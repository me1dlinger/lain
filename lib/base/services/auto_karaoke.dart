import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/lyrics_display_settings.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/lyric_list_view.dart' show updateLyricsNotifier;

/// Bump whenever the synthesis or the disk format changes; old cache entries
/// are then ignored and rewritten.
const int autoKaraokeCacheVersion = 2;

/// One synthesized word/character of a line.
class AutoKaraokeToken {
  const AutoKaraokeToken({
    required this.text,
    required this.startMs,
    required this.endMs,
  });

  final String text;
  final int startMs;
  final int endMs;

  Map<String, dynamic> toJson() => {'t': text, 's': startMs, 'e': endMs};

  static AutoKaraokeToken? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final text = raw['t'];
    final start = raw['s'];
    final end = raw['e'];
    if (text is! String || start is! num || end is! num) {
      return null;
    }
    return AutoKaraokeToken(
      text: text,
      startMs: start.toInt(),
      endMs: end.toInt(),
    );
  }
}

final _cjk = RegExp(r'[\u4e00-\u9fa5\u3040-\u30ff\uac00-\ud7af]');
final _punctuation = RegExp(r'[，。！？、：；「」『』（）【】《》〕｝)\]!?,.;:]');

List<String> _graphemes(String text) => [
  for (final rune in text.runes) String.fromCharCode(rune),
];

/// Splits [text] into timed tokens and spreads [start]..[end] over them.
///
/// The reference behaviour is folia-major's `buildTimedWords`
/// (utils/lyrics/estimatedLineTiming.ts): a line-synced lyric without real
/// word timings gets one token per CJK grapheme (punctuation is a token with
/// zero weight), one token per whitespace-separated word otherwise, spread over
/// 90% of the line's duration with a 50ms floor, scaled back when the result
/// would overrun the line.
List<AutoKaraokeToken> synthesizeTokensForLine(
  String text,
  Duration start,
  Duration end,
) {
  final durationMs = (end - start).inMilliseconds;
  final safeDuration = durationMs < 100 ? 100 : durationMs;

  // Whitespace is part of the lyric text and has to survive into the tokens:
  // KaraokeText paints the tokens, not line.text, so a plain split used to glue
  // English words together. Each whitespace run is glued to the end of the
  // token before it (zero weight, so it adds no duration); a leading run goes
  // onto the first token.
  final chunks = <({String text, String trailing})>[];
  var leading = '';
  var cursor = 0;
  for (final match in RegExp(r'\s+').allMatches(text)) {
    if (match.start > cursor) {
      chunks.add((
        text: text.substring(cursor, match.start),
        trailing: match.group(0)!,
      ));
      cursor = match.end;
    } else if (chunks.isEmpty) {
      leading = '$leading${match.group(0)!}';
      cursor = match.end;
    } else {
      final last = chunks.removeLast();
      chunks.add((text: last.text, trailing: '${last.trailing}${match.group(0)!}'));
      cursor = match.end;
    }
  }
  if (cursor < text.length) {
    chunks.add((text: text.substring(cursor), trailing: ''));
  }

  final parts = <({String text, double weight})>[];

  for (var ci = 0; ci < chunks.length; ci++) {
    final chunk = chunks[ci];
    final token = chunk.text;
    final startIndex = parts.length;
    if (_cjk.hasMatch(token)) {
      for (final char in _graphemes(token)) {
        final weight = _punctuation.hasMatch(char) ? 0.0 : 1.0;
        parts.add((text: char, weight: weight));
      }
    } else {
      parts.add((text: token, weight: 1.0 + token.length * 0.15));
    }
    if (parts.length > startIndex) {
      if (ci == 0 && leading.isNotEmpty) {
        // Whitespace at the very start belongs before the first glyph, not
        // glued behind it.
        final first = parts[startIndex];
        parts[startIndex] = (
          text: '$leading${first.text}',
          weight: first.weight,
        );
        leading = '';
      }
      if (chunk.trailing.isNotEmpty) {
        final last = parts.removeLast();
        parts.add((text: '${last.text}${chunk.trailing}', weight: last.weight));
      }
    }
  }

  if (parts.isEmpty) {
    return const [];
  }

  var totalWeight = parts.fold<double>(0, (sum, part) => sum + part.weight);
  if (totalWeight <= 0) {
    totalWeight = 1;
  }

  final activeMs = safeDuration * 0.9;
  final msPerWeight = activeMs / totalWeight;
  var cursorMs = start.inMilliseconds.toDouble();
  final result = <AutoKaraokeToken>[];

  for (final part in parts) {
    final wordMs = part.weight * msPerWeight;
    final finalMs = wordMs < 50 ? 50.0 : wordMs;
    result.add(
      AutoKaraokeToken(
        text: part.text,
        startMs: cursorMs.round(),
        endMs: (cursorMs + finalMs).round(),
      ),
    );
    cursorMs += part.weight > 0 ? wordMs : 50;
  }

  // A long tail (many zero-weight tokens) may push the last token past the
  // line; scale everything back so the line never bleeds into the next one.
  final last = result.last;
  final endMs = start.inMilliseconds + safeDuration;
  if (last.endMs > endMs) {
    final span = last.endMs - start.inMilliseconds;
    final scale = span <= 0 ? 1.0 : safeDuration / span;
    final startMs = start.inMilliseconds;
    for (var i = 0; i < result.length; i++) {
      final token = result[i];
      result[i] = AutoKaraokeToken(
        text: token.text,
        startMs: startMs + ((token.startMs - startMs) * scale).round(),
        endMs: startMs + ((token.endMs - startMs) * scale).round(),
      );
    }
  }
  return result;
}

