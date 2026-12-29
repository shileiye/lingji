import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/audio_service.dart';
import '../ffi/native_engine.dart';
import '../models/meeting.dart';
import '../models/model_catalog.dart';
import 'engine_bridge_base.dart';
import 'export_service.dart';
import 'id3_lyrics.dart';
import 'model_manager.dart';

/// Native implementation of [EngineBridge]: Dart FFI to the Rust tinyasr/LAME core
/// plus platform-native audio capture/playback. No WebView or JS anywhere.
class NativeEngineBridge implements EngineBridge {
  NativeEngineBridge({NativeEngine? engine, AudioService? audio})
    : _engine = engine ?? NativeEngine(),
      _audio = audio ?? AudioService();

  final NativeEngine _engine;
  final AudioService _audio;
  EngineEventHandler? _handler;
  ModelManager? _mm;
  StreamSubscription<Float32List>? _pcmSub;
  StreamSubscription<Map<String, dynamic>>? _stateSub;
  StreamSubscription<Map<String, dynamic>>? _engineSub;
  Timer? _recTicker;
  final Stopwatch _recClock = Stopwatch();

  bool _recording = false;
  bool _recPaused = false;
  double _sessionOffset = 0;
  bool _auto = true;
  String _lang = 'zh-Hans';
  String _modelFile = 'zh.tzf';
  String? _currentWav;
  double _position = 0;
  double _duration = 0;
  bool _playing = false;
  double _rate = 1.0;
  double _level = 0;
  String? _lastExportPath;

  /// Full path of the most recent export when written directly to the default folder.
  String? get lastExportPath => _lastExportPath;

  // LID accumulators at 1/2/5/10/20 seconds.
  final Float32List _lidBuffer = Float32List(16000 * 20);
  int _lidSamples = 0;
  final Set<int> _lidCheckpoints = {16000, 32000, 80000, 160000, 320000};
  String? _switchingLang;
  bool _lidDetectedOther = false;

  @override
  void setEventHandler(EngineEventHandler handler) => _handler = handler;

  void _emit(Map<String, dynamic> ev) => _handler?.call(ev);

  ModelManager get mm {
    final m = _mm;
    if (m == null) throw StateError('NativeEngineBridge not initialized');
    return m;
  }

  @override
  Future<Map<String, dynamic>> init(Map<String, dynamic> options) async {
    final dir = await getApplicationDocumentsDirectory();
    _mm = ModelManager(dir);
    _emit({'type': 'initProgress', 'value': 0.08, 'text': '解压内置中文模型'});
    await mm.prepareBundled(
      onProgress: (p, text) => _emit({
        'type': 'initProgress',
        'value': 0.08 + 0.32 * p,
        'text': text,
      }),
    );
    await _audio.attach();
    _stateSub = _audio.stateStream.listen(_onAudioState);
    _engineSub = _engine.events.listen((ev) {
      final type = ev['event'];
      if (type == 'initProgress') {
        _emit({
          'type': 'initProgress',
          'value': 0.4 + 0.55 * (ev['value'] as num).toDouble(),
          'text': ev['text'],
        });
      } else if (type == 'fileProgress') {
        _emit({'type': 'fileProgress', 'done': ev['value']});
      } else if (type == 'warning') {
        _emit({'type': 'status', 'status': 'warning', 'message': ev['text']});
      }
    });
    final res = await _engine.init(
      asr: mm.asrPath,
      vad: mm.vadPath,
      lid: mm.lidPath,
      para: mm.paraPath,
    );
    _pcmSub = _audio.pcmStream.listen(_onPcmChunk);
    return {
      'loaded': ['zh.tzf'],
      'cached': mm.cachedModels(),
      'lidLangs': res['langs'],
      'runtime': 'native',
    };
  }

  void _onAudioState(Map<String, dynamic> st) {
    if (st.containsKey('level')) {
      _level = (st['level'] as num).toDouble().clamp(0.0, 1.0);
      return;
    }
    if (st.containsKey('position')) {
      final v = (st['position'] as num).toDouble();
      if (v.isFinite && v >= 0) _position = v;
    }
    if (st.containsKey('duration')) {
      final v = (st['duration'] as num).toDouble();
      if (v.isFinite && v > 0) _duration = v;
    }
    if (st.containsKey('playing')) _playing = st['playing'] == true;
    if (st.containsKey('rate')) _rate = (st['rate'] as num).toDouble();
  }

