import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Metadata of a published GitHub Release that has an Android APK asset.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.tag,
    required this.name,
    required this.body,
    required this.publishedAt,
    required this.apkUrl,
    required this.apkName,
    required this.apkSize,
  });

  final String version;
  final String tag;
  final String name;
  final String body;
  final String publishedAt;
  final String apkUrl;
  final String apkName;
  final int apkSize;

  static UpdateInfo? fromReleaseJson(
    Object? raw, {
    required String currentVersion,
  }) {
    if (raw is! Map) return null;
    final tag = (raw['tag_name'] ?? '').toString();
    final version = tag.replaceFirst(RegExp(r'^v'), '');
    if (version.isEmpty || compareVersion(version, currentVersion) <= 0) {
      return null;
    }
    final assets = raw['assets'];
    if (assets is! List) return null;
    Map? apk;
    for (final a in assets) {
      if (a is Map && (a['name'] ?? '').toString().toLowerCase().endsWith('.apk')) {
        apk = a;
        break;
      }
    }
    if (apk == null) return null;
    final url = (apk['browser_download_url'] ?? '').toString();
    if (url.isEmpty) return null;
    return UpdateInfo(
      version: version,
      tag: tag,
      name: (raw['name'] ?? tag).toString(),
      body: (raw['body'] ?? '').toString(),
      publishedAt: (raw['published_at'] ?? '').toString(),
      apkUrl: url,
      apkName: (apk['name'] ?? 'lingji.apk').toString(),
      apkSize: (apk['size'] as num?)?.toInt() ?? 0,
    );
  }

  /// Compares dotted semantic versions (ignores build metadata after '+').
  static int compareVersion(String a, String b) {
    final pa = _parts(a);
    final pb = _parts(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
    }
    return 0;
  }

  static List<int> _parts(String version) {
    final core = version.trim().replaceFirst(RegExp(r'^v'), '').split('+').first;
    final seg = core.split('.');
    return [
      for (var i = 0; i < 3; i++)
        int.tryParse(i < seg.length ? seg[i].trim() : '0') ?? 0,
    ];
  }
}

/// A domestic acceleration mirror (or user-defined proxy / full URL).
class MirrorRoute {
  const MirrorRoute(this.name, this.prefix);

  final String name;
  final String prefix;

  /// Supports plain prefixes, `{url}` templates and full APK URLs.
  String urlFor(String originUrl) {
    if (prefix.contains('{url}')) {
      return prefix.replaceAll('{url}', originUrl);
    }
    if (prefix.toLowerCase().endsWith('.apk')) return prefix;
    return '$prefix$originUrl';
  }

  /// Parses a user-supplied acceleration prefix, `{url}` template or full URL.
  static MirrorRoute? parse(String input) {
    var raw = input.trim();
    if (raw.isEmpty || raw.contains(RegExp(r'\s'))) return null;
    if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      raw = 'https://$raw';
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    final host = uri.host;
    if (host.isEmpty || !RegExp(r'^[A-Za-z0-9.\[\]:\-]+$').hasMatch(host) ||
        host.startsWith('.') || host.endsWith('.')) {
      return null;
    }
    String prefix;
    if (raw.contains('{url}') ||
        raw.toLowerCase().endsWith('.apk') ||
        raw.endsWith('/') ||
        uri.query.isNotEmpty) {
      prefix = raw;
    } else {
      prefix = '$raw/';
    }
    return MirrorRoute('自定义 · ${uri.host}', prefix);
  }
}

/// Speed probe result for one download route.
class MirrorCandidate {
  const MirrorCandidate({
    required this.route,
    required this.url,
    this.speedBytesPerSec = 0,
    this.probedBytes = 0,
    this.error,
  });

  final MirrorRoute route;
  final String url;
  final double speedBytesPerSec;
  final int probedBytes;
  final String? error;

  String get speedLabel {
    if (error != null) return '不可用';
    final mb = speedBytesPerSec / 1024 / 1024;
    return mb >= 1
        ? '${mb.toStringAsFixed(1)} MB/s'
        : '${(speedBytesPerSec / 1024).toStringAsFixed(0)} KB/s';
  }
}

/// Checks GitHub Releases, benchmarks domestic mirrors and installs the APK.
class UpdateService {
  UpdateService({
    HttpClient? client,
    MethodChannel? channel,
    this._jsonFetcher,
    String? currentVersion,
  })  : _client = client ??
            (HttpClient()..connectionTimeout = const Duration(seconds: 8)),
        _channel = channel ?? const MethodChannel('lingji/update'),
        currentVersion = currentVersion ?? appVersion;

  /// Baked in at build time via `--dart-define=LINGJI_APP_VERSION=<version>`.
  static const String appVersion = String.fromEnvironment(
    'LINGJI_APP_VERSION',
    defaultValue: '0.3.1',
  );

  static const String repo = 'shileiye/lingji';
  static const String apiUrl = 'https://api.github.com/repos/$repo/releases/latest';
  static const String customRoutesFile = 'updates/custom_mirrors.json';

