import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:material_ui/material_ui.dart';

import 'package:lingji/controllers/meeting_controller.dart';
import 'package:lingji/models/meeting.dart';
import 'package:lingji/models/transcript.dart';
import 'package:lingji/services/engine_bridge.dart';
import 'package:lingji/services/export_service.dart';
import 'package:lingji/services/id3_lyrics.dart';
import 'package:lingji/services/model_manager.dart';
import 'package:lingji/ui/import_dialog.dart';

class _StubEngine implements EngineBridge {
  EngineEventHandler? _handler;
  final List<String> calls = <String>[];
  final List<Map<String, dynamic>> saved = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> history = <Map<String, dynamic>>[];
  Future<Map<String, dynamic>> Function()? onPick;
  Future<Map<String, dynamic>> Function()? onTranscribe;
  Map<String, dynamic>? retranscribeResult;
  Map<String, dynamic>? historyAudioResult;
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
      {'loaded': ['zh.tzf'], 'cached': <String>[]};

  @override
  Future<void> ensureModel(String file) async {}

  @override
  Future<void> startRecording({
    required String file,
    required String lang,
    required bool auto,
    String? meetingId,
    bool append = false,
    double startOffset = 0,
  }) async {
    calls.add('startRecording:$meetingId:$append:$startOffset');
  }

  @override
  Future<void> pauseRecording() async => calls.add('pause');

  @override
  Future<void> resumeRecording() async => calls.add('resume');

  @override
  Future<void> stopRecording() async => calls.add('stop');

  @override
  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    calls.add('pickAudioFile');
    if (onPick != null) return onPick!();
    return {'cancelled': true};
  }

  @override
  Future<Map<String, dynamic>> transcribeImportedAudio({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    calls.add('transcribeImportedAudio');
    if (onTranscribe != null) return onTranscribe!();
    return {'file': file, 'lang': lang};
  }

  @override
  Future<Map<String, dynamic>> retranscribeCurrent({
    required String lang,
  }) async {
    calls.add('retranscribeCurrent:$lang');
    return retranscribeResult ?? {'words': const []};
  }

  @override
  Future<Map<String, dynamic>> audioPlay() async => Map.from(audio);

  @override
  Future<Map<String, dynamic>> audioPause() async => Map.from(audio);

  @override
  Future<Map<String, dynamic>> audioSeek(double seconds) async => Map.from(audio);

  @override
  Future<Map<String, dynamic>> audioSetRate(double rate) async => Map.from(audio);

  @override
  Map<String, dynamic> audioState() => Map.from(audio);

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> clearAudio() async => calls.add('clearAudio');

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
    final rec = Map<String, dynamic>.from(meeting);
    saved.add(rec);
    history.removeWhere((m) => m['id'] == rec['id']);
    history.insert(0, rec);
    return history;
  }

  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async {
    history.removeWhere((m) => m['id'] == id);
    return history;
  }

  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async {
    calls.add('openHistoryAudio:$id');
    return historyAudioResult ?? {'ok': false};
  }

  @override
  Future<bool> downloadCurrentAudio() async => false;

  @override
  Future<void> downloadText(String filename, String text) async {}
}

List<int> _synchsafe(int value) => [
  (value >> 21) & 0x7F,
  (value >> 14) & 0x7F,
  (value >> 7) & 0x7F,
  value & 0x7F,
];

List<int> _id3Tag(List<List<int>> frames) {
  final body = frames.expand((f) => f).toList();
  return [
    0x49, 0x44, 0x33, 0x04, 0x00, 0x00,
    ..._synchsafe(body.length),
    ...body,
  ];
}

