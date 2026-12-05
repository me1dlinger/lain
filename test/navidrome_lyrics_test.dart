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

  test('the cover URL is stable across calls despite the random salt', () {
    final client = NavidromeClient(
      baseUrl: 'http://localhost:4533',
      username: 'u',
      password: 'p',
    );
    final first = client.getPictureUrl('cover-1');
    final second = client.getPictureUrl('cover-1');
    expect(second, first);
    expect(first, contains('getCoverArt'));
    expect(first, contains('id=cover-1'));
  });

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

  test('enhanced cues plus native rows give word timing and romanization',
      () {
    final cueLines = [
      NavidromeCueLyric(
        start: 13735,
        end: 16535,
        value: '高架橋を抜けたら穿过高架桥ta ka ha shi o nu ke ta ra',
        cues: const [
          NavidromeCue(start: 13735, end: 14054, value: '高', byteStart: 0, byteEnd: 2),
          NavidromeCue(start: 14054, end: 14214, value: '架', byteStart: 3, byteEnd: 5),
          NavidromeCue(start: 14214, end: 14370, value: '橋', byteStart: 6, byteEnd: 8),
          NavidromeCue(start: 14370, end: 16535, value: 'を抜けたら', byteStart: 9, byteEnd: 20),
        ],
      ),
    ];
    // The native row uses an ideographic space and a slightly different start.
    const rows = <({int start, String value})>[
      (start: 14230, value: '高架橋を　抜けたら'),
      (start: 14230, value: '穿过高架桥'),
    ];
    final ttml = navidromeCueLyricsToTtml(cueLines, rows);
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    final line = parsed.lines.single;
    expect(parsed.isKaraoke, isTrue);
    expect(line.text, '高架橋を抜けたら');
    expect(line.translates, ['穿过高架桥']);
    expect(line.romanization, 'ta ka ha shi o nu ke ta ra');
    expect(line.tokens.first.start, const Duration(milliseconds: 13735));
  });

  test('a translation that differs from the server value still exposes the romaji',
      () {
    final cueLines = [
      NavidromeCueLyric(
        start: 19955,
        end: 22383,
        value: '今日はまだ来ないかな？（知晓了那初尝的感情(的) ）kyo u wa ma da ko na i ka na?',
        cues: const [
          NavidromeCue(start: 19955, end: 22383, value: '今日はまだ来ないかな？'),
        ],
      ),
    ];
    const rows = <({int start, String value})>[
      (start: 19955, value: '今日はまだ来ないかな？'),
      (start: 19955, value: '今天怎么还没到来呢？'),
    ];
    final ttml = navidromeCueLyricsToTtml(cueLines, rows);
    expect(ttml, contains('x-roman'));
    expect(ttml, contains('kyo u wa ma da ko na i ka na?'));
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

  test('a repeated chorus line keeps one translation per occurrence', () {
    final cueLines = [
      for (final start in [10000, 40000])
        NavidromeCueLyric(
          start: start,
          end: start + 2000,
          value: '木陰に座る坐在树荫下',
          cues: [
            NavidromeCue(start: start, end: start + 500, value: '木陰に座る'),
          ],
        ),
    ];
    final ttml = navidromeCueLyricsToTtml(cueLines, const []);
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    expect(parsed.lines, hasLength(2));
    for (final line in parsed.lines) {
      expect(line.translates, ['坐在树荫下']);
    }
  });
}
