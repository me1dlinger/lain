import 'dart:async';
import 'package:lain/base/data/romaji_setting.dart';
import 'package:lain/base/data/offline_setting.dart';
import 'package:lain/base/services/romaji_api_client.dart';
import 'package:lain/base/services/romaji_cache.dart';

/// Kana ranges only: kanji is shared with Chinese, so a line without kana is
/// left alone instead of being romanised as Japanese.
final _kanaPattern = RegExp(r'[\u3040-\u30ff\u31f0-\u31ff]');

/// Whether [text] contains Japanese kana, i.e. is worth romanising.
bool hasJapaneseKana(String text) => _kanaPattern.hasMatch(text);

/// CJK ideographs. A kanji-only line cannot be classified on its own, but
/// once another line in the same lyric contains kana, it is almost certainly a
/// Japanese line and should be romanised too.
bool hasCjkIdeographs(String text) => RegExp(r'[㐀-鿿]').hasMatch(text);

final _creditPattern = RegExp(
  r'^(作词|作詞|作曲|编曲|編曲|制作|製作|混音|母带|母帶|翻译|翻譯|演唱|和声|和聲|录音|錄音|lyrics?|composed|arranged|produced|mixed|mastered|translated)(\s+by)?\s*[:：]',
  caseSensitive: false,
);

final _placeholderPattern = RegExp(
  r'^(纯音乐|純音樂|暂无歌词|暫無歌詞|无歌词|無歌詞|instrumental|no lyrics|//|[\s\*＊・.。…\-—_=~]+)$',
  caseSensitive: false,
);

/// Credits and placeholder lines are metadata, not lyrics. Leaving them in
/// the Japanese signal makes a Chinese credit line with a Japanese name look
/// like a Japanese lyric and can make the whole song's decision unstable.
bool isLyricContentLine(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  return !_creditPattern.hasMatch(trimmed) &&
      !_placeholderPattern.hasMatch(trimmed);
}

final _japaneseScriptPattern = RegExp(r'[぀-ヿ㐀-鿿々]');

bool containsJapaneseScript(String text) =>
    _japaneseScriptPattern.hasMatch(text);

/// Lyrics sometimes carry inline readings such as `運命(さだめ)`. The reference
/// implementation replaced them with the reading before tokenising; the
/// conversion itself now happens on the service, but the helper stays for the
/// formatter tests and for any future normalisation of the text sent to it.
String normalizeAnnotatedReading(String text) {
  final pattern = RegExp(r'([㐀-鿿々]+)[（(]([぀-ヿー]+)[）)]');
  return text.replaceAllMapped(pattern, (match) => match.group(2)!);
}

/// The service separates tokens with several spaces around non-Japanese
/// words; a lyric line reads better with single spaces.
String normalizeRomajiSpacing(String text) {
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _isKanaRune(int rune) =>
    (rune >= 0x3040 && rune <= 0x30ff) || (rune >= 0x31f0 && rune <= 0x31ff);

bool _isKanjiRune(int rune) =>
    (rune >= 0x3400 && rune <= 0x4dbf) ||
    (rune >= 0x4e00 && rune <= 0x9fff) ||
    (rune >= 0xf900 && rune <= 0xfaff) ||
    rune == 0x3005; // 々, the ideographic iteration mark

/// How many spoken Japanese characters [text] carries. Kana and kanji each
/// count as one; punctuation and latin text count as zero. It is the weight
/// used to divide a whole-line reading between word-timed tokens when a token
/// has no reading of its own.
int romajiSpokenWeight(String text) {
  var weight = 0;
  for (final rune in text.runes) {
    if (_isKanaRune(rune) || _isKanjiRune(rune)) {
      weight++;
    }
  }
  return weight;
}

/// Converts a whole-line [lineRomaji] into one slice per token, splitting the
/// romaji words in proportion to each token's [romajiSpokenWeight].
///
/// The service returns one reading per line; word-timed lyrics still need the
/// reading divided over their tokens, and a token's own text is the only
/// weight available without a second request. Tokens without any Japanese
/// character (punctuation, latin words) receive null.
List<String?> distributeRomajiAcrossTokens(
  String? lineRomaji,
  List<String> tokenTexts,
) {
  final result = List<String?>.filled(tokenTexts.length, null);
  if (lineRomaji == null || tokenTexts.isEmpty) {
    return result;
  }
  final words = normalizeRomajiSpacing(
    lineRomaji,
  ).split(' ').where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) {
    return result;
  }

  final weights = [for (final text in tokenTexts) romajiSpokenWeight(text)];
  final totalWeight = weights.fold(0, (sum, weight) => sum + weight);
  if (totalWeight == 0) {
    return result;
  }

  // Largest remainder method: every token gets its proportional floor, then
  // the leftover words go to the tokens with the largest fractional part.
  final quotas = [
    for (final weight in weights) words.length * weight / totalWeight,
  ];
  final counts = [for (final quota in quotas) quota.floor()];
  var assigned = counts.fold(0, (sum, count) => sum + count);
  if (assigned < words.length) {
    final order = List<int>.generate(tokenTexts.length, (index) => index)
      ..sort((a, b) {
        final fractionA = quotas[a] - counts[a];
        final fractionB = quotas[b] - counts[b];
        final diff = fractionB - fractionA;
        if (diff.abs() > 1e-9) {
          return diff > 0 ? 1 : -1;
        }
        return a.compareTo(b);
      });
    final leftover = words.length - assigned;
    for (var i = 0; i < leftover; i++) {
      counts[order[i % order.length]]++;
    }
  }

  var cursor = 0;
  for (var i = 0; i < tokenTexts.length; i++) {
    final count = counts[i];
    if (count <= 0) {
      continue;
    }
    final end = (cursor + count).clamp(0, words.length);
    if (end <= cursor) {
      continue;
    }
    result[i] = words.sublist(cursor, end).join(' ');
    cursor = end;
  }
  return result;
}