/// End of a line-synced lyric line, estimated from the next line's start.
///
/// A long instrumental gap would otherwise give the line an enormous sweep, so
/// a reading time (half a second per character) plus two seconds caps it, as in
/// folia-major's `estimateLrcLineEndTime`.
Duration estimateAutoLineEnd(
  String text,
  Duration start,
  Duration? nextStart,
) {
  var durationMs = nextStart == null
      ? 5000
      : (nextStart - start).inMilliseconds;
  if (durationMs < 0) {
    durationMs = 0;
  }
  final readingMs = text.length * 500;
  final capMs = readingMs + 2000;
  if (durationMs > capMs && durationMs > 5000) {
    durationMs = durationMs < capMs ? durationMs : capMs;
  }
  return start + Duration(milliseconds: durationMs);
}

/// Synthesized tokens for every line, in line order.
List<List<AutoKaraokeToken>> synthesizeLyricsTokens(List<LyricLine> lines) {
  final result = <List<AutoKaraokeToken>>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final nextStart = i + 1 < lines.length ? lines[i + 1].start : null;
    final end = estimateAutoLineEnd(line.text, line.start, nextStart);
    result.add(synthesizeTokensForLine(line.text, line.start, end));
  }
  return result;
}

/// Writes the synthesized tokens onto [parsed] in place.
///
/// Real word timings (a parsed TTML or Enhanced LRC) are never touched: the
/// caller only invokes this for line-synced text.
void applyAutoKaraokeTokens(
  ParsedLyrics parsed,
  List<List<AutoKaraokeToken>> tokens,
) {
  for (var i = 0; i < parsed.lines.length && i < tokens.length; i++) {
    final line = parsed.lines[i];
    final lineTokens = tokens[i];
    if (lineTokens.length < 2) {
      continue;
    }
    line.tokens
      ..clear()
      ..addAll(
        [
          for (final token in lineTokens)
            LyricToken(
              Duration(milliseconds: token.startMs),
              token.text,
              Duration(milliseconds: token.endMs),
            ),
        ],
      );
    line.autoTimed = true;
  }
  parsed.isKaraoke = parsed.lines.any(
    (line) => line.tokens.length > 1 && line.autoTimed,
  );
}

/// Lyrics signature for the cache key: line text and start time, the same
/// identity the segmentation record uses upstream. Any lyric edit/change makes
/// a new key, so an old split can never land on different lyrics.
String autoKaraokeLyricsSignature(List<LyricLine> lines) {
  final buffer = StringBuffer();
  for (final line in lines) {
    buffer
      ..write(line.start.inMilliseconds)
      ..write('|')
      ..write(line.text)
      ..write('\n');
  }
  return buffer.toString();
}

