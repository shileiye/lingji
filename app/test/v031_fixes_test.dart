import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:material_ui/material_ui.dart';

import 'package:lingji/controllers/meeting_controller.dart';
import 'package:lingji/services/engine_bridge.dart';
import 'package:lingji/services/history_store.dart';
import 'package:lingji/services/update_service.dart';
import 'package:lingji/ui/app_shell.dart';

class _StubEngine implements EngineBridge {
  @override
  void setEventHandler(EngineEventHandler handler) {}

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
  }) async {}
  @override
  Future<void> pauseRecording() async {}
  @override
  Future<void> resumeRecording() async {}
  @override
  Future<void> stopRecording() async {}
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
  Future<Map<String, dynamic>> audioPlay() async => {};
  @override
  Future<Map<String, dynamic>> audioPause() async => {};
  @override
  Future<Map<String, dynamic>> audioSeek(double seconds) async => {};
  @override
  Future<Map<String, dynamic>> audioSetRate(double rate) async => {};
  @override
  Map<String, dynamic> audioState() => {
    'time': 0.0,
    'duration': 0.0,
    'playing': false,
    'ended': false,
  };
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
  Future<List<Map<String, dynamic>>> listHistory() async => const [];
  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) async => [meeting];
  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async => const [];
  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async => {'ok': false};
  @override
  Future<bool> downloadCurrentAudio() async => false;
  @override
  Future<void> downloadText(String filename, String text) async {}
}

Map<String, dynamic> _release(String tag) => {
  'tag_name': tag,
  'name': '聆记 $tag',
  'body': '更新说明',
  'published_at': '2026-12-30T00:00:00Z',
  'assets': [
    {
      'name': 'lingji-$tag-android.apk',
      'browser_download_url':
          'https://github.com/shileiye/lingji/releases/download/$tag/lingji-$tag-android.apk',
      'size': 126830476,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.3.1 history store persistence', () {
    late Directory tmp;
    late MeetingHistoryStore store;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('lingji_hist_');
      store = MeetingHistoryStore(
        directory: tmp,
        audioFileFor: (id) => File('${tmp.path}/audio/$id.wav'),
      );
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('first save on a fresh install succeeds and persists', () {
      expect(store.file.existsSync(), isFalse);
      final list = store.load();
      // Regression: this threw UnsupportedError when load() returned const [].
      expect(() {
        list.removeWhere((m) => m['id'] == 'm1');
        list.insert(0, {'id': 'm1', 'title': '第一场会议', 'hasAudio': false});
      }, returnsNormally);
      store.write(list);
      expect(store.file.existsSync(), isTrue);
      final reloaded = store.load();
      expect(reloaded, hasLength(1));
      expect(reloaded.first['title'], '第一场会议');
    });

    test('updating, multiple meetings and deletion keep stable order', () {
      final list = store.load();
      list.insert(0, {'id': 'a', 'title': 'A', 'hasAudio': false});
      store.write(list);

      final list2 = store.load();
      list2.removeWhere((m) => m['id'] == 'a');
      list2.insert(0, {'id': 'a', 'title': 'A2', 'hasAudio': true});
      list2.insert(0, {'id': 'b', 'title': 'B', 'hasAudio': true});
      store.write(list2);

      final reloaded = store.load();
      expect(reloaded.map((m) => m['id']).toList(), ['b', 'a']);
      expect(reloaded[1]['title'], 'A2');

      final afterDelete = store.load()..removeWhere((m) => m['id'] == 'b');
      store.write(afterDelete);
      expect(store.load().single['id'], 'a');
    });

    test('recovers a valid tmp file after interrupted atomic replace', () {
      store.file.writeAsStringSync('{broken');
      final tmp = File('${store.file.path}.tmp');
      tmp.writeAsStringSync(jsonEncode([
        {'id': 'recovered', 'title': '断电恢复', 'hasAudio': true},
      ]));
      final loaded = store.load();
      expect(loaded.single['id'], 'recovered');
    });

    test('reconciles hasAudio with files present on disk', () {
      final audioDir = Directory('${tmp.path}/audio')..createSync();
      final wav = File('${audioDir.path}/m1.wav')..writeAsBytesSync([
        0, 0, 0, 0, // dummy content > 44 bytes
        ...List<int>.filled(80, 1),
      ]);
      store.write([
        {'id': 'm1', 'title': '有音频', 'hasAudio': false},
        {'id': 'm2', 'title': '音频丢失', 'hasAudio': true},
      ]);
      final list = store.loadWithAudioState();
      expect(list[0]['hasAudio'], isTrue);
      expect(list[1]['hasAudio'], isFalse);
      expect(wav.existsSync(), isTrue);
    });
  });

  group('v0.3.1 update check feedback', () {
    test('network failure throws instead of pretending up to date', () async {
      final svc = UpdateService(
        currentVersion: '0.3.0',
        jsonFetcher: (_) async => throw Exception('offline'),
      );
      addTearDown(svc.close);
      await expectLater(svc.checkForUpdate(), throwsA(isA<HttpException>()));
    });

    testWidgets('top update button shows progress then update dialog', (
      tester,
    ) async {
      final stub = _StubEngine();
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      await c.init();

      final gate = Completer<String>();
      var calls = 0;
      final svc = UpdateService(
        currentVersion: '0.3.0',
        jsonFetcher: (_) async {
          calls++;
          // First call is AppShell's silent startup check: same version.
          if (calls == 1) return jsonEncode(_release('v0.3.0'));
          return gate.future;
        },
      );
      addTearDown(svc.close);

      await tester.pumpWidget(
        MaterialApp(
          home: AppShell(controller: c, updateService: svc),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 1);

      await tester.tap(find.byTooltip('检查更新'));
      await tester.pump();
      expect(c.notice, contains('正在检查更新'));

      gate.complete(jsonEncode(_release('v0.3.1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('发现新版本 0.3.1'), findsWidgets);
      expect(c.notice, contains('发现新版本 0.3.1'));
    });
  });
}
