import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models/meeting.dart';
import '../models/transcript.dart';

/// Where an exported file should be written.
enum ExportDestination { picker, appFolder }

/// Exports a meeting to DOCX / Markdown / TXT and builds ID3v2.4 SYLT+USLT tags
/// for MP3 files carrying line-synchronized lyrics.
class ExportService {
  /// Predictable on-device directory used when the user chooses direct export.
  static Future<String> defaultExportDirectory() async {
    if (Platform.isAndroid) {
      try {
        final dir = await const MethodChannel('lingji/update')
            .invokeMethod<String>('getExportDir');
        if (dir != null && dir.isNotEmpty) return dir;
      } catch (_) {}
      final ext = await getExternalStorageDirectory();
      if (ext != null) return '${ext.path}/exports';
    }
    if (Platform.isWindows) {
      return '${File(Platform.resolvedExecutable).parent.path}/exports';
    }
    return '${(await getApplicationDocumentsDirectory()).path}/exports';
  }

  /// Returns a non-conflicting file path inside [directory].
  static String uniquePath(String directory, String filename) {
    final file = File('$directory/$filename');
    if (!file.existsSync()) return file.path;
    final dot = filename.lastIndexOf('.');
    final stem = dot > 0 ? filename.substring(0, dot) : filename;
    final ext = dot > 0 ? filename.substring(dot) : '';
    for (var i = 1; i < 1000; i++) {
      final candidate = File('$directory/${stem}_$i$ext');
      if (!candidate.existsSync()) return candidate.path;
    }
    return file.path;
  }

  static List<LyricLine> linesOf(MeetingRecord m) =>
      buildLyricLines(m.words).where((l) => !l.isTransient).toList();

  static String timestamp(double seconds) {
    final total = seconds < 0 ? 0 : seconds.floor();
    final h = total ~/ 3600;
    final mm = (total % 3600) ~/ 60;
    final ss = total % 60;
    String pad(int v) => v.toString().padLeft(2, '0');
    return h > 0 ? '${pad(h)}:${pad(mm)}:${pad(ss)}' : '${pad(mm)}:${pad(ss)}';
  }

  static String formatDate(int millis) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    String p(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${p(d.month)}-${p(d.day)} ${p(d.hour)}:${p(d.minute)}';
  }

  static List<String> metaLines(MeetingRecord m) {
    final lines = linesOf(m);
    return [
      '会议标题：${m.title}',
      '创建时间：${formatDate(m.createdAt)}',
      '时长：${timestamp(m.duration)}',
      '识别语种：${m.lang}',
      '识别模型：${m.modelFile}',
      '文稿行数：${lines.length}',
    ];
  }

  static String buildMarkdown(
    MeetingRecord m, {
    bool includeTimestamps = true,
    bool includeMeta = true,
  }) {
    final b = StringBuffer()
      ..writeln('# ${m.title}')
      ..writeln();
    if (includeMeta) {
      for (final l in metaLines(m)) {
        b.writeln('- $l');
      }
      b.writeln();
    }
    b.writeln('## 转写正文');
    b.writeln();
    for (final line in linesOf(m)) {
      final text = line.plainText.trim();
      if (text.isEmpty) continue;
      b.writeln(includeTimestamps ? '[${timestamp(line.start)}] $text' : text);
      b.writeln();
    }
    return b.toString();
  }

  static String buildTxt(
    MeetingRecord m, {
    bool includeTimestamps = true,
    bool includeMeta = true,
  }) {
    final b = StringBuffer()..writeln(m.title);
    if (includeMeta) {
      b.writeln('=' * m.title.length.clamp(4, 40));
      for (final l in metaLines(m)) {
        b.writeln(l);
      }
      b.writeln();
    }
    for (final line in linesOf(m)) {
      final text = line.plainText.trim();
      if (text.isEmpty) continue;
      b.writeln(includeTimestamps ? '[${timestamp(line.start)}] $text' : text);
    }
    return b.toString();
  }

