import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../audio/audio_service.dart';
import '../ffi/native_engine.dart';
import '../models/meeting.dart';
import '../models/model_catalog.dart';
import 'engine_bridge_base.dart';
import 'export_service.dart';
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
  bool _auto = true;
  String _lang = 'zh-Hans';
  String _modelFile = 'zh.tzf';
  String? _currentWav;
  double _position = 0;
  double _duration = 0;
  bool _playing = false;
  double _rate = 1.0;
  double _level = 0;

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
      _position = (st['position'] as num).toDouble();
    }
    if (st.containsKey('duration')) {
      _duration = (st['duration'] as num).toDouble();
    }
    if (st.containsKey('playing')) _playing = st['playing'] == true;
    if (st.containsKey('rate')) _rate = (st['rate'] as num).toDouble();
  }

  Future<void> _onPcmChunk(Float32List pcm) async {
    if (!_recording) return;
    // LID accumulator (20 s max)
    final copy = pcm.length.clamp(0, _lidBuffer.length - _lidSamples);
    if (copy > 0) {
      _lidBuffer.setRange(_lidSamples, _lidSamples + copy, pcm);
      _lidSamples += copy;
    }
    try {
      final events = await _engine.sessionPush(pcm);
      if (events.isNotEmpty && _recording) {
        _emit({'type': 'events', 'ev': events});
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
        final partial = File('${mm.audioDir}/reswitch.wav');
        _snapshotWav(File(_currentWav!), partial);
        final words = await _engine.fileTranscribe(partial.path, _lang);
        final events = [
          {'type': 'replace', 'words': words},
        ];
        _emit({'type': 'events', 'ev': events, 'final': false});
        await _engine.sessionStart(_lang);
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
  void _snapshotWav(File source, File target) {
    final bytes = source.readAsBytesSync();
    final dataLen = (bytes.length - 44) ~/ 2 * 2;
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

  @override
  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
  }) async {
    _recording = true;
    _auto = auto;
    _lang = lang;
    _modelFile = file;
    _lidSamples = 0;
    _lidCheckpoints.addAll({16000, 32000, 80000, 160000, 320000});
    _switchingLang = null;
    _lidDetectedOther = false;
    _currentWav =
        '${mm.audioDir}/rec_${DateTime.now().millisecondsSinceEpoch}.wav';
    await _engine.sessionStart(lang);
    final actualPath = await _audio.startRecording(_currentWav!);
    if (actualPath != null && actualPath.isNotEmpty) _currentWav = actualPath;
    _recClock
      ..reset()
      ..start();
    _recTicker?.cancel();
    _recTicker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!_recording) return;
      _emit({
        'type': 'recTick',
        'elapsed': _recClock.elapsedMilliseconds / 1000.0,
        'level': _level,
      });
    });
  }

  @override
  Future<void> stopRecording() async {
    if (!_recording) return;
    _recording = false;
    _recTicker?.cancel();
    _recClock.stop();
    final dur = await _audio.stopRecording();
    final events = await _engine.sessionFinish();
    if (events.isNotEmpty) {
      _emit({'type': 'events', 'ev': events, 'final': true});
    }
    _duration = dur;
    _position = 0;
    _emit({'type': 'audioReady', 'duration': dur, 'source': 'recording'});
    _emit({'type': 'sessionState', 'state': 'stopped'});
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
    final wav =
        '${mm.audioDir}/import_${DateTime.now().millisecondsSinceEpoch}.wav';
    try {
      await _engine.decodeToWav(picked, wav);
    } catch (e) {
      return {'error': e.toString()};
    }
    _currentWav = wav;
    final bytes = File(wav).readAsBytesSync();
    final dur = bytes.length < 44 ? 0.0 : (bytes.length - 44) / 32000.0;
    _duration = dur;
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
      final words = await _engine.fileTranscribe(wav, activeLang);
      _emit({
        'type': 'events',
        'ev': [
          {'type': 'commit', 'words': words},
        ],
        'reset': true,
        'final': true,
      });
    } catch (e) {
      return {'error': e.toString()};
    }
    _emit({'type': 'fileProgress', 'done': 1.0});
    _emit({'type': 'fileDone', 'rtf': 0});
    _emit({'type': 'audioReady', 'duration': dur, 'source': 'file'});
    return {'file': activeFile, 'lang': activeLang};
  }

  @override
  Future<Map<String, dynamic>> audioPlay() async {
    if (_currentWav != null && File(_currentWav!).existsSync()) {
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

  String get _historyFile => '${mm.appDir.path}/history.json';

  List<Map<String, dynamic>> _readHistory() {
    final f = File(_historyFile);
    if (!f.existsSync()) return const [];
    try {
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
    } catch (_) {}
    return const [];
  }

  void _writeHistory(List<Map<String, dynamic>> list) {
    File(_historyFile).writeAsStringSync(jsonEncode(list));
  }

  @override
  Future<List<Map<String, dynamic>>> listHistory() async => _readHistory();

  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) async {
    final list = _readHistory();
    final id = meeting['id'].toString();
    final rec = Map<String, dynamic>.from(meeting);
    if (includeAudio &&
        _currentWav != null &&
        File(_currentWav!).existsSync()) {
      final target = File('${mm.audioDir}/$id.wav');
      if (target.path != _currentWav) {
        File(_currentWav!).copySync(target.path);
      }
      rec['hasAudio'] = true;
    } else {
      rec['hasAudio'] = false;
    }
    list.removeWhere((m) => m['id'] == id);
    list.insert(0, rec);
    _writeHistory(list);
    return list;
  }

  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async {
    final list = _readHistory()..removeWhere((m) => m['id'] == id);
    _writeHistory(list);
    final f = File('${mm.audioDir}/$id.wav');
    if (f.existsSync()) await f.delete();
    return list;
  }

  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async {
    final f = File('${mm.audioDir}/$id.wav');
    if (!f.existsSync()) return {'ok': false};
    await stopPlayback();
    _currentWav = f.path;
    _duration = duration;
    _position = 0;
    return {'ok': true, 'duration': duration};
  }

  @override
  Future<bool> downloadCurrentAudio() async {
    if (_currentWav == null || !File(_currentWav!).existsSync()) return false;
    final mp3 =
        '${mm.audioDir}/export_${DateTime.now().millisecondsSinceEpoch}.mp3';
    await _engine.encodeMp3(_currentWav!, mp3);
    final bytes = File(mp3).readAsBytesSync();
    File(mp3).deleteSync();
    return _audio.saveFile('聆记录音.mp3', bytes);
  }

  @override
  Future<void> downloadText(String filename, String text) async {
    await _audio.saveFile(filename, utf8.encode(text));
  }

  /// Exports DOCX / Markdown / TXT using the native file save dialog.
  Future<bool> exportDocument(
    MeetingRecord meeting, {
    required String format,
    bool includeTimestamps = true,
    bool includeMeta = true,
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
    return _audio.saveFile('$safe.$ext', bytes);
  }

  /// Encodes the original recording to MP3 and embeds ID3v2.4 SYLT + USLT lyrics.
  Future<bool> exportLyricsMp3(MeetingRecord meeting) async {
    if (_currentWav == null || !File(_currentWav!).existsSync()) return false;
    final tmp =
        '${mm.audioDir}/lyrics_${DateTime.now().millisecondsSinceEpoch}.mp3';
    try {
      await _engine.encodeMp3(_currentWav!, tmp);
      final tagged = Id3Writer.tag(File(tmp).readAsBytesSync(), meeting);
      final safe = meeting.title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
      return await _audio.saveFile('$safe.mp3', tagged);
    } finally {
      if (File(tmp).existsSync()) File(tmp).deleteSync();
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