  /// Shifts chunk timestamps when appending to an existing meeting's audio.
  List<Map<String, dynamic>> _offsetEvents(List<Map<String, dynamic>> events) {
    if (_sessionOffset <= 0) return events;
    return events.map((e) {
      final words = e['words'];
      if (words is! List) return e;
      final copy = Map<String, dynamic>.from(e);
      copy['words'] = words.map((w) {
        if (w is! Map) return w;
        final m = Map<String, dynamic>.from(w);
        final s = m['start'];
        final en = m['end'];
        if (s is num) m['start'] = s.toDouble() + _sessionOffset;
        if (en is num) m['end'] = en.toDouble() + _sessionOffset;
        return m;
      }).toList();
      return copy;
    }).toList(growable: false);
  }

  Future<void> _onPcmChunk(Float32List pcm) async {
    if (!_recording || _recPaused) return;
    // LID accumulator (20 s max)
    final copy = pcm.length.clamp(0, _lidBuffer.length - _lidSamples);
    if (copy > 0) {
      _lidBuffer.setRange(_lidSamples, _lidSamples + copy, pcm);
      _lidSamples += copy;
    }
    try {
      final events = await _engine.sessionPush(pcm);
      if (events.isNotEmpty && _recording) {
        _emit({'type': 'events', 'ev': _offsetEvents(events)});
      }
    } catch (e) {
      _emit({'type': 'error', 'message': e.toString()});
      return;
    }
    if (_auto && _switchingLang == null && !_lidDetectedOther) {
      for (final cp in _lidCheckpoints.toList()) {
        if (_lidSamples >= cp) {
          _lidCheckpoints.remove(cp);
          await _runLid(cp);
        }
      }
    }
  }

  Future<void> _runLid(int samples) async {
    if (_switchingLang != null) return;
    final view = Float32List.sublistView(_lidBuffer, 0, samples);
    try {
      final det = await _engine.lidDetect(view, [
        'zh',
        'en',
        'ja',
        'ko',
        'ru',
        'de',
        'fr',
        'es',
        'uk',
      ]);
      if (det == null) return;
      final lang = det['lang'] as String;
      final p = (det['p'] as num).toDouble();
      _emit({'type': 'lid', 'lang': lang, 'p': p});
      if (p < 0.75) return;
      final target =
          kModelForLanguage[lang.split('-').first] ?? kModelForLanguage[lang];
      if (target == null || target.id == 'zh') return;
      if (kModelsById[_modelFile.replaceAll('.tzf', '')]?.id == target.id) {
        return;
      }
      _lidDetectedOther = true;
      await _hotSwitch(target, lang);
    } catch (_) {}
  }

  Future<void> _hotSwitch(ModelInfo target, String lang) async {
    _switchingLang = lang;
    _emit({
      'type': 'status',
      'status': 'switching',
      'lang': lang,
      'model': target.file,
      'message': '检测到 ${langDisplay(lang)}，正在切换模型并重排前段文字',
    });
    try {
      await ensureModel(target.file);
      await _engine.setModel(mm.pathFor(target.file));
      _modelFile = target.file;
      _lang = resolveModelLang(target, lang, prefs: const {});
      _emit({
        'type': 'status',
        'status': 'switched',
        'lang': _lang,
        'model': target.file,
      });
      // Re-decode the already captured WAV in the background.
      if (_recording && _currentWav != null && _lidSamples > 16000) {
        final partial = mm.audioFile('reswitch.wav');
        final partialBytes = _snapshotWav(File(_currentWav!), partial);
        final words = await _engine.fileTranscribe(partial.path, _lang);
        final events = _offsetEvents([
          {'type': 'replace', 'words': words},
        ]);
        _emit({'type': 'events', 'ev': events, 'final': false});
        await _engine.sessionStart(_lang);
        _sessionOffset += partialBytes / 32000.0;
      }
    } catch (e) {
      _emit({
        'type': 'status',
        'status': 'switchFailed',
        'message': e.toString(),
      });
    } finally {
      _switchingLang = null;
    }
  }

