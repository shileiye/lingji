import 'dart:convert';
import 'dart:io';

/// One lyric line parsed from an MP3's ID3v2 tag.
class EmbeddedLyricLine {
  const EmbeddedLyricLine({required this.start, required this.text});

  final double start;
  final String text;
}

/// Lyrics embedded in an audio file (ID3v2 SYLT / USLT and optional title).
class EmbeddedLyrics {
  const EmbeddedLyrics({this.title, required this.lines});

  final String? title;
  final List<EmbeddedLyricLine> lines;

  bool get isEmpty => lines.isEmpty;
}

/// Minimal, tolerant ID3v2.2 / v2.3 / v2.4 reader dedicated to embedded lyrics.
///
/// Supports:
/// - `TIT2` / `TT2` title
/// - `SYLT` / `SLT` synchronised lyrics (millisecond or MPEG-frame timestamps)
/// - `USLT` / `ULT` unsynchronised lyrics (plain text or LRC `[mm:ss.xx]` lines)
///
/// Any malformed tag/frame is ignored instead of throwing so an odd MP3 can
/// still be decoded and transcribed normally.
class Id3LyricsReader {
  static const int _maxTagBytes = 8 * 1024 * 1024;

  /// Reads the ID3v2 tag bytes from [path] and extracts lyrics. The full MP3
  /// payload is never loaded into memory.
  static EmbeddedLyrics? readFile(String path, {double duration = 0}) {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      final raf = file.openSync(mode: FileMode.read);
      try {
        final head = raf.readSync(10);
        if (head.length < 10 ||
            head[0] != 0x49 ||
            head[1] != 0x44 ||
            head[2] != 0x33) {
          return null;
        }
        final size = decodeSynchsafe(head.sublist(6, 10));
        if (size <= 0 || size > _maxTagBytes) return null;
        final footer = (head[5] & 0x10) != 0 ? 10 : 0;
        final total = 10 + size + footer;
        raf.setPositionSync(0);
        final bytes = raf.readSync(total);
        return parse(bytes, duration: duration);
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return null;
    }
  }

  /// Parses a complete ID3v2 tag (header included) from [bytes].
  static EmbeddedLyrics? parse(List<int> bytes, {double duration = 0}) {
    try {
      if (bytes.length < 10 ||
          bytes[0] != 0x49 ||
          bytes[1] != 0x44 ||
          bytes[2] != 0x33) {
        return null;
      }
      final version = bytes[3];
      if (version != 2 && version != 3 && version != 4) return null;
      final flags = bytes[5];
      final tagSize = decodeSynchsafe(bytes.sublist(6, 10));
      if (tagSize <= 0 || tagSize > _maxTagBytes) return null;
      final end = (10 + tagSize + ((flags & 0x10) != 0 ? 10 : 0)).clamp(
        10,
        bytes.length,
      );
      final data = bytes.sublist(0, end);
      var pos = 10;
      // Extended header (skipped; rarely used for lyrics).
      if (version == 4 && (flags & 0x40) != 0) {
        if (pos + 4 > data.length) return null;
        final ext = decodeSynchsafe(data.sublist(pos, pos + 4));
        if (ext < 4 || pos + ext > data.length) return null;
        pos += ext;
      } else if (version == 3 && (flags & 0x40) != 0) {
        if (pos + 4 > data.length) return null;
        final ext = _uint32be(data, pos);
        if (ext < 0 || pos + 4 + ext > data.length) return null;
        pos += 4 + ext;
      }

      String? title;
      List<EmbeddedLyricLine>? synced;
      List<String>? plain;

      while (pos < data.length) {
        if (data[pos] == 0) break; // padding
        String id;
        int size;
        int bodyStart;
        if (version == 2) {
          if (pos + 6 > data.length) break;
          id = _latin1(data.sublist(pos, pos + 3));
          size =
              (data[pos + 3] << 16) | (data[pos + 4] << 8) | data[pos + 5];
          bodyStart = pos + 6;
        } else {
          if (pos + 10 > data.length) break;
          id = _latin1(data.sublist(pos, pos + 4));
          if (!_isFrameId(id)) break;
          final sizeBytes = data.sublist(pos + 4, pos + 8);
          var s = version == 4 ? decodeSynchsafe(sizeBytes) : _uint32be(sizeBytes, 0);
          // Some v2.4 encoders wrongly write a plain big-endian size.
          if (version == 4 && s > data.length - pos - 10) {
            final raw = _uint32be(sizeBytes, 0);
            if (raw <= data.length - pos - 10) s = raw;
          } else if (version == 4 && s == 0) {
            final raw = _uint32be(sizeBytes, 0);
            if (raw > 0 && raw <= data.length - pos - 10) s = raw;
          }
          size = s;
          bodyStart = pos + 10;
        }
        if (size <= 0 || bodyStart + size > data.length) break;
        final body = data.sublist(bodyStart, bodyStart + size);
        pos = bodyStart + size;

        if (id == 'TIT2' || id == 'TT2') {
          final t = _parseTextFrame(body).trim();
          if (t.isNotEmpty) title = t;
        } else if (id == 'SYLT' || id == 'SLT') {
          final parsed = _parseSylt(body);
          if (parsed.isNotEmpty) synced = parsed;
        } else if (id == 'USLT' || id == 'ULT') {
          final parsed = _parseUsltLines(body);
          if (parsed.isNotEmpty) plain = parsed;
        }
      }

      List<EmbeddedLyricLine> lines;
      if (synced != null && synced.isNotEmpty) {
        lines = synced..sort((a, b) => a.start.compareTo(b.start));
      } else if (plain != null && plain.isNotEmpty) {
        lines = _timedPlainLines(plain, duration);
      } else {
        return null;
      }
      return EmbeddedLyrics(title: title, lines: lines);
    } catch (_) {
      return null;
    }
  }

