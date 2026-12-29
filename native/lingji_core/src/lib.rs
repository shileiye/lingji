//! Lingji native core: tinyasr/tinylid FFI + cross-platform audio decode/encode.
//! C ABI is intentionally small so Dart `dart:ffi` can call it from a background isolate.
//! License: GPL-3.0-or-later (links tinyasr GPL-3.0 and libmp3lame LGPL-2.1).

use std::ffi::{c_char, c_float, c_int, c_void, CStr, CString};
use std::io::{BufWriter, Seek, SeekFrom, Write};
use std::path::Path;
use std::sync::OnceLock;
use std::time::Instant;

use serde_json::json;
use symphonia::core::codecs::{DecoderOptions, CODEC_TYPE_NULL};
use symphonia::core::formats::FormatOptions;
use symphonia::core::io::MediaSourceStream;
use symphonia::core::meta::MetadataOptions;
use symphonia::core::probe::Hint;

static START: OnceLock<Instant> = OnceLock::new();

fn mono_clock() -> f64 {
    START.get_or_init(Instant::now).elapsed().as_secs_f64()
}

unsafe fn cstr(p: *const c_char) -> Option<String> {
    if p.is_null() {
        None
    } else {
        Some(unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned())
    }
}

fn set_err(buf: *mut c_char, len: usize, msg: &str) {
    if buf.is_null() || len == 0 {
        return;
    }
    let bytes = msg.as_bytes();
    let n = bytes.len().min(len - 1);
    unsafe {
        std::ptr::copy_nonoverlapping(bytes.as_ptr(), buf as *mut u8, n);
        *buf.add(n) = 0;
    }
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s.replace('\0', ""))
        .unwrap_or_else(|_| CString::new("").unwrap())
        .into_raw()
}

#[no_mangle]
pub extern "C" fn lj_free_str(p: *mut c_char) {
    if !p.is_null() {
        unsafe {
            drop(CString::from_raw(p));
        }
    }
}

#[no_mangle]
pub extern "C" fn lj_version() -> u32 {
    1
}

// ---------------------------------------------------------------------------
// tinyasr models / sessions / file transcription
// ---------------------------------------------------------------------------

struct ModelHandle {
    m: tinyasr::Models,
}

struct SessionHandle {
    s: tinyasr::Session<'static>,
}

struct FileHandle {
    f: tinyasr::Transcription<'static>,
}

fn models_of<'a>(p: *const c_void) -> Option<&'a tinyasr::Models> {
    if p.is_null() {
        return None;
    }
    Some(unsafe { &(*(p as *const ModelHandle)).m })
}

fn models_of_mut<'a>(p: *mut c_void) -> Option<&'a mut tinyasr::Models> {
    if p.is_null() {
        return None;
    }
    Some(unsafe { &mut (*(p as *mut ModelHandle)).m })
}