/// Turns per-token conversions into the readings shown under a karaoke line.
///
/// A token keeps its own conversion when it is usable (non-empty and fully
/// romanised); otherwise the matching slice of [lineRomaji] is used, so a
/// single difficult token does not leave a hole under the word.
List<String?> mergeRomajiWords({
  required List<String> tokenTexts,
  required List<String?> tokenRomaji,
  required String? lineRomaji,
}) {
  final fallback = distributeRomajiAcrossTokens(lineRomaji, tokenTexts);
  final merged = <String?>[];
  for (var i = 0; i < tokenTexts.length; i++) {
    final own = i < tokenRomaji.length ? tokenRomaji[i] : null;
    final normalized = own == null ? null : normalizeRomajiSpacing(own);
    if (normalized != null &&
        normalized.isNotEmpty &&
        !containsJapaneseScript(normalized)) {
      merged.add(normalized);
    } else {
      merged.add(fallback[i]);
    }
  }
  return merged;
}

/// Generates romaji for lyric lines through the external romaji service.
///
/// The phone used to run its own Kuroshiro tokeniser on a background isolate;
/// that meant shipping a 23MB dictionary, loading it once per launch and
/// paying that cost before the first reading appeared. The conversion now
/// happens on `lain-romaji-api`, which the user configures in the settings and
/// can add to the same machine as the other services. When the service is off
/// or unset the lyrics simply carry no romaji - there is no second engine that
/// could disagree with the first.
///
/// [convertSong] keeps both the line-level readings and the per-token readings
/// in a persistent song-level cache, so a song is converted once and re-used
/// across switches and app restarts; the service caches by the same key.
/// One conversion request, as the tests see it: the client in production, a
/// deterministic stub in the tests.
typedef RomajiConvertRequest =
    Future<List<String?>> Function({
      required String cacheKey,
      required String songId,
      required String songInfo,
      required bool preferJapanese,
      required List<String> lines,
    });

class RomajiService {
  RomajiService({RomajiCache? cache, RomajiConvertRequest? convert})
    : _songCache = cache ?? RomajiCache(),
      _convertOverride = convert;

  final RomajiCache _songCache;
  final RomajiConvertRequest? _convertOverride;
  final _inFlightSongs = <String, Future<List<RomajiLine?>?>>{};

  /// The last few finished song conversions, kept synchronously.
  ///
  /// The disk cache is async, so switching to a song whose romaji was already
  /// computed still showed one or more frames without it (and a re-timing or a
  /// metadata refresh could even start a full recompute). This small map lets
  /// the lyrics view install the previous result in the same frame.
  final _syncSongs = <String, List<RomajiLine?>>{};
  static const _syncSongsLimit = 8;

  /// Whether the external service is switched on and has a usable server.
  bool get enabled {
    if (_convertOverride != null) {
      return true;
    }
    if (offlineModeNotifier.value) {
      return false;
    }
    if (!romajiSwitchNotifier.value) {
      return false;
    }
    final server = activeRomajiServer;
    return server != null && server.isUsable;
  }

  String _songKey({
    required String songId,
    required List<String> lines,
    required List<List<String>> tokenTexts,
    required String songInfo,
    required bool preferJapanese,
  }) => romajiCacheKey(
    songId: songId,
    contentSignature: romajiContentSignature(lines, tokenTexts),
    infoSignature: romajiSongInfoSignature(songInfo),
    preferJapanese: preferJapanese,
  );

  void _rememberSync(String key, List<RomajiLine?> result) {
    _syncSongs.remove(key);
    _syncSongs[key] = result;
    if (_syncSongs.length > _syncSongsLimit) {
      _syncSongs.remove(_syncSongs.keys.first);
    }
  }

  /// The finished conversion for these inputs, if it is still in memory.
  ///
  /// Synchronous by design: the lyrics view asks for it before falling back to
  /// the async cache, so a switch back to a known song does not blank the
  /// readings for a frame.
  List<RomajiLine?>? peekSong({
    required String songId,
    required List<String> lines,
    List<List<String>> tokenTexts = const [],
    String songInfo = '',
    bool preferJapanese = false,
  }) {
    if (!preferJapanese &&
        !lines.where(isLyricContentLine).any(hasJapaneseKana)) {
      return null;
    }
    return _syncSongs[_songKey(
      songId: songId,
      lines: lines,
      tokenTexts: tokenTexts,
      songInfo: songInfo,
      preferJapanese: preferJapanese,
    )];
  }

