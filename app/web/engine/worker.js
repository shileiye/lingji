// Lingji recognition worker. Wraps tinyasr's C API compiled to WebAssembly:
// one Models per loaded model file, one live Session per recording, plus chunked file transcription.
let x = null;
let MEM = null;
const models = {};
const BEAM = 1; // greedy full-context passes: fast enough for live re-decoding in wasm
let S = 0;
let M = 0;
let vad = null;
let para = null;

function mem() {
  return new Uint8Array(MEM.buffer);
}

function str(p) {
  if (!p) return null;
  const m = mem();
  let e = p;
  while (m[e]) e++;
  return new TextDecoder().decode(m.slice(p, e));
}

function put(b) {
  const p = x.tinyasr_alloc(b.length);
  mem().set(b, p);
  return [p, b.length];
}

function cstr(s) {
  return put(new TextEncoder().encode(s + "\0"));
}

function free(pair) {
  x.tinyasr_dealloc(pair[0], pair[1]);
}

function withPcm(a, fn) {
  const p = x.tinyasr_alloc(a.length * 4);
  new Float32Array(MEM.buffer, p, a.length).set(a);
  try {
    return fn(p);
  } finally {
    x.tinyasr_dealloc(p, a.length * 4);
  }
}

function load(file, buf) {
  if (models[file]) return;
  const a = put(new Uint8Array(buf));
  const v = put(vad);
  const err = x.tinyasr_alloc(256);
  const m = x.tinyasr_load(a[0], a[1], v[0], v[1], err, 256);
  free(a);
  free(v);
  const e = str(err);
  x.tinyasr_dealloc(err, 256);
  if (!m) throw new Error(e || "could not load " + file);
  if (para) {
    const pb = put(para);
    const pe = x.tinyasr_alloc(256);
    x.tinyasr_set_para(m, pb[0], pb[1], pe, 256);
    free(pb);
    x.tinyasr_dealloc(pe, 256);
  }
  models[file] = m;
}

// tinyasr recognizes exactly one language per session; tinylid picks it before recognition.
function create(make, lang) {
  const l = cstr(lang || "");
  const err = x.tinyasr_alloc(512);
  mem()[err] = 0;
  const p = make(l[0], err, 512);
  const e = str(err);
  free(l);
  x.tinyasr_dealloc(err, 512);
  if (!p) throw new Error(e || "could not start recognition");
  return p;
}

function newSession(lang) {
  return create(
    (l, err, n) => x.tinyasr_session_new(M, l, x.tinyasr_clock(), BEAM, 0, err, n),
    lang
  );
}

function stop(extra) {
  if (!S) return;
  let ev = [];
  try {
    ev = JSON.parse(str(x.tinyasr_session_finish(S)) || "[]");
  } catch (e) {
    ev = [];
  }
  postMessage(Object.assign({ type: "events", ev, final: true }, extra || {}));
  x.tinyasr_session_free(S);
  S = 0;
}

onmessage = async (ev) => {
  const m = ev.data;
  try {
    if (m.type === "init") {
      vad = new Uint8Array(m.vad);
      para = m.para ? new Uint8Array(m.para) : null;
      const now = () => performance.now() / 1000;
      x = new WebAssembly.Instance(new WebAssembly.Module(m.wasm), { env: { now } }).exports;
      MEM = x.memory;
      postMessage({ type: "ready", threads: 1 });
    } else if (m.type === "model") {
      const t = performance.now();
      try {
        load(m.file, m.buf);
        postMessage({ type: "loaded", file: m.file, ms: performance.now() - t });
      } catch (e) {
        postMessage({ type: "modelError", file: m.file, text: String((e && e.message) || e) });
      }
    } else if (m.type === "start") {
      stop();
      M = models[m.file];
      S = newSession(m.lang);
    } else if (m.type === "replay") {
      // Auto-detect switched the language: drop the old session and replay the recording so far.
      if (S) {
        x.tinyasr_session_free(S);
        S = 0;
      }
      M = models[m.file];
      S = newSession(m.lang);
      const out = [];
      for (const c of m.chunks) {
        out.push(...JSON.parse(str(withPcm(c, (p) => x.tinyasr_session_push(S, p, c.length))) || "[]"));
      }
      postMessage({ type: "events", reset: true, ev: out });
      if (m.finish) {
        stop();
        postMessage({ type: "stopped" });
      }
    } else if (m.type === "audio") {
      if (S) {
        const evs = JSON.parse(str(withPcm(m.x, (p) => x.tinyasr_session_push(S, p, m.x.length))) || "[]");
        if (evs.length) postMessage({ type: "events", ev: evs });
      }
    } else if (m.type === "stop") {
      stop();
      postMessage({ type: "stopped" });
    } else if (m.type === "file") {
      stop();
      const t = performance.now();
      const totalSec = m.x.length / 16000;
      const f = create((l, err, n) => x.tinyasr_file_new(models[m.file], l, BEAM, err, n), m.lang);
      const drain = () => {
        for (let r; (r = x.tinyasr_file_next(f)); ) {
          const words = JSON.parse(str(r) || "[]");
          if (words.length) postMessage({ type: "events", ev: [{ type: "commit", words }] });
          postMessage({
            type: "progress",
            done: totalSec > 0 ? Math.min(1, x.tinyasr_file_position(f) / totalSec) : 1,
            lang: str(x.tinyasr_file_lang(f)),
          });
        }
      };
      try {
        for (let off = 0; off < m.x.length; off += 80000) {
          const ch = m.x.subarray(off, Math.min(off + 80000, m.x.length));
          withPcm(ch, (p) => x.tinyasr_file_push(f, p, ch.length));
          drain();
        }
        x.tinyasr_file_finish(f);
        drain();
        const lang = str(x.tinyasr_file_lang(f));
        postMessage({ type: "filedone", rtf: (performance.now() - t) / 1000 / Math.max(0.001, totalSec), lang });
      } finally {
        x.tinyasr_file_free(f);
      }
    }
  } catch (err) {
    postMessage({ type: "error", text: String((err && err.stack) || err) });
  }
};