/// Load a .tzf recognizer + silero_vad.onnx (+ optional tinypar .tpar) from disk.
/// `threads`: tinyasr's own worker threads (0/1 = single thread).
#[no_mangle]
pub unsafe extern "C" fn lj_load_models(
    asr_path: *const c_char,
    vad_path: *const c_char,
    para_path: *const c_char,
    threads: u32,
    err: *mut c_char,
    err_len: usize,
) -> *mut c_void {
    let (Some(asr), Some(vad)) = (unsafe { cstr(asr_path) }, unsafe { cstr(vad_path) }) else {
        set_err(err, err_len, "missing asr or vad path");
        return std::ptr::null_mut();
    };
    match tinyasr::Models::load_file(&asr, &vad) {
        Ok(mut m) => {
            if let Some(para) = unsafe { cstr(para_path) } {
                if !para.is_empty() {
                    if let Err(e) = m.set_para_file(Some(Path::new(&para))) {
                        set_err(err, err_len, &format!("tinypar: {e}"));
                        return std::ptr::null_mut();
                    }
                }
            }
            if threads > 1 {
                m.set_threads(threads as usize);
            }
            Box::into_raw(Box::new(ModelHandle { m })) as *mut c_void
        }
        Err(e) => {
            set_err(err, err_len, e);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub extern "C" fn lj_free_models(p: *mut c_void) {
    if !p.is_null() {
        unsafe {
            drop(Box::from_raw(p as *mut ModelHandle));
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lj_model_langs(p: *const c_void) -> *mut c_char {
    let langs: Vec<&str> = match models_of(p) {
        Some(m) => m.langs(),
        None => Vec::new(),
    };
    to_c_string(json!(langs).to_string())
}

fn word_json(w: &tinyasr::Word) -> serde_json::Value {
    json!({"text": w.text, "start": w.start, "end": w.end, "join": w.join})
}

fn words_json(ws: &[tinyasr::Word]) -> serde_json::Value {
    json!(ws.iter().map(word_json).collect::<Vec<_>>())
}

fn events_json(events: Vec<tinyasr::Event>) -> String {
    let arr: Vec<serde_json::Value> = events
        .into_iter()
        .map(|e| match e {
            tinyasr::Event::Commit(w) => json!({"type": "commit", "words": words_json(&w)}),
            tinyasr::Event::Replace(w) => json!({"type": "replace", "words": words_json(&w)}),
            tinyasr::Event::Partial { open, tail } => {
                json!({"type": "partial", "open": words_json(&open), "tail": words_json(&tail)})
            }
            tinyasr::Event::Eou { at, p } => json!({"type": "eou", "at": at, "p": p}),
        })
        .collect();
    json!(arr).to_string()
}

#[no_mangle]
pub unsafe extern "C" fn lj_session_new(
    m: *const c_void,
    lang: *const c_char,
    beam: u32,
    low_cpu: c_int,
    err: *mut c_char,
    err_len: usize,
) -> *mut c_void {
    let (Some(models), Some(lang)) = (models_of(m), unsafe { cstr(lang) }) else {
        set_err(err, err_len, "models or lang is null");
        return std::ptr::null_mut();
    };
    // Session borrows Models for 'static; caller guarantees models outlive all sessions.
    let static_models: &'static tinyasr::Models = unsafe { &*(models as *const tinyasr::Models) };
    let opt = tinyasr::Options {
        clock: Some(Box::new(mono_clock)),
        decode_rtf: 0.1,
        beam: beam.max(1) as usize,
        low_cpu: low_cpu != 0,
    };
    match tinyasr::Session::new(static_models, &lang, opt) {
        Ok(s) => Box::into_raw(Box::new(SessionHandle { s })) as *mut c_void,
        Err(e) => {
            set_err(err, err_len, &e);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lj_session_push(s: *mut c_void, pcm: *const c_float, n: usize) -> *mut c_char {
    if s.is_null() || pcm.is_null() || n == 0 {
        return to_c_string("[]".to_string());
    }
    let sh = &mut *(s as *mut SessionHandle);
    let slice = unsafe { std::slice::from_raw_parts(pcm, n) };
    to_c_string(events_json(sh.s.push(slice)))
}

#[no_mangle]
pub unsafe extern "C" fn lj_session_finish(s: *mut c_void) -> *mut c_char {
    if s.is_null() {
        return to_c_string("[]".to_string());
    }
    let sh = &mut *(s as *mut SessionHandle);
    to_c_string(events_json(sh.s.finish()))
}

#[no_mangle]
pub extern "C" fn lj_session_free(s: *mut c_void) {
    if !s.is_null() {
        unsafe {
            drop(Box::from_raw(s as *mut SessionHandle));
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lj_file_new(
    m: *const c_void,
    lang: *const c_char,
    beam: u32,
    err: *mut c_char,
    err_len: usize,
) -> *mut c_void {
    let (Some(models), Some(lang)) = (models_of(m), unsafe { cstr(lang) }) else {
        set_err(err, err_len, "models or lang is null");
        return std::ptr::null_mut();
    };
    let static_models: &'static tinyasr::Models = unsafe { &*(models as *const tinyasr::Models) };
    match tinyasr::Transcription::new(static_models, &lang, beam.max(1) as usize) {
        Ok(f) => Box::into_raw(Box::new(FileHandle { f })) as *mut c_void,
        Err(e) => {
            set_err(err, err_len, &e);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lj_file_push(f: *mut c_void, pcm: *const c_float, n: usize) {
    if f.is_null() || pcm.is_null() || n == 0 {
        return;
    }
    let fh = &mut *(f as *mut FileHandle);
    fh.f.push(unsafe { std::slice::from_raw_parts(pcm, n) });
}

#[no_mangle]
pub extern "C" fn lj_file_finish(f: *mut c_void) {
    if !f.is_null() {
        unsafe { (*(f as *mut FileHandle)).f.finish() };
    }
}

/// Returns a JSON array of word arrays ready for decoding, or `null` when drained.
/// Each call drains up to 64 pieces so Dart can poll without blocking a frame.
#[no_mangle]
pub extern "C" fn lj_file_next(f: *mut c_void) -> *mut c_char {
    if f.is_null() {
        return to_c_string("null".to_string());
    }
    let fh = unsafe { &mut *(f as *mut FileHandle) };
    let mut pieces = Vec::new();
    for _ in 0..64 {
        match fh.f.next() {
            Some(words) => pieces.push(words_json(&words)),
            None => break,
        }
    }
    if pieces.is_empty() {
        to_c_string("null".to_string())
    } else {
        to_c_string(json!(pieces).to_string())
    }
}

#[no_mangle]
pub extern "C" fn lj_file_progress(f: *mut c_void) -> c_float {
    if f.is_null() {
        return -1.0;
    }
    unsafe { (*(f as *mut FileHandle)).f.position() }
}

#[no_mangle]
pub extern "C" fn lj_file_free(f: *mut c_void) {
    if !f.is_null() {
        unsafe {
            drop(Box::from_raw(f as *mut FileHandle));
        }
    }
}

// ---------------------------------------------------------------------------
// tinylid language identification
// ---------------------------------------------------------------------------

struct LidHandle {
    m: tinyasr::lid::Model,
}

#[no_mangle]
pub unsafe extern "C" fn lj_lid_load(
    path: *const c_char,
    vad_path: *const c_char,
    threads: u32,
    err: *mut c_char,
    err_len: usize,
) -> *mut c_void {
    let Some(path) = (unsafe { cstr(path) }) else {
        set_err(err, err_len, "missing lid path");
        return std::ptr::null_mut();
    };
    let bytes = match std::fs::read(&path) {
        Ok(b) => b,
        Err(e) => {
            set_err(err, err_len, &e.to_string());
            return std::ptr::null_mut();
        }
    };
    match tinyasr::lid::Model::from_bytes(&bytes) {
        Ok(mut m) => {
            if let Some(vp) = unsafe { cstr(vad_path) } {
                if let Ok(vad) = std::fs::read(&vp) {
                    let _ = m.set_vad(&vad);
                }
            }
            if threads > 1 {
                m.set_threads(threads as usize);
            }
            Box::into_raw(Box::new(LidHandle { m })) as *mut c_void
        }
        Err(e) => {
            set_err(err, err_len, e);
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lj_lid_detect(
    lid: *mut c_void,
    pcm: *const c_float,
    n: usize,
    candidates: *const c_char,
) -> *mut c_char {
    if lid.is_null() || pcm.is_null() || n == 0 {
        return to_c_string("null".to_string());
    }
    let Some(cands) = (unsafe { cstr(candidates) }) else {
        return to_c_string("null".to_string());
    };
    let list: Vec<&str> = cands.split(',').map(|s| s.trim()).filter(|s| !s.is_empty()).collect();
    let slice = unsafe { std::slice::from_raw_parts(pcm, n) };
    let h = unsafe { &mut *(lid as *mut LidHandle) };
    match h.m.detect(slice, &list) {
        Some((lang, p)) => to_c_string(json!({"lang": lang, "p": p}).to_string()),
        None => to_c_string("null".to_string()),
    }
}

#[no_mangle]
pub extern "C" fn lj_lid_free(p: *mut c_void) {
    if !p.is_null() {
        unsafe {
            drop(Box::from_raw(p as *mut LidHandle));
        }
    }
}

// ---------------------------------------------------------------------------
// WAV writer / reader
// ---------------------------------------------------------------------------

struct WavWriter {
    f: BufWriter<std::fs::File>,
    data_len: u32,
}

impl WavWriter {
    fn create(path: &str, rate: u32) -> std::io::Result<Self> {
        let mut f = BufWriter::new(std::fs::File::create(path)?);
        // RIFF/WAVE PCM16 mono placeholder
        f.write_all(b"RIFF")?;
        f.write_all(&36u32.to_le_bytes())?;
        f.write_all(b"WAVEfmt ")?;
        f.write_all(&16u32.to_le_bytes())?;
        f.write_all(&1u16.to_le_bytes())?; // PCM
        f.write_all(&1u16.to_le_bytes())?; // mono
        f.write_all(&rate.to_le_bytes())?;
        f.write_all(&(rate * 2).to_le_bytes())?;
        f.write_all(&2u16.to_le_bytes())?;
        f.write_all(&16u16.to_le_bytes())?;
        f.write_all(b"data")?;
        f.write_all(&0u32.to_le_bytes())?;
        Ok(Self { f, data_len: 0 })
    }

    fn write_f32(&mut self, samples: &[f32]) -> std::io::Result<()> {
        let mut buf = Vec::with_capacity(samples.len() * 2);
        for &s in samples {
            let v = (s.clamp(-1.0, 1.0) * 32767.0).round() as i16;
            buf.extend_from_slice(&v.to_le_bytes());
        }
        self.f.write_all(&buf)?;
        self.data_len = self.data_len.saturating_add(buf.len() as u32);
        Ok(())
    }

    fn finish(mut self) -> std::io::Result<()> {
        self.f.flush()?;
        let total = self.data_len as u64 + 36;
        self.f.seek(SeekFrom::Start(4))?;
        self.f.write_all(&(total as u32).to_le_bytes())?;
        self.f.seek(SeekFrom::Start(40))?;
        self.f.write_all(&self.data_len.to_le_bytes())?;
        self.f.flush()
    }
}

struct LinearResampler {
    in_rate: f64,
    out_rate: f64,
    pos: f64,
    prev: f32,
    buf: Vec<f32>,
    consumed: usize,
}

impl LinearResampler {
    fn new(in_rate: f64, out_rate: f64) -> Self {
        Self { in_rate, out_rate, pos: 0.0, prev: 0.0, buf: Vec::new(), consumed: 0 }
    }

    fn process(&mut self, input: &[f32]) -> Vec<f32> {
        if (self.in_rate - self.out_rate).abs() < 1e-6 {
            return input.to_vec();
        }
        self.buf.extend_from_slice(input);
        let ratio = self.in_rate / self.out_rate;
        let mut out = Vec::new();
        while self.pos < self.buf.len() as f64 {
            let i = self.pos.floor() as usize;
            let frac = (self.pos - i as f64) as f32;
            let a = if i == 0 { self.prev } else { self.buf[i - 1] };
            let b = *self.buf.get(i).unwrap_or(&a);
            out.push(a + (b - a) * frac);
            self.pos += ratio;
        }
        self.consumed = (self.pos.floor() as usize).saturating_sub(1).min(self.buf.len());
        if self.consumed > 4096 {
            self.prev = self.buf[self.consumed - 1];
            self.buf.drain(..self.consumed);
            self.pos -= self.consumed as f64;
            self.consumed = 0;
        }
        out
    }

    fn flush(&mut self) -> Vec<f32> {
        if (self.in_rate - self.out_rate).abs() < 1e-6 || self.buf.is_empty() {
            return Vec::new();
        }
        let last = *self.buf.last().unwrap_or(&0.0);
        let ratio = self.in_rate / self.out_rate;
        let mut out = Vec::new();
        while self.pos < self.buf.len() as f64 {
            let i = self.pos.floor() as usize;
            let frac = (self.pos - i as f64) as f32;
            let a = if i == 0 { self.prev } else { self.buf[i - 1] };
            let b = *self.buf.get(i).unwrap_or(&last);
            out.push(a + (b - a) * frac);
            self.pos += ratio;
        }
        out
    }
}

/// Decode any supported audio file (mp3/wav/m4a/flac/ogg/aac) to 16 kHz mono PCM16 WAV.
/// Returns 0 on success, -1 on error (reason in `err`).
#[no_mangle]
pub unsafe extern "C" fn lj_decode_to_wav(
    in_path: *const c_char,
    out_wav: *const c_char,
    target_rate: u32,
    err: *mut c_char,
    err_len: usize,
) -> c_int {
    let (Some(in_path), Some(out_wav)) = (unsafe { cstr(in_path) }, unsafe { cstr(out_wav) }) else {
        set_err(err, err_len, "missing input or output path");
        return -1;
    };
    match decode_to_wav_inner(&in_path, &out_wav, target_rate.max(8000)) {
        Ok(_) => 0,
        Err(e) => {
            set_err(err, err_len, &e);
            -1
        }
    }
}

struct MemorySource {
    cursor: std::io::Cursor<Vec<u8>>,
}

impl std::io::Read for MemorySource {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        std::io::Read::read(&mut self.cursor, buf)
    }
}

impl std::io::Seek for MemorySource {
    fn seek(&mut self, pos: SeekFrom) -> std::io::Result<u64> {
        std::io::Seek::seek(&mut self.cursor, pos)
    }
}

impl symphonia::core::io::MediaSource for MemorySource {
    fn is_seekable(&self) -> bool {
        true
    }

    fn byte_len(&self) -> Option<u64> {
        Some(self.cursor.get_ref().len() as u64)
    }
}

fn open_reader(
    in_path: &str,
    hint_ext: Option<&str>,
) -> Result<Box<dyn symphonia::core::formats::FormatReader>, String> {
    let src = std::fs::File::open(in_path).map_err(|e| format!("无法打开音频文件：{e}"))?;
    let mss = MediaSourceStream::new(Box::new(src), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = hint_ext {
        if !ext.is_empty() {
            hint.with_extension(ext);
        }
    }
    let probed = symphonia::default::get_probe()
        .format(&hint, mss, &FormatOptions::default(), &MetadataOptions::default())
        .map_err(|e| e.to_string())?;
    Ok(probed.format)
}

fn read_after_id3(in_path: &str) -> Result<Vec<u8>, String> {
    let mut f = std::fs::File::open(in_path).map_err(|e| e.to_string())?;
    let mut head = [0u8; 10];
    std::io::Read::read_exact(&mut f, &mut head).map_err(|e| e.to_string())?;
    if &head[0..3] != b"ID3" {
        return Err("not an ID3v2 file".to_string());
    }
    let size = ((head[6] as usize & 0x7F) << 21)
        | ((head[7] as usize & 0x7F) << 14)
        | ((head[8] as usize & 0x7F) << 7)
        | (head[9] as usize & 0x7F);
    let footer = if head[5] & 0x10 != 0 { 10 } else { 0 };
    f.seek(SeekFrom::Start((10 + size + footer) as u64))
        .map_err(|e| e.to_string())?;
    let mut data = Vec::new();
    std::io::Read::read_to_end(&mut f, &mut data).map_err(|e| e.to_string())?;
    if data.is_empty() {
        return Err("no audio after ID3 tag".to_string());
    }
    Ok(data)
}

fn open_reader_from_bytes(
    data: Vec<u8>,
    hint_ext: Option<&str>,
) -> Result<Box<dyn symphonia::core::formats::FormatReader>, String> {
    let source = MemorySource {
        cursor: std::io::Cursor::new(data),
    };
    let mss = MediaSourceStream::new(Box::new(source), Default::default());
    let mut hint = Hint::new();
    if let Some(ext) = hint_ext {
        hint.with_extension(ext);
    }
    let probed = symphonia::default::get_probe()
        .format(&hint, mss, &FormatOptions::default(), &MetadataOptions::default())
        .map_err(|e| e.to_string())?;
    Ok(probed.format)
}

fn decode_to_wav_inner(in_path: &str, out_wav: &str, target_rate: u32) -> Result<usize, String> {
    let ext = Path::new(in_path)
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_string());
    let mut format = match open_reader(in_path, ext.as_deref()) {
        Ok(f) => f,
        Err(first) => match open_reader(in_path, None) {
            Ok(f) => f,
            Err(_) => {
                // Some MP3s carry very large/odd ID3v2 headers that confuse probing;
                // retry on the raw audio payload after the tag.
                let failed = format!("无法识别音频格式：{first}");
                match read_after_id3(in_path) {
                    Ok(data) => match open_reader_from_bytes(data, Some("mp3")) {
                        Ok(f) => f,
                        Err(e) => return Err(format!("{failed}（{e}）")),
                    },
                    Err(_) => return Err(failed),
                }
            }
        },
    };
    let track = format
        .tracks()
        .iter()
        .find(|t| t.codec_params.codec != CODEC_TYPE_NULL)
        .ok_or_else(|| "音频中没有可解码的音轨".to_string())?;
    let track_id = track.id;
    let in_rate = track.codec_params.sample_rate.unwrap_or(target_rate) as f64;
    let mut decoder = symphonia::default::get_codecs()
        .make(&track.codec_params, &DecoderOptions::default())
        .map_err(|e| format!("不支持的音频编码：{e}"))?;

    if let Some(parent) = Path::new(out_wav).parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("无法创建音频输出目录：{e}"))?;
        }
    }
    let mut writer =
        WavWriter::create(out_wav, target_rate).map_err(|e| format!("无法创建解码输出文件：{e}"))?;
    let mut resampler = LinearResampler::new(in_rate, target_rate as f64);
    let mut total = 0usize;
    let mut bad_frames = 0usize;
    let mut last_error: Option<String> = None;

    loop {
        let packet = match format.next_packet() {
            Ok(p) => p,
            Err(symphonia::core::errors::Error::ResetRequired) => {
                decoder.reset();
                continue;
            }
            Err(symphonia::core::errors::Error::IoError(e))
                if e.kind() == std::io::ErrorKind::UnexpectedEof =>
            {
                break;
            }
            Err(_) => break,
        };
        if packet.track_id() != track_id {
            continue;
        }
        let decoded = match decoder.decode(&packet) {
            Ok(d) => d,
            Err(symphonia::core::errors::Error::ResetRequired) => {
                decoder.reset();
                continue;
            }
            Err(e) => {
                // Tolerate damaged/id3-padded frames; skip them instead of
                // aborting the whole file (common with downloaded MP3s).
                last_error = Some(e.to_string());
                bad_frames += 1;
                if total == 0 && bad_frames > 64 {
                    return Err(format!("音频解码失败：{e}"));
                }
                if bad_frames > 4096 {
                    break;
                }
                continue;
            }
        };
        bad_frames = 0;
        let spec = *decoded.spec();
        let ch = spec.channels.count().max(1);
        let capacity = decoded.capacity().max(decoded.frames()).max(1);
        let mut sb =
            symphonia::core::audio::SampleBuffer::<f32>::new(capacity as u64, spec);
        sb.copy_interleaved_ref(decoded);
        let samples = sb.samples();
        let mut mono = Vec::with_capacity(samples.len() / ch);
        for frame in samples.chunks_exact(ch) {
            mono.push(frame.iter().sum::<f32>() / ch as f32);
        }
        let out = resampler.process(&mono);
        total += out.len();
        writer.write_f32(&out).map_err(|e| format!("写入解码音频失败：{e}"))?;
    }
    let tail = resampler.flush();
    total += tail.len();
    writer.write_f32(&tail).map_err(|e| format!("写入解码音频失败：{e}"))?;
    writer.finish().map_err(|e| format!("完成解码文件失败：{e}"))?;
    if total == 0 {
        let detail = last_error.unwrap_or_else(|| "没有解码出任何音频样本".to_string());
        return Err(format!("音频解码失败：{detail}"));
    }
    Ok(total)
}

// ---------------------------------------------------------------------------
// libmp3lame encoder (16 kHz mono PCM16 WAV -> MP3)
// ---------------------------------------------------------------------------

#[repr(C)]
struct LameGlobalFlags {
    _opaque: [u8; 0],
}

extern "C" {
    fn lame_init() -> *mut LameGlobalFlags;
    fn lame_set_in_samplerate(gfp: *mut LameGlobalFlags, rate: c_int) -> c_int;
    fn lame_set_out_samplerate(gfp: *mut LameGlobalFlags, rate: c_int) -> c_int;
    fn lame_set_num_channels(gfp: *mut LameGlobalFlags, n: c_int) -> c_int;
    fn lame_set_mode(gfp: *mut LameGlobalFlags, mode: c_int) -> c_int;
    fn lame_set_brate(gfp: *mut LameGlobalFlags, brate: c_int) -> c_int;
    fn lame_set_VBR(gfp: *mut LameGlobalFlags, vbr: c_int) -> c_int;
    fn lame_set_quality(gfp: *mut LameGlobalFlags, q: c_int) -> c_int;
    fn lame_init_params(gfp: *mut LameGlobalFlags) -> c_int;
    fn lame_encode_buffer(
        gfp: *mut LameGlobalFlags,
        pcm_l: *const i16,
        pcm_r: *const i16,
        nsamples: c_int,
        mp3buf: *mut u8,
        mp3buf_size: c_int,
    ) -> c_int;
    fn lame_encode_flush(gfp: *mut LameGlobalFlags, mp3buf: *mut u8, mp3buf_size: c_int) -> c_int;
    fn lame_close(gfp: *mut LameGlobalFlags) -> c_int;
}

/// Encode a mono PCM16 WAV to MP3 (CBR, 16 kHz, default 128 kbps).
/// Returns 0 on success, -1 on error.
#[no_mangle]
pub unsafe extern "C" fn lj_encode_wav_to_mp3(
    wav_path: *const c_char,
    out_mp3: *const c_char,
    kbps: c_int,
    err: *mut c_char,
    err_len: usize,
) -> c_int {
    let (Some(wav_path), Some(out_mp3)) = (unsafe { cstr(wav_path) }, unsafe { cstr(out_mp3) }) else {
        set_err(err, err_len, "missing wav or mp3 path");
        return -1;
    };
    match encode_inner(&wav_path, &out_mp3, kbps) {
        Ok(_) => 0,
        Err(e) => {
            set_err(err, err_len, &e);
            -1
        }
    }
}

fn encode_inner(wav_path: &str, out_mp3: &str, kbps: c_int) -> Result<(), String> {
    // Parse a PCM16 WAV header (created by the native audio channels or standard tools).
    let mut f = std::fs::File::open(wav_path)
        .map_err(|e| format!("无法打开录音 WAV：{e}"))?;
    let file_len = f.metadata().map_err(|e| e.to_string())?.len();
    let mut hdr = [0u8; 44];
    std::io::Read::read_exact(&mut f, &mut hdr)
        .map_err(|e| format!("WAV 头读取失败：{e}"))?;
    if &hdr[0..4] != b"RIFF" || &hdr[8..12] != b"WAVE" {
        return Err("录音文件不是有效的 RIFF/WAVE 格式".to_string());
    }
    let channels = u16::from_le_bytes([hdr[22], hdr[23]]);
    let rate = u32::from_le_bytes([hdr[24], hdr[25], hdr[26], hdr[27]]);
    let bits = u16::from_le_bytes([hdr[34], hdr[35]]);
    if channels != 1 || bits != 16 {
        return Err(format!("不支持的 WAV 格式：ch={channels} bits={bits} rate={rate}"));
    }
    // Clamp to an MPEG-1/2 Layer III sample rate so an imprecise or stale header
    // can never abort an otherwise valid speech recording.
    const SUPPORTED_RATES: [u32; 9] = [
        8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000,
    ];
    let rate = if SUPPORTED_RATES.contains(&rate) {
        rate
    } else {
        SUPPORTED_RATES
            .iter()
            .copied()
            .min_by_key(|r| (*r as i64 - rate as i64).abs())
            .unwrap_or(16000)
    };

    let mut data_len = u32::from_le_bytes([hdr[40], hdr[41], hdr[42], hdr[43]]) as usize;
    let mut data_offset = 44usize;
    // Handle optional extra chunks before "data".
    if &hdr[36..40] != b"data" {
        let mut pos = 12usize;
        loop {
            let mut chunk = [0u8; 8];
            std::io::Read::read_exact(&mut f, &mut chunk)
                .map_err(|e| format!("解析 WAV 扩展块失败：{e}"))?;
            let size = u32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]]) as usize;
            pos += 8;
            if &chunk[0..4] == b"data" {
                data_len = size;
                data_offset = pos;
                break;
            }
            let skip = size as i64 + (size % 2) as i64;
            f.seek(SeekFrom::Current(skip)).map_err(|e| e.to_string())?;
            pos += skip as usize;
            if pos > 1024 * 1024 {
                return Err("WAV 中找不到 data 块".to_string());
            }
        }
    }
    // Never trust a stale data size: bound it by the real file length.
    let available = file_len.saturating_sub(data_offset as u64) as usize;
    let data_len = data_len.min(available) & !1;
    if data_len < 2 {
        return Err("录音内容为空，无法编码 MP3".to_string());
    }
    f.seek(SeekFrom::Start(data_offset as u64))
        .map_err(|e| e.to_string())?;
    let samples = data_len / 2;

    // 16 kHz MPEG-2 Layer III caps at 160 kbps; speech is clear at 64 kbps.
    let max_kbps = if rate < 32000 { 160 } else { 320 };
    let kbps = if kbps <= 0 {
        64
    } else {
        kbps.min(max_kbps)
    };

    unsafe {
        let gfp = lame_init();
        if gfp.is_null() {
            return Err("LAME 编码器初始化失败".to_string());
        }
        lame_set_in_samplerate(gfp, rate as c_int);
        lame_set_out_samplerate(gfp, rate as c_int);
        lame_set_num_channels(gfp, 1);
        lame_set_mode(gfp, 3); // MONO
        lame_set_brate(gfp, kbps);
        lame_set_VBR(gfp, 0); // CBR
        lame_set_quality(gfp, 5);
        if lame_init_params(gfp) < 0 {
            lame_close(gfp);
            return Err(format!("LAME 参数初始化失败（rate={rate} kbps={kbps}）"));
        }
        if let Some(parent) = Path::new(out_mp3).parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|e| format!("无法创建 MP3 输出目录：{e}"))?;
            }
        }
        let mut out = BufWriter::new(
            std::fs::File::create(out_mp3)
                .map_err(|e| format!("无法创建 MP3 输出文件：{e}"))?,
        );
        let mut buf = vec![0u8; 32768];
        let mut pcm = vec![0i16; 1152];
        let mut left = samples;
        while left > 0 {
            let n = left.min(1152);
            std::io::Read::read_exact(
                &mut f,
                std::slice::from_raw_parts_mut(pcm.as_mut_ptr() as *mut u8, n * 2),
            )
            .map_err(|e| format!("读取 PCM 数据失败：{e}"))?;
            let written = lame_encode_buffer(
                gfp,
                pcm.as_ptr(),
                pcm.as_ptr(),
                n as c_int,
                buf.as_mut_ptr(),
                buf.len() as c_int,
            );
            if written < 0 {
                lame_close(gfp);
                return Err("LAME PCM 编码失败".to_string());
            }
            out.write_all(&buf[..written as usize])
                .map_err(|e| format!("写入 MP3 失败：{e}"))?;
            left -= n;
        }
        let written = lame_encode_flush(gfp, buf.as_mut_ptr(), buf.len() as c_int);
        if written < 0 {
            lame_close(gfp);
            return Err("LAME 收尾编码失败".to_string());
        }
        out.write_all(&buf[..written as usize])
            .map_err(|e| format!("写入 MP3 结尾失败：{e}"))?;
        out.flush().map_err(|e| format!("刷新 MP3 失败：{e}"))?;
        lame_close(gfp);
    }
    Ok(())
}
