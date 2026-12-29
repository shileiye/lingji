import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Unified wrapper over the platform-native audio channel (WinMM / AudioRecord / AVAudioEngine).
/// All PCM exchanged with the recognizer is 16 kHz mono float in [-1, 1].
class AudioService {
  AudioService({MethodChannel? method, EventChannel? pcm, EventChannel? state})
    : _method = method ?? const MethodChannel('lingji/audio'),
      _pcm = pcm ?? const EventChannel('lingji/audio/pcm'),
      _state = state ?? const EventChannel('lingji/audio/state');

  final MethodChannel _method;
  final EventChannel _pcm;
  final EventChannel _state;

  StreamSubscription<dynamic>? _pcmSub;
  final StreamController<Float32List> _pcmController =
      StreamController<Float32List>.broadcast();
  final StreamController<Map<String, dynamic>> _stateController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Float32List> get pcmStream => _pcmController.stream;
  Stream<Map<String, dynamic>> get stateStream => _stateController.stream;

  Future<void> attach() async {
    if (_pcmSub != null) return;
    _pcmSub = _pcm.receiveBroadcastStream().listen(
      (raw) {
        if (raw is Uint8List) {
          _pcmController.add(pcm16ToFloat(raw));
        }
      },
      onError: (e) {
        _pcmController.addError(e);
      },
    );
    _state.receiveBroadcastStream().listen(
      (raw) {
        if (raw is Map) {
          _stateController.add(raw.map((k, v) => MapEntry(k.toString(), v)));
        }
      },
      onError: (e) {
        _stateController.addError(e);
      },
    );
  }

  static Float32List pcm16ToFloat(Uint8List bytes) {
    final n = bytes.length ~/ 2;
    final out = Float32List(n);
    final view = ByteData.sublistView(bytes);
    for (var i = 0; i < n; i++) {
      out[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  /// Returns the actual WAV path used by the native side (may fall back to
  /// app-private storage on Android when the requested directory is unwritable).
  Future<String?> startRecording(
    String path, {
    bool append = false,
    int initialBytes = 0,
  }) =>
      _method.invokeMethod<String>('startRecording', {
        'path': path,
        'append': append,
        'initialBytes': initialBytes,
      });

  Future<void> pauseRecording() =>
      _method.invokeMethod<void>('pauseRecording');

  Future<void> resumeRecording() =>
      _method.invokeMethod<void>('resumeRecording');

  Future<double> stopRecording() async {
    final v = await _method.invokeMethod<num>('stopRecording');
    return (v ?? 0).toDouble();
  }

  Future<void> startPlayback(String path) =>
      _method.invokeMethod<void>('startPlayback', {'path': path});

  Future<void> pausePlayback() => _method.invokeMethod<void>('pausePlayback');
  Future<void> resumePlayback() => _method.invokeMethod<void>('resumePlayback');
  Future<void> stopPlayback() => _method.invokeMethod<void>('stopPlayback');
  Future<void> seek(double seconds) =>
      _method.invokeMethod<void>('seek', {'seconds': seconds});
  Future<void> setRate(double rate) =>
      _method.invokeMethod<void>('setRate', {'rate': rate});

  Future<String?> pickAudioFile() =>
      _method.invokeMethod<String>('pickAudioFile');

  Future<bool> saveFile(String suggestedName, List<int> data) async {
    final ok = await _method.invokeMethod<bool>('saveFile', {
      'suggestedName': suggestedName,
      'data': data is Uint8List ? data : Uint8List.fromList(data),
    });
    return ok == true;
  }

  /// Streams a previously written export file to the platform save dialog.
  /// Avoids sending multi-megabyte MP3 payloads across the MethodChannel.
  Future<bool> saveFileFromPath(
    String suggestedName,
    String sourcePath, {
    String? mimeType,
  }) async {
    final ok = await _method.invokeMethod<bool>('saveFileFromPath', {
      'suggestedName': suggestedName,
      'sourcePath': sourcePath,
      'mimeType': mimeType,
    });
    return ok == true;
  }

  Future<void> dispose() async {
    await _pcmSub?.cancel();
    _pcmSub = null;
    await _pcmController.close();
    await _stateController.close();
  }
}
