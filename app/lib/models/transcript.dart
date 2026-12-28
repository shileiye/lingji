// Transcript primitives and lyric-style line segmentation.

class TranscriptWord {
  const TranscriptWord({
    required this.id,
    required this.text,
    required this.start,
    required this.end,
    this.join = false,
  });

  final int id;
  final String text;
  final double start;
  final double end;

  /// tinyasr sets `join` when the word is written without a space before it
  /// (Chinese characters, Khmer syllables, punctuation pieces…).
  final bool join;

  bool get isBreak => text.trim().isEmpty && text.contains('\n');

  String get displayText => text.replaceAll('\n', '');

  TranscriptWord copyWith({String? text}) => TranscriptWord(
    id: id,
    text: text ?? this.text,
    start: start,
    end: end,
    join: join,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'start': start,
    'end': end,
    'join': join,
  };

  factory TranscriptWord.fromJson(
    Map<String, dynamic> json, {
    int? fallbackId,
  }) {
    return TranscriptWord(
      id: (json['id'] as num?)?.toInt() ?? fallbackId ?? 0,
      text: (json['text'] ?? '').toString(),
      start: ((json['start'] as num?) ?? 0).toDouble(),
      end: ((json['end'] as num?) ?? 0).toDouble(),
      join: json['join'] == true,
    );
  }
}

class LyricLine {
  const LyricLine({
    required this.index,
    required this.words,
    required this.paragraph,
    this.isLive = false,
    this.isPending = false,
  });

  final int index;
  final List<TranscriptWord> words;
  final int paragraph;

  /// The last, still-open line of the live partial hypothesis (accent + caret).
  final bool isLive;

  /// Earlier live-partial lines that are not committed yet (they may still be replaced).
  final bool isPending;

  bool get isTransient => isLive || isPending;

  double get start => words.isEmpty ? 0 : words.first.start;
  double get end => words.isEmpty ? start : words.last.end;

  String get plainText {
    final b = StringBuffer();
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      if (i > 0 && !w.join) b.write(' ');
      b.write(w.displayText);
    }
    return b.toString();
  }
}

final RegExp _cjkRe = RegExp(
  r'[\u3400-\u9FFF\uF900-\uFAFF\u3040-\u30FF\uAC00-\uD7AF]',
);
final RegExp _sentenceEndRe = RegExp(r'[。！？!?.;；…]["”’」』）)]*$');

bool _hasCjk(Iterable<TranscriptWord> words) =>
    words.any((w) => _cjkRe.hasMatch(w.displayText));

int _charCount(Iterable<TranscriptWord> words) {
  var n = 0;
  for (final w in words) {
    n += w.displayText.runes.length;
  }
  return n;
}

bool _shouldBreakBefore(List<TranscriptWord> cur, TranscriptWord next) {
  if (cur.isEmpty) return false;
  final prev = cur.last;
  final gap = next.start - prev.end;
  final chars = _charCount(cur);
  final dur = prev.end - cur.first.start;
  final cjk = _hasCjk(cur);
  final maxChars = cjk ? 24 : 62;
  final maxDur = cjk ? 5.2 : 5.8;
  final minForPunct = cjk ? 10 : 26;
  final prevEnded = _sentenceEndRe.hasMatch(prev.text.trim());
  return gap > 1.05 ||
      dur >= maxDur ||
      chars >= maxChars ||
      (prevEnded && chars >= minForPunct);
}

/// Splits committed words and the live partial hypothesis into lyric-like lines:
/// natural pauses, sentence ends, paragraph breaks (`\n` / `\n\n` tokens from tinypar)
/// and a maximum line length so the active line always fits on screen.
List<LyricLine> buildLyricLines(
  List<TranscriptWord> words, {
  List<TranscriptWord> liveWords = const [],
}) {
  final lines = <LyricLine>[];
  var cur = <TranscriptWord>[];
  var paragraph = 0;
  var curParagraph = 0;

  void flush() {
    if (cur.isEmpty) return;
    lines.add(
      LyricLine(
        index: lines.length,
        words: List.unmodifiable(cur),
        paragraph: curParagraph,
      ),
    );
    cur = <TranscriptWord>[];
  }

  for (final w in words) {
    final raw = w.text;
    if (raw.trim().isEmpty) {
      if (raw.contains('\n')) {
        flush();
        paragraph++;
      }
      continue;
    }
    final clean = w.displayText;
    if (clean.trim().isEmpty) {
      if (raw.contains('\n')) {
        flush();
        paragraph++;
      }
      continue;
    }
    final cw = clean == raw ? w : w.copyWith(text: clean);

    if (_shouldBreakBefore(cur, cw)) flush();
    if (cur.isEmpty) curParagraph = paragraph;
    cur.add(cw);
    if (raw.endsWith('\n')) {
      flush();
      paragraph++;
    }
  }
  flush();

  // The live hypothesis is segmented with the same rhythm as committed text so it
  // scrolls like lyrics while the speaker keeps talking without pausing.
  final liveSegments = <List<TranscriptWord>>[];
  cur = <TranscriptWord>[];
  for (final w in liveWords) {
    final clean = w.displayText;
    if (clean.trim().isEmpty) continue;
    final cw = clean == w.text ? w : w.copyWith(text: clean);
    if (_shouldBreakBefore(cur, cw)) {
      liveSegments.add(cur);
      cur = <TranscriptWord>[];
    }
    cur.add(cw);
  }
  if (cur.isNotEmpty) liveSegments.add(cur);
  for (var i = 0; i < liveSegments.length; i++) {
    lines.add(
      LyricLine(
        index: lines.length,
        words: List.unmodifiable(liveSegments[i]),
        paragraph: paragraph,
        isLive: i == liveSegments.length - 1,
        isPending: i < liveSegments.length - 1,
      ),
    );
  }
  return lines;
}

/// Index of the line active at [t] seconds (for playback). Returns 0 before the first
/// word starts, and -1 when there are no lines.
int activeLineIndexAt(List<LyricLine> lines, double t) {
  if (lines.isEmpty) return -1;
  var active = 0;
  for (final line in lines) {
    if (line.isTransient) continue;
    if (line.start <= t + 0.04) {
      active = line.index;
    } else {
      break;
    }
  }
  return active;
}

/// Id of the word being spoken at [t] seconds, or null before the first word.
int? activeWordIdAt(List<LyricLine> lines, double t) {
  int? current;
  for (final line in lines) {
    if (line.isTransient) continue;
    for (final w in line.words) {
      if (w.start <= t + 0.04) {
        current = w.id;
      } else {
        return current;
      }
    }
  }
  return current;
}

/// Plain text for copy / export, preserving paragraph breaks.
String buildPlainTranscript(List<TranscriptWord> words) {
  final b = StringBuffer();
  var atLineStart = true;
  for (final w in words) {
    final raw = w.text;
    if (raw.trim().isEmpty) {
      if (raw.contains('\n')) {
        if (!atLineStart) b.write('\n');
        if (raw.contains('\n\n')) b.write('\n');
        atLineStart = true;
      }
      continue;
    }
    final t = w.displayText;
    if (t.trim().isEmpty) continue;
    if (!atLineStart && !w.join) b.write(' ');
    b.write(t);
    atLineStart = false;
    if (raw.endsWith('\n')) {
      b.write('\n');
      atLineStart = true;
    }
  }
  return b.toString().trim();
}
