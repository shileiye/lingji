import 'transcript.dart';

/// A saved meeting: transcript words, timing metadata and whether audio is stored on local disk.
class MeetingRecord {
  const MeetingRecord({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.duration,
    required this.lang,
    required this.modelFile,
    required this.words,
    this.hasAudio = false,
  });

  final String id;
  final String title;
  final int createdAt;
  final double duration;
  final String lang;
  final String modelFile;
  final List<TranscriptWord> words;
  final bool hasAudio;

  String get plainText => buildPlainTranscript(words);

  int get charCount =>
      words.fold(0, (n, w) => n + (w.isBreak ? 0 : w.displayText.runes.length));

  MeetingRecord copyWith({
    String? title,
    double? duration,
    String? lang,
    String? modelFile,
    List<TranscriptWord>? words,
    bool? hasAudio,
  }) => MeetingRecord(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    duration: duration ?? this.duration,
    lang: lang ?? this.lang,
    modelFile: modelFile ?? this.modelFile,
    words: words ?? this.words,
    hasAudio: hasAudio ?? this.hasAudio,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt,
    'duration': duration,
    'lang': lang,
    'modelFile': modelFile,
    'hasAudio': hasAudio,
    'words': words.map((w) => w.toJson()).toList(growable: false),
  };

  factory MeetingRecord.fromJson(Map<String, dynamic> json) {
    final rawWords = (json['words'] as List?) ?? const [];
    final words = <TranscriptWord>[];
    for (var i = 0; i < rawWords.length; i++) {
      final m = rawWords[i];
      if (m is Map) {
        words.add(
          TranscriptWord.fromJson(Map<String, dynamic>.from(m), fallbackId: i),
        );
      }
    }
    return MeetingRecord(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '未命名会议').toString(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      duration: ((json['duration'] as num?) ?? 0).toDouble(),
      lang: (json['lang'] ?? 'zh-Hans').toString(),
      modelFile: (json['modelFile'] ?? 'zh.tzf').toString(),
      words: List.unmodifiable(words),
      hasAudio: json['hasAudio'] == true,
    );
  }
}

class LidCandidate {
  const LidCandidate({required this.lang, required this.p});

  final String lang;
  final double p;

  Map<String, dynamic> toJson() => {'lang': lang, 'p': p};

  factory LidCandidate.fromJson(Map<String, dynamic> json) => LidCandidate(
    lang: (json['lang'] ?? '').toString(),
    p: ((json['p'] as num?) ?? 0).toDouble(),
  );
}
