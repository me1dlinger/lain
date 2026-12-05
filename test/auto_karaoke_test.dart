import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/lyrics_display_settings.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/auto_karaoke.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/romaji_cache.dart';

void main() {
  setUpAll(() {
    appSupportDir = Directory.systemTemp.createTempSync('auto_karaoke_test');
  });

  test('a line-level TTML is word-timed when the switch is on', () async {
    lyricsAutoKaraokeNotifier.value = true;
    final parsed = ParsedLyrics();
    applyTtmlParsing(
      parsed,
      '<tt xmlns="http://www.w3.org/ns/ttml"><body><div>'
      '<p begin="00:01.000" end="00:04.000">君が持ってきた漫画</p>'
      '</div></body></tt>',
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    expect(parsed.isKaraoke, isFalse);
    final song = MyAudioMetadata(
      AudioMetadata(title: 'ttml line', duration: const Duration(seconds: 5)),
      id: 'ttml-line-auto-test',
      path: '/tmp/ttml-line-auto-test.mp3',
    );
    song.parsedLyrics = parsed;

    expect(await autoKaraokeService.decorate(song), isTrue);
    expect(song.parsedLyrics!.isKaraoke, isTrue);
    expect(song.parsedLyrics!.lines.first.autoTimed, isTrue);
    expect(song.parsedLyrics!.lines.first.tokens.length, greaterThan(1));
    lyricsAutoKaraokeNotifier.value = false;
  });

  group('synthesizeTokensForLine', () {
    test('splits CJK into one token per character and stays in the line', () {
      final tokens = synthesizeTokensForLine(
        '君が持ってきた漫画',
        Duration.zero,
        const Duration(seconds: 4),
      );
      expect(tokens, hasLength(9));
      expect(tokens.map((t) => t.text).join(), '君が持ってきた漫画');
      expect(tokens.first.startMs, 0);
      for (var i = 0; i < tokens.length; i++) {
        expect(tokens[i].endMs, greaterThanOrEqualTo(tokens[i].startMs));
        if (i > 0) {
          expect(tokens[i].startMs, greaterThanOrEqualTo(tokens[i - 1].startMs));
        }
      }
      expect(tokens.last.endMs, lessThanOrEqualTo(4000));
      // 90% of 4s spread over 9 equal weights.
      expect(tokens.first.endMs - tokens.first.startMs, closeTo(400, 2));
    });

    test('punctuation takes a token but no weight', () {
      final tokens = synthesizeTokensForLine(
        '君、が',
        Duration.zero,
        const Duration(seconds: 3),
      );
      expect(tokens.map((t) => t.text), ['君', '、', 'が']);
      final comma = tokens[1];
      expect(comma.endMs - comma.startMs, 50);
      // The characters still share the active duration evenly (2 weights).
      expect(tokens[0].endMs - tokens[0].startMs, closeTo(1350, 2));
    });

    test('splits latin on whitespace with longer words weighted more', () {
      final tokens = synthesizeTokensForLine(
        'hello hi',
        Duration.zero,
        const Duration(seconds: 2),
      );
      expect(tokens.map((t) => t.text.trim()), ['hello', 'hi']);
      final first = tokens[0].endMs - tokens[0].startMs;
      final second = tokens[1].endMs - tokens[1].startMs;
      expect(first, greaterThan(second));
    });

    test('spaces between words survive into the tokens', () {
      for (final text in [
        'hello world',
        '君が hello world を',
        ' leading and trailing ',
        'a  b   c',
      ]) {
        final tokens = synthesizeTokensForLine(
          text,
          Duration.zero,
          const Duration(seconds: 4),
        );
        expect(
          tokens.map((token) => token.text).join(),
          text,
          reason: 'round trip of $text',
        );
      }
    });

    test('an empty line has no tokens', () {
      expect(synthesizeTokensForLine('', Duration.zero, Duration.zero), isEmpty);
    });
  });

  test('line end is capped for a long instrumental gap', () {
    final end = estimateAutoLineEnd(
      'short',
      Duration.zero,
      const Duration(seconds: 30),
    );
    // 5 characters -> 2.5s reading time + 2s cap.
    expect(end, const Duration(milliseconds: 4500));
    final tight = estimateAutoLineEnd(
      'short',
      Duration.zero,
      const Duration(seconds: 3),
    );
    expect(tight, const Duration(seconds: 3));
  });

  test('synthesized tokens make a line-synced lyric karaoke', () {
    final parsed = ParsedLyrics();
    applyLrcParsing(parsed, [
      '[00:01.00]君が持ってきた漫画',
      '[00:05.00]くれた知らない名前のお花',
    ], noLyricsMessage: 'none', parseFailedMessage: 'failed');
    expect(parsed.isKaraoke, isFalse);

    final tokens = synthesizeLyricsTokens(parsed.lines);
    applyAutoKaraokeTokens(parsed, tokens);
    expect(parsed.isKaraoke, isTrue);
    expect(parsed.lines.first.autoTimed, isTrue);
    expect(parsed.lines.first.tokens.length, greaterThan(1));
    expect(parsed.lines.first.text, '君が持ってきた漫画');
    // The second line starts at its own time, never before it.
    expect(
      parsed.lines[1].tokens.first.start,
      greaterThanOrEqualTo(const Duration(seconds: 5)),
    );
  });

  test('the key is namespaced away from the romaji cache', () {
    final key = autoKaraokeKey(
      songId: 'song-1',
      lineTexts: ['君が持ってきた漫画'],
      lineStartsMs: [1000],
      songInfo: 'title|artist|album',
    );
    expect(key, startsWith('auto-karaoke:'));
    final romaji = romajiCacheKey(
      songId: 'song-1',
      contentSignature: romajiContentSignature(['君が持ってきた漫画']),
      infoSignature: romajiSongInfoSignature('title|artist|album'),
      preferJapanese: true,
    );
    expect(romaji, isNot(key));
  });

  test('the cache round-trips through disk', () async {
    final dir = Directory.systemTemp.createTempSync('auto-karaoke');
    final path = '${dir.path}/auto_karaoke_cache.json';
    final cache = AutoKaraokeCache(filePath: path, saveDelay: Duration.zero);
    final tokens = synthesizeTokensForLine(
      '君が',
      Duration.zero,
      const Duration(seconds: 2),
    );
    await cache.put('auto-karaoke:1:key', 'song-1', [tokens]);
    await cache.flush();

    final reloaded = AutoKaraokeCache(filePath: path);
    final cached = await reloaded.get('auto-karaoke:1:key');
    expect(cached, isNotNull);
    expect(cached!.single.map((t) => t.text), ['君', 'が']);
    // A different namespace asks a different key and gets nothing.
    expect(await reloaded.get('ttml:key'), isNull);
  });
}
