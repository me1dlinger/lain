import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric.dart';

void main() {
  ParsedLyrics parse(String ttml) {
    final result = ParsedLyrics();
    applyTtmlParsing(
      result,
      ttml,
      noLyricsMessage: '(no lyrics)',
      parseFailedMessage: '(failed)',
    );
    return result;
  }

  test('inline x-translation spans become the line translation', () {
    final result = parse(
      '<?xml version="1.0"?>'
      '<tt xmlns="http://www.w3.org/ns/ttml" '
      'xmlns:ttm="http://www.w3.org/ns/ttml#metadata">'
      '<body><div>'
      '<p begin="1.0" end="2.0">'
      '<span begin="1.0" end="1.4">こ</span>'
      '<span begin="1.4" end="2.0">ん</span>'
      '<span ttm:role="x-translation" xml:lang="zh-CN">你好</span>'
      '</p>'
      '<p begin="3.0" end="4.0">'
      '<span begin="3.0" end="4.0">さ</span>'
      '<span ttm:role="x-roman">sa</span>'
      '<span ttm:role="x-translation" xml:lang="zh-CN">再见</span>'
      '</p>'
      '</div></body></tt>',
    );

    expect(result.lines, hasLength(2));
    expect(result.lines[0].text, 'こん');
    expect(result.lines[0].tokens, hasLength(2));
    expect(result.lines[0].translates, ['你好']);
    // The romanisation is not sung text and must not leak into the line.
    expect(result.lines[1].text, 'さ');
    expect(result.lines[1].translates, ['再见']);
    expect(result.isKaraoke, isTrue);
  });

  test('a whole translation paragraph attaches to the line before it', () {
    final result = parse(
      '<tt xmlns="http://www.w3.org/ns/ttml" '
      'xmlns:ttm="http://www.w3.org/ns/ttml#metadata">'
      '<body><div>'
      '<p begin="1.0" end="2.0">'
      '<span begin="1.0" end="2.0">こん</span>'
      '</p>'
      '<p begin="1.0" ttm:role="x-translation" xml:lang="zh-CN">'
      '<span>你好</span>'
      '</p>'
      '</div></body></tt>',
    );

    expect(result.lines, hasLength(1));
    expect(result.lines.single.text, 'こん');
    expect(result.lines.single.translates, ['你好']);
  });
}
