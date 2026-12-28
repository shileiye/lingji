/* Lingji engine bridge: tinyasr (WebAssembly) + microphone + playback + local history.
 * All audio stays on this device. Flutter talks to this class through dart:js_interop.
 */
(function () {
  "use strict";

  const CACHE_NAME = "lingji-models-v1";
  const HISTORY_KEY = "lingji.history.v1";
  const LID_AT = [[1, 0.85], [2, 0.75], [5, 0.6], [10, 0.6], [20, 0.6]];
  const LID_MOVE = 0.4;
  const CODES = { nn: "no-Nynorsk", kmr: "ku-Kurmanji", ckb: "ku-Sorani" };
  const base = (t) => String(t).split("-")[0].toLowerCase();

  function bytesToU8(v) {
    if (v instanceof Uint8Array) return v;
    if (v instanceof ArrayBuffer) return new Uint8Array(v);
    if (ArrayBuffer.isView(v)) return new Uint8Array(v.buffer, v.byteOffset, v.byteLength);
    return new Uint8Array(v);
  }

  async function fetchBytes(url, timeoutMs) {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), timeoutMs || 45000);
    try {
      const r = await fetch(url, { signal: ctl.signal });
      if (!r.ok) throw new Error(r.status + " " + (r.statusText || ""));
      return await r.arrayBuffer();
    } finally {
      clearTimeout(timer);
    }
  }

  async function fetchWithProgress(url, onProgress, idleMs) {
    const ctl = new AbortController();
    let timer = null;
    const arm = () => {
      if (timer) clearTimeout(timer);
      timer = setTimeout(() => ctl.abort(), idleMs || 30000);
    };
    arm();
    try {
      const r = await fetch(url, { signal: ctl.signal });
      if (!r.ok) throw new Error(r.status + " " + (r.statusText || ""));
      const total = +r.headers.get("content-length") || 0;
      if (!r.body) {
        const b = await r.arrayBuffer();
        if (onProgress) onProgress(b.byteLength, total || b.byteLength);
        return b;
      }
      const reader = r.body.getReader();
      const parts = [];
      let got = 0;
      let last = 0;
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        arm();
        parts.push(value);
        got += value.length;
        const now = performance.now();
        if (onProgress && (now - last > 70 || !total)) {
          last = now;
          onProgress(got, total || 0);
        }
      }
      if (onProgress) onProgress(got, total || got);
      const out = new Uint8Array(got);
      let off = 0;
      for (const p of parts) {
        out.set(p, off);
        off += p.length;
      }
      return out.buffer;
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  async function gunzip(buf) {
    const b = new Uint8Array(buf, 0, Math.min(2, buf.byteLength));
    if (b[0] !== 0x1f || b[1] !== 0x8b) return buf;
    if (typeof DecompressionStream === "undefined") throw new Error("当前浏览器不支持 gzip 解压");
    return new Response(new Blob([buf]).stream().pipeThrough(new DecompressionStream("gzip"))).arrayBuffer();
  }

  function wavBlob(chunks) {
    let n = 0;
    for (const c of chunks) n += c.length;
    const b = new DataView(new ArrayBuffer(44 + 2 * n));
    const putStr = (o, t) => {
      for (let i = 0; i < t.length; i++) b.setUint8(o + i, t.charCodeAt(i));
    };
    putStr(0, "RIFF");
    b.setUint32(4, 36 + 2 * n, true);
    putStr(8, "WAVEfmt ");
    b.setUint32(16, 16, true);
    b.setUint16(20, 1, true);
    b.setUint16(22, 1, true);
    b.setUint32(24, 16000, true);
    b.setUint32(28, 32000, true);
    b.setUint16(32, 2, true);
    b.setUint16(34, 16, true);
    putStr(36, "data");
    b.setUint32(40, 2 * n, true);
    let o = 44;
    for (const c of chunks) {
      for (let i = 0; i < c.length; i++) {
        const v = Math.max(-1, Math.min(1, c[i]));
        b.setInt16(o, v < 0 ? v * 32768 : v * 32767, true);
        o += 2;
      }
    }
    return new Blob([b], { type: "audio/wav" });
  }

  // ---- IndexedDB for meeting audio blobs ----
  let _dbPromise = null;
  function openDB() {
    if (!_dbPromise) {
      _dbPromise = new Promise((resolve, reject) => {
        try {
          const req = indexedDB.open("lingji-media", 1);
          req.onupgradeneeded = () => {
            const db = req.result;
            if (!db.objectStoreNames.contains("audio")) db.createObjectStore("audio");
          };
          req.onsuccess = () => resolve(req.result);
          req.onerror = () => reject(req.error || new Error("IndexedDB unavailable"));
        } catch (e) {
          reject(e);
        }
      });
    }
    return _dbPromise;
  }
  async function idbPut(key, blob) {
    const db = await openDB();
    return new Promise((resolve, reject) => {
      const tx = db.transaction("audio", "readwrite");
      tx.objectStore("audio").put(blob, key);
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => reject(tx.error || new Error("audio save failed"));
    });
  }
  async function idbGet(key) {
    const db = await openDB();
    return new Promise((resolve, reject) => {
      const tx = db.transaction("audio", "readonly");
      const req = tx.objectStore("audio").get(key);
      req.onsuccess = () => resolve(req.result || null);
      req.onerror = () => reject(req.error || new Error("audio read failed"));
    });
  }
  async function idbDelete(key) {
    const db = await openDB();
    return new Promise((resolve, reject) => {
      const tx = db.transaction("audio", "readwrite");
      tx.objectStore("audio").delete(key);
      tx.oncomplete = () => resolve(true);
      tx.onerror = () => reject(tx.error || new Error("audio delete failed"));
    });
  }

  class TinyAsrEngine {
    constructor() {
      this._eventHandler = null;
      this.catalog = [];
      this.remoteBases = [];
      this.bundled = {};
      this.sizeMb = {};
      this.modelOf = {};
      this.loaded = {};
      this.loading = {};
      this.cached = new Set();
      this._pendingModel = {};
      this._lidWait = {};
      this._lidSeq = 0;
      this.rec = null;
      this.mic = null;
      this.recAudio = [];
      this.recTotal = 0;
      this.epoch = 0;
      this.mode = "idle";
      this.rate = 1;
      this.audio = null;
      this.audioDuration = 0;
      this.currentAudioBlob = null;
      this.currentAudioUrl = null;
      this.currentFile = null;
      this.lidLangs = null;
      this._lastTick = 0;
    }

    setEventHandler(fn) {
      this._eventHandler = fn;
    }

    emit(ev) {
      if (!this._eventHandler) return;
      try {
        this._eventHandler(ev);
      } catch (e) {
        console.error("event handler", e);
      }
    }

    post(msg) {
      if (this.worker) this.worker.postMessage(msg);
    }

    cacheKey(file) {
      return location.origin + "/__lingji_models__/" + encodeURIComponent(file);
    }

    async pickWasm(rt) {
      try {
        const b = await fetchBytes(rt + "tinyasr-relaxed.wasm", 30000);
        if (typeof WebAssembly.validate !== "function" || WebAssembly.validate(b)) return b;
      } catch (e) {
        console.warn("relaxed wasm unavailable", e);
      }
      return await fetchBytes(rt + "tinyasr.wasm", 30000);
    }

    async init(opt) {
      this.catalog = opt.catalog || [];
      this.remoteBases = opt.remoteBases || [];
      this.bundled = opt.bundled || {};
      this.runtimeBase = opt.runtimeBase || "models/runtime/";
      this.defaultLang = opt.defaultLang || "zh";
      for (const M of this.catalog) {
        this.sizeMb[M.file] = M.mb;
        for (const l of M.langs) {
          const b = base(l);
          if (!(b in this.modelOf)) this.modelOf[b] = M.file;
        }
      }
      this._pendingModel = {};
      this.epoch = (this.epoch || 0) + 1;
      const rt = this.runtimeBase;
      this.emit({ type: "initProgress", stage: "runtime", value: 0.04, text: "加载 WebAssembly 引擎" });
      const [wasm, vadGz, paraGz, lidGz] = await Promise.all([
        this.pickWasm(rt),
        fetchBytes(rt + "silero_vad.onnx.gz"),
        fetchBytes(rt + "tinypar.tpar.gz").catch(() => null),
        fetchBytes(rt + "tinylid.bin.gz").catch(() => null),
      ]);
      this.emit({ type: "initProgress", stage: "runtime", value: 0.16, text: "解压语音运行时" });
      const vad = await gunzip(vadGz);
      const para = paraGz ? await gunzip(paraGz).catch(() => null) : null;
      const lidModel = lidGz ? await gunzip(lidGz).catch(() => null) : null;
      this.vad = new Uint8Array(vad);
      this.para = para ? new Uint8Array(para) : null;

      this.worker = new Worker(new URL("engine/worker.js", document.baseURI).href);
      this.worker.onmessage = (ev) => this.onWorker(ev.data);
      this.worker.onerror = (e) => {
        const msg = "识别引擎异常：" + ((e && e.message) || "worker error");
        this.emit({ type: "error", message: msg });
      };
      await new Promise((resolve, reject) => {
        this._initResolve = resolve;
        this._initReject = reject;
        this.worker.postMessage({ type: "init", wasm, vad: this.vad, para: this.para });
      });
      this._initResolve = null;
      this._initReject = null;

      this.lid = null;
      this.lidLangs = null;
      if (lidModel) {
        this.emit({ type: "initProgress", stage: "lid", value: 0.22, text: "加载语种识别模型" });
        try {
          const lw = new Worker(new URL("engine/lid_worker.js", document.baseURI).href);
          lw.onmessage = (ev) => this.onLid(ev.data);
          lw.onerror = (e) => console.warn("lid worker error", e);
          await new Promise((resolve, reject) => {
            this._lidReadyResolve = resolve;
            this._lidReadyReject = reject;
            lw.postMessage({ type: "init", wasm, model: lidModel });
          });
          this.lid = lw;
        } catch (e) {
          console.warn("tinylid init failed", e);
          this.lid = null;
          this.lidLangs = null;
        }
      }

      this.emit({ type: "initProgress", stage: "model", value: 0.3, text: "加载内置中文模型", file: "zh.tzf" });
      await this.ensureModel("zh.tzf");

      try {
        const cache = await caches.open(CACHE_NAME);
        for (const M of this.catalog) {
          if (this.bundled[M.file]) continue;
          const hit = await cache.match(this.cacheKey(M.file));
          if (hit) this.cached.add(M.file);
        }
      } catch (e) {
        console.warn("cache enumeration failed", e);
      }
      this.emit({ type: "initProgress", stage: "done", value: 1, text: "准备就绪" });
      return {
        loaded: Object.keys(this.loaded),
        cached: Array.from(this.cached),
        lidLangs: this.lidLangs || [],
        threads: 1,
      };
    }

    onWorker(m) {
      switch (m.type) {
        case "ready":
          if (this._initResolve) {
            const r = this._initResolve;
            this._initResolve = null;
            r();
          }
          break;
        case "loaded": {
          const p = this._pendingModel[m.file];
          if (p) {
            delete this._pendingModel[m.file];
            p.resolve(m);
          }
          break;
        }
        case "modelError": {
          const p = this._pendingModel[m.file];
          if (p) {
            delete this._pendingModel[m.file];
            p.reject(new Error(m.text || "模型加载失败"));
          } else {
            this.emit({ type: "error", message: m.text || "模型加载失败" });
          }
          break;
        }
        case "events":
          this.emit({ type: "events", ev: m.ev || [], reset: !!m.reset, final: !!m.final });
          break;
        case "stopped":
          this.emit({ type: "sessionState", state: "stopped" });
          break;
        case "progress":
          this.emit({ type: "fileProgress", done: m.done, lang: m.lang });
          break;
        case "filedone":
          this.emit({ type: "fileDone", rtf: m.rtf, lang: m.lang });
          break;
        case "error": {
          if (this._initReject) {
            const r = this._initReject;
            this._initResolve = null;
            this._initReject = null;
            r(new Error(m.text || "引擎初始化失败"));
          } else {
            this.emit({ type: "error", message: m.text || "引擎错误" });
          }
          break;
        }
        default:
          break;
      }
    }

    onLid(m) {
      if (m.type === "ready") {
        this.lidLangs = m.langs || [];
        if (this._lidReadyResolve) {
          const r = this._lidReadyResolve;
          this._lidReadyResolve = null;
          this._lidReadyReject = null;
          r();
        }
      } else if (m.type === "probs") {
        const w = this._lidWait[m.id];
        delete this._lidWait[m.id];
        if (w) w(m.probs);
      } else if (m.type === "error") {
        if (m.id === undefined && this._lidReadyReject) {
          const r = this._lidReadyReject;
          this._lidReadyResolve = null;
          this._lidReadyReject = null;
          r(new Error(m.text || "tinylid init failed"));
        } else {
          const w = this._lidWait[m.id];
          delete this._lidWait[m.id];
          if (w) w(null);
        }
      }
    }

    // ---- model management ----
    async loadModelBytes(file) {
      const fallbackTotal = Math.round((this.sizeMb[file] || 35) * 1e6);
      if (this.bundled[file]) {
        const url = this.bundled[file];
        this.emit({ type: "modelEvent", file, phase: "download", loaded: 0, total: fallbackTotal, bundled: true, source: "bundled" });
        const gz = await fetchWithProgress(url, (loaded, total) => {
          this.emit({ type: "modelEvent", file, phase: "download", loaded, total: total || fallbackTotal, bundled: true, source: "bundled" });
        });
        this.emit({ type: "modelEvent", file, phase: "decompress", bundled: true });
        return { buf: await gunzip(gz), fromCache: true, bundled: true };
      }
      let cache = null;
      try {
        cache = await caches.open(CACHE_NAME);
        const hit = await cache.match(this.cacheKey(file));
        if (hit) {
          this.cached.add(file);
          this.emit({ type: "modelEvent", file, phase: "cache", source: "cache" });
          const gz = await hit.arrayBuffer();
          this.emit({ type: "modelEvent", file, phase: "decompress", source: "cache" });
          return { buf: await gunzip(gz), fromCache: true };
        }
      } catch (e) {
        console.warn("model cache read failed", e);
      }
      let lastErr = null;
      for (const baseUrl of this.remoteBases) {
        const url = baseUrl + "models/" + file + ".gz";
        try {
          this.emit({ type: "modelEvent", file, phase: "download", loaded: 0, total: fallbackTotal, source: baseUrl });
          const gz = await fetchWithProgress(url, (loaded, total) => {
            this.emit({ type: "modelEvent", file, phase: "download", loaded, total: total || fallbackTotal, source: baseUrl });
          });
          if (cache) {
            try {
              await cache.put(this.cacheKey(file), new Response(gz, { headers: { "Content-Type": "application/gzip" } }));
              this.cached.add(file);
            } catch (e) {
              console.warn("model cache write failed", e);
            }
          }
          this.emit({ type: "modelEvent", file, phase: "decompress", source: baseUrl });
          return { buf: await gunzip(gz), fromCache: false };
        } catch (e) {
          lastErr = e;
          console.warn("model download failed", url, e);
        }
      }
      throw new Error("无法下载模型 " + file + "：" + ((lastErr && (lastErr.message || lastErr)) || "网络不可用"));
    }

    async ensureModel(file) {
      if (!file) throw new Error("缺少模型文件名");
      if (!file.endsWith(".tzf")) file += ".tzf";
      if (this.loaded[file]) return;
      if (this.loading[file]) return this.loading[file];
      const p = (async () => {
        const t0 = performance.now();
        try {
          const { buf, fromCache } = await this.loadModelBytes(file);
          this.emit({ type: "modelEvent", file, phase: "load", cached: fromCache || this.cached.has(file) });
          const res = await new Promise((resolve, reject) => {
            this._pendingModel[file] = { resolve, reject };
            try {
              this.worker.postMessage({ type: "model", file, buf }, [buf]);
            } catch (e) {
              delete this._pendingModel[file];
              reject(e);
            }
          });
          this.loaded[file] = true;
          this.emit({
            type: "modelEvent",
            file,
            phase: "loaded",
            ms: (res && res.ms) || Math.round(performance.now() - t0),
            cached: fromCache || this.cached.has(file),
          });
        } catch (e) {
          this.emit({ type: "modelEvent", file, phase: "error", message: String((e && e.message) || e) });
          throw e;
        } finally {
          delete this.loading[file];
        }
      })();
      this.loading[file] = p;
      return p;
    }

    async deleteCachedModel(file) {
      if (!this.bundled[file]) {
        try {
          const cache = await caches.open(CACHE_NAME);
          await cache.delete(this.cacheKey(file));
        } catch (e) {
          console.warn("cache delete failed", e);
        }
        this.cached.delete(file);
      }
      return { cached: Array.from(this.cached), loaded: Object.keys(this.loaded) };
    }

    async listCachedModels() {
      return { cached: Array.from(this.cached), loaded: Object.keys(this.loaded) };
    }

    // ---- language helpers ----
    savedLang() {
      let l = null;
      try {
        l = localStorage.getItem("lingji.lang");
      } catch (e) {}
      return l && l in this.modelOf ? l : null;
    }

    saveLang(l) {
      try {
        localStorage.setItem("lingji.lang", l);
      } catch (e) {}
    }

    variantOf(M, l) {
      if (!M) return l;
      const v = M.langs.filter((t) => base(t) === base(l));
      let picked = null;
      try {
        picked = localStorage.getItem("lingji.variant." + base(l));
      } catch (e) {}
      return v.includes(picked) ? picked : v[0] || l;
    }

    code(file, l) {
      const M = this.catalog.find((m) => m.file === file);
      l = CODES[l] || l;
      if (M && M.langs.includes(l)) return l;
      return this.variantOf(M, l);
    }

    // ---- microphone ----
    async openMic(raw, onChunk) {
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: raw ? { echoCancellation: false, noiseSuppression: false, autoGainControl: false } : true,
      });
      const ctx = new AudioContext();
      const proc = `class P extends AudioWorkletProcessor{constructor(){super();this.r=sampleRate/16000;this.t=0;this.p=0;this.q=0;this.o=[]}
process(i){const c=i[0][0];if(!c)return true;const r=this.r,n=c.length,x=new Float32Array(n);
for(let j=0;j<n;j++){const a=j>0?c[j-1]:this.p,b=c[j],d=j+1<n?c[j+1]:c[j];x[j]=r>=2?(a+b+d)/3:b}
let t=this.t;while(t<n-1){const k=Math.floor(t),f=t-k,a=k<0?this.q:x[k];this.o.push(a+(x[k+1]-a)*f);t+=r}
this.t=t-n;this.p=c[n-1];this.q=x[n-1];
if(this.o.length>=640){const o=Float32Array.from(this.o);this.o=[];this.port.postMessage(o,[o.buffer])}return true}}
registerProcessor("p",P)`;
      await ctx.audioWorklet.addModule(URL.createObjectURL(new Blob([proc], { type: "text/javascript" })));
      const src = ctx.createMediaStreamSource(stream);
      const node = new AudioWorkletNode(ctx, "p");
      node.port.onmessage = (ev) => onChunk(ev.data);
      src.connect(node);
      if (ctx.state === "suspended") await ctx.resume();
      return { stream, ctx };
    }

    closeMic(m) {
      if (!m) return;
      try {
        m.stream.getTracks().forEach((t) => t.stop());
      } catch (e) {}
      try {
        m.ctx.close();
      } catch (e) {}
    }

    // ---- recording ----
    async startRecording(opt) {
      if (this.rec) throw new Error("当前正在录音");
      const file = opt.file;
      await this.ensureModel(file);
      this.releaseAudio();
      this.currentFile = null;
      this.recAudio = [];
      this.recTotal = 0;
      this._lastTick = 0;
      this.epoch = (this.epoch || 0) + 1;
      const rec = {
        epoch: this.epoch,
        lang: this.code(file, opt.lang),
        file,
        auto: !!opt.auto,
        step: 0,
        busy: false,
        done: false,
        confirmed: false,
        cleared: false,
        raw: true,
        peak: 0,
        silenceChecked: false,
      };
      this.rec = rec;
      this.mode = "recording";
      let mic;
      try {
        mic = await this.openMic(true, (x) => this.onMicChunk(x, rec));
      } catch (e) {
        if (this.rec === rec) this.rec = null;
        this.mode = "idle";
        throw new Error("无法使用麦克风：" + ((e && e.message) || e));
      }
      if (this.rec !== rec) {
        this.closeMic(mic);
        return;
      }
      this.mic = mic;
      this.post({ type: "start", file, lang: rec.lang });
      this.emit({ type: "sessionState", state: "listening", file, lang: rec.lang, auto: rec.auto });
    }

    onMicChunk(x, rec) {
      if (rec.done || this.rec !== rec) return;
      const copy = x.slice();
      let peak = 0;
      let sum = 0;
      for (let i = 0; i < copy.length; i++) {
        const v = copy[i];
        const a = v < 0 ? -v : v;
        if (a > peak) peak = a;
        sum += v * v;
      }
      if (peak > rec.peak) rec.peak = peak;
      this.recAudio.push(copy);
      this.recTotal += copy.length;
      const now = performance.now();
      if (now - this._lastTick > 70) {
        this._lastTick = now;
        const rms = Math.sqrt(sum / Math.max(1, copy.length));
        const level = Math.min(1, Math.max(0, Math.pow(rms * 6.0, 0.6)));
        this.emit({ type: "recTick", elapsed: this.recTotal / 16000, level });
      }
      if (!rec.silenceChecked && this.recTotal >= 2 * 16000) {
        rec.silenceChecked = true;
        if (rec.peak < 0.001 && rec.raw) {
          // Some setups deliver only zeros without browser processing; reopen once with processing enabled.
          rec.raw = false;
          rec.peak = 0;
          const old = this.mic;
          this.mic = null;
          this.closeMic(old);
          this.openMic(false, (y) => this.onMicChunk(y, rec))
            .then((m) => {
              if (this.rec === rec && !rec.done) this.mic = m;
              else this.closeMic(m);
            })
            .catch((err) => this.emit({ type: "status", code: "micFallbackFailed", message: String((err && err.message) || err) }));
        }
      }
      try {
        this.worker.postMessage({ type: "audio", x }, [x.buffer]);
      } catch (e) {
        console.warn("audio post failed", e);
      }
      if (rec.auto && !rec.done) this.autoStep(rec);
    }

    mergedAudio() {
      let n = 0;
      for (const c of this.recAudio) n += c.length;
      const x = new Float32Array(n);
      let k = 0;
      for (const c of this.recAudio) {
        x.set(c, k);
        k += c.length;
      }
      return x;
    }

    async stopRecording() {
      const rec = this.rec;
      if (!rec) return;
      this.rec = null;
      rec.done = true;
      const mic = this.mic;
      this.mic = null;
      this.closeMic(mic);
      this.releaseAudio();
      this.currentAudioBlob = wavBlob(this.recAudio);
      this.currentAudioUrl = URL.createObjectURL(this.currentAudioBlob);
      this.audioDuration = this.recTotal / 16000;
      this.mode = "playback";
      this.setupAudio(this.currentAudioUrl, this.audioDuration);
      this.emit({ type: "audioReady", url: this.currentAudioUrl, duration: this.audioDuration, source: "recording" });
      this.post({ type: "stop" });
      if (rec.auto && !rec.confirmed) {
        try {
          await this.finalCheck(rec);
        } catch (e) {
          console.warn("finalCheck failed", e);
        }
      }
    }

    // ---- language ID ----
    detect(x) {
      if (!this.lid || !this.lidLangs) return Promise.resolve(null);
      const id = ++this._lidSeq;
      return new Promise((res) => {
        this._lidWait[id] = (probs) => {
          if (!probs) return res(null);
          const top = Array.from(probs)
            .map((p, i) => ({ lang: this.lidLangs[i], p }))
            .sort((a, b) => b.p - a.p)
            .slice(0, 5);
          res({ lang: top[0].lang, p: top[0].p, top });
        };
        try {
          this.lid.postMessage({ type: "predict", id, x });
        } catch (e) {
          delete this._lidWait[id];
          res(null);
        }
      });
    }

    // Only speech frames: 30 ms frames louder than the noise floor (+12 dB, at least -55 dBFS), padded 200 ms.
    speechOnly(a) {
      const hop = 480;
      const nf = Math.floor(a.length / hop);
      if (!nf) return a.subarray(0, 0);
      const db = new Float32Array(nf);
      for (let f = 0; f < nf; f++) {
        let e = 0;
        for (let i = f * hop; i < (f + 1) * hop; i++) e += a[i] * a[i];
        db[f] = 10 * Math.log10(e / hop + 1e-12);
      }
      const sorted = Array.from(db).sort((x, y) => x - y);
      const floor = sorted[Math.floor(nf * 0.1)];
      const thr = Math.max(floor + 12, -55);
      const pad = Math.round(0.2 / 0.03);
      const keep = new Uint8Array(nf);
      for (let f = 0; f < nf; f++) {
        if (db[f] > thr) {
          for (let g = Math.max(0, f - pad); g <= Math.min(nf - 1, f + pad); g++) keep[g] = 1;
        }
      }
      let count = 0;
      for (let f = 0; f < nf; f++) count += keep[f];
      const out = new Float32Array(count * hop);
      let o = 0;
      for (let f = 0; f < nf; f++) {
        if (keep[f]) {
          out.set(a.subarray(f * hop, (f + 1) * hop), o);
          o += hop;
        }
      }
      return out;
    }

    async verdict(x, sec, minP) {
      const sp = this.speechOnly(x);
      if (sp.length < sec * 16000) return undefined;
      const r = await this.detect(sp.slice(0, Math.round(sec * 16000)));
      if (r) {
        r.sure = r.p >= minP && r.lang !== "other";
        this.emit({ type: "lid", top: r.top, speechSec: sec, minP, sure: r.sure });
      }
      return r;
    }

    likeliest(r) {
      return (r.top || []).find((t) => t.lang in this.modelOf && t.p >= 0.1) || null;
    }

    autoStep(rec) {
      if (rec.busy || rec.done || rec.step >= LID_AT.length || !this.lidLangs) return;
      const [sec, minP] = LID_AT[rec.step];
      if (this.recTotal < sec * 16000) return;
      rec.busy = true;
      const x = this.mergedAudio();
      this.verdict(x, sec, minP)
        .then((r) => {
          rec.busy = false;
          if (r !== undefined) rec.step++;
          if (!r || !r.sure) return;
          if (!(r.lang in this.modelOf)) {
            if (this.rec === rec) this.emit({ type: "status", code: "unsupported", lang: r.lang, p: r.p, staying: rec.lang });
            return;
          }
          if (base(r.lang) === base(rec.lang)) {
            rec.confirmed = true;
            this.saveLang(r.lang);
            if (this.rec === rec) this.emit({ type: "status", code: "confirmed", lang: r.lang, p: r.p, file: rec.file });
            return;
          }
          if (rec.confirmed && r.p < 0.8) return;
          this.saveLang(r.lang);
          rec.confirmed = true;
          this.switchTo(rec, r, true, false).catch((e) =>
            this.emit({ type: "status", code: "switchFailed", lang: r.lang, message: String((e && e.message) || e) })
          );
        })
        .catch((e) => {
          rec.busy = false;
          console.warn("autoStep failed", e);
        });
    }

    async finalCheck(rec) {
      if (rec.confirmed || !this.recAudio.length) return;
      const x = this.mergedAudio();
      const sec = this.speechOnly(x).length / 16000;
      if (sec < 0.5 || sec > 30) return;
      const r = await this.verdict(x, sec, 0.6);
      if (!r) return;
      if (r.sure) {
        if (!(r.lang in this.modelOf)) {
          this.emit({ type: "status", code: "unsupported", lang: r.lang, p: r.p, staying: rec.lang });
          return;
        }
        this.saveLang(r.lang);
        if (base(r.lang) !== base(rec.lang)) await this.switchTo(rec, r, true, true);
        return;
      }
      const t = this.likeliest(r);
      if (t && t.p >= LID_MOVE && base(t.lang) !== base(rec.lang)) await this.switchTo(rec, t, false, true);
    }

    async switchTo(rec, r, sure, finish) {
      const file = this.modelOf[r.lang];
      if (!file) return;
      if (rec.epoch !== this.epoch) return;
      const live = this.rec === rec && !rec.done;
      this.emit({
        type: "status",
        code: "switching",
        lang: r.lang,
        p: r.p,
        sure,
        file,
        live,
        finish,
        needDownload: !this.loaded[file] && !this.loading[file],
      });
      await this.ensureModel(file);
      if (rec.epoch !== this.epoch) return;
      if (this.mode === "file" || rec.cleared) return;
      if (this.rec && this.rec !== rec) return;
      const stillLive = this.rec === rec && !rec.done;
      rec.lang = this.code(file, r.lang);
      rec.file = file;
      rec.confirmed = true;
      this.emit({ type: "status", code: "switched", lang: r.lang, p: r.p, sure, file, live: stillLive, finish: finish || !stillLive });
      this.post({ type: "replay", file, lang: rec.lang, chunks: this.recAudio.map((c) => c.slice()), finish: finish || !stillLive });
    }

    // ---- file import & transcription ----
    pickAudioFile(opt) {
      return new Promise((resolve) => {
        if (this.rec) return resolve({ cancelled: false, error: "请先停止录音，再导入音频文件" });
        const input = document.createElement("input");
        input.type = "file";
        input.accept = "audio/*,video/*";
        input.style.display = "none";
        let settled = false;
        const done = (v) => {
          if (settled) return;
          settled = true;
          input.remove();
          resolve(v);
        };
        input.onchange = async () => {
          const f = input.files && input.files[0];
          if (!f) return done({ cancelled: true });
          try {
            const res = await this.transcribeFile(f, opt);
            done(Object.assign({ cancelled: false, name: f.name }, res || {}));
          } catch (e) {
            done({ cancelled: false, name: f.name, error: String((e && e.message) || e) });
          }
        };
        input.addEventListener("cancel", () => done({ cancelled: true }));
        document.body.appendChild(input);
        input.click();
      });
    }

    async transcribeFile(f, opt) {
      if (this.rec) throw new Error("请先停止当前录音");
      this.epoch = (this.epoch || 0) + 1;
      const myEpoch = this.epoch;
      this.mode = "file";
      this.releaseAudio();
      this.currentFile = f;
      this.currentAudioBlob = f;
      this.currentAudioUrl = URL.createObjectURL(f);
      this.emit({ type: "fileDecode", name: f.name });
      let dec;
      const tmp = new AudioContext();
      try {
        dec = await tmp.decodeAudioData(await f.arrayBuffer());
      } catch (e) {
        this.releaseAudio();
        this.mode = "idle";
        throw new Error("无法解码音频文件：" + ((e && e.message) || e));
      } finally {
        try {
          tmp.close();
        } catch (e) {}
      }
      const off = new OfflineAudioContext(1, Math.max(1, Math.ceil(dec.duration * 16000)), 16000);
      const src = off.createBufferSource();
      src.buffer = dec;
      src.connect(off.destination);
      src.start();
      const x = (await off.startRendering()).getChannelData(0).slice();
      const duration = x.length / 16000;
      if (myEpoch !== this.epoch) return { cancelled: true };
      this.audioDuration = duration;
      this.setupAudio(this.currentAudioUrl, duration);
      this.emit({ type: "audioReady", url: this.currentAudioUrl, duration, source: "file", name: f.name });

      let L = null;
      let file = null;
      let p = 0;
      let sure = false;
      if (opt.auto) {
        this.emit({ type: "status", code: "detectingFile", name: f.name });
        let r = null;
        let first = null;
        const sp = this.speechOnly(x).length / 16000;
        const seq = [[Math.min(30, sp), 0.6], ...[...LID_AT].reverse()];
        for (const [sec, minP] of seq) {
          if (sec < 0.5) continue;
          r = await this.verdict(x, sec, minP);
          first = first || r;
          if (r && r.sure) break;
        }
        if (r && r.sure && r.lang in this.modelOf) {
          L = r.lang;
          sure = true;
          p = r.p;
          this.saveLang(L);
        } else {
          const t = first && !first.sure ? this.likeliest(first) : null;
          if (t && (t.p >= LID_MOVE || !this.savedLang())) {
            L = t.lang;
            p = t.p;
          } else {
            L = this.savedLang() || this.defaultLang;
            p = 0;
          }
        }
        file = this.modelOf[L] || this.modelOf[this.defaultLang] || "zh.tzf";
        L = this.code(file, L);
      } else {
        L = opt.lang;
        file = opt.file;
        await this.ensureModel(file);
        L = this.code(file, L);
      }
      this.emit({ type: "status", code: "transcribing", lang: L, p, sure, file });
      await this.ensureModel(file);
      if (myEpoch !== this.epoch || this.mode !== "file") return { cancelled: true };
      this.post({ type: "file", file, x, lang: L });
      return { duration, lang: L, file, p, sure };
    }

    // ---- playback ----
    setupAudio(url, duration) {
      if (this.audio) {
        try {
          this.audio.pause();
        } catch (e) {}
      }
      const a = new Audio();
      a.preload = "auto";
      a.src = url;
      a.playbackRate = this.rate;
      this.audio = a;
      this.audioDuration = duration || 0;
    }

    releaseAudio() {
      if (this.audio) {
        try {
          this.audio.pause();
        } catch (e) {}
        try {
          this.audio.src = "";
        } catch (e) {}
        this.audio = null;
      }
      if (this.currentAudioUrl && String(this.currentAudioUrl).startsWith("blob:")) {
        try {
          URL.revokeObjectURL(this.currentAudioUrl);
        } catch (e) {}
      }
      this.currentAudioUrl = null;
      this.currentAudioBlob = null;
      this.audioDuration = 0;
    }

    audioState() {
      const a = this.audio;
      if (!a) return { time: 0, duration: 0, playing: false, ended: false };
      const d = isFinite(a.duration) && a.duration > 0 ? a.duration : this.audioDuration || 0;
      return { time: a.currentTime || 0, duration: d, playing: !a.paused && !a.ended, ended: !!a.ended };
    }

    async audioPlay() {
      const a = this.audio;
      if (!a) return this.audioState();
      const d = isFinite(a.duration) && a.duration > 0 ? a.duration : this.audioDuration || 0;
      if (a.ended || (d > 0 && a.currentTime >= d - 0.05)) {
        try {
          a.currentTime = 0;
        } catch (e) {}
      }
      try {
        await a.play();
      } catch (e) {
        return Object.assign(this.audioState(), { error: String((e && e.message) || e) });
      }
      return this.audioState();
    }

    audioPause() {
      if (this.audio) {
        try {
          this.audio.pause();
        } catch (e) {}
      }
      return this.audioState();
    }

    audioSeek(t) {
      const a = this.audio;
      if (a) {
        const d = isFinite(a.duration) && a.duration > 0 ? a.duration : this.audioDuration || 0;
        let v = Math.max(0, Number(t) || 0);
        if (d > 0) v = Math.min(v, Math.max(0, d - 0.02));
        try {
          a.currentTime = v;
        } catch (e) {}
      }
      return this.audioState();
    }

    audioSetRate(r) {
      this.rate = Number(r) || 1;
      if (this.audio) this.audio.playbackRate = this.rate;
      return this.audioState();
    }

    stopPlayback() {
      if (this.audio) {
        try {
          this.audio.pause();
        } catch (e) {}
      }
    }

    clearAudio() {
      this.epoch = (this.epoch || 0) + 1;
      this.releaseAudio();
      this.currentFile = null;
      this.recAudio = [];
      this.recTotal = 0;
      if (!this.rec) this.mode = "idle";
    }

    cancelPending() {
      this.epoch = (this.epoch || 0) + 1;
      if (!this.rec) this.mode = "idle";
    }

    // ---- history persistence ----
    loadMeta() {
      try {
        const raw = localStorage.getItem(HISTORY_KEY);
        const list = raw ? JSON.parse(raw) : [];
        return Array.isArray(list) ? list : [];
      } catch (e) {
        return [];
      }
    }

    saveMeta(list) {
      try {
        localStorage.setItem(HISTORY_KEY, JSON.stringify(list));
      } catch (e) {
        console.warn("history save failed", e);
      }
    }

    async saveHistory(meeting, includeAudio) {
      const list = this.loadMeta();
      const item = Object.assign({}, meeting);
      delete item.url;
      const idx = list.findIndex((x) => x.id === item.id);
      const existing = idx >= 0 ? list[idx] : null;
      item.hasAudio = !!(existing && existing.hasAudio);
      if (includeAudio && this.currentAudioBlob) {
        try {
          await idbPut(item.id, this.currentAudioBlob);
          item.hasAudio = true;
        } catch (e) {
          console.warn("audio persist failed", e);
        }
      }
      if (idx >= 0) list[idx] = item;
      else list.unshift(item);
      list.sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
      this.saveMeta(list);
      return list;
    }

    async listHistory() {
      return this.loadMeta();
    }

    async deleteHistory(id) {
      const list = this.loadMeta().filter((x) => x.id !== id);
      this.saveMeta(list);
      try {
        await idbDelete(id);
      } catch (e) {}
      return list;
    }

    async openHistoryAudio(id, duration) {
      this.epoch = (this.epoch || 0) + 1;
      this.releaseAudio();
      this.currentFile = null;
      try {
        const blob = await idbGet(id);
        if (!blob) {
          this.mode = "history";
          return { url: null, duration: 0 };
        }
        this.currentAudioBlob = blob;
        this.currentAudioUrl = URL.createObjectURL(blob);
        this.audioDuration = duration || 0;
        this.mode = "history";
        this.setupAudio(this.currentAudioUrl, duration || 0);
        return { url: this.currentAudioUrl, duration: duration || 0 };
      } catch (e) {
        console.warn("open history audio failed", e);
        return { url: null, duration: 0 };
      }
    }

    // ---- export helpers ----
    downloadCurrentAudio() {
      if (!this.currentAudioBlob) return false;
      const a = document.createElement("a");
      const url = URL.createObjectURL(this.currentAudioBlob);
      a.href = url;
      let ext = "wav";
      if (this.currentFile && this.currentFile.name && this.currentFile.name.includes(".")) {
        ext = this.currentFile.name.split(".").pop() || "wav";
      }
      a.download = "lingji-" + new Date().toISOString().slice(0, 19).replace(/[T:]/g, "-") + "." + ext;
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 3000);
      return true;
    }

    downloadText(filename, text) {
      const blob = new Blob(["\ufeff" + String(text || "")], { type: "text/plain;charset=utf-8" });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = filename || "lingji-transcript.txt";
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 3000);
      return true;
    }
  }

  window.TinyAsrEngine = TinyAsrEngine;
})();
