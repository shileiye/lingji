import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:lingji/controllers/meeting_controller.dart';
import 'package:lingji/models/model_catalog.dart';
import 'package:lingji/services/engine_bridge.dart';

class FakeEngineBridge implements EngineBridge {
  EngineEventHandler? _handler;
  final List<String> calls = <String>[];
  final List<Map<String, dynamic>> saved = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> history = <Map<String, dynamic>>[];

  Map<String, dynamic> audio = {
    'time': 0.0,
    'duration': 0.0,
    'playing': false,
    'ended': false,
  };
  final Set<String> loaded = <String>{'zh.tzf'};
  Map<String, dynamic>? pickResult;
  Future<Map<String, dynamic>> Function()? onPickAudio;
  Future<Map<String, dynamic>> Function()? onTranscribeImported;
  Map<String, dynamic>? retranscribeResult;
  String? failModel;
  bool hasHistoryAudio = true;

  void emit(Map<String, dynamic> ev) => _handler?.call(ev);

  @override
  void setEventHandler(EngineEventHandler handler) => _handler = handler;

  @override
  Future<Map<String, dynamic>> init(Map<String, dynamic> options) async {
    calls.add('init');
    emit({'type': 'initProgress', 'value': 0.5, 'text': '加载中'});
    return {
      'loaded': loaded.toList(),
      'cached': <String>[],
      'lidLangs': ['zh', 'en', 'ja'],
    };
  }

  @override
  Future<void> ensureModel(String file) async {
    calls.add('ensureModel:$file');
    emit({
      'type': 'modelEvent',
      'file': file,
      'phase': 'download',
      'loaded': 100,
      'total': 200,
    });
    if (failModel == file) {
      emit({
        'type': 'modelEvent',
        'file': file,
        'phase': 'error',
        'message': 'network down',
      });
      throw Exception('network down');
    }
    emit({'type': 'modelEvent', 'file': file, 'phase': 'load'});
    loaded.add(file);
    emit({
      'type': 'modelEvent',
      'file': file,
      'phase': 'loaded',
      'ms': 1200,
      'cached': true,
    });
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
    calls.add(
      'startRecording:$file:$lang:$auto:${meetingId ?? ''}:$append:$startOffset',
    );
    emit({
      'type': 'sessionState',
      'state': 'listening',
      'file': file,
      'lang': lang,
    });
  }

  @override
  Future<void> pauseRecording() async {
    calls.add('pauseRecording');
    emit({'type': 'recordState', 'paused': true});
  }

  @override
  Future<void> resumeRecording() async {
    calls.add('resumeRecording');
    emit({'type': 'recordState', 'paused': false});
  }

  @override
  Future<void> stopRecording() async {
    calls.add('stopRecording');
  }