List<int> _textFrameV24(String id, String text) {
  final body = [0x03, ...utf8.encode(text)];
  return [...ascii.encode(id), ..._synchsafe(body.length), 0, 0, ...body];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.3.0 paths and history', () {
    test('ModelManager.audioFile builds a real path, never Directory: string', () async {
      final tmp = await Directory.systemTemp.createTemp('lingji_mm_');
      addTearDown(() => tmp.delete(recursive: true));
      final mm = ModelManager(tmp);
      final f = mm.audioFile('m1.wav');
      expect(f.path, isNot(contains('Directory:')));
      expect(f.parent.path, Directory('${tmp.path}/audio').path);
      expect(f.parent.existsSync(), isTrue);
      f.writeAsBytesSync([1, 2, 3]);
      expect(f.lengthSync(), 3);
    });

    test('loading a historical meeting exposes its audio for continuation', () async {
      final stub = _StubEngine();
      stub.historyAudioResult = {
        'ok': true,
        'url': '/data/user/0/com.lingji.lingji/app_flutter/audio/m1.wav',
        'duration': 12.5,
      };
      stub.history.add(
        MeetingRecord(
          id: 'm1',
          title: '已有会议',
          createdAt: 1700000000000,
          duration: 12,
          lang: 'zh-Hans',
          modelFile: 'zh.tzf',
          hasAudio: true,
          words: [
            TranscriptWord(id: 1, text: '已有文字', start: 0, end: 2, join: true),
          ],
        ).toJson(),
      );
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      await c.init();
      final record = c.history.first;

      await c.loadMeeting(record);
      expect(c.audioAvailable, isTrue);
      expect(c.duration, 12.5);
      expect(c.canContinueRecording, isTrue);

      await c.continueRecording();
      expect(
        stub.calls,
        contains('startRecording:m1:true:12.5'),
      );
      expect(c.recording, isTrue);
    });

    test('start recording persists the meeting before capture begins', () async {
      final stub = _StubEngine();
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      await c.init();
      await c.startRecording();
      expect(c.history, hasLength(1));
      expect(
        stub.calls,
        contains('save:${c.currentMeetingId}:false'),
      );
    });
  });

  group('v0.3.0 ID3 embedded lyrics', () {
    test('round-trips SYLT/USLT written by Id3Writer', () async {
      final tmp = await Directory.systemTemp.createTemp('lingji_id3_');
      addTearDown(() => tmp.delete(recursive: true));
      final meeting = MeetingRecord(
        id: 'm1',
        title: '测试歌词',
        createdAt: 1700000000000,
        duration: 6,
        lang: 'zh-Hans',
        modelFile: 'zh.tzf',
        hasAudio: true,
        words: const [
          TranscriptWord(id: 1, text: '第一句\n', start: 0, end: 2.5, join: false),
          TranscriptWord(id: 2, text: '第二句', start: 2.5, end: 5.5, join: false),
        ],
      );
      final tagged = Id3Writer.tag(
        [0xFF, 0xFB, 0x90, 0x00, 0x00, 0x00],
        meeting,
      );
      final file = File('${tmp.path}/song.mp3')..writeAsBytesSync(tagged);
      final parsed = Id3LyricsReader.readFile(file.path, duration: 6);
      expect(parsed, isNotNull);
      expect(parsed!.title, '测试歌词');
      expect(parsed.lines.map((l) => l.text).toList(), ['第一句', '第二句']);
      expect(parsed.lines[0].start, closeTo(0, 0.01));
      expect(parsed.lines[1].start, closeTo(2.5, 0.01));
    });

    test('parses USLT-only tags and distributes plain lines by duration', () {
      final usltBody = [
        0x03,
        ...ascii.encode('zho'),
        0x00,
        ...utf8.encode('第一段\n第二段\n第三段'),
      ];
      final frame = [
        ...ascii.encode('USLT'),
        ..._synchsafe(usltBody.length),
        0,
        0,
        ...usltBody,
      ];
      final tag = _id3Tag([
        _textFrameV24('TIT2', '纯歌词'),
        frame,
      ]);
      final parsed = Id3LyricsReader.parse(tag, duration: 9);
      expect(parsed, isNotNull);
      expect(parsed!.title, '纯歌词');
      expect(parsed.lines.map((l) => l.text).toList(), ['第一段', '第二段', '第三段']);
      expect(parsed.lines.first.start, closeTo(0, 0.01));
      expect(parsed.lines[1].start, closeTo(3, 0.01));
      expect(parsed.lines[2].start, closeTo(6, 0.01));
    });

    test('parses LRC timestamps inside USLT', () {
      final usltBody = [
        0x03,
        ...ascii.encode('zho'),
        0x00,
        ...utf8.encode('[00:01.50]开场\n[00:04.00]结束'),
      ];
      final frame = [
        ...ascii.encode('USLT'),
        ..._synchsafe(usltBody.length),
        0,
        0,
        ...usltBody,
      ];
      final parsed = Id3LyricsReader.parse(_id3Tag([frame]), duration: 10);
      expect(parsed, isNotNull);
      expect(parsed!.lines[0].start, closeTo(1.5, 0.01));
      expect(parsed.lines[1].start, closeTo(4.0, 0.01));
    });

    test('USLT frame written by Id3Writer has a valid descriptor terminator', () {
      const lines = [
        LyricLine(
          index: 0,
          words: [TranscriptWord(id: 1, text: '一句', start: 0, end: 2)],
          paragraph: 0,
        ),
        LyricLine(
          index: 1,
          words: [TranscriptWord(id: 2, text: '二句', start: 2, end: 4)],
          paragraph: 0,
        ),
      ];
      final frame = Id3Writer.usltFrame(lines, 'zh-Hans');
      final parsed = Id3LyricsReader.parse(_id3Tag([frame]), duration: 4);
      expect(parsed, isNotNull);
      expect(parsed!.lines.map((l) => l.text).toList(), ['一句', '二句']);
    });

    test('ignores malformed tags without throwing', () {
      expect(Id3LyricsReader.parse(const [0, 1, 2, 3]), isNull);
      expect(
        Id3LyricsReader.parse([0x49, 0x44, 0x33, 0x04, 0, 0, 0, 0, 0, 10]),
        isNull,
      );
    });
  });

  group('v0.3.0 import with embedded lyrics', () {
    test('prompts and imports embedded lyrics directly', () async {
      final stub = _StubEngine();
      ImportLyricsInfo? seen;
      stub.onPick = () async {
        stub.emit({'type': 'fileDecode', 'name': 'song.mp3'});
        return {
          'needsChoice': true,
          'name': 'song.mp3',
          'title': '我的歌',
          'duration': 6.0,
          'lyrics': [
            {'start': 0.0, 'text': '第一句'},
            {'start': 2.0, 'text': '第二句'},
          ],
          'file': 'zh.tzf',
          'lang': 'zh-Hans',
        };
      };
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      c.importLyricsPrompt = (info) async {
        seen = info;
        return ImportChoice.lyrics;
      };
      await c.init();
      await c.importAudio();
      await Future<void>.delayed(const Duration(milliseconds: 15));

      expect(seen, isNotNull);
      expect(seen!.lineCount, 2);
      expect(seen!.title, '我的歌');
      expect(c.title, '我的歌');
      expect(c.mode, MeetingMode.ready);
      expect(c.audioAvailable, isTrue);
      expect(c.lines, hasLength(2));
      expect(c.plainText, contains('第一句'));
      expect(c.plainText, contains('第二句'));
      expect(stub.calls, isNot(contains('transcribeImportedAudio')));
      expect(c.history.first.hasAudio, isTrue);
    });

    test('choosing re-recognition calls transcribeImportedAudio', () async {
      final stub = _StubEngine();
      stub.onPick = () async {
        stub.emit({'type': 'fileDecode', 'name': 'song.mp3'});
        return {
          'needsChoice': true,
          'name': 'song.mp3',
          'duration': 6.0,
          'lyrics': [
            {'start': 0.0, 'text': '原始歌词'},
          ],
          'file': 'zh.tzf',
          'lang': 'zh-Hans',
        };
      };
      stub.onTranscribe = () async {
        stub.emit({
          'type': 'events',
          'ev': [
            {
              'type': 'commit',
              'words': [
                {'text': '语音识别结果', 'start': 0.0, 'end': 2.0, 'join': false},
              ],
            },
          ],
          'reset': true,
          'final': true,
        });
        stub.emit({'type': 'fileProgress', 'done': 1.0});
        stub.emit({'type': 'fileDone', 'rtf': 0});
        stub.emit({'type': 'audioReady', 'duration': 6.0, 'source': 'file'});
        return {'file': 'zh.tzf', 'lang': 'zh-Hans'};
      };
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      c.importLyricsPrompt = (info) async => ImportChoice.asr;
      await c.init();
      await c.importAudio();
      expect(stub.calls, contains('transcribeImportedAudio'));
      expect(c.plainText, '语音识别结果');
      expect(c.plainText.contains('原始歌词'), isFalse);
      expect(c.mode, MeetingMode.ready);
    });

    test('cancelling the prompt discards the pending import', () async {
      final stub = _StubEngine();
      stub.onPick = () async {
        stub.emit({'type': 'fileDecode', 'name': 'song.mp3'});
        return {
          'needsChoice': true,
          'name': 'song.mp3',
          'duration': 6.0,
          'lyrics': [
            {'start': 0.0, 'text': '原始歌词'},
          ],
          'file': 'zh.tzf',
          'lang': 'zh-Hans',
        };
      };
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      c.importLyricsPrompt = (info) async => null;
      await c.init();
      await c.importAudio();
      expect(c.mode, MeetingMode.empty);
      expect(c.history, isEmpty);
      expect(stub.calls, contains('clearAudio'));
    });

    test('retranscribeCurrent replaces lyrics with recognized words', () async {
      final stub = _StubEngine();
      stub.onPick = () async {
        stub.emit({'type': 'fileDecode', 'name': 'song.mp3'});
        return {
          'needsChoice': true,
          'name': 'song.mp3',
          'duration': 6.0,
          'lyrics': [
            {'start': 0.0, 'text': '原始歌词'},
          ],
          'file': 'zh.tzf',
          'lang': 'zh-Hans',
        };
      };
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      c.importLyricsPrompt = (info) async => ImportChoice.lyrics;
      await c.init();
      await c.importAudio();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(c.plainText, '原始歌词');

      stub.retranscribeResult = {
        'duration': 6.0,
        'words': [
          {'text': '重新识别文本', 'start': 0.0, 'end': 2.0, 'join': false},
        ],
      };
      await c.retranscribeCurrent();
      expect(c.plainText, '重新识别文本');
      expect(c.plainText.contains('原始歌词'), isFalse);
      expect(c.mode, MeetingMode.ready);
      expect(c.notice, contains('已重新识别'));
    });

    testWidgets('import dialog offers lyrics import and re-recognition', (
      tester,
    ) async {
      ImportChoice? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  result = await showImportLyricsDialog(
                    ctx,
                    info: const ImportLyricsInfo(
                      fileName: 'song.mp3',
                      title: '测试歌曲',
                      lineCount: 12,
                      duration: 63,
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('发现内嵌歌词'), findsOneWidget);
      expect(find.text('直接导入内嵌歌词'), findsOneWidget);
      expect(find.text('重新识别语音中的文本'), findsOneWidget);
      await tester.tap(find.text('重新识别语音中的文本'));
      await tester.pumpAndSettle();
      expect(result, ImportChoice.asr);
    });
  });
}
