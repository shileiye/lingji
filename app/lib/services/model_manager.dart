import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../models/model_catalog.dart';

/// Manages bundled + online-downloaded tinyasr INT4 models on native storage.
class ModelManager {
  ModelManager(this.appDir);

  final Directory appDir;
  late final Directory modelDir = Directory('${appDir.path}/models');
  late final Directory audioDir = Directory('${appDir.path}/audio');

  /// Always use [audioPath] / [audioFile] when building file paths: interpolating
  /// the [Directory] object itself produces `Directory: '...'` strings.
  String get audioPath {
    if (!audioDir.existsSync()) audioDir.createSync(recursive: true);
    return audioDir.path;
  }

  File audioFile(String name) {
    if (!audioDir.existsSync()) audioDir.createSync(recursive: true);
    return File('${audioDir.path}/$name');
  }

  File appFile(String name) {
    if (!appDir.existsSync()) appDir.createSync(recursive: true);
    return File('${appDir.path}/$name');
  }

  static const _bundled = [
    'zh.tzf',
    'silero_vad.onnx',
    'tinylid.bin',
    'tinypar.tpar',
  ];

  String get asrPath => '${modelDir.path}/zh.tzf';
  String get vadPath => '${modelDir.path}/silero_vad.onnx';
  String get lidPath => '${modelDir.path}/tinylid.bin';
  String get paraPath => '${modelDir.path}/tinypar.tpar';

  String pathFor(String file) => '${modelDir.path}/$file';

  Future<void> prepareBundled({
    void Function(double progress, String text)? onProgress,
  }) async {
    modelDir.createSync(recursive: true);
    audioDir.createSync(recursive: true);
    for (var i = 0; i < _bundled.length; i++) {
      final name = _bundled[i];
      final target = File('${modelDir.path}/$name');
      onProgress?.call((i + 0.5) / _bundled.length, '准备模型 $name');
      if (target.existsSync() && target.lengthSync() > 1024) continue;
      final data = await rootBundle.load('assets/models/$name');
      await target.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      onProgress?.call((i + 1) / _bundled.length, '准备模型 $name');
    }
  }

  List<String> cachedModels() {
    if (!modelDir.existsSync()) return const [];
    return modelDir
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.tzf'))
        .toList(growable: false);
  }

  bool isCached(String file) => File(pathFor(file)).existsSync();

  Future<void> removeCached(String file) async {
    if (file == 'zh.tzf') return; // bundled model cannot be deleted
    final f = File(pathFor(file));
    if (f.existsSync()) await f.delete();
  }

  static const _mirrors = [
    'https://hf-mirror.com/TelegramMessenger/TinyASR/resolve/main/models/',
    'https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models/',
    'https://gh-proxy.com/https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/',
    'https://cdn.jsdelivr.net/gh/dkaraush/tinyasr@main/models/',
  ];

  /// Downloads `<id>.tzf.gz`, decompresses and caches it as `<id>.tzf`.
  Future<String> ensureModel(
    ModelInfo model, {
    void Function(int loaded, int total)? onProgress,
  }) async {
    modelDir.createSync(recursive: true);
    final target = File(pathFor(model.file));
    if (target.existsSync() && target.lengthSync() > 1024 * 1024) {
      return target.path;
    }

    final gzUrl = '${model.id}.tzf.gz';
    Exception? lastError;
    for (final base in _mirrors) {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 20);
      try {
        final req = await client.getUrl(Uri.parse('$base$gzUrl'));
        final resp = await req.close();
        if (resp.statusCode != 200) {
          throw Exception('HTTP ${resp.statusCode}');
        }
        final total = resp.contentLength;
        final compressed = BytesBuilder(copy: false);
        await resp.forEach((chunk) {
          compressed.add(chunk);
          onProgress?.call(compressed.length, total > 0 ? total : 0);
        });
        final raw = gzip.decode(compressed.takeBytes());
        if (raw.length < 1024 * 1024) throw Exception('模型数据不完整');
        final tmp = File('${target.path}.part');
        await tmp.writeAsBytes(raw);
        await tmp.rename(target.path);
        return target.path;
      } catch (e) {
        lastError = e is Exception ? e : Exception(e.toString());
      } finally {
        client.close(force: true);
      }
    }
    throw Exception('下载模型 ${model.name} 失败：${lastError ?? "所有镜像均不可用"}');
  }
}
