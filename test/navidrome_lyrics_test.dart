import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/navidrome_client.dart';

void main() {
  // A slice of what Navidrome 0.64 returns in /api/song's `lyrics` field for a
  // TTML lyric: the sung line, then its translation at the same start.
  const rows = <({int start, String value})>[
    (start: 0, value: '作词 : さユり'),
    (start: 1000, value: '作曲 : さユり'),
    (start: 14230, value: '君が持ってきた漫画'),
    (start: 14230, value: '看着你所带来的漫画'),
    (start: 16740, value: 'くれた知らない名前のお花'),
    (start: 16740, value: '与你赠我的不知名花朵'),
    (start: 20210, value: '今日はまだ来ないかな？'),
    (start: 20210, value: '今天怎么还没到来呢？'),
  ];

  test('native lyric rows become a TTML with attached translations', () {
    final ttml = nativeLyricsToTtml(rows);
    expect(ttml, startsWith('<?xml'));
    expect(ttml, contains('x-translation'));

    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    expect(parsed.lines, hasLength(5));
    expect(parsed.lines[0].text, '作词 : さユり');
    expect(parsed.lines[2].text, '君が持ってきた漫画');
    expect(parsed.lines[2].translates, ['看着你所带来的漫画']);
    expect(parsed.lines[4].translates, ['今天怎么还没到来呢？']);
    expect(parsed.lines[2].start, const Duration(milliseconds: 14230));
    // The line ends where the next line starts.
    expect(parsed.lines[2].tokens.last.end, const Duration(milliseconds: 16740));
  });

  test('a romanisation row is not treated as a translation', () {
    final ttml = nativeLyricsToTtml([
      (start: 1000, value: '君が'),
      (start: 1000, value: 'ki mi ga'),
    ]);
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    expect(parsed.lines.single.translates, isEmpty);
  });

  test('XML-sensitive text is escaped', () {
    final ttml = nativeLyricsToTtml([
      (start: 0, value: 'A & B <C>'),
    ]);
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    expect(parsed.lines.single.text, 'A & B <C>');
  });
}
