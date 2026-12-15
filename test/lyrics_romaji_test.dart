import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/romaji.dart';

void main() {
  group('hasJapaneseKana', () {
    test('accepts hiragana and katakana', () {
      expect(hasJapaneseKana('こんにちは'), isTrue);
      expect(hasJapaneseKana('カタカナ'), isTrue);
    });

    test('rejects kanji-only, latin and Chinese text', () {
      expect(hasJapaneseKana('君名前'), isFalse);
      expect(hasJapaneseKana('Hello world'), isFalse);
      expect(hasJapaneseKana('你好世界'), isFalse);
    });
  });

  group('lyric content filtering', () {
    test('credits and placeholder lines are not lyrics', () {
      expect(isLyricContentLine('作词 : 椎名林檎'), isFalse);
      expect(isLyricContentLine('Composed by: Someone'), isFalse);
      expect(isLyricContentLine('*************'), isFalse);
      expect(isLyricContentLine('約束は 要らないわ'), isTrue);
    });

    test('inline readings replace the annotated kanji', () {
      expect(normalizeAnnotatedReading('運命(さだめ)'), 'さだめ');
      expect(normalizeAnnotatedReading('溶(な)くなる'), 'なくなる');
    });
  });

  group('normalizeRomajiSpacing', () {
    test('collapses runs of spaces and trims', () {
      expect(normalizeRomajiSpacing('  Hello   world  '), 'Hello world');
      expect(normalizeRomajiSpacing('a\tb\nc'), 'a b c');
    });
  });
}
