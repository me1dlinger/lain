import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/romaji.dart';

const _ttml = '<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>'
    '<p begin="00:15.805" end="00:17.940">'
    '<span begin="00:15.805" end="00:16.007">高</span>'
    '<span begin="00:16.007" end="00:16.136">架</span>'
    '<span begin="00:16.136" end="00:16.503">橋</span>'
    '<span begin="00:16.503" end="00:16.765">を</span>'
    '<span begin="00:16.765" end="00:17.466">抜けた</span>'
    '<span begin="00:17.466" end="00:17.940">ら</span>'
    '<span ttm:role="x-roman">ta ka ha shi o nu ke ta ra</span>'
    '<span ttm:role="x-translation" xml:lang="zh-CN">穿过高架桥</span>'
    '</p></div></body></tt>';

void main() {
  test('x-roman becomes the line romanization and leaves the text clean', () {
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      _ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    final line = parsed.lines.single;
    expect(line.text, '高架橋を抜けたら');
    expect(line.romanization, 'ta ka ha shi o nu ke ta ra');
    expect(line.translates, ['穿过高架桥']);
    expect(line.tokens.length, greaterThan(1));
  });

  test('the TTML romanization can be shown per word', () {
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      _ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    final line = parsed.lines.single;
    final tokenTexts = [for (final token in line.tokens) token.text];
    final words = distributeRomajiAcrossTokens(line.romanization, tokenTexts);
    expect(words, hasLength(tokenTexts.length));
    expect(words.where((word) => word != null), isNotEmpty);
    // Every syllable lands somewhere, in order.
    expect(words.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim(), line.romanization);
  });
}