  static bool _isFrameId(String id) =>
      id.length == 4 && RegExp(r'^[A-Z0-9]{4}$').hasMatch(id);

  static String _latin1(List<int> bytes) => latin1.decode(bytes, allowInvalid: true);

  static int _uint32be(List<int> bytes, int offset) {
    if (offset + 4 > bytes.length) return 0;
    return ((bytes[offset] & 0xFF) << 24) |
        ((bytes[offset + 1] & 0xFF) << 16) |
        ((bytes[offset + 2] & 0xFF) << 8) |
        (bytes[offset + 3] & 0xFF);
  }

  static int decodeSynchsafe(List<int> bytes) {
    if (bytes.length < 4) return 0;
    return ((bytes[0] & 0x7F) << 21) |
        ((bytes[1] & 0x7F) << 14) |
        ((bytes[2] & 0x7F) << 7) |
        (bytes[3] & 0x7F);
  }

  static String _decodeBytes(List<int> bytes, int encoding) {
    if (bytes.isEmpty) return '';
    switch (encoding) {
      case 0:
        return latin1.decode(bytes, allowInvalid: true);
      case 1:
        return _decodeUtf16(bytes, defaultBigEndian: false);
      case 2:
        return _decodeUtf16(bytes, defaultBigEndian: true);
      case 3:
        return utf8.decode(bytes, allowMalformed: true);
      default:
        return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static String _decodeUtf16(List<int> bytes, {required bool defaultBigEndian}) {
    var start = 0;
    var big = defaultBigEndian;
    if (bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        start = 2;
        big = false;
      } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        start = 2;
        big = true;
      } else if (bytes.length >= 2 && bytes[0] == 0 && bytes[1] != 0) {
        big = true;
      }
    }
    final units = <int>[];
    for (var i = start; i + 1 < bytes.length; i += 2) {
      final a = bytes[i] & 0xFF;
      final b = bytes[i + 1] & 0xFF;
      final unit = big ? ((a << 8) | b) : (a | (b << 8));
      if (unit != 0) units.add(unit);
    }
    return String.fromCharCodes(units);
  }

  static String _parseTextFrame(List<int> body) {
    if (body.isEmpty) return '';
    final enc = body[0];
    return _decodeBytes(body.sublist(1), enc).replaceAll('\u0000', '').trim();
  }

