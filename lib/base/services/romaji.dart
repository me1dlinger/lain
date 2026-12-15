import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:kuroshiro/kuroshiro.dart';
import 'package:lain/base/data/romaji_setting.dart';
import 'package:lain/base/services/romaji_cache.dart';
import 'package:lain/base/services/romaji_api_client.dart';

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

/// Normalises invisible padding that lyric providers sometimes inject around
/// a line. A zero-width or non-breaking space can make Kuroshiro reject an
/// otherwise ordinary line, which used to leave the original Japanese text
/// mixed into the romaji output.
String sanitizeRomajiText(String text) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final invisible =
        rune < 0x20 ||
        rune == 0x7f ||
        (rune >= 0x200b && rune <= 0x200f) ||
        (rune >= 0x202a && rune <= 0x202e) ||
        rune == 0x2060 ||
        rune == 0xfeff ||
        rune == 0x00a0 ||
        rune == 0x3000;
    buffer.write(invisible ? ' ' : String.fromCharCode(rune));
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool containsJapaneseScript(String text) =>
    _japaneseScriptPattern.hasMatch(text);

/// Lyrics sometimes carry inline readings such as `運命(さだめ)`. Use the
/// reading for romaji instead of asking the tokeniser to guess an unusual
/// kanji compound; this also avoids parser failures on the parentheses.
String normalizeAnnotatedReading(String text) {
  final pattern = RegExp(r'([㐀-鿿々]+)[（(]([぀-ヿー]+)[）)]');
  return text.replaceAllMapped(pattern, (match) => match.group(2)!);
}

/// Kuroshiro's spaced mode separates tokens with several spaces around
/// non-Japanese words; a lyric line reads better with single spaces.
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
/// This is the fallback for tokens whose own conversion failed: Japanese
/// tokenisers are context-sensitive, so a single kanji converted alone can be
/// wrong or fail outright, while the whole-line conversion is reliable. Tokens
/// without any Japanese character (punctuation, latin words) receive null.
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

/// Generates romaji for lyric lines on a background isolate.
///
/// The Japanese tokeniser needs its dictionary loaded once (hundreds of
/// milliseconds, tens of megabytes); keeping a worker alive across songs
/// means only the first request pays that cost. Results are cached by the
/// lyric text, so switching back to a song is immediate. Any failure yields
/// `null` entries - the lyrics page simply keeps showing the original lines.
///
/// [convertSong] additionally produces per-token readings for word-timed
/// lyrics and keeps both levels in a persistent song-level cache, so a song is
/// converted once and re-used across switches and app restarts.
class RomajiService {
  RomajiService({RomajiCache? cache}) : _songCache = cache ?? RomajiCache();

  Isolate? _isolate;
  ReceivePort? _replies;
  SendPort? _requests;
  Future<void>? _starting;
  int _nextId = 1;
  final _pending = <int, Completer<List<String?>?>>{};
  final _pendingSongs = <int, Completer<List<RomajiLine?>?>>{};
  final _cache = <String, List<String?>>{};
  final _inFlight = <String, Future<List<String?>?>>{};
  final RomajiCache _songCache;
  final _inFlightSongs = <String, Future<List<RomajiLine?>?>>{};

  /// The last few finished song conversions, kept synchronously.
  ///
  /// The disk cache is async, so switching to a song whose romaji was already
  /// computed still showed one or more frames without it (and a re-timing or a
  /// metadata refresh could even start a full recompute). This small map lets
  /// the lyrics view install the previous result in the same frame.
  final _syncSongs = <String, List<RomajiLine?>>{};
  static const _syncSongsLimit = 8;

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

  static const _cacheLimit = 8;
  static const _requestTimeout = Duration(seconds: 20);

  Future<List<String?>> convertLines(
    List<String> lines, {
    bool preferJapanese = false,
  }) async {
    final empty = List<String?>.filled(lines.length, null);
    if (!preferJapanese &&
        !lines.where(isLyricContentLine).any(hasJapaneseKana)) {
      return empty;
    }

    final key = md5
        .convert(utf8.encode('${lines.join('\u0000')}|$preferJapanese'))
        .toString();
    final cached = _cache[key];
    if (cached != null) {
      return cached;
    }

    final running = _inFlight[key];
    if (running != null) {
      return await running ?? empty;
    }

    final request = _request(lines, preferJapanese);
    _inFlight[key] = request;
    try {
      final result = await request;
      if (result == null) {
        return empty;
      }
      _cache[key] = result;
      if (_cache.length > _cacheLimit) {
        _cache.remove(_cache.keys.first);
      }
      return result;
    } finally {
      _inFlight.remove(key);
    }
  }

