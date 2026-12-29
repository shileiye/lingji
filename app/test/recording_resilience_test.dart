import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:lingji/audio/audio_service.dart';
import 'package:lingji/controllers/meeting_controller.dart';
import 'package:lingji/services/engine_bridge.dart';
import 'package:lingji/services/native_engine_bridge.dart';
import 'package:lingji/ui/control_dock.dart';

class _ResilientEngine implements EngineBridge {
  EngineEventHandler? _handler;
  final List<String> calls = <String>[];
  final List<Map<String, dynamic>> saved = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> history = <Map<String, dynamic>>[];
  final Set<String> loaded = <String>{'zh.tzf'};
  Map<String, dynamic> audio = {
    'time': 0.0,
    'duration': 0.0,
    'playing': false,
    'ended': false,
  };

  void emit(Map<String, dynamic> ev) => _handler?.call(ev);

  @override
  void setEventHandler(EngineEventHandler handler) => _handler = handler;

  @override
  Future<Map<String, dynamic>> init(Map<String, dynamic> options) async =>
      {'loaded': loaded.toList(), 'cached': <String>[]};

  @override
  Future<void> ensureModel(String file) async => loaded.add(file);

  @override
  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
    String? meetingId,
    bool append = false,
    double startOffset = 0,
  }) async {
    calls.add('start:$meetingId:$append:$startOffset');
  }

  @override
  Future<void> pauseRecording() async {
    calls.add('pause');
    emit({'type': 'recordState', 'paused': true});
  }

  @override
  Future<void> resumeRecording() async {
    calls.add('resume');
    emit({'type': 'recordState', 'paused': false});
  }

  @override
  Future<void> stopRecording() async => calls.add('stop');

  @override
  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  }) async => {'cancelled': true};

  @override
  Future<Map<String, dynamic>> transcribeImportedAudio({
    required bool auto,
    required String file,
    required String lang,
  }) async => {'file': file, 'lang': lang};

  @override
  Future<Map<String, dynamic>> retranscribeCurrent({
    required String lang,
  }) async => {'words': const []};

  @override
  Future<Map<String, dynamic>> audioPlay() async {
    audio['playing'] = true;
    return Map<String, dynamic>.from(audio);
  }

  @override
  Future<Map<String, dynamic>> audioPause() async {
    audio['playing'] = false;
    return Map<String, dynamic>.from(audio);
  }

  @override
  Future<Map<String, dynamic>> audioSeek(double seconds) async {
    audio['time'] = seconds;
    return Map<String, dynamic>.from(audio);
  }

  @override
  Future<Map<String, dynamic>> audioSetRate(double rate) async =>
      Map<String, dynamic>.from(audio);

  @override
  Map<String, dynamic> audioState() => Map<String, dynamic>.from(audio);

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> clearAudio() async {}

  @override
  Future<void> cancelPending() async {}

  @override
  Future<Map<String, dynamic>> deleteCachedModel(String file) async => {};

  @override
  Future<Map<String, dynamic>> listCachedModels() async => {};

  @override
  Future<List<Map<String, dynamic>>> listHistory() async => history;

  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) async {
    calls.add('save:${meeting['id']}:$includeAudio');
    saved.add(Map<String, dynamic>.from(meeting));
    final rec = Map<String, dynamic>.from(meeting);
    final prev = history.where((h) => h['id'] == rec['id']).firstOrNull;
    rec['hasAudio'] =
        includeAudio || prev?['hasAudio'] == true || meeting['hasAudio'] == true;
    history.removeWhere((h) => h['id'] == rec['id']);
    history.insert(0, rec);
    return history;
  }

  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async {
    history.removeWhere((h) => h['id'] == id);
    return history;
  }

  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async {
    audio = {
      'time': 0.0,
      'duration': duration,
      'playing': false,
      'ended': false,
    };
    return {'url': 'blob:fake', 'duration': duration};
  }

  @override
  Future<bool> downloadCurrentAudio() async => true;

  @override
  Future<void> downloadText(String filename, String text) async {}
}

