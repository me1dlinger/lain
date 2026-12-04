import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';

void main() {
  test('a computed reading is not split over tokens', () {
    expect(
      showWordRomajiFor(
        isCurrent: true,
        isKaraoke: true,
        wordTimed: true,
        autoTimed: false,
        romanization: null,
        hasWords: true,
      ),
      isFalse,
    );
  });

  test('a TTML-provided reading is split over tokens', () {
    expect(
      showWordRomajiFor(
        isCurrent: true,
        isKaraoke: true,
        wordTimed: true,
        autoTimed: false,
        romanization: 'ha ra ri',
        hasWords: true,
      ),
      isTrue,
    );
  });

  test('only the current karaoke line is split', () {
    expect(
      showWordRomajiFor(
        isCurrent: false,
        isKaraoke: true,
        wordTimed: true,
        autoTimed: false,
        romanization: 'ha ra ri',
        hasWords: true,
      ),
      isFalse,
    );
    expect(
      showWordRomajiFor(
        isCurrent: true,
        isKaraoke: false,
        wordTimed: false,
        autoTimed: false,
        romanization: 'ha ra ri',
        hasWords: true,
      ),
      isFalse,
    );
  });

  test('synthesized word timing keeps the whole-line reading', () {
    expect(
      showWordRomajiFor(
        isCurrent: true,
        isKaraoke: true,
        wordTimed: true,
        autoTimed: true,
        romanization: null,
        hasWords: true,
      ),
      isFalse,
    );
  });
}