  /// Reads a null-terminated string according to ID3 text encoding.
  /// Returns the decoded text and the offset right after the terminator.
  static ({String text, int next}) _readTerminated(
    List<int> data,
    int start,
    int encoding,
  ) {
    if (start >= data.length) return (text: '', next: data.length);
    if (encoding == 1 || encoding == 2) {
      var i = start;
      while (i + 1 < data.length) {
        if (data[i] == 0 && data[i + 1] == 0) {
          return (
            text: _decodeBytes(data.sublist(start, i), encoding),
            next: i + 2,
          );
        }
        i += 2;
      }
      return (text: _decodeBytes(data.sublist(start), encoding), next: data.length);
    }
    var i = start;
    while (i < data.length && data[i] != 0) {
      i++;
    }
    return (
      text: _decodeBytes(data.sublist(start, i), encoding),
      next: i < data.length ? i + 1 : data.length,
    );
  }

  static List<EmbeddedLyricLine> _parseSylt(List<int> body) {
    if (body.length < 6) return const [];
    final encoding = body[0];
    final timeFormat = body[4];
    var pos = 6;
    final out = <EmbeddedLyricLine>[];
    while (pos < body.length) {
      final r = _readTerminated(body, pos, encoding);
      if (r.next + 4 > body.length) break;
      final stamp = _uint32be(body, r.next);
      pos = r.next + 4;
      final text = r.text.replaceAll('\u0000', '').trim();
      if (text.isEmpty) continue;
      // timeFormat: 1 = MPEG frames, 2 = milliseconds.
      final seconds = timeFormat == 2 ? stamp / 1000.0 : stamp * 0.026122;
      out.add(EmbeddedLyricLine(start: seconds < 0 ? 0 : seconds, text: text));
    }
    return out;
  }

  static List<String> _parseUsltLines(List<int> body) {
    if (body.length < 4) return const [];
    final encoding = body[0];
    final r = _readTerminated(body, 4, encoding);
    if (r.next >= body.length) return const [];
    var text = _decodeBytes(body.sublist(r.next), encoding);
    // Strip trailing terminator / NULs and normalise line breaks.
    text = text.replaceAll('\u0000', '').trim();
    if (text.isEmpty) return const [];
    return text
        .split(RegExp(r'\r?\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }

  static final RegExp _lrcRe = RegExp(
    r'^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]\s*(.*)$',
  );

  static List<EmbeddedLyricLine> _timedPlainLines(
    List<String> lines,
    double duration,
  ) {
    // Prefer LRC timestamps when present.
    var timed = 0;
    final lrc = <EmbeddedLyricLine>[];
    for (final line in lines) {
      final m = _lrcRe.firstMatch(line);
      if (m == null) {
        lrc.clear();
        break;
      }
      final min = int.tryParse(m.group(1)!) ?? 0;
      final sec = int.tryParse(m.group(2)!) ?? 0;
      final fracRaw = m.group(3) ?? '';
      var frac = 0.0;
      if (fracRaw.isNotEmpty) {
        frac = int.parse(fracRaw) / (fracRaw.length == 2 ? 100.0 : 1000.0);
      }
      final text = m.group(4)!.trim();
      if (text.isEmpty) continue;
      timed++;
      lrc.add(EmbeddedLyricLine(start: min * 60 + sec + frac, text: text));
    }
    if (timed > 0 && lrc.isNotEmpty) {
      lrc.sort((a, b) => a.start.compareTo(b.start));
      return lrc;
    }

    // Plain lyrics: spread lines across the audio duration by character count.
    final totalChars = lines.fold<int>(
      0,
      (n, s) => n + s.runes.length.clamp(1, 1000),
    );
    var acc = 0;
    final out = <EmbeddedLyricLine>[];
    for (final line in lines) {
      final weight = line.runes.length.clamp(1, 1000);
      final start = (duration > 0 && totalChars > 0)
          ? duration * (acc / totalChars)
          : 0.0;
      out.add(EmbeddedLyricLine(start: start, text: line));
      acc += weight;
    }
    return out;
  }
}

/// Helper for tests / callers that only need the raw line maps.
List<Map<String, dynamic>> embeddedLyricsToJson(EmbeddedLyrics lyrics) => lyrics
    .lines
    .map((l) => {'start': l.start, 'text': l.text})
    .toList(growable: false);
