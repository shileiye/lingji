import 'dart:io';

import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:material_ui/material_ui.dart';

import 'package:lingji/controllers/meeting_controller.dart';
import 'package:lingji/models/transcript.dart';
import 'package:lingji/services/engine_bridge_base.dart';
import 'package:lingji/ui/app_shell.dart';
import 'package:lingji/ui/export_dialog.dart';

class _FakeEngine implements EngineBridge {
  @override
  void setEventHandler(EngineEventHandler handler) {}
  @override
  Future<Map<String, dynamic>> init(Map<String, dynamic> options) async => {};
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
  Future<Map<String, dynamic>> audioPlay() async => audioState();
  @override
  Future<Map<String, dynamic>> audioPause() async => audioState();
  @override
  Future<Map<String, dynamic>> audioSeek(double seconds) async => audioState();
  @override
  Future<Map<String, dynamic>> audioSetRate(double rate) async => audioState();
  @override
  Map<String, dynamic> audioState() => {
    'time': 0,
    'duration': 0,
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
  Future<List<Map<String, dynamic>>> listHistory() async => [];
  @override
  Future<List<Map<String, dynamic>>> saveHistory(
    Map<String, dynamic> meeting,
    bool includeAudio,
  ) async => [];
  @override
  Future<List<Map<String, dynamic>>> deleteHistory(String id) async => [];
  @override
  Future<Map<String, dynamic>> openHistoryAudio(
    String id,
    double duration,
  ) async => {};
  @override
  Future<bool> downloadCurrentAudio() async => false;
  @override
  Future<void> downloadText(String filename, String text) async {}
}

MeetingController _readyController() {
  final c = MeetingController(engine: _FakeEngine());
  c.phase = EnginePhase.ready;
  c.mode = MeetingMode.ready;
  c.title = '项目周会 · 语音引擎接入';
  c.duration = 24.0;
  c.position = 13.4;
  c.audioAvailable = true;
  c.activeModelFile = 'zh.tzf';
  c.activeLang = 'zh-Hans';
  c.lidConfidence = 0.97;
  c.words = [
    const TranscriptWord(id: 1, text: '大家', start: 0.2, end: 0.5, join: true),
    const TranscriptWord(id: 2, text: '好，', start: 0.5, end: 0.8, join: true),
    const TranscriptWord(
      id: 3,
      text: '欢迎参加今天的项目周会。',
      start: 0.9,
      end: 3.4,
      join: true,
    ),
    const TranscriptWord(
      id: 4,
      text: '我们先回顾一下上周的进展。',
      start: 3.8,
      end: 6.9,
      join: true,
    ),
    const TranscriptWord(
      id: 5,
      text: '上周完成了语音识别引擎的接入，',
      start: 7.4,
      end: 10.8,
      join: true,
    ),
    const TranscriptWord(
      id: 6,
      text: '实时转写的延迟已经降到三百毫秒以内。',
      start: 11.1,
      end: 15.6,
      join: true,
    ),
    const TranscriptWord(
      id: 7,
      text: '接下来，产品经理会介绍下个版本的发布计划。',
      start: 16.2,
      end: 20.1,
      join: true,
    ),
    const TranscriptWord(
      id: 8,
      text: '测试团队也准备了完整的验收清单。',
      start: 20.5,
      end: 23.6,
      join: true,
    ),
  ];
  c.lines = buildLyricLines(c.words);
  c.activeLineIndex = 3;
  c.activeWordId = 6;
  return c;
}

/// Golden pixel comparison is opt-in (local only); CI runs structural assertions
/// so font rasterization differences between runners never break the build.
Future<void> _checkGolden(
  WidgetTester tester,
  Finder finder,
  String path,
) async {
  if (Platform.environment['LINGJI_GOLDEN'] == '1') {
    await expectLater(finder, matchesGoldenFile(path));
  } else {
    expect(finder, findsOneWidget);
  }
}

void main() {
  testWidgets('lyrics and transcript views render and toggle', (tester) async {
    final c = _readyController();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('歌词'), findsOneWidget);
    expect(find.text('纪要'), findsOneWidget);
    await _checkGolden(
      tester,
      find.byType(AppShell),
      'goldens/native_lyrics.png',
    );

    await tester.tap(find.text('纪要'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(c.viewMode, ViewMode.transcript);
    expect(find.text('段落纪要'), findsOneWidget);
    await _checkGolden(
      tester,
      find.byType(AppShell),
      'goldens/native_transcript.png',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 150));
    c.dispose();
  });

  testWidgets('export dialog shows DOCX, Markdown, TXT and lyrics MP3', (
    tester,
  ) async {
    final c = _readyController();
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pump(const Duration(milliseconds: 600));
    // showDialog's Future completes only when the dialog is popped; do not await it here.
    showExportDialog(tester.element(find.byType(AppShell)), c);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Word 文档'), findsOneWidget);
    expect(find.text('Markdown'), findsOneWidget);
    expect(find.text('纯文本'), findsOneWidget);
    expect(find.text('嵌入歌词的 MP3'), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _checkGolden(
      tester,
      find.byType(Dialog),
      'goldens/native_export.png',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 150));
    c.dispose();
  });

  testWidgets('mobile layout renders without overflow', (tester) async {
    final c = _readyController();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    await _checkGolden(
      tester,
      find.byType(AppShell),
      'goldens/native_mobile.png',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 150));
    c.dispose();
  });

  testWidgets('Android status bar and nav bar insets keep content clear', (
    tester,
  ) async {
    final c = _readyController();
    await tester.binding.setSurfaceSize(const Size(390, 844));
    final dpr = tester.view.devicePixelRatio;
    tester.view.padding = FakeViewPadding(top: 32 * dpr, bottom: 20 * dpr);
    tester.view.viewPadding = FakeViewPadding(top: 32 * dpr, bottom: 20 * dpr);
    addTearDown(() {
      tester.view.resetPadding();
      tester.view.resetViewPadding();
    });
    await tester.pumpWidget(MaterialApp(home: AppShell(controller: c)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    // Header title input must sit below the 32px status bar inset.
    final title = tester.getTopLeft(find.byType(TextField).first);
    expect(title.dy, greaterThanOrEqualTo(32));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 150));
    c.dispose();
  });
}
