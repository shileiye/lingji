import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lingji/services/update_service.dart';
import 'package:lingji/ui/update_dialog.dart';

Map<String, dynamic> _release({
  String tag = 'v0.2.0',
  String body = '## 本版修复\n- 锁屏录音\n- 在线升级',
  bool withApk = true,
}) {
  return {
    'tag_name': tag,
    'name': '聆记 $tag',
    'body': body,
    'published_at': '2026-12-29T14:00:00Z',
    'assets': [
      if (withApk)
        {
          'name': 'lingji-$tag-android.apk',
          'browser_download_url':
              'https://github.com/shileiye/lingji/releases/download/$tag/lingji-$tag-android.apk',
          'size': 126419424,
        },
    ],
  };
}

void main() {
  group('UpdateInfo version parsing', () {
    test('compares dotted versions and ignores build metadata', () {
      expect(UpdateInfo.compareVersion('0.2.0', '0.1.1'), 1);
      expect(UpdateInfo.compareVersion('0.1.1+2', '0.1.1'), 0);
      expect(UpdateInfo.compareVersion('v0.2.0', '0.2.0+3'), 0);
      expect(UpdateInfo.compareVersion('0.1.9', '0.2.0'), -1);
      expect(UpdateInfo.compareVersion('1.0.0', '0.9.9'), 1);
    });

    test('parses a newer release with an APK asset', () {
      final info = UpdateInfo.fromReleaseJson(
        _release(),
        currentVersion: '0.1.1',
      );
      expect(info, isNotNull);
      expect(info!.version, '0.2.0');
      expect(info.tag, 'v0.2.0');
      expect(info.apkName, 'lingji-v0.2.0-android.apk');
      expect(info.apkSize, 126419424);
      expect(info.body, contains('锁屏录音'));
      expect(info.apkUrl, endsWith('lingji-v0.2.0-android.apk'));
    });

    test('returns null for same/older versions or missing APK', () {
      expect(
        UpdateInfo.fromReleaseJson(_release(), currentVersion: '0.2.0'),
        isNull,
      );
      expect(
        UpdateInfo.fromReleaseJson(_release(tag: 'v0.1.0'), currentVersion: '0.1.1'),
        isNull,
      );
      expect(
        UpdateInfo.fromReleaseJson(
          _release(withApk: false),
          currentVersion: '0.1.1',
        ),
        isNull,
      );
    });
  });

  group('mirror routes and ranking', () {
    test('routes build prefixed URLs', () {
      const origin = 'https://github.com/shileiye/lingji/releases/download/v0.2.0/a.apk';
      expect(
        const MirrorRoute('GH-Proxy.org', 'https://gh-proxy.org/').urlFor(origin),
        'https://gh-proxy.org/$origin',
      );
      expect(
        const MirrorRoute('GitHub 官方', '').urlFor(origin),
        origin,
      );
      expect(UpdateService.kMirrorRoutes.length, greaterThanOrEqualTo(5));
    });

    test('ranks fastest usable route first and failed routes last', () {
      final ranked = UpdateService.rank([
        const MirrorCandidate(
          route: MirrorRoute('Slow', ''),
          url: 'https://slow',
          speedBytesPerSec: 1000,
        ),
        const MirrorCandidate(
          route: MirrorRoute('Broken', ''),
          url: 'https://broken',
          error: 'HTTP 403',
        ),
        const MirrorCandidate(
          route: MirrorRoute('Fast', ''),
          url: 'https://fast',
          speedBytesPerSec: 9000,
        ),
      ]);
      expect(ranked.map((c) => c.route.name).toList(), ['Fast', 'Slow', 'Broken']);
      expect(const MirrorCandidate(
        route: MirrorRoute('Fast', ''),
        url: 'https://fast',
        speedBytesPerSec: 2 * 1024 * 1024,
      ).speedLabel, '2.0 MB/s');
    });
  });

  test('checkForUpdate uses injected fetcher', () async {
    final svc = UpdateService(
      jsonFetcher: (url) async => url.startsWith('https://api.github.com/')
          ? '{"tag_name":"v0.2.0","name":"聆记 v0.2.0","body":"更新","assets":[{"name":"lingji-v0.2.0-android.apk","browser_download_url":"https://example.com/a.apk","size":100}]}'
          : throw 'unexpected',
      currentVersion: '0.1.1',
    );
    final info = await svc.checkForUpdate();
    expect(info?.version, '0.2.0');
    svc.close();
  });

  testWidgets('update dialog shows release notes and update action', (
    tester,
  ) async {
    final info = UpdateInfo.fromReleaseJson(
      _release(),
      currentVersion: '0.1.1',
    )!;
    final svc = UpdateService();
    await tester.binding.setSurfaceSize(const Size(900, 800));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showUpdateDialog(
                ctx,
                info: info,
                service: svc,
                canInstall: true,
              ),
              child: const Text('show'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本 0.2.0'), findsOneWidget);
    expect(find.textContaining('锁屏录音'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);
    expect(find.text('稍后再说'), findsOneWidget);
    expect(find.text('自动 · 选择最快线路'), findsOneWidget);
    expect(find.text('添加'), findsOneWidget);
    expect(find.textContaining('自定义加速线路'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('custom and selectable download routes', () {
    const origin = 'https://github.com/shileiye/lingji/releases/download/v0.2.1/a.apk';

    test('parses prefix, {url} template and full APK URL', () {
      expect(
        MirrorRoute.parse('gh-proxy.org')!.urlFor(origin),
        'https://gh-proxy.org/$origin',
      );
      expect(
        MirrorRoute.parse('https://my.proxy/?u={url}')!.urlFor(origin),
        'https://my.proxy/?u=$origin',
      );
      expect(
        MirrorRoute.parse('https://cdn.example.com/a.apk')!.urlFor(origin),
        'https://cdn.example.com/a.apk',
      );
      expect(MirrorRoute.parse('   '), isNull);
      expect(MirrorRoute.parse('not a url'), isNull);
    });

    test('places user-selected route first without losing fallback', () {
      final candidates = [
        const MirrorCandidate(
          route: MirrorRoute('Fast', ''),
          url: 'https://fast',
          speedBytesPerSec: 9000,
        ),
        const MirrorCandidate(
          route: MirrorRoute('Custom · my.proxy', ''),
          url: 'https://custom',
          speedBytesPerSec: 1000,
        ),
        const MirrorCandidate(
          route: MirrorRoute('Broken', ''),
          url: 'https://broken',
          error: 'HTTP 403',
        ),
      ];
      final ordered = UpdateService.orderCandidates(
        candidates,
        preferredName: 'Custom · my.proxy',
      );
      expect(
        ordered.map((c) => c.route.name).toList(),
        ['Custom · my.proxy', 'Fast', 'Broken'],
      );
    });

    test('persists custom routes to disk', () async {
      final dir = await Directory.systemTemp.createTemp('lingji_mirrors_');
      addTearDown(() => dir.delete(recursive: true));
      final svc = UpdateService();
      await svc.saveCustomRoutes(
        [MirrorRoute.parse('https://my-gh.example.com/')!],
        baseDir: dir,
      );
      final loaded = await svc.loadCustomRoutes(baseDir: dir);
      expect(loaded.length, 1);
      expect(loaded.first.name, '自定义 · my-gh.example.com');
      expect(loaded.first.urlFor(origin), 'https://my-gh.example.com/$origin');
      svc.close();
    });
  });
}