  /// Minimal valid OOXML .docx written in pure Dart (no native dependencies).
  static List<int> buildDocx(
    MeetingRecord m, {
    bool includeTimestamps = true,
    bool includeMeta = true,
  }) {
    final body = StringBuffer();
    void para(String text, {String style = 'BodyText', bool bold = false}) {
      final escaped = _xmlEscape(text);
      final runs = bold ? '<w:rPr><w:b/></w:rPr>' : '';
      body.write(
        '<w:p><w:pPr><w:pStyle w:val="$style"/></w:pPr>'
        '<w:r>$runs<w:t xml:space="preserve">$escaped</w:t></w:r></w:p>',
      );
    }

    para(m.title, style: 'Title', bold: true);
    if (includeMeta) {
      for (final l in metaLines(m)) {
        para(l, style: 'Meta');
      }
    }
    for (final line in linesOf(m)) {
      final text = line.plainText.trim();
      if (text.isEmpty) continue;
      if (includeTimestamps) {
        body.write(
          '<w:p><w:pPr><w:pStyle w:val="BodyText"/></w:pPr>'
          '<w:r><w:rPr><w:color w:val="B03E1D"/><w:b/></w:rPr>'
          '<w:t xml:space="preserve">[${timestamp(line.start)}] </w:t></w:r>'
          '<w:r><w:t xml:space="preserve">${_xmlEscape(text)}</w:t></w:r></w:p>',
        );
      } else {
        para(text);
      }
    }

    final document =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$body'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>'
        '</w:body></w:document>';

    final styles =
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:docDefaults><w:rPrDefault><w:rPr>'
        '<w:rFonts w:ascii="Noto Sans SC" w:hAnsi="Noto Sans SC" w:eastAsia="Noto Sans SC"/>'
        '<w:sz w:val="22"/></w:rPr></w:rPrDefault></w:docDefaults>'
        '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
        '<w:name w:val="Normal"/></w:style>'
        '<w:style w:type="paragraph" w:styleId="Title">'
        '<w:name w:val="Title"/><w:rPr><w:b/><w:sz w:val="36"/>'
        '<w:color w:val="1D1C19"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="Meta">'
        '<w:name w:val="Meta"/><w:rPr><w:color w:val="55524A"/><w:sz w:val="18"/></w:rPr></w:style>'
        '<w:style w:type="paragraph" w:styleId="BodyText">'
        '<w:name w:val="Body Text"/><w:pPr><w:spacing w:after="120" w:line="320" w:lineRule="auto"/></w:pPr>'
        '</w:style></w:styles>';

    final zip = Archive()
      ..addFile(
        ArchiveFile(
          '[Content_Types].xml',
          utf8.encode(_contentTypes).length,
          utf8.encode(_contentTypes),
        ),
      )
      ..addFile(
        ArchiveFile(
          '_rels/.rels',
          utf8.encode(_rels).length,
          utf8.encode(_rels),
        ),
      )
      ..addFile(
        ArchiveFile(
          'word/_rels/document.xml.rels',
          utf8.encode(_docRels).length,
          utf8.encode(_docRels),
        ),
      )
      ..addFile(
        ArchiveFile(
          'word/styles.xml',
          utf8.encode(styles).length,
          utf8.encode(styles),
        ),
      )
      ..addFile(
        ArchiveFile(
          'word/document.xml',
          utf8.encode(document).length,
          utf8.encode(document),
        ),
      );
    return ZipEncoder().encode(zip) ?? <int>[];
  }

  static const _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '</Types>';
  static const _rels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
  static const _docRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

/// ID3v2.4 tag builder with line-synchronized lyrics (SYLT) + plain lyrics (USLT).
class Id3Writer {
  /// Encodes a 28-bit synchsafe integer (used for ID3v2 sizes).
  static List<int> synchsafe(int value) {
    var v = value & 0x0FFFFFFF;
    return [(v >> 21) & 0x7F, (v >> 14) & 0x7F, (v >> 7) & 0x7F, v & 0x7F];
  }

