import 'package:flutter_test/flutter_test.dart';
import 'package:lingji/models/model_catalog.dart';
import 'package:lingji/models/transcript.dart';

void main() {
  group('buildLyricLines', () {
    test('joins Chinese characters without spaces and starts a new line at punctuation', () {
      final words = <TranscriptWord>[
        const TranscriptWord(
          id: 1,
          text: '大家',
          start: 0.0,
          end: 0.4,
          join: true,
        ),
        const TranscriptWord(
          id: 2,
          text: '好',
          start: 0.4,
          end: 0.6,
          join: true,
        ),
        const TranscriptWord(
          id: 3,
          text: '，',
          start: 0.6,
          end: 0.7,
          join: true,
        ),
        const TranscriptWord(
          id: 4,
          text: '欢迎',
          start: 0.7,
          end: 1.0,
          join: true,
        ),
        const TranscriptWord(
          id: 5,
          text: '参加',
          start: 1.0,
          end: 1.3,
          join: true,
        ),
        const TranscriptWord(
          id: 6,
          text: '今天',
          start: 1.3,
          end: 1.6,
          join: true,
        ),
        const TranscriptWord(
          id: 7,
          text: '的',
          start: 1.6,
          end: 1.7,
          join: true,
        ),
        const TranscriptWord(
          id: 8,
          text: '项目',
          start: 1.7,
          end: 2.0,
          join: true,
        ),
        const TranscriptWord(
          id: 9,
          text: '周会',
          start: 2.0,
          end: 2.3,
          join: true,
        ),
        const TranscriptWord(
          id: 10,
          text: '。',
          start: 2.3,
          end: 2.4,
          join: true,
        ),
        const TranscriptWord(
          id: 11,
          text: '我们',
          start: 2.8,
          end: 3.1,
          join: true,
        ),
        const TranscriptWord(
          id: 12,
          text: '先',
          start: 3.1,
          end: 3.2,
          join: true,
        ),
        const TranscriptWord(
          id: 13,
          text: '回顾',
          start: 3.2,
          end: 3.5,
          join: true,
        ),
        const TranscriptWord(
          id: 14,
          text: '一下',
          start: 3.5,
          end: 3.8,
          join: true,
        ),
        const TranscriptWord(
          id: 15,
          text: '上周',
          start: 3.8,
          end: 4.1,
          join: true,
        ),
        const TranscriptWord(
          id: 16,
          text: '的',
          start: 4.1,
          end: 4.2,
          join: true,
        ),
        const TranscriptWord(
          id: 17,
          text: '进展',
          start: 4.2,
          end: 4.5,
          join: true,
        ),
        const TranscriptWord(
          id: 18,
          text: '。',
          start: 4.5,
          end: 4.6,
          join: true,
        ),
      ];
      final lines = buildLyricLines(words);
      expect(lines.length, 2);
      expect(lines.first.plainText, '大家好，欢迎参加今天的项目周会。');
      expect(lines.last.plainText, '我们先回顾一下上周的进展。');
    });

    test(
      'starts a new line after a long pause and respects paragraph breaks',
      () {
        final words = <TranscriptWord>[
          const TranscriptWord(id: 1, text: 'Hello', start: 0.0, end: 0.4),
          const TranscriptWord(id: 2, text: 'everyone,', start: 0.5, end: 0.9),
          const TranscriptWord(id: 3, text: 'welcome', start: 2.4, end: 2.9),
          const TranscriptWord(id: 4, text: 'to', start: 3.0, end: 3.1),
          const TranscriptWord(id: 5, text: 'the', start: 3.1, end: 3.2),
          const TranscriptWord(id: 6, text: 'meeting.', start: 3.2, end: 3.7),
          const TranscriptWord(id: 7, text: '\n\n', start: 3.8, end: 3.8),
          const TranscriptWord(id: 8, text: 'Next', start: 4.0, end: 4.4),
          const TranscriptWord(id: 9, text: 'topic.', start: 4.4, end: 4.9),
        ];
        final lines = buildLyricLines(words);
        expect(lines.length, 3);
        expect(lines[0].plainText, 'Hello everyone,');
        expect(lines[1].plainText, 'welcome to the meeting.');
        expect(lines[2].plainText, 'Next topic.');
        expect(lines[2].paragraph, greaterThan(lines[1].paragraph));
      },
    );

    test('appends live partial words as a live line', () {
      final words = <TranscriptWord>[
        const TranscriptWord(
          id: 1,
          text: '今天',
          start: 0.0,
          end: 0.6,
          join: true,
        ),
      ];
      final live = <TranscriptWord>[
        const TranscriptWord(
          id: -1,
          text: '天气',
          start: 0.8,
          end: 1.2,
          join: true,
        ),
      ];
      final lines = buildLyricLines(words, liveWords: live);
      expect(lines.length, 2);
      expect(lines.last.isLive, isTrue);
      expect(lines.last.plainText, '天气');
    });
  });

  group('playback lookup', () {
    final words = <TranscriptWord>[
      const TranscriptWord(id: 1, text: 'one', start: 0.0, end: 0.5),
      const TranscriptWord(id: 2, text: 'two', start: 1.0, end: 1.5),
      const TranscriptWord(id: 3, text: 'three', start: 4.0, end: 4.5),
    ];
    final lines = buildLyricLines(words);

    test('finds active line and word for a position', () {
      expect(activeLineIndexAt(lines, 0.2), 0);
      expect(activeWordIdAt(lines, 0.2), 1);
      expect(activeWordIdAt(lines, 0.8), 1);
      expect(activeWordIdAt(lines, 1.1), 2);
      expect(activeWordIdAt(lines, 3.5), 2);
      expect(activeLineIndexAt(lines, 4.1), lines.length - 1);
      expect(activeWordIdAt(lines, 4.1), 3);
    });

    test('plain transcript keeps paragraph breaks', () {
      final all = <TranscriptWord>[
        ...words,
        const TranscriptWord(id: 4, text: '\n', start: 5.0, end: 5.0),
        const TranscriptWord(id: 5, text: 'four', start: 5.2, end: 5.6),
      ];
      expect(buildPlainTranscript(all), 'one two three\nfour');
    });
  });

  group('model catalog', () {
    test('maps base languages to a model, preferring bundled Chinese', () {
      expect(kModelForLanguage['zh']?.file, 'zh.tzf');
      expect(kModelForLanguage['en']?.file, 'en-ru-uk.tzf');
      expect(kModelForLanguage['ja']?.file, 'ja.tzf');
      expect(kModelForLanguage['fr']?.file, 'fr-de.tzf');
      expect(kModelForLanguage['kk']?.file, 'kk-ky.tzf');
    });

    test('resolves language variants', () {
      final zh = kModelsById['zh']!;
      expect(resolveModelLang(zh, 'zh'), 'zh-Hans');
      expect(resolveModelLang(zh, 'zh', prefs: {'zh': 'zh-Hant'}), 'zh-Hant');
      expect(langDisplay('zh-Hans'), '中文（简体）');
      expect(langDisplay('en'), '英语');
      expect(formatDuration(125), '02:05');
      expect(formatDuration(3661, hours: true), '01:01:01');
    });
  });
}