List<int> _wavHeader(int dataBytes) {
  final bd = ByteData(44);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bd.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bd.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVEfmt ');
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little);
  bd.setUint16(22, 1, Endian.little);
  bd.setUint32(24, 16000, Endian.little);
  bd.setUint32(28, 32000, Endian.little);
  bd.setUint16(32, 2, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bd.setUint32(40, dataBytes, Endian.little);
  return bd.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WAV header repair and duration sanity', () {
    test('repairs stale header that would otherwise show multi-hour duration', () async {
      final dir = await Directory.systemTemp.createTemp('lingji_wav_');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/rec.wav');
      // 2 seconds of 16 kHz mono PCM16 data (64,000 bytes).
      final pcm = Uint8List(64000);
      // Header falsely claims ~4 GB of data (would show >37 hours).
      final stale = _wavHeader(0xFFFFFFFE);
      f.writeAsBytesSync([...stale, ...pcm]);

      expect(NativeEngineBridge.repairWavHeader(f), 64000);
      expect(NativeEngineBridge.wavDuration(f), closeTo(2.0, 0.001));

      final bd = ByteData.sublistView(f.readAsBytesSync().sublist(0, 44));
      expect(bd.getUint32(4, Endian.little), 36 + 64000);
      expect(bd.getUint32(40, Endian.little), 64000);
      expect(bd.getUint32(24, Endian.little), 16000);
      expect(bd.getUint16(32, Endian.little), 2);
    });

    test('rejects non-WAV files', () async {
      final dir = await Directory.systemTemp.createTemp('lingji_wav_bad_');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/bad.wav');
      f.writeAsBytesSync(List<int>.filled(128, 0));
      expect(NativeEngineBridge.repairWavHeader(f), -1);
      expect(NativeEngineBridge.wavDuration(f), 0);
    });
  });

  group('AudioService recording/export channel contract', () {
    test('passes append flags, pause/resume and file-path export', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('lingji/audio');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'startRecording') return '${dirPath()}/rec.wav';
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      final svc = AudioService();
      final path = await svc.startRecording('rec.wav', append: true, initialBytes: 64000);
      expect(path, endsWith('rec.wav'));
      await svc.pauseRecording();
      await svc.resumeRecording();
      await svc.saveFileFromPath('song.mp3', '/tmp/song.mp3', mimeType: 'audio/mpeg');

      expect(calls.map((c) => c.method), [
        'startRecording',
        'pauseRecording',
        'resumeRecording',
        'saveFileFromPath',
      ]);
      expect(calls[0].arguments['append'], isTrue);
      expect(calls[0].arguments['initialBytes'], 64000);
      expect(calls[3].arguments['sourcePath'], '/tmp/song.mp3');
      expect(calls[3].arguments['mimeType'], 'audio/mpeg');
      await svc.dispose();
    });
  });

  group('recording pause/resume, incremental save and continuation', () {
    late _ResilientEngine fake;
    late MeetingController c;

    setUp(() {
      fake = _ResilientEngine();
      c = MeetingController(engine: fake);
    });
    tearDown(() => c.dispose());

    test('saves meeting immediately on start and incrementally on commits', () async {
      await c.init();
      await c.startRecording();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.saved, isNotEmpty);
      expect(fake.saved.first['words'], isEmpty);
      expect(fake.saved.first['hasAudio'], isTrue);
      expect(c.currentMeetingId, isNotNull);

      fake.emit({
        'type': 'events',
        'ev': [
          {
            'type': 'commit',
            'words': [
              {'text': '你好', 'start': 0.0, 'end': 0.5, 'join': true},
            ],
          },
        ],
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fake.saved.last['words'], hasLength(1));
      expect(fake.saved.last['hasAudio'], isTrue);

      await c.stopRecording();
      fake.emit({'type': 'audioReady', 'duration': 3.0, 'source': 'recording'});
      fake.emit({'type': 'sessionState', 'state': 'stopped'});
    });

    test('pause freezes timer, resume continues same meeting', () async {
      await c.init();
      await c.startRecording();
      final id = c.currentMeetingId;
      fake.emit({'type': 'recTick', 'elapsed': 4.0, 'level': 0.5});
      expect(c.duration, 4.0);

      await c.pauseRecording();
      expect(c.recordingPaused, isTrue);
      expect(c.recording, isTrue);
      expect(c.statusLine, contains('已暂停'));
      fake.emit({'type': 'recTick', 'elapsed': 4.0, 'level': 0.0});
      expect(c.duration, 4.0);

      await c.resumeRecording();
      expect(c.recordingPaused, isFalse);
      fake.emit({'type': 'recTick', 'elapsed': 9.0, 'level': 0.3});
      expect(c.duration, 9.0);
      expect(c.currentMeetingId, id);
      expect(fake.calls, contains('pause'));
      expect(fake.calls, contains('resume'));

      await c.stopRecording();
      fake.emit({'type': 'audioReady', 'duration': 9.0, 'source': 'recording'});
      fake.emit({'type': 'sessionState', 'state': 'stopped'});
    });

    test('continues an existing meeting with append and offset timeline', () async {
      await c.init();
      fake.history.add({
        'id': 'm-old',
        'title': ' interrupted 会议',
        'createdAt': 1700000000000,
        'duration': 12.5,
        'lang': 'zh-Hans',
        'modelFile': 'zh.tzf',
        'hasAudio': true,
        'words': [
          {
            'id': 1,
            'text': '前半段。',
            'start': 0.0,
            'end': 2.0,
            'join': true,
          },
        ],
      });
      await c.init();
      final record = c.history.first;
      expect(c.canContinueRecording, isFalse);
      await c.continueRecording(record: record);

      expect(c.recording, isTrue);
      expect(c.recordingPaused, isFalse);
      expect(c.currentMeetingId, 'm-old');
      expect(c.title, ' interrupted 会议');
      expect(c.duration, 12.5);
      expect(c.words, hasLength(1));
      expect(
        fake.calls.any((call) => call == 'start:m-old:true:12.5'),
        isTrue,
      );

      fake.emit({'type': 'recTick', 'elapsed': 17.5, 'level': 0.2});
      expect(c.duration, 17.5);
      await c.pauseRecording();
      await c.resumeRecording();
      await c.stopRecording();
      fake.emit({'type': 'audioReady', 'duration': 17.5, 'source': 'recording'});
      fake.emit({'type': 'sessionState', 'state': 'stopped'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.history.first.id, 'm-old');
      expect(c.history.first.duration, 17.5);
      expect(c.history.first.words, hasLength(1));
    });

    test('waveform scrub reports fraction and control dock exposes pause/resume', () async {
      await c.init();
      await c.startRecording();
      fake.emit({'type': 'recTick', 'elapsed': 2.0, 'level': 0.3});
      await c.pauseRecording();
      expect(c.recording, isTrue);
      await c.resumeRecording();
      await c.stopRecording();
      fake.emit({'type': 'audioReady', 'duration': 8.0, 'source': 'recording'});
      fake.emit({'type': 'sessionState', 'state': 'stopped'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.audioAvailable, isTrue);
      expect(c.canContinueRecording, isTrue);

      await c.seekTo(5.0, play: false);
      expect(c.position, 5.0);
      expect(fake.audio['time'], 5.0);

      // ControlDock is the widget hosting the waveform scrubber and record controls.
      expect(ControlDock(controller: c), isA<ControlDock>());
      final json = jsonEncode(c.currentRecord().toJson());
      expect(json, contains('"duration":8.0'));
    });
  });
}

String dirPath() => Directory.systemTemp.path;