/// The cache key of one song's synthesized timing.
///
/// Deliberately namespaced (`auto-karaoke`) and separate from every other lyric
/// cache: a real TTML file must keep its own timings even when the auto switch
/// is on, and the two must never read or overwrite each other's entries.
String autoKaraokeKey({
  required String songId,
  required List<String> lineTexts,
  required List<int> lineStartsMs,
  required String songInfo,
  int version = autoKaraokeCacheVersion,
}) {
  final lyrics = StringBuffer();
  for (var i = 0; i < lineTexts.length; i++) {
    lyrics
      ..write(lineStartsMs.length > i ? lineStartsMs[i] : 0)
      ..write('|')
      ..write(lineTexts[i])
      ..write('\n');
  }
  return 'auto-karaoke:$version:'
      '${sha256.convert(utf8.encode('$songId|$songInfo|$lyrics')).toString()}';
}

class _AutoKaraokeCacheEntry {
  _AutoKaraokeCacheEntry({
    required this.songId,
    required this.lines,
    required this.usedAt,
  });

  final String songId;
  final List<List<AutoKaraokeToken>> lines;
  final int usedAt;
}

/// Synthesized-timing cache: in-memory LRU over a bounded JSON file.
///
/// Separate file and key namespace from the romaji cache and from the TTML
/// sidecars: switching the auto switch off/on cannot disturb a TTML lyric, and
/// the file can be deleted safely at any time.
class AutoKaraokeCache {
  AutoKaraokeCache({
    this.maxSongs = 200,
    this.maxMemoryEntries = 8,
    String? filePath,
    this.saveDelay = const Duration(seconds: 2),
  }) : _filePath = filePath;

  final int maxSongs;
  final int maxMemoryEntries;
  final Duration saveDelay;
  final String? _filePath;

  final _memory = <String, _AutoKaraokeCacheEntry>{};
  final _disk = <String, _AutoKaraokeCacheEntry>{};
  File? _file;
  bool _loaded = false;
  bool _dirty = false;
  Future<void>? _loading;
  Timer? _saveTimer;
  int _clock = 0;

  String get _path => _filePath ?? '${appSupportDir.path}/auto_karaoke_cache.json';

  File get _cacheFile => _file ??= File(_path);

  int _nextUsedAt() {
    final now = DateTime.now().microsecondsSinceEpoch;
    _clock = now > _clock ? now : _clock + 1;
    return _clock;
  }

  Future<void> ensureLoaded() => _loaded ? Future.value() : (_loading ??= _load());

