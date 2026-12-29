import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lingji/ffi/native_bindings.dart';

/// Real native FFI integration test: loads tinyasr + tinylid + LAME from the
/// compiled `lingji_core` shared library and runs on real Chinese speech.
void main() {
  final dllPath =
      Platform.environment['LINGJI_CORE_DLL'] ??
      r'E:\Code\AIWork\tinyasr\native\lingji_core\target\release\lingji_core.dll';
  final assetDir = Directory(r'E:\Code\AIWork\tinyasr\app\assets\models');
  final sample = File(r'E:\Code\AIWork\tinyasr\test_samples\zh_meeting.mp3');

  test(
    'native core decodes, identifies language, transcribes and encodes MP3',
    () {
      if (!File(dllPath).existsSync() ||
          !assetDir.existsSync() ||
          !sample.existsSync()) {
        // Skip only on machines where native build artifacts are not present.
        return;
      }
      final b = NativeBindings(DynamicLibrary.open(dllPath));
      expect(b.version, 1);
      final tmp = Directory.systemTemp.createTempSync('lingji_ffi_test');
      addTearDown(() => tmp.deleteSync(recursive: true));

      String copy(String name) {
        final dst = '${tmp.path}\\$name';
        File('${assetDir.path}/$name').copySync(dst);
        return dst;
      }

      final asr = copy('zh.tzf');
      final vad = copy('silero_vad.onnx');
      final para = copy('tinypar.tpar');
      final lid = copy('tinylid.bin');

      final (models, loadErr) = b.loadModels(
        asrPath: asr,
        vadPath: vad,
        paraPath: para,
        threads: 2,
      );
      expect(loadErr, '');
      expect(models, isNot(nullptr));
      addTearDown(() => b.freeModels(models));
      expect(b.modelLangs(models), contains('zh-Hans'));

      final (lidHandle, lidErr) = b.lidLoad(lid, vad, threads: 2);
      expect(lidErr, '');
      expect(lidHandle, isNot(nullptr));
      addTearDown(() => b.lidFree(lidHandle));

      final wav = '${tmp.path}\\zh.wav';
      final (decoded, decErr) = b.decodeToWav(sample.path, wav);
      expect(decErr, '');
      expect(decoded, isTrue);
      final wavBytes = File(wav).readAsBytesSync();
      final sampleCount = (wavBytes.length - 44) ~/ 2;
      expect(sampleCount, greaterThan(16000));

      final pcm = Float32List(sampleCount);
      final view = ByteData.sublistView(wavBytes, 44, 44 + sampleCount * 2);
      for (var i = 0; i < sampleCount; i++) {
        pcm[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
      }
      final det = b.lidDetect(lidHandle, pcm, ['zh', 'en']);
      expect(det, isNotNull);
      expect(det!['lang'], 'zh');
      expect(det['p'] as double, greaterThan(0.8));

      final (file, fileErr) = b.fileNew(models, 'zh-Hans');
      expect(fileErr, '');
      expect(file, isNot(nullptr));
      for (var i = 0; i < sampleCount; i += 16000) {
        final end = (i + 16000).clamp(0, sampleCount);
        b.filePush(file, Float32List.sublistView(pcm, i, end));
      }
      b.fileFinish(file);
      final words = <Map<String, dynamic>>[];
      while (true) {
        final raw = b.fileNext(file);
        if (raw == null) break;
        for (final piece in jsonDecode(raw) as List<dynamic>) {
          for (final w in piece as List<dynamic>) {
            words.add(w as Map<String, dynamic>);
          }
        }
      }
      b.fileFree(file);
      expect(words.length, greaterThan(30));
      final text = words.map((w) => w['text'] as String).join();
      expect(text, contains('大家好'));
      expect(words.first['start'], isA<num>());

      final mp3 = '${tmp.path}\\out.mp3';
      final (encoded, encErr) = b.encodeMp3(wav, mp3);
      expect(encErr, '');
      expect(encoded, isTrue);
      expect(File(mp3).lengthSync(), greaterThan(10000));
    },
  );
}