  /// Copies currently recorded PCM16 samples from an in-progress WAV into a valid standalone WAV.
  /// Returns the number of PCM data bytes copied.
  int _snapshotWav(File source, File target) {
    if (!source.existsSync()) return 0;
    final bytes = source.readAsBytesSync();
    final dataLen = ((bytes.length - 44) ~/ 2 * 2).clamp(0, 0xFFFFFFFE);
    final out = ByteData(44);
    out.setUint8(0, 0x52);
    out.setUint8(1, 0x49);
    out.setUint8(2, 0x46);
    out.setUint8(3, 0x46);
    out.setUint32(4, 36 + dataLen, Endian.little);
    out.setUint8(8, 0x57);
    out.setUint8(9, 0x41);
    out.setUint8(10, 0x56);
    out.setUint8(11, 0x45);
    out.setUint8(12, 0x66);
    out.setUint8(13, 0x6D);
    out.setUint8(14, 0x74);
    out.setUint8(15, 0x20);
    out.setUint32(16, 16, Endian.little);
    out.setUint16(20, 1, Endian.little);
    out.setUint16(22, 1, Endian.little);
    out.setUint32(24, 16000, Endian.little);
    out.setUint32(28, 32000, Endian.little);
    out.setUint16(32, 2, Endian.little);
    out.setUint16(34, 16, Endian.little);
    out.setUint8(36, 0x64);
    out.setUint8(37, 0x61);
    out.setUint8(38, 0x74);
    out.setUint8(39, 0x61);
    out.setUint32(40, dataLen, Endian.little);
    target.writeAsBytesSync([
      ...out.buffer.asUint8List(),
      ...bytes.sublist(44, 44 + dataLen),
    ]);
    return dataLen;
  }

  @override
  Future<void> ensureModel(String file) async {
    if (file == 'zh.tzf' || mm.isCached(file)) return;
    final model = modelByFile(file);
    if (model == null) throw Exception('未知模型 $file');
    _emit({
      'type': 'modelEvent',
      'file': file,
      'phase': 'download',
      'loaded': 0,
      'total': model.mb * 1048576,
      'bundled': false,
    });
    await mm.ensureModel(
      model,
      onProgress: (loaded, total) {
        _emit({
          'type': 'modelEvent',
          'file': file,
          'phase': 'download',
          'loaded': loaded.toDouble(),
          'total': total.toDouble(),
          'bundled': false,
        });
      },
    );
    _emit({
      'type': 'modelEvent',
      'file': file,
      'phase': 'loaded',
      'cached': true,
      'bundled': false,
    });
  }

  /// Rewrites a canonical 44-byte PCM16 WAV header to match the real file length.
  /// Unlike patching only RIFF/data sizes, this also repairs corrupted byteRate,
  /// blockAlign or format fields left by older/interrupted recordings so that
  /// playback and MP3 encoding always see a valid WAV.
  /// Returns PCM data bytes (0 for an empty but valid file), or -1 if invalid.
  static int repairWavHeader(File file) {
    if (!file.existsSync()) return -1;
    final len = file.lengthSync();
    if (len < 44) return -1;
    final raf = file.openSync(mode: FileMode.append);
    try {
      raf.setPositionSync(0);
      final hdr = raf.readSync(44);
      if (hdr.length < 44 ||
          hdr[0] != 0x52 || hdr[1] != 0x49 || hdr[2] != 0x46 || hdr[3] != 0x46 ||
          hdr[8] != 0x57 || hdr[9] != 0x41 || hdr[10] != 0x56 || hdr[11] != 0x45 ||
          hdr[36] != 0x64 || hdr[37] != 0x61 || hdr[38] != 0x74 || hdr[39] != 0x61) {
        return -1;
      }
      final bd = ByteData.sublistView(hdr);
      if (bd.getUint16(22, Endian.little) != 1 ||
          bd.getUint32(24, Endian.little) != 16000 ||
          bd.getUint16(34, Endian.little) != 16) {
        return -1;
      }
      final dataBytes = (len - 44) & ~1;
      if (dataBytes > 0xFFFFFFFE) return -1;
      final out = ByteData(44);
      out.setUint8(0, 0x52); out.setUint8(1, 0x49);
      out.setUint8(2, 0x46); out.setUint8(3, 0x46);
      out.setUint32(4, 36 + dataBytes, Endian.little);
      out.setUint8(8, 0x57); out.setUint8(9, 0x41);
      out.setUint8(10, 0x56); out.setUint8(11, 0x45);
      out.setUint8(12, 0x66); out.setUint8(13, 0x6D);
      out.setUint8(14, 0x74); out.setUint8(15, 0x20);
      out.setUint32(16, 16, Endian.little);
      out.setUint16(20, 1, Endian.little);
      out.setUint16(22, 1, Endian.little);
      out.setUint32(24, 16000, Endian.little);
      out.setUint32(28, 32000, Endian.little);
      out.setUint16(32, 2, Endian.little);
      out.setUint16(34, 16, Endian.little);
      out.setUint8(36, 0x64); out.setUint8(37, 0x61);
      out.setUint8(38, 0x74); out.setUint8(39, 0x61);
      out.setUint32(40, dataBytes, Endian.little);
      raf.setPositionSync(0);
      raf.writeFromSync(out.buffer.asUint8List());
      return dataBytes;
    } finally {
      raf.closeSync();
    }
  }

