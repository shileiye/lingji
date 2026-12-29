import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'native_bindings.dart';

/// Runs all tinyasr / LAME FFI calls off the UI isolate.
void nativeIsolateMain(List<dynamic> args) {
  final SendPort parent = args[0] as SendPort;
  final commands = ReceivePort();
  parent.send({'control': commands.sendPort});
  final bindings = NativeBindings(NativeBindings.open());
  Pointer<Void> models = nullptr;
  Pointer<Void> lid = nullptr;
  Pointer<Void> session = nullptr;
  Pointer<Void> file = nullptr;
  String vadPath = '';
  String paraPath = '';
  String currentModelPath = '';
  List<String> modelLangs = <String>[];

  void emit(Map<String, dynamic> ev) => parent.send(ev);

  void reply(int id, Object? data, [String? error]) {
    parent.send({'id': id, 'ok': error == null, 'data': data, 'error': error});
  }

  void disposeSession() {
    if (session != nullptr) {
      bindings.sessionFree(session);
      session = nullptr;
    }
  }

  void disposeFile() {
    if (file != nullptr) {
      bindings.fileFree(file);
      file = nullptr;
    }
  }

  commands.listen((message) async {
    final map = message as Map<String, dynamic>;
    final id = map['id'] as int;
    final cmd = map['cmd'] as String;
    try {
      switch (cmd) {
        case 'init':
          {
            final asr = map['asr'] as String;
            vadPath = map['vad'] as String;
            paraPath = (map['para'] as String?) ?? '';
            final lidPath = map['lid'] as String;
            final threads = (map['threads'] as int?) ?? 2;
            emit({'event': 'initProgress', 'value': 0.2, 'text': '加载语音识别模型'});
            final (m, err) = bindings.loadModels(
              asrPath: asr,
              vadPath: vadPath,
              paraPath: paraPath.isEmpty ? null : paraPath,
              threads: threads,
            );
            if (m == nullptr) throw Exception('tinyasr 模型加载失败: $err');
            models = m;
            currentModelPath = asr;
            modelLangs = bindings.modelLangs(m);
            emit({'event': 'initProgress', 'value': 0.75, 'text': '加载语种识别模型'});
            final (l, lerr) = bindings.lidLoad(
              lidPath,
              vadPath,
              threads: threads,
            );
            if (l == nullptr) {
              // LID is optional; transcription still works in manual mode.
              emit({'event': 'warning', 'text': '语种识别不可用: $lerr'});
            } else {
              lid = l;
            }
            emit({'event': 'initProgress', 'value': 1.0, 'text': '就绪'});
            reply(id, {'langs': modelLangs, 'version': bindings.version});
            break;
          }

        case 'setModel':
          {
            final path = map['path'] as String;
            if (path == currentModelPath && models != nullptr) {
              reply(id, {'langs': modelLangs, 'switched': false});
              break;
            }
            disposeSession();
            disposeFile();
            final (m, err) = bindings.loadModels(
              asrPath: path,
              vadPath: vadPath,
              paraPath: paraPath.isEmpty ? null : paraPath,
              threads: (map['threads'] as int?) ?? 2,
            );
            if (m == nullptr) throw Exception('模型加载失败: $err');
            if (models != nullptr) bindings.freeModels(models);
            models = m;
            currentModelPath = path;
            modelLangs = bindings.modelLangs(m);
            reply(id, {'langs': modelLangs, 'switched': true});
            break;
          }

        case 'sessionStart':
          {
            disposeSession();
            final lang = map['lang'] as String;
            final (s, err) = bindings.sessionNew(models, lang);
            if (s == nullptr) throw Exception('创建识别会话失败: $err');
            session = s;
            reply(id, true);
            break;
          }

        case 'sessionPush':
          {
            if (session == nullptr) throw Exception('识别会话未启动');
            final pcm = map['pcm'] as Float32List;
            final raw = bindings.sessionPush(session, pcm);
            reply(id, raw);
            break;
          }

        case 'sessionFinish':
          {
            final raw = session == nullptr
                ? '[]'
                : bindings.sessionFinish(session);
            disposeSession();
            reply(id, raw);
            break;
          }

        case 'sessionStop':
          disposeSession();
          reply(id, true);
          break;

        case 'lidDetect':
          {
            final pcm = map['pcm'] as Float32List;
            final candidates = (map['candidates'] as List<dynamic>)
                .cast<String>();
            if (lid == nullptr) {
              reply(id, null);
            } else {
              reply(id, bindings.lidDetect(lid, pcm, candidates));
            }
            break;
          }

        case 'fileTranscribe':
          {
            disposeFile();
            final wavPath = map['wav'] as String;
            final lang = map['lang'] as String;
            final (f, err) = bindings.fileNew(models, lang);
            if (f == nullptr) throw Exception('文件识别失败: $err');
            file = f;
            final bytes = File(wavPath).readAsBytesSync();
            if (bytes.length < 44) throw Exception('音频文件过短');
            final dataLen =
                bytes[40] |
                (bytes[41] << 8) |
                (bytes[42] << 16) |
                (bytes[43] << 24);
            final samples = dataLen ~/ 2;
            const chunk = 16000; // 1 second
            for (var i = 0; i < samples; i += chunk) {
              final n = (samples - i).clamp(0, chunk);
              final pcm = Float32List(n);
              for (var j = 0; j < n; j++) {
                final off = 44 + (i + j) * 2;
                final v = bytes[off] | (bytes[off + 1] << 8);
                pcm[j] = v.toSigned(16) / 32768.0;
              }
              bindings.filePush(f, pcm);
              emit({'event': 'fileProgress', 'value': (i + n) / samples});
            }
            bindings.fileFinish(f);
            final words = <Map<String, dynamic>>[];
            while (true) {
              final raw = bindings.fileNext(f);
              if (raw == null) break;
              final pieces = jsonDecode(raw) as List<dynamic>;
              for (final piece in pieces) {
                for (final w in piece as List<dynamic>) {
                  words.add(w as Map<String, dynamic>);
                }
              }
              emit({'event': 'fileWords', 'count': words.length});
            }
            disposeFile();
            reply(id, words);
            break;
          }

        case 'decodeToWav':
          {
            final (ok, err) = bindings.decodeToWav(
              map['input'] as String,
              map['output'] as String,
              rate: (map['rate'] as int?) ?? 16000,
            );
            if (!ok) throw Exception('音频解码失败: $err');
            reply(id, map['output']);
            break;
          }

        case 'encodeMp3':
          {
            final (ok, err) = bindings.encodeMp3(
              map['wav'] as String,
              map['output'] as String,
              kbps: (map['kbps'] as int?) ?? 128,
            );
            if (!ok) throw Exception('MP3 编码失败: $err');
            reply(id, map['output']);
            break;
          }

        case 'ping':
          reply(id, bindings.version);
          break;

        case 'shutdown':
          disposeSession();
          disposeFile();
          if (lid != nullptr) bindings.lidFree(lid);
          if (models != nullptr) bindings.freeModels(models);
          reply(id, true);
          Isolate.current.kill();
          break;

        default:
          reply(id, null, 'unknown command: $cmd');
      }
    } catch (e) {
      reply(id, null, e.toString());
    }
  });
}