  /// Domestic GitHub Release acceleration routes, benchmarked before download.
  static const List<MirrorRoute> kMirrorRoutes = [
    MirrorRoute('GH-Proxy.org', 'https://gh-proxy.org/'),
    MirrorRoute('HK-GH-Proxy', 'https://hk.gh-proxy.org/'),
    MirrorRoute('GHProxy.net', 'https://ghproxy.net/'),
    MirrorRoute('GH-Proxy', 'https://gh-proxy.com/'),
    MirrorRoute('GHFast', 'https://ghfast.top/'),
    MirrorRoute('wget.la', 'https://wget.la/'),
    MirrorRoute('GH-Monlor', 'https://gh.monlor.com/'),
    MirrorRoute('Moeyy', 'https://github.moeyy.xyz/'),
    MirrorRoute('GHProxy CI', 'https://ghp.ci/'),
    MirrorRoute('GitHub 官方', ''),
  ];

  static const int probeBytes = 64 * 1024;
  static const Duration probeTimeout = Duration(seconds: 6);
  static const Duration checkTimeout = Duration(seconds: 4);

  final HttpClient _client;
  final MethodChannel _channel;
  final Future<String> Function(String url)? _jsonFetcher;
  final String currentVersion;

  /// Reads the authoritative installed version from native BuildConfig on
  /// Android, falling back to the build-time dart-define / default version.
  Future<String> resolvedVersion() async {
    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMethod<Map>('getVersion');
        final v = (raw?['version'] ?? '').toString().trim();
        if (v.isNotEmpty) return v.replaceFirst(RegExp(r'^v'), '');
      } catch (_) {
        // Plugin may be unavailable in unit tests or debug embeds.
      }
    }
    return currentVersion.replaceFirst(RegExp(r'^v'), '');
  }

  /// Returns an [UpdateInfo] when a newer release with an APK exists.
  Future<UpdateInfo?> checkForUpdate() async {
    final urls = <String>[
      apiUrl,
      'https://gh-proxy.com/$apiUrl',
    ];
    Object? decoded;
    String? lastError;
    final fetcher = _jsonFetcher;
    for (final url in urls) {
      try {
        final text = fetcher != null
            ? await fetcher(url)
            : await _fetchText(url);
        final parsed = jsonDecode(text);
        if (parsed is Map) {
          decoded = parsed;
          break;
        }
        lastError = '更新服务器返回了无法识别的数据';
      } catch (e) {
        lastError = e.toString();
      }
    }
    if (decoded == null) {
      throw HttpException(
        lastError == null || lastError.isEmpty
            ? '无法连接更新服务器，请检查网络'
            : '无法连接更新服务器：$lastError',
      );
    }
    return UpdateInfo.fromReleaseJson(
      decoded,
      currentVersion: await resolvedVersion(),
    );
  }

  /// Directory used for downloaded update APKs. On Android this must live under
  /// `context.getFilesDir()` so the configured FileProvider `<files-path>` can
  /// expose it to the system package installer.
  Future<Directory> downloadDirectory() async {
    final base = Platform.isAndroid
        ? await getApplicationSupportDirectory()
        : await getApplicationDocumentsDirectory();
    return Directory('${base.path}/updates')..createSync(recursive: true);
  }

  Future<String> _fetchText(String url) async {
    final req = await _client.getUrl(Uri.parse(url)).timeout(checkTimeout);
    req.headers
      ..set('Accept', 'application/vnd.github+json')
      ..set('Cache-Control', 'no-cache')
      ..set('User-Agent', 'lingji-updater');
    final resp = await req.close().timeout(checkTimeout);
    final body =
        await utf8.decoder.bind(resp).join().timeout(checkTimeout);
    if (resp.statusCode >= 400) {
      throw HttpException('HTTP ${resp.statusCode}');
    }
    return body;
  }

  /// Ranks mirror routes by measured download throughput (fastest first).
  static List<MirrorCandidate> rank(List<MirrorCandidate> candidates) {
    final usable = candidates
        .where((c) => c.error == null && c.speedBytesPerSec > 0)
        .toList()
      ..sort((a, b) => b.speedBytesPerSec.compareTo(a.speedBytesPerSec));
    final unusable = candidates
        .where((c) => c.error != null || c.speedBytesPerSec <= 0)
        .toList();
    return [...usable, ...unusable];
  }

  /// Puts a user-selected route first (when usable), keeping speed ranking for the rest.
  static List<MirrorCandidate> orderCandidates(
    List<MirrorCandidate> candidates, {
    String? preferredName,
  }) {
    final ranked = rank(candidates);
    if (preferredName == null || preferredName.isEmpty) return ranked;
    final idx = ranked.indexWhere(
      (c) => c.route.name == preferredName && c.error == null,
    );
    if (idx <= 0) return ranked;
    final chosen = ranked.removeAt(idx);
    return [chosen, ...ranked];
  }

  Future<File> _customRoutesFile({Directory? baseDir}) async {
    final dir = baseDir ?? await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/$customRoutesFile');
    await f.parent.create(recursive: true);
    return f;
  }

  /// Persisted user-defined acceleration routes.
  Future<List<MirrorRoute>> loadCustomRoutes({Directory? baseDir}) async {
    try {
      final f = await _customRoutesFile(baseDir: baseDir);
      if (!f.existsSync()) return const [];
      final raw = jsonDecode(await f.readAsString());
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map(
            (m) => MirrorRoute(
              (m['name'] ?? '').toString(),
              (m['prefix'] ?? '').toString(),
            ),
          )
          .where((r) => r.name.isNotEmpty && r.prefix.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveCustomRoutes(
    List<MirrorRoute> routes, {
    Directory? baseDir,
  }) async {
    final f = await _customRoutesFile(baseDir: baseDir);
    await f.writeAsString(
      jsonEncode(routes.map((r) => {'name': r.name, 'prefix': r.prefix}).toList()),
    );
  }

  /// Concurrently measures 64 KB from each route (including user-defined ones).
  Future<List<MirrorCandidate>> probeMirrors(
    String apkUrl, {
    List<MirrorRoute> extraRoutes = const [],
  }) async {
    final routes = [...kMirrorRoutes, ...extraRoutes];
    final results = await Future.wait(
      routes.map((route) => _probeOne(route, apkUrl)),
    );
    return rank(results);
  }

  /// Benchmarks a single route (useful when adding a custom mirror).
  Future<MirrorCandidate> probeRoute(MirrorRoute route, String apkUrl) =>
      _probeOne(route, apkUrl);

  Future<MirrorCandidate> _probeOne(MirrorRoute route, String apkUrl) async {
    final url = route.urlFor(apkUrl);
    final sw = Stopwatch()..start();
    // Isolated client so probing never exhausts connections used for downloading.
    final probeClient = HttpClient();
    try {
      final req = await probeClient.getUrl(Uri.parse(url)).timeout(probeTimeout);
      req.headers
        ..set('Range', 'bytes=0-${probeBytes - 1}')
        ..set('User-Agent', 'lingji-updater');
      final resp = await req.close().timeout(probeTimeout);
      if (resp.statusCode >= 400) {
        return MirrorCandidate(
          route: route,
          url: url,
          error: 'HTTP ${resp.statusCode}',
        );
      }
      var bytes = 0;
      await for (final chunk in resp.timeout(probeTimeout)) {
        bytes += chunk.length;
        if (bytes >= probeBytes) break;
      }
      sw.stop();
      if (bytes < 1024) {
        return MirrorCandidate(route: route, url: url, error: '响应过短');
      }
      final secs = (sw.elapsedMilliseconds / 1000.0).clamp(0.001, 999.0);
      return MirrorCandidate(
        route: route,
        url: url,
        probedBytes: bytes,
        speedBytesPerSec: bytes / secs,
      );
    } catch (e) {
      sw.stop();
      return MirrorCandidate(route: route, url: url, error: '$e');
    } finally {
      probeClient.close(force: true);
    }
  }

  /// Downloads the APK using the chosen (or fastest) route, falling back on failure.
  Future<String> downloadApk(
    UpdateInfo info,
    List<MirrorCandidate> candidates, {
    String? preferredRouteName,
    void Function(int received, int total, String route, double speed)?
        onProgress,
  }) async {
    final dir = await downloadDirectory();
    final target = File('${dir.path}/lingji-${info.version}.apk');
    final errors = <String>[];
    final ordered = orderCandidates(
      candidates,
      preferredName: preferredRouteName,
    );
    for (final candidate in ordered.where((c) => c.error == null)) {
      final part = File('${target.path}.part');
      if (part.existsSync()) part.deleteSync();
      try {
        final req = await _client
            .getUrl(Uri.parse(candidate.url))
            .timeout(const Duration(seconds: 15));
        req.headers
          ..set('User-Agent', 'lingji-updater')
          ..set('Accept', 'application/octet-stream');
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.statusCode >= 400) {
          throw HttpException('HTTP ${resp.statusCode}');
        }
        final total = resp.contentLength > 0 ? resp.contentLength : info.apkSize;
        final sink = part.openWrite();
        var received = 0;
        final sw = Stopwatch()..start();
        try {
          await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
            sink.add(chunk);
            received += chunk.length;
            final secs = (sw.elapsedMilliseconds / 1000.0).clamp(0.001, 999.0);
            onProgress?.call(received, total, candidate.route.name, received / secs);
          }
        } finally {
          await sink.close();
        }
        if (received < 1024) throw const HttpException('下载内容为空');
        if (target.existsSync()) await target.delete();
        await part.rename(target.path);
        return target.path;
      } catch (e) {
        errors.add('${candidate.route.name}: $e');
      }
    }
    throw HttpException('所有线路下载失败：${errors.join('；')}');
  }

  /// Opens the Android package installer via the native FileProvider channel.
  Future<bool> installApk(String path) async {
    try {
      final ok = await _channel.invokeMethod<bool>('installApk', {'path': path});
      return ok == true;
    } on PlatformException catch (e) {
      throw Exception(e.message ?? '无法安装更新');
    }
  }

  void close() => _client.close();
}