  static double wavDuration(File file) {
    final dataBytes = repairWavHeader(file);
    return dataBytes > 0 ? dataBytes / 32000.0 : 0.0;
  }

  @override
  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
    String? meetingId,
    bool append = false,
    double startOffset = 0,
  }) async {
    _recording = true;
    _recPaused = false;
    _auto = auto;
    _lang = lang;
    _modelFile = file;
    _sessionOffset = append && startOffset > 0 ? startOffset : 0;
    _lidSamples = 0;
    _lidCheckpoints.addAll({16000, 32000, 80000, 160000, 320000});
    _switchingLang = null;
    // On continuation the language is already known; do not re-transcribe old audio.
    _lidDetectedOther = append;
    final id = meetingId ?? 'rec_${DateTime.now().microsecondsSinceEpoch}';
    final target = mm.audioFile('$id.wav');
    var initialBytes = 0;
    if (append) {
      initialBytes = repairWavHeader(target);
      if (initialBytes < 0) {
        _recording = false;
        throw Exception('无法续录：原会议音频不存在或已损坏');
      }
    }
    _currentWav = target.path;
    await _engine.sessionStart(lang);
    final actualPath = await _audio.startRecording(
      _currentWav!,
      append: append,
      initialBytes: initialBytes,
    );
    if (actualPath != null && actualPath.isNotEmpty) _currentWav = actualPath;
    _recClock
      ..reset()
      ..start();
    _recTicker?.cancel();
    _recTicker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!_recording) return;
      _emit({
        'type': 'recTick',
        'elapsed': _sessionOffset + _recClock.elapsedMilliseconds / 1000.0,
        'level': _recPaused ? 0.0 : _level,
        'paused': _recPaused,
      });
    });
  }

  @override
  Future<void> pauseRecording() async {
    if (!_recording || _recPaused) return;
    await _audio.pauseRecording();
    _recClock.stop();
    _recPaused = true;
    _emit({'type': 'recordState', 'paused': true});
  }

  @override
  Future<void> resumeRecording() async {
    if (!_recording || !_recPaused) return;
    await _audio.resumeRecording();
    _recClock.start();
    _recPaused = false;
    _emit({'type': 'recordState', 'paused': false});
  }

  @override
  Future<void> stopRecording() async {
    if (!_recording) return;
    _recording = false;
    _recPaused = false;
    _recTicker?.cancel();
    _recClock.stop();
    final nativeDur = await _audio.stopRecording();
    final events = await _engine.sessionFinish();
    if (events.isNotEmpty) {
      _emit({'type': 'events', 'ev': _offsetEvents(events), 'final': true});
    }
    // The WAV PCM payload is the single source of truth for duration; this also
    // eliminates bogus multi-hour durations from stale or corrupted headers.
    final fileDur =
        _currentWav == null ? 0.0 : wavDuration(File(_currentWav!));
    final dur = fileDur > 0 ? fileDur : nativeDur;
    _duration = dur;
    _position = 0;
    _emit({'type': 'audioReady', 'duration': dur, 'source': 'recording'});
    _emit({'type': 'sessionState', 'state': 'stopped'});
  }

  static String _importError(Object? e) {
    var s = (e ?? '未知错误').toString();
    while (s.startsWith('Exception: ')) {
      s = s.substring(11);
    }
    return s;
  }

  @override
  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    final picked = await _audio.pickAudioFile();
    if (picked == null || picked.isEmpty) return {'cancelled': true};
    final name = picked.split(Platform.pathSeparator).last;
    _emit({'type': 'fileDecode', 'name': name});
    final wav = mm.audioFile(
      'import_${DateTime.now().microsecondsSinceEpoch}.wav',
    );
    try {
      await _engine.decodeToWav(picked, wav.path);
    } catch (e) {
      return {'error': _importError(e)};
    }
    if (!wav.existsSync() || wav.lengthSync() <= 44) {
      return {'error': '音频解码结果为空，请换一个文件重试'};
    }
    _currentWav = wav.path;
    final bytes = wav.readAsBytesSync();
    final dur = bytes.length < 44 ? 0.0 : (bytes.length - 44) / 32000.0;
    _duration = dur;
    _position = 0;
    _playing = false;

    // MP3s produced by this app (or tagged by other tools) may carry SYLT/USLT
    // lyrics. Let the user decide whether to import them directly or re-run ASR.
    final embedded = Id3LyricsReader.readFile(picked, duration: dur);
    if (embedded != null && embedded.lines.isNotEmpty) {
      return {
        'needsChoice': true,
        'name': name,
        'title': embedded.title,
        'duration': dur,
        'lyrics': embeddedLyricsToJson(embedded),
        'file': file,
        'lang': lang,
      };
    }
    final res = await transcribeImportedAudio(auto: auto, file: file, lang: lang);
    res['name'] ??= name;
    res['duration'] ??= dur;
    return res;
  }

  @override
  Future<Map<String, dynamic>> transcribeImportedAudio({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    final wavPath = _currentWav;
    if (wavPath == null || !File(wavPath).existsSync()) {
      return {'error': '音频尚未解码，请重新选择文件'};
    }
    final bytes = File(wavPath).readAsBytesSync();
    final dur = bytes.length < 44 ? 0.0 : (bytes.length - 44) / 32000.0;
    _duration = dur;
    _position = 0;
    var activeFile = file;
    var activeLang = lang;

    if (auto && bytes.length > 44) {
      final n = ((bytes.length - 44) ~/ 2).clamp(0, 16000 * 30);
      final pcm = Float32List(n);
      final bd = ByteData.sublistView(bytes, 44, 44 + n * 2);
      for (var i = 0; i < n; i++) {
        pcm[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
      }
      try {
        final det = await _engine.lidDetect(pcm, [
          'zh',
          'en',
          'ja',
          'ko',
          'ru',
          'de',
          'fr',
          'es',
          'uk',
        ]);
        if (det != null) {
          final l = det['lang'] as String;
          final p = (det['p'] as num).toDouble();
          _emit({'type': 'lid', 'lang': l, 'p': p});
          final target =
              kModelForLanguage[l.split('-').first] ?? kModelForLanguage[l];
          if (target != null && target.id != 'zh' && p >= 0.7) {
            _emit({
              'type': 'status',
              'status': 'switching',
              'lang': l,
              'model': target.file,
            });
            await ensureModel(target.file);
            await _engine.setModel(mm.pathFor(target.file));
            activeFile = target.file;
            activeLang = resolveModelLang(target, l, prefs: const {});
            _emit({
              'type': 'status',
              'status': 'switched',
              'lang': activeLang,
              'model': activeFile,
            });
          }
        }
      } catch (_) {}
    }

    try {
      final words = await _engine.fileTranscribe(wavPath, activeLang);
      _emit({
        'type': 'events',
        'ev': [
          {'type': 'commit', 'words': words},
        ],
        'reset': true,
        'final': true,
      });
    } catch (e) {
      return {'error': _importError(e)};
    }
    _emit({'type': 'fileProgress', 'done': 1.0});
    _emit({'type': 'fileDone', 'rtf': 0});
    _emit({'type': 'audioReady', 'duration': dur, 'source': 'file'});
    return {'file': activeFile, 'lang': activeLang, 'duration': dur};
  }

  @override
  Future<Map<String, dynamic>> retranscribeCurrent({
    required String lang,
  }) async {
    final wavPath = _currentWav;
    if (wavPath == null || !File(wavPath).existsSync()) {
      return {'error': '这段会议没有可重新识别的音频'};
    }
    final dataBytes = repairWavHeader(File(wavPath));
    if (dataBytes <= 0) {
      return {'error': '音频文件为空或已损坏，无法重新识别'};
    }
    _emit({'type': 'fileProgress', 'done': 0.05});
    try {
      final words = await _engine.fileTranscribe(wavPath, lang);
      return {'words': words, 'duration': dataBytes / 32000.0};
    } catch (e) {
      return {'error': _importError(e)};
    }
  }

  @override
  Future<Map<String, dynamic>> audioPlay() async {
    if (_currentWav != null && File(_currentWav!).existsSync()) {
      repairWavHeader(File(_currentWav!));
      await _audio.startPlayback(_currentWav!);
      await _audio.seek(_position);
      await _audio.setRate(_rate);
      await _audio.resumePlayback();
    }
    return audioState();
  }

  @override
  Future<Map<String, dynamic>> audioPause() async {
    await _audio.pausePlayback();
    return audioState();
  }

  @override
  Future<Map<String, dynamic>> audioSeek(double seconds) async {
    _position = seconds;
    await _audio.seek(seconds);
    return audioState();
  }

  @override
  Future<Map<String, dynamic>> audioSetRate(double rate) async {
    _rate = rate;
    await _audio.setRate(rate);
    return audioState();
  }

  @override
  Map<String, dynamic> audioState() => {
    'time': _position,
    'duration': _duration,
    'playing': _playing,
    'ended': _duration > 0 && _position >= _duration - 0.05,
  };

  @override
  Future<void> stopPlayback() async {
    await _audio.stopPlayback();
    _position = 0;
    _playing = false;
  }

  @override
  Future<void> clearAudio() async {
    await stopPlayback();
    final w = _currentWav;
    if (w != null) {
      final name = w.split(Platform.pathSeparator).last;
      if (name.startsWith('import_') || name.startsWith('reswitch')) {
        try {
          final f = File(w);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
    _currentWav = null;
    _duration = 0;
    _position = 0;
  }

  @override
  Future<void> cancelPending() async {
    _recording = false;
    _recTicker?.cancel();
  }

  @override
  Future<Map<String, dynamic>> deleteCachedModel(String file) async {
    await mm.removeCached(file);
    return {
      'cached': mm.cachedModels(),
      'loaded': ['zh.tzf'],
    };
  }

  @override
  Future<Map<String, dynamic>> listCachedModels() async => {
    'cached': mm.cachedModels(),
    'loaded': ['zh.tzf'],
  };

  File get _historyFile => mm.appFile('history.json');
  Future<void> _historyChain = Future.value();

  /// Serializes read-modify-write history operations to prevent lost updates
  /// from concurrent incremental saves.
  Future<T> _withHistoryLock<T>(Future<T> Function() action) {
    final task = _historyChain.then((_) => action(), onError: (_) => action());
    _historyChain = task.then((_) {}, onError: (_) {});
    return task;
  }

  List<Map<String, dynamic>> _readHistory() {
    final f = _historyFile;
    if (!f.existsSync()) return const [];
    try {
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    } catch (_) {}
    // Crash recovery: an interrupted atomic replace may have left a valid tmp file.
    try {
      final tmp = File('${f.path}.tmp');
      if (tmp.existsSync()) {
        final raw = jsonDecode(tmp.readAsStringSync());
        if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
      }
    } catch (_) {}
    return const [];
  }

  void _writeHistory(List<Map<String, dynamic>> list) {
    final target = _historyFile;
    final tmp = File('${target.path}.tmp');
    tmp.parent.createSync(recursive: true);
    tmp.writeAsStringSync(jsonEncode(list), flush: true);
    try {
      tmp.renameSync(target.path);
    } catch (_) {
      try {
        if (target.existsSync()) target.deleteSync();
        tmp.renameSync(target.path);
      } catch (_) {
        // Last resort: write directly so a failed atomic swap never loses data.
        target.writeAsStringSync(jsonEncode(list), flush: true);
        if (tmp.existsSync()) tmp.deleteSync();
      }
    }
  }

  @override
  Future<List<Map<String, dynamic>>> listHistory() async {
    final list = _readHistory();
    var changed = false;
    for (final m in list) {
      final id = m['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final f = mm.audioFile('$id.wav');
      final exists = f.existsSync() && f.lengthSync() > 44;
      if (exists && m['hasAudio'] != true) {
        m['hasAudio'] = true;
        changed = true;
      } else if (!exists && m['hasAudio'] == true) {
        m['hasAudio'] = false;
        changed = true;
      }
    }
    if (changed) _writeHistory(list);
    return list;
  }

  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) => _withHistoryLock(() async {
    final list = _readHistory();
    final id = meeting['id'].toString();
    final rec = Map<String, dynamic>.from(meeting);
    var hasAudio = false;
    if (includeAudio &&
        _currentWav != null &&
        File(_currentWav!).existsSync()) {
      try {
        final target = mm.audioFile('$id.wav');
        if (target.path != _currentWav) {
          File(_currentWav!).copySync(target.path);
          final old = _currentWav!;
          _currentWav = target.path;
          // The canonical meeting copy now lives at `$id.wav`; clean up the
          // one-off import temp file to avoid duplicating large recordings.
          if (old.split(Platform.pathSeparator).last.startsWith('import_')) {
            try {
              final oldFile = File(old);
              if (oldFile.existsSync()) oldFile.deleteSync();
            } catch (_) {}
          }
        }
        // Mid-recording saves keep the live file playable even after power loss.
        final dataBytes = repairWavHeader(target);
        hasAudio = dataBytes >= 0;
        if (hasAudio && dataBytes > 0) {
          final realDuration = dataBytes / 32000.0;
          final prevDuration = (rec['duration'] as num?)?.toDouble() ?? 0;
          if (realDuration > prevDuration + 0.25) {
            rec['duration'] = realDuration;
          }
        }
      } catch (e) {
        // Audio copy problems must never prevent the transcript from being saved.
        debugPrint('save history audio failed: $e');
        hasAudio = false;
      }
    }
    if (!hasAudio) {
      final prev = list.where((m) => m['id'] == id).firstOrNull;
      final onDisk = mm.audioFile('$id.wav').existsSync();
      hasAudio = prev?['hasAudio'] == true && onDisk;
    }
    rec['hasAudio'] = hasAudio;
    list.removeWhere((m) => m['id'] == id);
    list.insert(0, rec);
    _writeHistory(list);
    return list;
  });

  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) =>
      _withHistoryLock(() async {
        final list = _readHistory()..removeWhere((m) => m['id'] == id);
        _writeHistory(list);
        final f = mm.audioFile('$id.wav');
        if (f.existsSync()) await f.delete();
        return list;
      });

  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async {
    final f = mm.audioFile('$id.wav');
    if (!f.existsSync()) return {'ok': false};
    // Repair any unfinished header left by an interrupted recording.
    final repairedBytes = repairWavHeader(f);
    if (repairedBytes < 0) return {'ok': false};
    final fileDur = repairedBytes / 32000.0;
    await stopPlayback();
    _currentWav = f.path;
    _duration = fileDur > 0 ? fileDur : duration;
    _position = 0;
    return {'ok': true, 'url': f.path, 'duration': _duration};
  }

  @override
  Future<bool> downloadCurrentAudio() async {
    if (_currentWav == null || !File(_currentWav!).existsSync()) return false;
    if (repairWavHeader(File(_currentWav!)) <= 0) return false;
    final mp3 = mm.audioFile(
      'export_${DateTime.now().millisecondsSinceEpoch}.mp3',
    );
    try {
      await _engine.encodeMp3(_currentWav!, mp3.path);
      return await _audio.saveFileFromPath(
        '聆记录音.mp3',
        mp3.path,
        mimeType: 'audio/mpeg',
      );
    } finally {
      if (mp3.existsSync()) mp3.deleteSync();
    }
  }

  @override
  Future<void> downloadText(String filename, String text) async {
    await _audio.saveFile(filename, utf8.encode(text));
  }

  /// Writes the temporary export either through the system save dialog or
  /// directly into the app's default export directory.
  Future<bool> _finishExport(
    String suggestedName,
    String tempPath, {
    required ExportDestination destination,
    required String mimeType,
  }) async {
    final source = File(tempPath);
    if (!source.existsSync() || source.lengthSync() == 0) return false;
    if (destination == ExportDestination.picker) {
      return _audio.saveFileFromPath(
        suggestedName,
        tempPath,
        mimeType: mimeType,
      );
    }
    final dir = await ExportService.defaultExportDirectory();
    Directory(dir).createSync(recursive: true);
    final targetPath = ExportService.uniquePath(dir, suggestedName);
    source.copySync(targetPath);
    _lastExportPath = targetPath;
    return true;
  }

  /// Exports DOCX / Markdown / TXT using the native file save dialog.
  Future<bool> exportDocument(
    MeetingRecord meeting, {
    required String format,
    bool includeTimestamps = true,
    bool includeMeta = true,
    ExportDestination destination = ExportDestination.picker,
  }) async {
    final safe = meeting.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    List<int> bytes;
    final ext = format.toLowerCase();
    if (ext == 'docx') {
      bytes = ExportService.buildDocx(
        meeting,
        includeTimestamps: includeTimestamps,
        includeMeta: includeMeta,
      );
    } else if (ext == 'md') {
      bytes = utf8.encode(
        ExportService.buildMarkdown(
          meeting,
          includeTimestamps: includeTimestamps,
          includeMeta: includeMeta,
        ),
      );
    } else {
      bytes = utf8.encode(
        ExportService.buildTxt(
          meeting,
          includeTimestamps: includeTimestamps,
          includeMeta: includeMeta,
        ),
      );
    }
    final tmp = mm.audioFile(
      'doc_${DateTime.now().microsecondsSinceEpoch}.$ext',
    ).path;
    try {
      File(tmp).writeAsBytesSync(bytes, flush: true);
      return await _finishExport(
        '$safe.$ext',
        tmp,
        destination: destination,
        mimeType: _mimeFor(ext),
      );
    } finally {
      if (File(tmp).existsSync()) File(tmp).deleteSync();
    }
  }

  static String _mimeFor(String ext) => switch (ext) {
        'docx' => 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'md' => 'text/markdown',
        'txt' => 'text/plain',
        'mp3' => 'audio/mpeg',
        _ => '*/*',
      };

  /// Encodes the original recording to MP3 and embeds ID3v2.4 SYLT + USLT lyrics.
  Future<bool> exportLyricsMp3(
    MeetingRecord meeting, {
    ExportDestination destination = ExportDestination.picker,
  }) async {
    if (_currentWav == null || !File(_currentWav!).existsSync()) return false;
    if (repairWavHeader(File(_currentWav!)) <= 0) return false;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final tmp = mm.audioFile('lyrics_$stamp.mp3').path;
    final tagged = mm.audioFile('lyrics_tagged_$stamp.mp3').path;
    try {
      await _engine.encodeMp3(_currentWav!, tmp);
      File(tagged).writeAsBytesSync(
        Id3Writer.tag(File(tmp).readAsBytesSync(), meeting),
        flush: true,
      );
      final safe = meeting.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      return await _finishExport(
        '$safe.mp3',
        tagged,
        destination: destination,
        mimeType: 'audio/mpeg',
      );
    } finally {
      for (final f in [tmp, tagged]) {
        if (File(f).existsSync()) File(f).deleteSync();
      }
    }
  }

  Future<void> dispose() async {
    _recTicker?.cancel();
    await _pcmSub?.cancel();
    await _stateSub?.cancel();
    await _engineSub?.cancel();
    await _audio.dispose();
    await _engine.dispose();
  }
}
