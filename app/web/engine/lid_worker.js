// Lingji language-ID worker: tinylid from the same tinyasr WebAssembly build.
let ex = null;
let MEM = null;
let h = 0;
let n = 0;
let langs = [];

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

onmessage = async (ev) => {
  const m = ev.data;
  try {
    if (m.type === "init") {
      const now = () => performance.now() / 1000;
      ex = new WebAssembly.Instance(new WebAssembly.Module(m.wasm), { env: { now } }).exports;
      MEM = ex.memory;
      const b = new Uint8Array(m.model);
      const p = ex.tinylid_alloc(b.length);
      mem().set(b, p);
      h = ex.tinylid_load(p, b.length);
      ex.tinylid_dealloc(p, b.length);
      if (!h) throw new Error("tinylid model load failed");
      n = ex.tinylid_num_languages(h);
      langs = [];
      for (let i = 0; i < n; i++) langs.push(str(ex.tinylid_language(h, i)));
      postMessage({ type: "ready", langs });
    } else if (m.type === "predict") {
      const a = ex.tinylid_alloc(m.x.length * 4);
      const o = ex.tinylid_alloc(n * 4);
      new Float32Array(MEM.buffer, a, m.x.length).set(m.x);
      const rc = ex.tinylid_predict(h, a, m.x.length, 16000, 0, o);
      const probs = new Float32Array(MEM.buffer, o, n).slice();
      ex.tinylid_dealloc(a, m.x.length * 4);
      ex.tinylid_dealloc(o, n * 4);
      postMessage({ type: "probs", id: m.id, probs: rc === 0 ? Array.from(probs) : null });
    }
  } catch (err) {
    postMessage({ type: "error", id: m.id, text: String((err && err.message) || err) });
  }
};