  /// The largest song the service accepts in one request: 300 lines, 20000
  /// characters of text. A longer lyric (a concert recording, a spoken track)
  /// is left without readings rather than split into pieces that would arrive
  /// at different times.
  static bool _fitsService(List<String> lines) {
    if (lines.length > 300) {
      return false;
    }
    var total = 0;
    for (final line in lines) {
      total += line.length;
      if (total > 20000) {
        return false;
      }
    }
    return true;
  }

  /// Converts one song on the service, line by line.
  ///
  /// [songId], [songInfo] and the lyric content all take part in the cache key
  /// the service uses: a new lyric file, a re-timing of one word or an updated
  /// title/artist/album tag changes the key and recomputes; an unchanged song
  /// is answered from the service cache without tokenising.
  ///
  /// [tokenTexts] is indexed like [lines]; each inner list is the token text of
  /// a word-timed line (empty for a line-level line). The returned list is
  /// aligned to [lines] and never shorter than it.
  Future<List<RomajiLine?>> convertSong({
    required String songId,
    required List<String> lines,
    List<List<String>> tokenTexts = const [],
    String songInfo = '',
    bool preferJapanese = false,
  }) async {
    final empty = List<RomajiLine?>.filled(lines.length, null);
    if (!enabled) {
      return empty;
    }
    if (!preferJapanese &&
        !lines.where(isLyricContentLine).any(hasJapaneseKana)) {
      return empty;
    }
    if (!_fitsService(lines)) {
      return empty;
    }

    final key = _songKey(
      songId: songId,
      lines: lines,
      tokenTexts: tokenTexts,
      songInfo: songInfo,
      preferJapanese: preferJapanese,
    );

    final sync = _syncSongs[key];
    if (sync != null && sync.length == lines.length) {
      return sync;
    }

    try {
      final cached = await _songCache.get(key);
      if (cached != null && cached.length == lines.length) {
        _rememberSync(key, cached);
        return cached;
      }
    } catch (_) {
      // A broken cache is a cache miss, not a failure.
    }

    final running = _inFlightSongs[key];
    if (running != null) {
      return await running ?? empty;
    }

    final request = _requestSongFromService(
      key: key,
      songId: songId,
      lines: lines,
      songInfo: songInfo,
      preferJapanese: preferJapanese,
    );
    _inFlightSongs[key] = request;
    try {
      final result = await request;
      if (result == null || result.length != lines.length) {
        return empty;
      }
      final filled = <RomajiLine?>[
        for (var i = 0; i < result.length; i++)
          _withDistributedWords(
            result[i],
            i < tokenTexts.length ? tokenTexts[i] : const <String>[],
          ),
      ];
      _rememberSync(key, filled);
      try {
        await _songCache.put(key, songId, filled);
      } catch (_) {
        // Showing the result matters more than persisting it.
      }
      return filled;
    } finally {
      _inFlightSongs.remove(key);
    }
  }

  /// Adds per-token readings to a converted line by splitting its romaji with
  /// the same weight allocator the format fallback uses.
  RomajiLine? _withDistributedWords(RomajiLine? line, List<String> tokenTexts) {
    if (line == null || line.text == null || tokenTexts.length < 2) {
      return line;
    }
    return RomajiLine(
      text: line.text,
      words: distributeRomajiAcrossTokens(line.text, tokenTexts),
    );
  }

  /// Converts one song on the service. Returns null when it failed; the caller
  /// then shows no readings. It deliberately does not fall back to a local
  /// engine - the two engines could disagree from one song to the next.
  Future<List<RomajiLine?>?> _requestSongFromService({
    required String key,
    required String songId,
    required List<String> lines,
    required String songInfo,
    required bool preferJapanese,
  }) async {
    final override = _convertOverride;
    if (override != null) {
      try {
        final linesOut = await override(
          cacheKey: key,
          songId: songId,
          songInfo: songInfo,
          preferJapanese: preferJapanese,
          lines: lines,
        );
        return linesOut.length == lines.length
            ? [
                for (final text in linesOut)
                  text == null ? null : RomajiLine(text: text),
              ]
            : null;
      } catch (_) {
        return null;
      }
    }
    final server = activeRomajiServer;
    if (server == null) {
      return null;
    }
    try {
      final result = await RomajiApiClient(server).convert(
        cacheKey: key,
        songId: songId,
        songInfo: songInfo,
        preferJapanese: preferJapanese,
        lines: lines,
      );
      if (result.length != lines.length) {
        return null;
      }
      return [
        for (final text in result) text == null ? null : RomajiLine(text: text),
      ];
    } catch (_) {
      // Unreachable, a refused key or an engine that is still loading: the
      // lyrics stay without readings.
      return null;
    }
  }
}

final romajiService = RomajiService();
