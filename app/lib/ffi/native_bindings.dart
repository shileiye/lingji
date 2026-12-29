import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Low-level C ABI bindings to `native/lingji_core` (see `src/lib.rs`).
/// All exported string pointers must be released with `lj_free_str`.
class NativeBindings {
  NativeBindings(DynamicLibrary lib)
    : _version = lib.lookupFunction<Uint32 Function(), int Function()>(
        'lj_version',
      ),
      _freeStr = lib
          .lookupFunction<
            Void Function(Pointer<Char>),
            void Function(Pointer<Char>)
          >('lj_free_str'),
      _loadModels = lib
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Char>,
              Pointer<Char>,
              Pointer<Char>,
              Uint32,
              Pointer<Char>,
              UintPtr,
            ),
            Pointer<Void> Function(
              Pointer<Char>,
              Pointer<Char>,
              Pointer<Char>,
              int,
              Pointer<Char>,
              int,
            )
          >('lj_load_models'),
      _freeModels = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('lj_free_models'),
      _modelLangs = lib
          .lookupFunction<
            Pointer<Char> Function(Pointer<Void>),
            Pointer<Char> Function(Pointer<Void>)
          >('lj_model_langs'),
      _sessionNew = lib
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Char>,
              Uint32,
              Int32,
              Pointer<Char>,
              UintPtr,
            ),
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Char>,
              int,
              int,
              Pointer<Char>,
              int,
            )
          >('lj_session_new'),
      _sessionPush = lib
          .lookupFunction<
            Pointer<Char> Function(Pointer<Void>, Pointer<Float>, UintPtr),
            Pointer<Char> Function(Pointer<Void>, Pointer<Float>, int)
          >('lj_session_push'),
      _sessionFinish = lib
          .lookupFunction<
            Pointer<Char> Function(Pointer<Void>),
            Pointer<Char> Function(Pointer<Void>)
          >('lj_session_finish'),
      _sessionFree = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('lj_session_free'),
      _fileNew = lib
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Char>,
              Uint32,
              Pointer<Char>,
              UintPtr,
            ),
            Pointer<Void> Function(
              Pointer<Void>,
              Pointer<Char>,
              int,
              Pointer<Char>,
              int,
            )
          >('lj_file_new'),
      _filePush = lib
          .lookupFunction<
            Void Function(Pointer<Void>, Pointer<Float>, UintPtr),
            void Function(Pointer<Void>, Pointer<Float>, int)
          >('lj_file_push'),
      _fileFinish = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('lj_file_finish'),
      _fileNext = lib
          .lookupFunction<
            Pointer<Char> Function(Pointer<Void>),
            Pointer<Char> Function(Pointer<Void>)
          >('lj_file_next'),
      _fileProgress = lib
          .lookupFunction<
            Float Function(Pointer<Void>),
            double Function(Pointer<Void>)
          >('lj_file_progress'),
      _fileFree = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('lj_file_free'),
      _lidLoad = lib
          .lookupFunction<
            Pointer<Void> Function(
              Pointer<Char>,
              Pointer<Char>,
              Uint32,
              Pointer<Char>,
              UintPtr,
            ),
            Pointer<Void> Function(
              Pointer<Char>,
              Pointer<Char>,
              int,
              Pointer<Char>,
              int,
            )
          >('lj_lid_load'),
      _lidDetect = lib
          .lookupFunction<
            Pointer<Char> Function(
              Pointer<Void>,
              Pointer<Float>,
              UintPtr,
              Pointer<Char>,
            ),
            Pointer<Char> Function(
              Pointer<Void>,
              Pointer<Float>,
              int,
              Pointer<Char>,
            )
          >('lj_lid_detect'),
      _lidFree = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('lj_lid_free'),
      _decode = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Char>,
              Pointer<Char>,
              Uint32,
              Pointer<Char>,
              UintPtr,
            ),
            int Function(Pointer<Char>, Pointer<Char>, int, Pointer<Char>, int)
          >('lj_decode_to_wav'),
      _encode = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Char>,
              Pointer<Char>,
              Int32,
              Pointer<Char>,
              UintPtr,
            ),
            int Function(Pointer<Char>, Pointer<Char>, int, Pointer<Char>, int)
          >('lj_encode_wav_to_mp3');

  final int Function() _version;
  final void Function(Pointer<Char>) _freeStr;
  final Pointer<Void> Function(
    Pointer<Char>,
    Pointer<Char>,
    Pointer<Char>,
    int,
    Pointer<Char>,
    int,
  )
  _loadModels;
  final void Function(Pointer<Void>) _freeModels;
  final Pointer<Char> Function(Pointer<Void>) _modelLangs;
  final Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Char>,
    int,
    int,
    Pointer<Char>,
    int,
  )
  _sessionNew;
  final Pointer<Char> Function(Pointer<Void>, Pointer<Float>, int) _sessionPush;
  final Pointer<Char> Function(Pointer<Void>) _sessionFinish;
  final void Function(Pointer<Void>) _sessionFree;
  final Pointer<Void> Function(
    Pointer<Void>,
    Pointer<Char>,
    int,
    Pointer<Char>,
    int,
  )
  _fileNew;
  final void Function(Pointer<Void>, Pointer<Float>, int) _filePush;
  final void Function(Pointer<Void>) _fileFinish;
  final Pointer<Char> Function(Pointer<Void>) _fileNext;
  final double Function(Pointer<Void>) _fileProgress;
  final void Function(Pointer<Void>) _fileFree;
  final Pointer<Void> Function(
    Pointer<Char>,
    Pointer<Char>,
    int,
    Pointer<Char>,
    int,
  )
  _lidLoad;
  final Pointer<Char> Function(
    Pointer<Void>,
    Pointer<Float>,
    int,
    Pointer<Char>,
  )
  _lidDetect;
  final void Function(Pointer<Void>) _lidFree;
  final int Function(Pointer<Char>, Pointer<Char>, int, Pointer<Char>, int)
  _decode;
  final int Function(Pointer<Char>, Pointer<Char>, int, Pointer<Char>, int)
  _encode;

  int get version => _version();

  static DynamicLibrary open() {
    final override = Platform.environment['LINGJI_CORE_DLL'];
    if (override != null && override.isNotEmpty) {
      return DynamicLibrary.open(override);
    }
    if (Platform.isWindows) {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      return DynamicLibrary.open('$exeDir\\lingji_core.dll');
    }
    if (Platform.isAndroid) return DynamicLibrary.open('liblingji_core.so');
    // macOS / iOS: symbols are statically linked into the app binary.
    return DynamicLibrary.process();
  }

  String takeString(Pointer<Char> ptr) {
    if (ptr == nullptr) return '';
    try {
      return ptr.cast<Utf8>().toDartString();
    } finally {
      _freeStr(ptr);
    }
  }

  R _withCString<R>(String s, R Function(Pointer<Char>) fn) {
    final p = s.toNativeUtf8().cast<Char>();
    try {
      return fn(p);
    } finally {
      calloc.free(p);
    }
  }

  String _error(Pointer<Char> err) => err.cast<Utf8>().toDartString();

  (Pointer<Void>, String) loadModels({
    required String asrPath,
    required String vadPath,
    String? paraPath,
    int threads = 1,
  }) {
    final err = calloc<Char>(512);
    final asr = asrPath.toNativeUtf8().cast<Char>();
    final vad = vadPath.toNativeUtf8().cast<Char>();
    final para = (paraPath ?? '').toNativeUtf8().cast<Char>();
    try {
      final ptr = _loadModels(asr, vad, para, threads, err, 512);
      return (ptr, ptr == nullptr ? _error(err) : '');
    } finally {
      calloc.free(err);
      calloc.free(asr);
      calloc.free(vad);
      calloc.free(para);
    }
  }

  void freeModels(Pointer<Void> ptr) => _freeModels(ptr);

  List<String> modelLangs(Pointer<Void> ptr) {
    final raw = takeString(_modelLangs(ptr));
    // Simple JSON string array parse without extra deps.
    final out = <String>[];
    final re = RegExp(r'"([^"]+)"');
    for (final m in re.allMatches(raw)) {
      out.add(m.group(1)!);
    }
    return out;
  }

  (Pointer<Void>, String) sessionNew(
    Pointer<Void> models,
    String lang, {
    int beam = 4,
    bool lowCpu = false,
  }) {
    final err = calloc<Char>(512);
    final lp = lang.toNativeUtf8().cast<Char>();
    try {
      final ptr = _sessionNew(models, lp, beam, lowCpu ? 1 : 0, err, 512);
      return (ptr, ptr == nullptr ? _error(err) : '');
    } finally {
      calloc.free(err);
      calloc.free(lp);
    }
  }

  String sessionPush(Pointer<Void> session, Float32List pcm) {
    if (pcm.isEmpty) return '[]';
    final p = calloc<Float>(pcm.length);
    try {
      for (var i = 0; i < pcm.length; i++) {
        p[i] = pcm[i];
      }
      return takeString(_sessionPush(session, p, pcm.length));
    } finally {
      calloc.free(p);
    }
  }

  String sessionFinish(Pointer<Void> session) =>
      takeString(_sessionFinish(session));
  void sessionFree(Pointer<Void> session) => _sessionFree(session);

  (Pointer<Void>, String) fileNew(
    Pointer<Void> models,
    String lang, {
    int beam = 4,
  }) {
    final err = calloc<Char>(512);
    final lp = lang.toNativeUtf8().cast<Char>();
    try {
      final ptr = _fileNew(models, lp, beam, err, 512);
      return (ptr, ptr == nullptr ? _error(err) : '');
    } finally {
      calloc.free(err);
      calloc.free(lp);
    }
  }

  void filePush(Pointer<Void> f, Float32List pcm) {
    if (pcm.isEmpty) return;
    final p = calloc<Float>(pcm.length);
    try {
      for (var i = 0; i < pcm.length; i++) {
        p[i] = pcm[i];
      }
      _filePush(f, p, pcm.length);
    } finally {
      calloc.free(p);
    }
  }

  void fileFinish(Pointer<Void> f) => _fileFinish(f);
  String? fileNext(Pointer<Void> f) {
    final s = takeString(_fileNext(f));
    return s == 'null' ? null : s;
  }

  double fileProgress(Pointer<Void> f) => _fileProgress(f);
  void fileFree(Pointer<Void> f) => _fileFree(f);

  (Pointer<Void>, String) lidLoad(
    String lidPath,
    String vadPath, {
    int threads = 1,
  }) {
    final err = calloc<Char>(512);
    final lp = lidPath.toNativeUtf8().cast<Char>();
    final vp = vadPath.toNativeUtf8().cast<Char>();
    try {
      final ptr = _lidLoad(lp, vp, threads, err, 512);
      return (ptr, ptr == nullptr ? _error(err) : '');
    } finally {
      calloc.free(err);
      calloc.free(lp);
      calloc.free(vp);
    }
  }

  Map<String, dynamic>? lidDetect(
    Pointer<Void> lid,
    Float32List pcm,
    List<String> candidates,
  ) {
    if (pcm.isEmpty) return null;

    final p = calloc<Float>(pcm.length);
    try {
      for (var i = 0; i < pcm.length; i++) {
        p[i] = pcm[i];
      }
      final raw = _withCString(
        candidates.join(','),
        (c) => takeString(_lidDetect(lid, p, pcm.length, c)),
      );
      if (raw == 'null' || raw.isEmpty) return null;
      // Minimal JSON object parse.
      final lang = RegExp(r'"lang"\s*:\s*"([^"]+)"').firstMatch(raw)?.group(1);
      final prob = RegExp(r'"p"\s*:\s*([0-9.eE+-]+)').firstMatch(raw)?.group(1);
      if (lang == null) return null;
      return {'lang': lang, 'p': double.tryParse(prob ?? '0') ?? 0.0};
    } finally {
      calloc.free(p);
    }
  }

  void lidFree(Pointer<Void> lid) => _lidFree(lid);

  (bool, String) decodeToWav(String input, String output, {int rate = 16000}) {
    final err = calloc<Char>(512);
    final a = input.toNativeUtf8().cast<Char>();
    final b = output.toNativeUtf8().cast<Char>();
    try {
      final rc = _decode(a, b, rate, err, 512);
      return (rc == 0, rc == 0 ? '' : _error(err));
    } finally {
      calloc.free(err);
      calloc.free(a);
      calloc.free(b);
    }
  }

  (bool, String) encodeMp3(String wav, String output, {int kbps = 128}) {
    final err = calloc<Char>(512);
    final a = wav.toNativeUtf8().cast<Char>();
    final b = output.toNativeUtf8().cast<Char>();
    try {
      final rc = _encode(a, b, kbps, err, 512);
      return (rc == 0, rc == 0 ? '' : _error(err));
    } finally {
      calloc.free(err);
      calloc.free(a);
      calloc.free(b);
    }
  }
}
