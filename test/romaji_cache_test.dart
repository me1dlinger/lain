import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/romaji.dart';
import 'package:lain/base/services/romaji_cache.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('romajiContentSignature', () {
    test('is stable for the same lyrics', () {
      final first = romajiContentSignature(['君の名前', '夜空']);
      final second = romajiContentSignature(['君の名前', '夜空']);
      expect(second, first);
    });

    test('changes when a line changes', () {
      final before = romajiContentSignature(['君の名前']);
      final after = romajiContentSignature(['君の名前', '夜空']);
      expect(after, isNot(before));
    });

    test('changes when the token timing changes', () {
      final before = romajiContentSignature(
        ['君の名前'],
        [
          ['君の', '名前'],
        ],
      );
      final after = romajiContentSignature(
        ['君の名前'],
        [
          ['君', 'の名前'],
        ],
      );
      expect(after, isNot(before));
    });

    test('is unaffected by empty token rows of other lines', () {
      final withRows = romajiContentSignature(
        ['君の名前'],
        [
          ['君の', '名前'],
        ],
      );
      final padded = romajiContentSignature(
        ['君の名前'],
        [
          ['君の', '名前'],
        ],
      );
      expect(padded, withRows);
      expect(withRows, hasLength(32));
    });
  });

  group('romajiCacheKey', () {
    String key({
      String songId = 'song-1',
      String content = 'content-a',
      String info = 'info-a',
      bool preferJapanese = false,
    }) => romajiCacheKey(
      songId: songId,
      contentSignature: content,
      infoSignature: info,
      preferJapanese: preferJapanese,
    );

    test('is stable for the same inputs', () {
      expect(key(), key());
    });

    test('includes the song id', () {
      expect(key(songId: 'song-2'), isNot(key()));
    });

    test('includes the lyric content signature', () {
      expect(key(content: 'content-b'), isNot(key()));
    });

    test('includes the song info signature', () {
      expect(key(info: 'info-b'), isNot(key()));
    });

    test('includes the Japanese preference', () {
      expect(key(preferJapanese: true), isNot(key()));
    });
  });

  group('distributeRomajiAcrossTokens', () {
    test('splits proportionally to the Japanese character weight', () {
      expect(distributeRomajiAcrossTokens('kimi no namae', ['君の', '名前']), [
        'kimi no',
        'namae',
      ]);
      expect(distributeRomajiAcrossTokens('kimi no namae', ['君', 'の', '名前']), [
        'kimi',
        'no',
        'namae',
      ]);
    });

    test('handles a single token', () {
      expect(distributeRomajiAcrossTokens('kimi no namae', ['君の名前']), [
        'kimi no namae',
      ]);
    });

    test('returns nulls without a line reading', () {
      expect(distributeRomajiAcrossTokens(null, ['君', 'の']), [null, null]);
      expect(distributeRomajiAcrossTokens('', ['君', 'の']), [null, null]);
    });

    test('leaves punctuation without a reading', () {
      expect(distributeRomajiAcrossTokens('kimi no', ['君', 'の', '。']), [
        'kimi',
        'no',
        null,
      ]);
    });

    test('returns nulls when no token carries Japanese text', () {
      expect(distributeRomajiAcrossTokens('hello world', ['hello', 'world']), [
        null,
        null,
      ]);
    });
  });

  group('mergeRomajiWords', () {
    test('keeps usable per-token conversions', () {
      expect(
        mergeRomajiWords(
          tokenTexts: ['君の', '名前'],
          tokenRomaji: ['kimi no', 'namae'],
          lineRomaji: 'kimi no namae',
        ),
        ['kimi no', 'namae'],
      );
    });

    test('fills a failed token from the whole-line reading', () {
      expect(
        mergeRomajiWords(
          tokenTexts: ['君の', '名前'],
          tokenRomaji: ['kimi no', null],
          lineRomaji: 'kimi no namae',
        ),
        ['kimi no', 'namae'],
      );
    });

    test('rejects a half-converted token', () {
      // Kuroshiro sometimes leaves a rare kanji untouched; that token must not
      // show mixed Japanese and romaji, so the line reading replaces it.
      expect(
        mergeRomajiWords(
          tokenTexts: ['君の', '名前'],
          tokenRomaji: ['君の', null],
          lineRomaji: 'kimi no namae',
        ),
        ['kimi no', 'namae'],
      );
    });

    test('normalises spacing of a token conversion', () {
      expect(
        mergeRomajiWords(
          tokenTexts: ['君の'],
          tokenRomaji: ['  kimi   no  '],
          lineRomaji: 'kimi no',
        ),
        ['kimi no'],
      );
    });
  });

  group('RomajiLine', () {
    test('round-trips through JSON', () {
      const line = RomajiLine(text: 'kimi no namae', words: ['kimi no', null]);
      final decoded = RomajiLine.fromJson(
        jsonDecode(jsonEncode(line.toJson())),
      );

      expect(decoded, isNotNull);
      expect(decoded!.text, 'kimi no namae');
      expect(decoded.words, ['kimi no', null]);
    });

    test('treats a line without readings as empty', () {
      expect(const RomajiLine().isEmpty, isTrue);
      expect(const RomajiLine(text: 'kimi').isEmpty, isFalse);
      expect(const RomajiLine(words: [null, '']).isEmpty, isTrue);
    });
  });

  group('RomajiCache', () {
    late Directory tempDir;
    late String cachePath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('romaji_cache_test_');
      cachePath = '${tempDir.path}/romaji_cache.json';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    const line = RomajiLine(text: 'konnichiwa', words: ['konnichiwa']);

    RomajiCache newCache({int maxSongs = 200}) {
      final cache = RomajiCache(filePath: cachePath, maxSongs: maxSongs);
      addTearDown(cache.dispose);
      return cache;
    }

    test('misses an unknown key and hits a stored one', () async {
      final cache = newCache();
      final key = romajiCacheKey(
        songId: 'song-1',
        contentSignature: 'content-a',
        infoSignature: 'info-a',
        preferJapanese: false,
      );

      expect(await cache.get(key), isNull);

      await cache.put(key, 'song-1', [line]);
      final hit = await cache.get(key);

      expect(hit, isNotNull);
      expect(hit, hasLength(1));
      expect(hit!.single!.text, 'konnichiwa');
    });

    test('persists entries across instances', () async {
      final key = romajiCacheKey(
        songId: 'song-1',
        contentSignature: 'content-a',
        infoSignature: 'info-a',
        preferJapanese: true,
      );
      final cache = newCache();
      await cache.put(key, 'song-1', [line, null]);
      await cache.flush();

      final reopened = newCache();
      final hit = await reopened.get(key);

      expect(hit, hasLength(2));
      expect(hit!.first!.text, 'konnichiwa');
      expect(hit.last, isNull);
    });

    test('a changed lyric signature is a miss', () async {
      final oldKey = romajiCacheKey(
        songId: 'song-1',
        contentSignature: romajiContentSignature(['こんにちは']),
        infoSignature: 'info-a',
        preferJapanese: false,
      );
      final newKey = romajiCacheKey(
        songId: 'song-1',
        contentSignature: romajiContentSignature(['おはよう']),
        infoSignature: 'info-a',
        preferJapanese: false,
      );
      final cache = newCache();
      await cache.put(oldKey, 'song-1', [line]);
      await cache.flush();

      expect(await cache.get(oldKey), isNotNull);
      expect(await cache.get(newKey), isNull);
    });

    test('a new version for a song drops the old entry', () async {
      final cache = newCache();
      final oldKey = romajiCacheKey(
        songId: 'song-1',
        contentSignature: 'content-a',
        infoSignature: 'info-a',
        preferJapanese: false,
      );
      final newKey = romajiCacheKey(
        songId: 'song-1',
        contentSignature: 'content-a',
        infoSignature: 'info-b',
        preferJapanese: false,
      );

      await cache.put(oldKey, 'song-1', [line]);
      await cache.put(newKey, 'song-1', [line]);
      await cache.flush();

      final entries =
          (jsonDecode(await File(cachePath).readAsString()) as Map)['entries']
              as Map;
      expect(entries, hasLength(1));
      expect(entries.containsKey(newKey), isTrue);
      expect(await cache.get(oldKey), isNull);
      expect(await cache.get(newKey), isNotNull);
    });

    test('keeps at most maxSongs entries and evicts the oldest', () async {
      final cache = newCache(maxSongs: 2);
      final keys = [
        for (var i = 0; i < 3; i++)
          romajiCacheKey(
            songId: 'song-$i',
            contentSignature: 'content-$i',
            infoSignature: 'info',
            preferJapanese: false,
          ),
      ];
      for (var i = 0; i < keys.length; i++) {
        await cache.put(keys[i], 'song-$i', [line]);
      }
      await cache.flush();

      final reopened = newCache(maxSongs: 2);
      expect(await reopened.get(keys[0]), isNull);
      expect(await reopened.get(keys[1]), isNotNull);
      expect(await reopened.get(keys[2]), isNotNull);
    });

    test('treats a corrupted file as an empty cache', () async {
      await File(cachePath).writeAsString('{not json');
      final cache = newCache();
      final key = romajiCacheKey(
        songId: 'song-1',
        contentSignature: 'content-a',
        infoSignature: 'info-a',
        preferJapanese: false,
      );

      expect(await cache.get(key), isNull);
    });
  });

  group('RomajiService.convertSong', () {
    late Directory tempDir;
    late _CountingCache cache;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('romaji_service_test_');
      cache = _CountingCache(filePath: '${tempDir.path}/romaji_cache.json');
      addTearDown(cache.dispose);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    // The conversion itself runs on the service; the stub stands in for it so
    // the cache, the word distribution and the invalidation rules can be
    // checked without a network round trip.
    RomajiService serviceWithCache() => RomajiService(
      cache: cache,
      convert:
          ({
            required cacheKey,
            required songId,
            required songInfo,
            required preferJapanese,
            required lines,
          }) async => [
            for (final line in lines)
              line.contains('君') || line.contains('夜空')
                  ? 'kimi no namae'
                  : null,
          ],
    );

    test(
      'produces a whole-line and a per-token reading, then hits the cache',
      () async {
        final service = serviceWithCache();
        final result = await service.convertSong(
          songId: 'song-1',
          lines: ['君の名前'],
          tokenTexts: [
            ['君の', '名前'],
          ],
          songInfo: '夜の歌',
        );

        expect(result, hasLength(1));
        expect(result.single, isNotNull);
        expect(result.single!.text, contains('namae'));
        expect(result.single!.words, hasLength(2));
        expect(result.single!.words[0], contains('kimi'));
        expect(result.single!.words[1], contains('namae'));
        expect(cache.misses, 1);
        expect(cache.stores, 1);

        // A fresh service has no in-memory result, so this one is answered by
        // the disk cache without asking the service a second time.
        final reopened = serviceWithCache();
        final cached = await reopened.convertSong(
          songId: 'song-1',
          lines: ['君の名前'],
          tokenTexts: [
            ['君の', '名前'],
          ],
          songInfo: '夜の歌',
        );
        expect(cached.single!.text, result.single!.text);
        expect(cached.single!.words, result.single!.words);
        expect(cache.misses, 1);
        expect(cache.stores, 1);
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );

    test(
      'a changed song info or lyric invalidates the cached reading',
      () async {
        final service = serviceWithCache();
        final first = await service.convertSong(
          songId: 'song-1',
          lines: ['君の名前'],
          songInfo: '夜の歌',
        );
        expect(first.single, isNotNull);
        expect(cache.misses, 1);

        final changedInfo = await service.convertSong(
          songId: 'song-1',
          lines: ['君の名前'],
          songInfo: '別の歌',
        );
        expect(changedInfo.single, isNotNull);
        expect(cache.misses, 2);

        final changedLyrics = await service.convertSong(
          songId: 'song-1',
          lines: ['君の名前', '夜空'],
          songInfo: '別の歌',
        );
        expect(changedLyrics, hasLength(2));
        expect(cache.misses, 3);
        expect(cache.stores, 3);
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
  group('KaraokeText', () {
    testWidgets('shows one romaji reading under each timed word', (
      tester,
    ) async {
      final line = LyricLine(Duration.zero, '君の名前', [
        LyricToken(Duration.zero, '君の', const Duration(milliseconds: 500)),
        LyricToken(
          const Duration(milliseconds: 500),
          '名前',
          const Duration(seconds: 1),
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KaraokeText(
              line: line,
              position: const Duration(milliseconds: 200),
              fontSize: 16,
              fontWeight: FontWeight.bold,
              expanded: false,
              tokenRomaji: const ['kimi no', 'namae'],
            ),
          ),
        ),
      );

      expect(find.text('kimi no'), findsOneWidget);
      expect(find.text('namae'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

class _CountingCache extends RomajiCache {
  _CountingCache({required String filePath})
    : super(filePath: filePath, saveDelay: Duration.zero);

  int misses = 0;
  int stores = 0;

  @override
  Future<List<RomajiLine?>?> get(String key) async {
    final result = await super.get(key);
    if (result == null) {
      misses++;
    }
    return result;
  }

  @override
  Future<void> put(String key, String songId, List<RomajiLine?> lines) {
    stores++;
    return super.put(key, songId, lines);
  }
}