  /// Generates the romaji of one song, with per-token readings for word-timed
  /// lines, and keeps the result in the persistent song cache.
  ///
  /// [songId], [songInfo] and the lyric content all take part in the cache key:
  /// a new lyric file, a re-timing of one word or an updated title/artist/album
  /// tag changes the key and recomputes; an unchanged song is served from
  /// memory or disk without touching the tokeniser.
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
    if (!preferJapanese &&
        !lines.where(isLyricContentLine).any(hasJapaneseKana)) {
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

    // Convert each line once and split the line's romaji across its tokens by
    // Japanese weight. Converting every token individually made the worker do
    // hundreds of Kuroshiro calls for one word-timed lyric - slow enough that
    // the 20s request timeout hit and the readings never appeared at all.
    //
    // When the romaji service is configured the app's own engine is silenced:
    // the service tokenises the song (with the same dictionary) and the result
    // is cached here as well. A service failure means no readings rather than a
    // silent switch back to the local engine - the two engines could disagree
    // from one song to the next.
    final client = _serviceClient();
    final request = client != null && _fitsService(lines)
        ? _requestSongFromService(
            client: client,
            key: key,
            songId: songId,
            lines: lines,
            tokenTexts: tokenTexts,
            songInfo: songInfo,
            preferJapanese: preferJapanese,
          )
        : _requestSong(lines, const [], preferJapanese);
    _inFlightSongs[key] = request;
    try {
      final result = await request;
      if (result == null) {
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

  /// The external service when it is switched on and has a usable server.
  RomajiApiClient? _serviceClient() {
    if (!romajiSwitchNotifier.value) {
      return null;
    }
    final server = activeRomajiServer;
    if (server == null || !server.isUsable) {
      return null;
    }
    return RomajiApiClient(server);
  }

  /// The largest song the service accepts in one request: 300 lines, 20000
  /// characters of text. A longer lyric (a whole concert, a spoken track) is
  /// rare enough that the local engine can still handle it.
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

  /// Converts one song on the service. Returns null when the service failed,
  /// which the caller renders as "no readings" - it must not fall back to the
  /// local engine while the service is the configured source.
  Future<List<RomajiLine?>?> _requestSongFromService({
    required RomajiApiClient client,
    required String key,
    required String songId,
    required List<String> lines,
    required List<List<String>> tokenTexts,
    required String songInfo,
    required bool preferJapanese,
  }) async {
    if (!_fitsService(lines)) {
      return null;
    }
    try {
      final result = await client.convert(
        cacheKey: key,
        songId: songId,
        songInfo: songInfo,
        preferJapanese: preferJapanese,
        lines: lines,
        tokenTexts: tokenTexts,
      );
      if (result.length != lines.length) {
        return null;
      }
      return [
        for (final text in result) text == null ? null : RomajiLine(text: text),
      ];
    } catch (_) {
      // Unreachable, a refused key or an engine that is still loading: the
      // lyrics stay without readings instead of computing them on the phone.
      return null;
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

  Future<List<RomajiLine?>?> _requestSong(
    List<String> lines,
    List<List<String>> tokenTexts,
    bool preferJapanese,
  ) async {
    try {
      await _ensureWorker();
      final id = _nextId++;
      final completer = Completer<List<RomajiLine?>?>();
      _pendingSongs[id] = completer;
      _requests!.send([id, lines, preferJapanese, tokenTexts]);
      return await completer.future.timeout(_requestTimeout);
    } catch (_) {
      _shutdown();
      return null;
    }
  }

  Future<List<String?>?> _request(
    List<String> lines,
    bool preferJapanese,
  ) async {
    try {
      await _ensureWorker();
      final id = _nextId++;
      final completer = Completer<List<String?>?>();
      _pending[id] = completer;
      _requests!.send([id, lines, preferJapanese]);
      return await completer.future.timeout(_requestTimeout);
    } catch (_) {
      _shutdown();
      return null;
    }
  }

  Future<void> _ensureWorker() {
    if (_requests != null) {
      return Future.value();
    }
    return _starting ??= _startWorker();
  }

  Future<void> _startWorker() async {
    final replies = ReceivePort();
    final ready = Completer<SendPort>();
    replies.listen((message) {
      if (message is SendPort) {
        if (!ready.isCompleted) {
          ready.complete(message);
        }
        return;
      }
      _handleReply(message);
    });

    try {
      _isolate = await Isolate.spawn(
        _romajiWorkerMain,
        replies.sendPort,
        debugName: 'lyrics-romaji',
      );
      _replies = replies;
      _requests = await ready.future.timeout(_requestTimeout);
    } catch (_) {
      replies.close();
      _shutdown();
      rethrow;
    } finally {
      _starting = null;
    }
  }

  void _handleReply(Object? message) {
    if (message is! List || message.length != 3) {
      return;
    }
    final id = message[0];
    if (id is! int) {
      return;
    }
    final result = message[1];
    final lineCompleter = _pending.remove(id);
    if (lineCompleter != null) {
      lineCompleter.complete(
        result is List
            ? [for (final value in result) value is String ? value : null]
            : null,
      );
      return;
    }
    final songCompleter = _pendingSongs.remove(id);
    if (songCompleter != null) {
      songCompleter.complete(_parseSongResult(result));
    }
  }

  List<RomajiLine?>? _parseSongResult(Object? result) {
    if (result is! List) {
      return null;
    }
    return [
      for (final value in result)
        if (value is List && value.length == 2)
          RomajiLine(
            text: value[0] is String ? value[0] as String : null,
            words: value[1] is List
                ? [
                    for (final word in value[1] as List)
                      word is String ? word : null,
                  ]
                : const [],
          )
        else
          null,
    ];
  }

  void _shutdown() {
    _requests = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _replies?.close();
    _replies = null;
    _starting = null;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    }
    _pending.clear();
    for (final completer in _pendingSongs.values) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    }
    _pendingSongs.clear();
  }

  void dispose() => _shutdown();
}

/// Converts one line with a per-token fallback. Kuroshiro occasionally
/// throws on one rare kanji; splitting the line keeps the rest readable
/// instead of losing the whole song to that one character.
Future<String?> _convertLine(Kuroshiro kuroshiro, String raw) async {
  final text = normalizeAnnotatedReading(sanitizeRomajiText(raw));

  Future<String?> convert(String value) async {
    try {
      final converted = await kuroshiro.convert(
        value,
        to: ConvertTo.romaji,
        mode: ConvertMode.spaced,
      );
      final normalized = normalizeRomajiSpacing(converted);
      // Never publish a half-converted line. Some tokenisers leave rare kanji
      // untouched; mixing Japanese and romaji in one line is worse than
      // showing no pronunciation for that line.
      if (normalized.isEmpty || containsJapaneseScript(normalized)) {
        return null;
      }
      return normalized;
    } catch (_) {
      return null;
    }
  }

  final whole = await convert(text);
  if (whole != null) {
    return whole;
  }

  final parts = text.split(RegExp(r'\s+')).where((part) => part.isNotEmpty);
  final converted = <String>[];
  for (final part in parts) {
    final value = await convert(part);
    if (value == null) {
      return null;
    }
    converted.add(value);
  }
  return converted.isEmpty ? null : normalizeRomajiSpacing(converted.join(' '));
}

/// Worker entry point. It receives `[id, lines]`, keeps its own Kuroshiro
/// instance alive between requests and answers on [reply] with
/// `[id, result, error]`.
Future<void> _romajiWorkerMain(SendPort reply) async {
  final inbound = ReceivePort();
  reply.send(inbound.sendPort);

  Kuroshiro? kuroshiro;
  await for (final message in inbound) {
    if (message is! List || message.length < 2 || message.length > 4) {
      continue;
    }
    final id = message[0];
    final rawLines = message[1];
    if (id is! int || rawLines is! List) {
      continue;
    }
    // Old callers send [id, lines] or [id, lines, preferJapanese]; the song
    // request adds the per-line token texts as a fourth element.
    final preferJapanese = message.length >= 3 && message[2] == true;
    final songMode = message.length == 4;
    if (songMode && message[3] is! List) {
      continue;
    }

    try {
      kuroshiro ??= await Kuroshiro().init();
      final texts = rawLines.whereType<String>().toList();
      // Detect the song once, not each line: a Japanese lyric often has
      // kanji-only lines between kana lines. Per-line detection dropped those
      // lines and made romaji look intermittent.
      final songIsJapanese =
          preferJapanese ||
          texts.where(isLyricContentLine).any(hasJapaneseKana);
      bool shouldRomanise(String raw) =>
          isLyricContentLine(raw) &&
          (hasJapaneseKana(raw) || (songIsJapanese && hasCjkIdeographs(raw)));

      if (!songMode) {
        final result = <String?>[];
        for (final raw in texts) {
          result.add(
            shouldRomanise(raw) ? await _convertLine(kuroshiro, raw) : null,
          );
        }
        reply.send([id, result, null]);
        continue;
      }

      final tokenRows = message[3] as List;
      final result = <List<Object?>?>[];
      for (var i = 0; i < texts.length; i++) {
        final raw = texts[i];
        if (!shouldRomanise(raw)) {
          result.add(null);
          continue;
        }
        final lineRomaji = await _convertLine(kuroshiro, raw);

        final rawTokens = i < tokenRows.length && tokenRows[i] is List
            ? [
                for (final token in tokenRows[i] as List)
                  if (token is String) token,
              ]
            : const <String>[];
        var words = const <String?>[];
        if (rawTokens.length > 1) {
          final tokenRomaji = <String?>[];
          for (final token in rawTokens) {
            tokenRomaji.add(
              shouldRomanise(token)
                  ? await _convertLine(kuroshiro, token)
                  : null,
            );
          }
          // A token keeps its own reading when it has one; the rest of the
          // line is apportioned over the remaining tokens.
          words = mergeRomajiWords(
            tokenTexts: rawTokens,
            tokenRomaji: tokenRomaji,
            lineRomaji: lineRomaji,
          );
        }
        result.add([lineRomaji, words]);
      }
      reply.send([id, result, null]);
    } catch (error) {
      reply.send([id, null, error.toString()]);
    }
  }
}

final romajiService = RomajiService();