  static int decodeSynchsafe(List<int> bytes) =>
      ((bytes[0] & 0x7F) << 21) |
      ((bytes[1] & 0x7F) << 14) |
      ((bytes[2] & 0x7F) << 7) |
      (bytes[3] & 0x7F);

  static List<int> _frame(String id, List<int> body) => [
    ...ascii.encode(id),
    ...synchsafe(body.length),
    0,
    0,
    ...body,
  ];

  static List<int> _textFrame(String id, String value) =>
      _frame(id, [0x03, ...utf8.encode(value)]);

  static String _lang3(String lang) {
    final base = lang.split('-').first.toLowerCase();
    const map = {
      'zh': 'zho',
      'en': 'eng',
      'ja': 'jpn',
      'ko': 'kor',
      'ru': 'rus',
      'de': 'deu',
      'fr': 'fra',
      'es': 'spa',
    };
    final code = map[base] ?? (base.length >= 3 ? base.substring(0, 3) : 'und');
    return code.padRight(3, 'd');
  }

  /// Builds SYLT (time format 2 = ms, content type 1 = line-based lyrics) from lines.
  static List<int> syltFrame(List<LyricLine> lines, String lang) {
    final body = <int>[0x03, ...ascii.encode(_lang3(lang)), 0x02, 0x01];
    for (final line in lines) {
      final text = line.plainText.trim();
      if (text.isEmpty) continue;
      body.addAll(utf8.encode(text));
      body.add(0x00);
      final ms = (line.start * 1000).round().clamp(0, 0x7FFFFFFF);
      body.addAll([
        (ms >> 24) & 0xFF,
        (ms >> 16) & 0xFF,
        (ms >> 8) & 0xFF,
        ms & 0xFF,
      ]);
    }
    return _frame('SYLT', body);
  }

  static List<int> usltFrame(List<LyricLine> lines, String lang) {
    final text = lines
        .map((l) => l.plainText.trim())
        .where((s) => s.isNotEmpty)
        .join('\n');
    return _frame('USLT', [
      0x03,
      ...ascii.encode(_lang3(lang)),
      0x00, // empty content descriptor terminator
      ...utf8.encode(text),
    ]);
  }

  /// Prepends a complete ID3v2.4 tag to MP3 audio bytes.
  static List<int> tag(List<int> mp3, MeetingRecord meeting) {
    final lines = ExportService.linesOf(meeting);
    final lang = meeting.lang;
    final frames = <int>[
      ..._textFrame('TIT2', meeting.title),
      ..._textFrame('TALB', '聆记'),
      ..._textFrame('TPE1', '聆记本地转写'),
      ..._textFrame('TDRC', ExportService.formatDate(meeting.createdAt)),
      ..._textFrame('TXXX', 'Model\u0000${meeting.modelFile}'),
      ...usltFrame(lines, lang),
      ...syltFrame(lines, lang),
    ];
    // Remove any existing ID3v2 tag so tags never stack.
    var audio = mp3;
    if (audio.length >= 10 &&
        audio[0] == 0x49 &&
        audio[1] == 0x44 &&
        audio[2] == 0x33) {
      final size =
          ((audio[6] & 0x7F) << 21) |
          ((audio[7] & 0x7F) << 14) |
          ((audio[8] & 0x7F) << 7) |
          (audio[9] & 0x7F);
      var skip = 10 + size;
      if (audio[5] & 0x10 != 0) skip += 10; // footer
      if (skip <= audio.length) audio = audio.sublist(skip);
    }
    return [
      0x49,
      0x44,
      0x33,
      0x04,
      0x00,
      0x00,
      ...synchsafe(frames.length),
      ...frames,
      ...audio,
    ];
  }
}
