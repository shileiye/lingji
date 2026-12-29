import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:io';
import 'dart:typed_data';

import 'native_isolate.dart';

/// Main-isolate facade for the native tinyasr/LAME worker isolate.
class NativeEngine {
  NativeEngine();

  Isolate? _isolate;
  SendPort? _port;
  ReceivePort? _receive;
  int _seq = 0;
  final Map<int, Completer<Object?>> _pending = {};
  final StreamController<Map<String, dynamic>> _events =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get events => _events.stream;

  bool get isRunning => _isolate != null;

  Future<void> spawn() async {
    if (_isolate != null) return;
    final ready = Completer<SendPort>();
    _receive = ReceivePort();
    _receive!.listen((message) {
      final map = message as Map<String, dynamic>;
      if (map['control'] is SendPort) {
        _port = map['control'] as SendPort;
        if (!ready.isCompleted) ready.complete(_port!);
        return;
      }
      final id = map['id'];
      if (id is int) {
        final completer = _pending.remove(id);
        if (completer != null) {
          if (map['ok'] == true) {
            completer.complete(map['data']);
          } else {
            completer.completeError(Exception(map['error'] ?? 'native error'));
          }
          return;
        }
      }
      _events.add(map);
    });
    _isolate = await Isolate.spawn(nativeIsolateMain, [_receive!.sendPort]);
    await ready.future.timeout(const Duration(seconds: 10));
  }

  Future<T> _call<T>(String cmd, Map<String, dynamic> args) async {
    final port = _port;
    if (port == null) throw StateError('NativeEngine not spawned');
    final id = ++_seq;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    port.send({'id': id, 'cmd': cmd, ...args});
    return (await completer.future) as T;
  }

  Future<Map<String, dynamic>> init({
    required String asr,
    required String vad,
    required String lid,
    String? para,
  }) async {
    await spawn();
    final threads = Platform.isAndroid
        ? 2
        : (Platform.numberOfProcessors - 1).clamp(1, 4);
    return _call<Map<String, dynamic>>('init', {
      'asr': asr,
      'vad': vad,
      'lid': lid,
      'para': para,
      'threads': threads,
    });
  }

  Future<Map<String, dynamic>> setModel(String path) =>
      _call<Map<String, dynamic>>('setModel', {'path': path});

  Future<void> sessionStart(String lang) =>
      _call<bool>('sessionStart', {'lang': lang});

  Future<List<Map<String, dynamic>>> sessionPush(Float32List pcm) async {
    final raw = await _call<String>('sessionPush', {'pcm': pcm});
    return _parseEvents(raw);
  }

  Future<List<Map<String, dynamic>>> sessionFinish() async {
    final raw = await _call<String>('sessionFinish', {});
    return _parseEvents(raw);
  }

  Future<void> sessionStop() => _call<bool>('sessionStop', {});

  Future<Map<String, dynamic>?> lidDetect(
    Float32List pcm,
    List<String> candidates,
  ) => _call<Map<String, dynamic>?>('lidDetect', {
    'pcm': pcm,
    'candidates': candidates,
  });

  Future<List<Map<String, dynamic>>> fileTranscribe(
    String wavPath,
    String lang,
  ) => _call<List<Map<String, dynamic>>>('fileTranscribe', {
    'wav': wavPath,
    'lang': lang,
  });

  Future<String> decodeToWav(String input, String output) =>
      _call<String>('decodeToWav', {'input': input, 'output': output});

  Future<String> encodeMp3(String wav, String output, {int kbps = 128}) =>
      _call<String>('encodeMp3', {'wav': wav, 'output': output, 'kbps': kbps});

  Future<void> dispose() async {
    if (_isolate == null) return;
    try {
      await _call<bool>('shutdown', {}).timeout(const Duration(seconds: 3));
    } catch (_) {
      _isolate!.kill(priority: Isolate.immediate);
    }
    _isolate = null;
    _port = null;
    _receive?.close();
    _receive = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(StateError('engine disposed'));
    }
    _pending.clear();
    await _events.close();
  }

  static List<Map<String, dynamic>> _parseEvents(String raw) {
    if (raw.isEmpty || raw == '[]') return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => (e as Map<String, dynamic>)).toList(growable: false);
  }
}