  @override
  Future<Map<String, dynamic>> pickAudioFile({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    calls.add('pickAudioFile:$auto:$file:$lang');
    if (onPickAudio != null) return onPickAudio!();
    return pickResult ?? {'cancelled': true};
  }

  @override
  Future<Map<String, dynamic>> transcribeImportedAudio({
    required bool auto,
    required String file,
    required String lang,
  }) async {
    calls.add('transcribeImportedAudio:$auto:$file:$lang');
    if (onTranscribeImported != null) return onTranscribeImported!();
    return {'file': file, 'lang': lang};
  }

  @override
  Future<Map<String, dynamic>> retranscribeCurrent({required String lang}) async {
    calls.add('retranscribeCurrent:$lang');
    return retranscribeResult ?? {'words': const []};
  }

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
  Future<Map<String, dynamic>> audioSetRate(double rate) async {
    calls.add('audioSetRate:$rate');
    return Map<String, dynamic>.from(audio);
  }

  @override
  Map<String, dynamic> audioState() => Map<String, dynamic>.from(audio);

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> clearAudio() async {
    calls.add('clearAudio');
    audio = {'time': 0.0, 'duration': 0.0, 'playing': false, 'ended': false};
  }

  @override
  Future<void> cancelPending() async {
    calls.add('cancelPending');
  }

  @override
  Future<Map<String, dynamic>> deleteCachedModel(String file) async {
    calls.add('deleteCachedModel:$file');
    return {'cached': <String>[], 'loaded': loaded.toList()};
  }

  @override
  Future<Map<String, dynamic>> listCachedModels() async => {
    'cached': <String>[],
    'loaded': loaded.toList(),
  };

  @override
  Future<List<Map<String, dynamic>>> listHistory() async =>
      history.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) async {
    calls.add('saveHistory:${meeting['lang']}:$includeAudio');
    saved.add(Map<String, dynamic>.from(meeting));
    final copy = Map<String, dynamic>.from(meeting);
    copy['hasAudio'] =
        includeAudio ||
        history.any((h) => h['id'] == meeting['id'] && h['hasAudio'] == true);
    final idx = history.indexWhere((h) => h['id'] == meeting['id']);
    if (idx >= 0) {
      history[idx] = copy;
    } else {
      history.insert(0, copy);
    }
    return history.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async {
    calls.add('deleteHistory:$id');
    history.removeWhere((h) => h['id'] == id);
    return history.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async {
    calls.add('openHistoryAudio:$id');
    if (!hasHistoryAudio) return {'url': null, 'duration': 0};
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
  Future<void> downloadText(String filename, String text) async {
    calls.add('downloadText:$filename');
  }
}

Map<String, dynamic> _word(
  String text,
  double start,
  double end, {
  bool join = true,
}) => {'text': text, 'start': start, 'end': end, 'join': join};

void main() {
  late FakeEngineBridge fake;
  late MeetingController c;

  setUp(() {
    fake = FakeEngineBridge();
    c = MeetingController(engine: fake);
  });

  tearDown(() => c.dispose());

  test('boot loads the bundled Chinese model and history', () async {
    fake.history.add({
      'id': 'old',
      'title': '旧会议',
      'createdAt': 1,
      'duration': 5.0,
      'lang': 'zh-Hans',
      'modelFile': 'zh.tzf',
      'words': [],
      'hasAudio': true,
    });
    await c.init();
    expect(c.phase, EnginePhase.ready);
    expect(c.loadedModels, contains('zh.tzf'));
    expect(c.autoDetect, isTrue);
    expect(c.activeLang, 'zh-Hans');
    expect(c.history.single.title, '旧会议');
    expect(c.title, isNotEmpty);
  });

  test('live recording commits, partials, final replace and saves history with audio', () async {
    await c.init();
    await c.startRecording();
    expect(c.recording, isTrue);
    expect(c.mode, MeetingMode.recording);
    expect(
      fake.calls.any((c) => c.startsWith('startRecording:zh.tzf:zh-Hans:true:')),
      isTrue,
    );

    fake.emit({
      'type': 'events',
      'ev': [
        {
          'type': 'commit',
          'words': [_word('大家', 0.0, 0.4), _word('好。', 0.4, 0.8)],
        },
        {
          'type': 'partial',
          'open': [_word('欢迎', 1.0, 1.4)],
          'tail': [_word('参加', 1.4, 1.7)],
        },
      ],
    });
    expect(c.words.length, 2);
    expect(c.hasLive, isTrue);
    expect(c.lines.length, 2);
    expect(c.lines.last.isLive, isTrue);
    expect(c.activeLineIndex, 1);
    expect(c.charCount, 2 + 2 + 2 + 2);

    fake.emit({'type': 'recTick', 'elapsed': 2.5, 'level': 0.8});
    expect(c.duration, 2.5);
    expect(c.position, 2.5);
    expect(c.liveLevel, 0.8);

    await c.stopRecording();
    expect(c.processing, isTrue);
    fake.emit({
      'type': 'audioReady',
      'url': 'blob:rec',
      'duration': 2.5,
      'source': 'recording',
    });
    expect(c.audioAvailable, isTrue);
    expect(c.duration, 2.5);
    fake.emit({
      'type': 'events',
      'final': true,
      'ev': [
        {
          'type': 'replace',
          'words': [
            _word('大家好。', 0.0, 0.8),
            _word('\n', 0.8, 0.8),
            _word('欢迎参加。', 1.0, 2.0),
          ],
        },
      ],
    });
    fake.emit({'type': 'sessionState', 'state': 'stopped'});
    await Future<void>.delayed(const Duration(milliseconds: 15));
    expect(c.recording, isFalse);
    expect(c.processing, isFalse);
    expect(c.mode, MeetingMode.ready);
    expect(c.hasLive, isFalse);
    expect(c.lines.length, 2);
    expect(c.plainText, '大家好。\n欢迎参加。');
    expect(c.history, hasLength(1));
    expect(fake.saved.last['lang'], 'zh-Hans');
    expect(fake.saved.last['words'], hasLength(3));
    expect(c.history.first.hasAudio, isTrue);
  });

  test(
    'auto language detection hot-loads the target model and resets transcript',
    () async {
      await c.init();
      await c.startRecording();
      fake.emit({
        'type': 'events',
        'ev': [
          {
            'type': 'commit',
            'words': [_word('你好', 0.0, 0.5)],
          },
        ],
      });
      fake.emit({
        'type': 'lid',
        'top': [
          {'lang': 'en', 'p': 0.93},
          {'lang': 'zh', 'p': 0.04},
        ],
        'speechSec': 2.0,
        'minP': 0.75,
        'sure': true,
      });
      expect(c.lidTop.first.lang, 'en');
      expect(c.lidSure, isTrue);

      fake.emit({
        'type': 'status',
        'code': 'switching',
        'lang': 'en',
        'p': 0.93,
        'file': 'en-ru-uk.tzf',
        'needDownload': true,
      });
      expect(c.pendingModelFile, 'en-ru-uk.tzf');
      expect(c.pendingLang, 'en');
      expect(c.displayLangLabel, '英语');

      await fake.ensureModel('en-ru-uk.tzf');
      fake.emit({
        'type': 'status',
        'code': 'switched',
        'lang': 'en',
        'p': 0.93,
        'sure': true,
        'file': 'en-ru-uk.tzf',
        'live': true,
      });
      expect(c.pendingModelFile, isNull);
      expect(c.activeModelFile, 'en-ru-uk.tzf');
      expect(c.activeLang, 'en');
      expect(c.loadedModels, contains('en-ru-uk.tzf'));
      expect(c.noticeKind, NoticeKind.success);

      fake.emit({
        'type': 'events',
        'reset': true,
        'ev': [
          {
            'type': 'commit',
            'words': [
              _word('Hello', 0.0, 0.4, join: false),
              _word('world.', 0.5, 0.9, join: false),
            ],
          },
        ],
      });
      expect(c.words, hasLength(2));
      expect(c.plainText, 'Hello world.');
      expect(c.lines.single.plainText, 'Hello world.');
    },
  );

  test(
    'auto switch download failure keeps the old language and reports an error',
    () async {
      await c.init();
      fake.failModel = 'ja.tzf';
      await c.startRecording();
      fake.emit({
        'type': 'status',
        'code': 'switching',
        'lang': 'ja',
        'p': 0.9,
        'file': 'ja.tzf',
        'needDownload': true,
      });
      await expectLater(fake.ensureModel('ja.tzf'), throwsException);
      fake.emit({
        'type': 'status',
        'code': 'switchFailed',
        'lang': 'ja',
        'message': 'network down',
      });
      expect(c.pendingModelFile, isNull);
      expect(c.activeLang, 'zh-Hans');
      expect(c.noticeKind, NoticeKind.error);
      expect(c.recording, isTrue);
    },
  );

  test('file import streams commits, finishes and saves history', () async {
    await c.init();
    fake.onPickAudio = () async {
      fake.emit({'type': 'fileDecode', 'name': '周会记录.mp3'});
      fake.emit({'type': 'audioReady', 'duration': 12.0, 'source': 'file'});
      fake.emit({'type': 'status', 'code': 'detectingFile'});
      fake.emit({
        'type': 'lid',
        'top': [
          {'lang': 'zh', 'p': 0.95},
        ],
        'speechSec': 10,
        'minP': 0.6,
        'sure': true,
      });
      fake.emit({
        'type': 'status',
        'code': 'transcribing',
        'lang': 'zh',
        'p': 0.95,
        'sure': true,
        'file': 'zh.tzf',
      });
      fake.emit({
        'type': 'events',
        'ev': [
          {
            'type': 'commit',
            'words': [_word('会议', 0.0, 0.5), _word('开始。', 0.5, 1.0)],
          },
        ],
      });
      fake.emit({'type': 'fileProgress', 'done': 0.6});
      fake.emit({'type': 'fileDone', 'rtf': 0.1, 'lang': 'zh-Hans'});
      return {
        'cancelled': false,
        'file': 'zh.tzf',
        'lang': 'zh-Hans',
        'duration': 12.0,
      };
    };
    await c.importAudio();
    await Future<void>.delayed(const Duration(milliseconds: 15));
    expect(c.mode, MeetingMode.ready);
    expect(c.transcribing, isFalse);
    expect(c.title, '周会记录');
    expect(c.audioAvailable, isTrue);
    expect(c.plainText, '会议开始。');
    expect(c.lines, hasLength(1));
    expect(c.activeModelFile, 'zh.tzf');
    expect(c.history, hasLength(1));
    expect(c.history.first.title, '周会记录');
    expect(c.history.first.hasAudio, isTrue);
  });

  test(
    'playback seek and word click update the active line and word',
    () async {
      await c.init();
      await c.startRecording();
      fake.emit({
        'type': 'events',
        'ev': [
          {
            'type': 'commit',
            'words': [_word('第一句话。', 0.0, 2.0), _word('第二句话。', 3.2, 5.2)],
          },
        ],
      });
      await c.stopRecording();
      fake.emit({'type': 'audioReady', 'duration': 5.2, 'source': 'recording'});
      fake.emit({'type': 'sessionState', 'state': 'stopped'});
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(c.audioAvailable, isTrue);
      expect(c.lines, hasLength(2));
      expect(c.activeLineIndex, 0);

      fake.audio['duration'] = 5.2;
      await c.seekTo(3.4, play: true);
      expect(c.position, 3.4);
      expect(c.isPlaying, isTrue);
      expect(c.activeLineIndex, 1);
      expect(c.activeWordId, c.lines[1].words.first.id);

      await c.seekTo(1.0, play: false);
      expect(c.isPlaying, isFalse);
      expect(c.activeLineIndex, 0);
      expect(c.activeWordId, c.lines[0].words.first.id);
    },
  );

  test(
    'manual model selection hot-loads, switches variants and keeps auto off',
    () async {
      await c.init();
      final ja = kModelsById['ja']!;
      await c.loadModel(ja, makeCurrent: true);
      expect(c.autoDetect, isFalse);
      expect(c.selectedModelId, 'ja');
      expect(c.selectedLang, 'ja');
      expect(c.activeModelFile, 'ja.tzf');
      expect(c.loadedModels, contains('ja.tzf'));
      expect(c.isModelCached('ja.tzf'), isTrue);

      c.selectManualLanguage('ja-Kana');
      expect(c.activeLang, 'ja-Kana');
      expect(c.selectedLang, 'ja-Kana');
      expect(c.variantPrefs['ja'], 'ja-Kana');

      final en = kModelsById['en-ru-uk']!;
      await c.loadModel(en, makeCurrent: false);
      expect(c.autoDetect, isFalse);
      expect(c.selectedModelId, 'ja');
      expect(c.activeModelFile, 'ja.tzf');
      expect(c.loadedModels, contains('en-ru-uk.tzf'));

      await c.setAutoDetect(true);
      expect(c.autoDetect, isTrue);
      await c.removeCachedModel(ja);
      expect(c.cachedModels.contains('ja.tzf'), isFalse);
      expect(c.loadedModels.contains('ja.tzf'), isTrue);
    },
  );

  test(
    'history load restores transcript and audio; new meeting clears state',
    () async {
      await c.init();
      fake.history.add({
        'id': 'h1',
        'title': '产品评审',
        'createdAt': 1700000000000,
        'duration': 8.0,
        'lang': 'zh-Hans',
        'modelFile': 'zh.tzf',
        'hasAudio': true,
        'words': [
          _word('开始', 0.0, 0.5),
          _word('评审。', 0.5, 1.0),
        ].map((w) => {...w, 'id': 0}).toList(),
      });
      await c.init();
      expect(c.history, hasLength(1));
      await c.loadMeeting(c.history.first);
      expect(c.title, '产品评审');
      expect(c.mode, MeetingMode.ready);
      expect(c.audioAvailable, isTrue);
      expect(c.plainText, '开始评审。');
      expect(c.activeLineIndex, 0);

      fake.audio['playing'] = true;
      await c.newMeeting();
      expect(c.mode, MeetingMode.empty);
      expect(c.words, isEmpty);
      expect(c.audioAvailable, isFalse);
      expect(c.isPlaying, isFalse);
      expect(fake.calls, contains('clearAudio'));
    },
  );
}