  Future<void> _load() async {
    try {
      final file = _cacheFile;
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map && raw['version'] == autoKaraokeCacheVersion) {
          final entries = raw['entries'];
          if (entries is Map) {
            final fallbackUsed = _nextUsedAt();
            for (final entry in entries.entries) {
              final key = entry.key;
              final value = entry.value;
              if (key is! String || value is! Map) {
                continue;
              }
              final songId = value['songId'];
              final rawLines = value['lines'];
              final used = value['used'];
              if (songId is! String || rawLines is! List) {
                continue;
              }
              final lines = <List<AutoKaraokeToken>>[];
              for (final rawLine in rawLines) {
                final line = <AutoKaraokeToken>[];
                if (rawLine is List) {
                  for (final rawToken in rawLine) {
                    final token = AutoKaraokeToken.fromJson(rawToken);
                    if (token != null) {
                      line.add(token);
                    }
                  }
                }
                lines.add(line);
              }
              _disk[key] = _AutoKaraokeCacheEntry(
                songId: songId,
                lines: lines,
                usedAt: used is int ? used : fallbackUsed,
              );
            }
          }
        }
      }
    } catch (_) {
      // A missing or corrupt cache is just an empty cache.
    } finally {
      _loaded = true;
    }
  }

  Future<List<List<AutoKaraokeToken>>?> get(String key) async {
    await ensureLoaded();
    final entry = _memory[key] ?? _disk[key];
    if (entry == null) {
      return null;
    }
    _memory
      ..remove(key)
      ..[key] = entry;
    return entry.lines;
  }

  Future<void> put(
    String key,
    String songId,
    List<List<AutoKaraokeToken>> lines,
  ) async {
    await ensureLoaded();
    final entry = _AutoKaraokeCacheEntry(
      songId: songId,
      lines: lines,
      usedAt: _nextUsedAt(),
    );
    _disk.removeWhere((k, v) => k != key && v.songId == songId);
    _memory.removeWhere((k, v) => k != key && v.songId == songId);
    _disk[key] = entry;
    _memory
      ..remove(key)
      ..[key] = entry;
    while (_memory.length > maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
    if (_disk.length > maxSongs) {
      final oldest = _disk.entries.toList()
        ..sort((a, b) => a.value.usedAt.compareTo(b.value.usedAt));
      for (final entry in oldest.take(_disk.length - maxSongs)) {
        _disk.remove(entry.key);
      }
      _memory.removeWhere((k, _) => !_disk.containsKey(k));
    }
    _dirty = true;
    _saveTimer?.cancel();
    if (saveDelay <= Duration.zero) {
      await flush();
    } else {
      _saveTimer = Timer(saveDelay, () => unawaited(flush()));
    }
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!_dirty) {
      return;
    }
    _dirty = false;
    try {
      final entries = <String, Object?>{};
      for (final entry in _disk.entries) {
        entries[entry.key] = {
          'songId': entry.value.songId,
          'used': entry.value.usedAt,
          'lines': [
            for (final line in entry.value.lines)
              [for (final token in line) token.toJson()],
          ],
        };
      }
      final file = _cacheFile;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({'version': autoKaraokeCacheVersion, 'entries': entries}),
        flush: true,
      );
    } catch (_) {
      // Best effort; the next run computes again.
    }
  }

  void dispose() {
    _saveTimer?.cancel();
    unawaited(flush());
  }
}

/// Applies synthesized timing to one song when the switch is on and the song
/// has no real word-level lyric.
class AutoKaraokeService {
  AutoKaraokeService({AutoKaraokeCache? cache})
    : cache = cache ?? AutoKaraokeCache();

  final AutoKaraokeCache cache;

  Future<bool> decorate(MyAudioMetadata song) async {
    if (!lyricsAutoKaraokeNotifier.value) {
      return false;
    }
    final parsed = song.parsedLyrics;
    if (parsed == null || parsed.isKaraoke || parsed.lines.isEmpty) {
      return false;
    }
    if (parsed.lines.every((line) => line.text.trim().isEmpty)) {
      return false;
    }
    // Plain text with no timestamps at all is not line-synced; synthesizing a
    // sweep over nothing would only invent timing.
    if (parsed.lines.every((line) => line.start == Duration.zero)) {
      return false;
    }
    final key = autoKaraokeKey(
      songId: song.id,
      lineTexts: [for (final line in parsed.lines) line.text],
      lineStartsMs: [
        for (final line in parsed.lines) line.start.inMilliseconds,
      ],
      songInfo: '${getTitle(song)}|${getArtist(song)}|${getAlbum(song)}',
    );
    final cached = await cache.get(key);
    if (cached != null && cached.length == parsed.lines.length) {
      applyAutoKaraokeTokens(parsed, cached);
      return true;
    }
    final tokens = synthesizeLyricsTokens(parsed.lines);
    await cache.put(key, song.id, tokens);
    applyAutoKaraokeTokens(parsed, tokens);
    return true;
  }
}

final autoKaraokeService = AutoKaraokeService();

/// Re-reads the current song's lyrics after the auto switch changed, so turning
/// it on shows the word-level sweep at once and turning it off restores the
/// plain line-level lyric.
Future<void> refreshAutoKaraokeForCurrentSong() async {
  final song = currentSongNotifier.value;
  if (song == null) {
    return;
  }
  song.parsedLyrics = null;
  await setParsedLyrics(song);
  updateLyricsNotifier.value++;
  audioHandler.refreshServiceMediaItem(force: true);
}
