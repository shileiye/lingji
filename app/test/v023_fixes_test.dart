import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:material_ui/material_ui.dart';

import 'package:lingji/controllers/meeting_controller.dart';
import 'package:lingji/models/meeting.dart';
import 'package:lingji/models/transcript.dart';
import 'package:lingji/services/engine_bridge.dart';
import 'package:lingji/services/export_service.dart';
import 'package:lingji/services/native_engine_bridge.dart';
import 'package:lingji/services/update_service.dart';
import 'package:lingji/ui/export_dialog.dart';
import 'package:lingji/ui/meetings_view.dart';

List<int> _wavHeader(int dataBytes, {int byteRate = 32000, int blockAlign = 2}) {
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
  bd.setUint32(28, byteRate, Endian.little);
  bd.setUint16(32, blockAlign, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bd.setUint32(40, dataBytes, Endian.little);
  return bd.buffer.asUint8List();
}

Map<String, dynamic> _release(String tag) => {
  'tag_name': tag,
  'name': '聆记 $tag',
  'body': '发布说明',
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

class _StubEngine implements EngineBridge {
  final List<Map<String, dynamic>> saved = [];
  final List<Map<String, dynamic>> history = [];

  @override
  void setEventHandler(EngineEventHandler handler) {}
  @override
  Future<Map<String, dynamic>> init(Map<String, dynamic> options) async => {
    'loaded': ['zh.tzf'],
    'cached': <String>[],
  };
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
    // Fail immediately to verify the meeting was already saved on first tap.
    throw Exception('mic unavailable');
  }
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
  Map<String, dynamic> audioState() => {};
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
    saved.add(Map<String, dynamic>.from(meeting));
    final rec = Map<String, dynamic>.from(meeting);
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
  ) async => {'ok': false};
  @override
  Future<bool> downloadCurrentAudio() async => false;
  @override
  Future<void> downloadText(String filename, String text) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.2.3 updater fixes', () {
    test('default version matches 0.3.1 and includes requested mirrors', () {
      expect(UpdateService.appVersion, '0.3.1');
      final prefixes = UpdateService.kMirrorRoutes.map((r) => r.prefix).toList();
      expect(prefixes, contains('https://hk.gh-proxy.org/'));
      expect(prefixes, contains('https://ghfast.top/'));
      expect(prefixes, contains('https://wget.la/'));
      expect(prefixes, contains('https://gh.monlor.com/'));
      expect(prefixes.length, prefixes.toSet().length);
    });

    test('same remote version does not trigger an update', () async {
      final svc = UpdateService(
        currentVersion: '0.2.2',
        jsonFetcher: (_) async => jsonEncode(_release('v0.2.2')),
      );
      addTearDown(svc.close);
      expect(await svc.checkForUpdate(), isNull);

      final newer = UpdateService(
        currentVersion: '0.2.2',
        jsonFetcher: (_) async => jsonEncode(_release('v0.2.3')),
      );
      addTearDown(newer.close);
      final info = await newer.checkForUpdate();
      expect(info?.version, '0.2.3');
    });
  });

  group('v0.2.3 WAV and export path fixes', () {
    test('repairs corrupted byteRate/blockAlign in legacy WAV header', () async {
      final dir = await Directory.systemTemp.createTemp('lingji_hdr_');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/legacy.wav');
      f.writeAsBytesSync([
        ..._wavHeader(64000, byteRate: 292968, blockAlign: 9),
        ...Uint8List(64000),
      ]);
      expect(NativeEngineBridge.repairWavHeader(f), 64000);
      final bd = ByteData.sublistView(f.readAsBytesSync().sublist(0, 44));
      expect(bd.getUint32(28, Endian.little), 32000);
      expect(bd.getUint16(32, Endian.little), 2);
      expect(bd.getUint32(40, Endian.little), 64000);
    });

    test('uniquePath avoids overwriting existing exports', () async {
      final dir = await Directory.systemTemp.createTemp('lingji_exp_');
      addTearDown(() => dir.delete(recursive: true));
      final first = ExportService.uniquePath(dir.path, 'meeting.mp3');
      expect(first, endsWith('meeting.mp3'));
      File(first).writeAsBytesSync([1]);
      final second = ExportService.uniquePath(dir.path, 'meeting.mp3');
      expect(second, endsWith('meeting_1.mp3'));
    });
  });

  group('v0.2.3 meeting persistence and all-meetings view', () {
    testWidgets('saves meeting before native capture even when start fails', (
      tester,
    ) async {
      final stub = _StubEngine();
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      await c.init();
      await c.startRecording();
      expect(stub.saved, isNotEmpty);
      expect(stub.saved.first['id'], c.currentMeetingId);
      expect(c.history, hasLength(1));
      expect(c.notice, contains('mic unavailable'));
    });

    testWidgets('all meetings dialog lists and filters every meeting', (
      tester,
    ) async {
      final stub = _StubEngine();
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      stub.history.add(
        MeetingRecord(
          id: 'm1',
          title: '项目复盘会',
          createdAt: 1700000000000,
          duration: 24,
          lang: 'zh-Hans',
          modelFile: 'zh.tzf',
          hasAudio: true,
          words: [
            TranscriptWord(
              id: 1,
              text: '季度目标',
              start: 0,
              end: 1,
              join: true,
            ),
          ],
        ).toJson(),
      );
      stub.history.add(
        MeetingRecord(
          id: 'm2',
          title: '晨会',
          createdAt: 1700003600000,
          duration: 8,
          lang: 'zh-Hans',
          modelFile: 'zh.tzf',
          words: const [],
        ).toJson(),
      );
      await c.init();
      expect(c.history, hasLength(2));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showAllMeetingsDialog(
                  ctx,
                  c,
                  onDelete: (_) {},
                  onContinueRecording: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('全部会议'), findsOneWidget);
      expect(find.text('项目复盘会'), findsOneWidget);
      expect(find.text('晨会'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '季度目标');
      await tester.pumpAndSettle();
      expect(find.text('项目复盘会'), findsOneWidget);
      expect(find.text('晨会'), findsNothing);
    });

    testWidgets('export dialog offers selectable save location', (tester) async {
      final stub = _StubEngine();
      final c = MeetingController(engine: stub);
      addTearDown(c.dispose);
      await c.init();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showExportDialog(ctx, c),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('保存位置'), findsOneWidget);
      expect(find.text('自选保存路径'), findsOneWidget);
      expect(find.text('默认导出目录'), findsOneWidget);
    });
  });
}
