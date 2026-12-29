import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lingji/models/meeting.dart';
import 'package:lingji/models/transcript.dart';
import 'package:lingji/services/export_service.dart';

MeetingRecord _sample() => MeetingRecord(
  id: 'm1',
  title: '产品周会',
  createdAt: DateTime(2026, 12, 29, 14, 30).millisecondsSinceEpoch,
  duration: 12.5,
  lang: 'zh-Hans',
  modelFile: 'zh.tzf',
  words: const [
    TranscriptWord(id: 1, text: '大家', start: 0.2, end: 0.5, join: true),
    TranscriptWord(id: 2, text: '好，', start: 0.5, end: 0.9, join: true),
    TranscriptWord(id: 3, text: '欢迎参加周会。', start: 1.0, end: 3.2, join: true),
    TranscriptWord(id: 4, text: '今天讨论发布计划。', start: 4.0, end: 7.5, join: true),
    TranscriptWord(id: 5, text: '测试已经完成。', start: 8.0, end: 11.0, join: true),
  ],
  hasAudio: true,
);

void main() {
  test('Markdown and TXT export metadata and toggleable timestamps', () {
    final m = _sample();
    final md = ExportService.buildMarkdown(m);
    expect(md, contains('# 产品周会'));
    expect(md, contains('识别模型：zh.tzf'));
    expect(md, contains('[00:00] 大家好，欢迎参加周会。'));
    final plain = ExportService.buildTxt(
      m,
      includeTimestamps: false,
      includeMeta: false,
    );
    expect(plain.contains('['), isFalse);
    expect(plain, contains('大家好，欢迎参加周会。'));
    expect(ExportService.timestamp(3661.4), '01:01:01');
  });

  test('DOCX export is a valid OOXML zip with transcript content', () {
    final bytes = ExportService.buildDocx(_sample());
    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((f) => f.name).toSet();
    expect(
      names,
      containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'word/document.xml',
        'word/styles.xml',
        'word/_rels/document.xml.rels',
      ]),
    );
    final doc = utf8.decode(
      archive.findFile('word/document.xml')!.content as List<int>,
    );
    expect(doc, contains('产品周会'));
    expect(doc, contains('[00:00] '));
    expect(doc, contains('今天讨论发布计划。'));
    expect(doc, contains('</w:document>'));
  });

  test('ID3v2.4 tag embeds SYLT line timestamps and USLT full lyrics', () {
    final m = _sample();
    final mp3 = List<int>.filled(64, 0xFF);
    final tagged = Id3Writer.tag(mp3, m);
    expect(tagged.sublist(0, 3), [0x49, 0x44, 0x33]);
    expect(tagged[3], 0x04); // ID3v2.4
    final tagSize = Id3Writer.decodeSynchsafe(tagged.sublist(6, 10));
    expect(tagSize, greaterThan(0));
    expect(tagged.length, 10 + tagSize + mp3.length);

    // Locate SYLT frame and verify timestamp bytes.
    var idx = 10;
    String? syltId;
    List<int>? syltBody;
    String? usltId;
    while (idx + 10 <= 10 + tagSize) {
      final id = ascii.decode(tagged.sublist(idx, idx + 4));
      final size = Id3Writer.decodeSynchsafe(tagged.sublist(idx + 4, idx + 8));
      final body = tagged.sublist(idx + 10, idx + 10 + size);
      if (id == 'SYLT') {
        syltId = id;
        syltBody = body;
      }
      if (id == 'USLT') usltId = id;
      idx += 10 + size;
      if (id == 'SYLT' || id == 'USLT') {
        // no-op
      }
    }
    expect(syltId, 'SYLT');
    expect(usltId, 'USLT');
    expect(syltBody![0], 0x03); // UTF-8
    expect(ascii.decode(syltBody.sublist(1, 4)), 'zho');
    expect(syltBody[4], 0x02); // milliseconds
    expect(syltBody[5], 0x01); // line-based
    // SYLT entries: UTF-8 text, 0x00 terminator, 4-byte big-endian ms timestamp.
    final entries = <(String, int)>[];
    var pos = 6;
    while (pos < syltBody.length) {
      final nul = syltBody.indexOf(0, pos);
      if (nul < 0 || nul + 4 >= syltBody.length) break;
      final text = utf8.decode(syltBody.sublist(pos, nul));
      final ms =
          (syltBody[nul + 1] << 24) |
          (syltBody[nul + 2] << 16) |
          (syltBody[nul + 3] << 8) |
          syltBody[nul + 4];
      entries.add((text, ms));
      pos = nul + 5;
    }
    expect(entries.length, 2);
    expect(entries[0].$1, '大家好，欢迎参加周会。');
    expect(entries[0].$2, 200);
    expect(entries[1].$2, 4000);

    // Re-tagging removes the previous tag instead of stacking.
    final taggedTwice = Id3Writer.tag(tagged, m);
    expect(taggedTwice.sublist(0, 3), [0x49, 0x44, 0x33]);
    expect(taggedTwice.length, tagged.length);
  });

  test('synchsafe encoding round-trips', () {
    expect(Id3Writer.decodeSynchsafe(Id3Writer.synchsafe(0)), 0);
    final encoded = Id3Writer.synchsafe(0x0ABCDE);
    final decoded =
        (encoded[0] << 21) |
        (encoded[1] << 14) |
        (encoded[2] << 7) |
        encoded[3];
    expect(decoded, 0x0ABCDE);
  });
}
