import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:charset/charset.dart';
import 'package:xml/xml.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/webdav_client.dart';
import 'package:lain/base/services/auto_karaoke.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/lrc_time.dart';

class LyricToken {
  final Duration start;
  final String text;
  Duration? end;

  LyricToken(this.start, this.text, [this.end]);

  Map<String, dynamic> toMap() {
    return {
      'start': start.inMilliseconds,
      'end': end?.inMilliseconds,
      'text': text,
    };
  }

  factory LyricToken.fromMap(Map raw) {
    final map = Map<String, dynamic>.from(raw);

    return LyricToken(
      Duration(milliseconds: map['start'] as int),
      map['text'] as String,
      map['end'] != null ? Duration(milliseconds: map['end'] as int) : null,
    );
  }
}

class LyricLine {
  final Duration start;
  final String text;
  final List<LyricToken> tokens;

  List<String> translates = [];

  /// True when [tokens] were synthesized from a line-synced lyric instead of
  /// coming from a real TTML / Enhanced LRC word timing.
  bool autoTimed = false;

  /// The romanisation the TTML itself carries (`ttm:role="x-roman"`), if any.
  /// When present it is displayed as-is and no romaji is computed or cached.
  String? romanization;

  LyricLine(this.start, this.text, this.tokens);

  Map<String, dynamic> toMap() {
    return {
      'start': start.inMilliseconds,
      'text': text,
      'tokens': tokens.map((t) => t.toMap()).toList(),
      'translates': translates,
      'autoTimed': autoTimed,
      'romanization': romanization,
    };
  }

  factory LyricLine.fromMap(Map raw) {
    final map = Map<String, dynamic>.from(raw);
    final lyricLine = LyricLine(
      Duration(milliseconds: map['start'] as int),
      map['text'] as String,
      (map['tokens'] as List).map((e) => LyricToken.fromMap(e as Map)).toList(),
    );
    lyricLine.translates = List<String>.from(map['translates']);
    lyricLine.autoTimed = map['autoTimed'] as bool? ?? false;
    lyricLine.romanization = map['romanization'] as String?;
    return lyricLine;
  }
}

/// Bumped whenever a song's [MyAudioMetadata.parsedLyrics] is (re)assigned.
///
/// The player opens as soon as the user taps, which for streamed sources can
/// be before the lyric fetch has finished; views listening here fill in the
/// lines when they land instead of building against a null.
final lyricsRevisionNotifier = ValueNotifier<int>(0);

class ParsedLyrics {
  bool isKaraoke = false;
  List<LyricLine> lines = [];
}

Duration parseTime(RegExpMatch m) => parseLrcTimestamp(m);

/// Whether [text] starts like a TTML document (`<tt>` or prefixed `<tt:tt>`),
/// skipping an optional XML declaration and byte-order mark.
bool looksLikeTtml(String text) {
  var trimmed = text.trimLeft().replaceFirst(RegExp(r'^\uFEFF'), '');
  if (trimmed.startsWith('<?xml')) {
    final declarationEnd = trimmed.indexOf('?>');
    if (declarationEnd == -1) {
      return false;
    }
    trimmed = trimmed.substring(declarationEnd + 2).trimLeft();
  }
  if (!trimmed.startsWith('<')) {
    return false;
  }
  return RegExp(r'^<\s*(?:[\w.-]+:)?tt[\s>]').hasMatch(trimmed);
}

/// Parses a TTML `begin`/`end` attribute value: clock times
/// (`HH:MM:SS.fff` / `MM:SS.fff`) and offset times (`1.5s`, `1230ms`,
/// `2m`, `1h`). Returns null for unsupported or malformed values.
Duration? parseTtmlTime(String raw) {
  final s = raw.trim();

  final offsetMatch = RegExp(r'^(\d+(?:\.\d+)?)(ms|s|m|h)?$').firstMatch(s);
  if (offsetMatch != null) {
    final value = double.parse(offsetMatch.group(1)!);
    return switch (offsetMatch.group(2)) {
      'ms' => Duration(milliseconds: value.round()),
      'm' => Duration(
        microseconds: (value * Duration.microsecondsPerMinute).round(),
      ),
      'h' => Duration(
        microseconds: (value * Duration.microsecondsPerHour).round(),
      ),
      _ => Duration(
        microseconds: (value * Duration.microsecondsPerSecond).round(),
      ),
    };
  }

  final clockMatch = RegExp(
    r'^(\d+):(\d+)(?::(\d+))?(?:\.(\d+))?$',
  ).firstMatch(s);
  if (clockMatch == null) {
    return null;
  }

  final hasHours = clockMatch.group(3) != null;
  final hours = hasHours ? int.parse(clockMatch.group(1)!) : 0;
  final minutes = hasHours
      ? int.parse(clockMatch.group(2)!)
      : int.parse(clockMatch.group(1)!);
  final seconds = hasHours
      ? int.parse(clockMatch.group(3)!)
      : int.parse(clockMatch.group(2)!);
  final milliseconds = int.parse(
    (clockMatch.group(4) ?? '').padRight(3, '0').substring(0, 3),
  );

  return Duration(
    hours: hours,
    minutes: minutes,
    seconds: seconds,
    milliseconds: milliseconds,
  );
}

String _normalizeWhitespace(String text) {
  return text.replaceAll(RegExp(r'\s+'), ' ');
}

/// The TTML metadata namespace, where `ttm:role` lives.
const _ttmNamespace = 'http://www.w3.org/ns/ttml#metadata';

/// The `ttm:role` of [element] (`x-translation`, `x-roman`, ...), or null.
String? _ttmRole(XmlElement element) =>
    element.getAttribute('role', namespaceUri: _ttmNamespace) ??
    element.getAttribute('ttm:role');

/// Whether [element] carries content that is not part of the sung line: an
/// inline translation or a romanisation. Their text must not reach `line.text`
/// or the word tokens, or the line would contain the translation twice.
bool _isMetaSpan(XmlElement element) {
  final role = _ttmRole(element);
  return role == 'x-translation' || role == 'x-roman';
}

/// Whether [node] is inside a meta span (translation / romanisation).
bool _insideMetaSpan(XmlNode node) {
  XmlNode? current = node.parent;
  while (current != null) {
    if (current is XmlElement && _isMetaSpan(current)) {
      return true;
    }
    current = current.parent;
  }
  return false;
}

/// Text content of [element] with `<br/>` turned into a space — innerText
/// alone would fuse the words around it.
///
/// [includeMeta] keeps the text of translation/romanisation spans, which is
/// only wanted when the element itself is such a span.
String _elementText(XmlElement element, {bool includeMeta = false}) {
  final buffer = StringBuffer();
  for (final node in element.descendants) {
    if (node is XmlText) {
      if (!includeMeta && _insideMetaSpan(node)) {
        continue;
      }
      buffer.write(node.value);
    } else if (node is XmlElement && node.name.local == 'br') {
      buffer.write(' ');
    }
  }
  return buffer.toString();
}

/// The inline translations of [paragraph] (`ttm:role="x-translation"`), in
/// document order. A translation span normally has no timing of its own: it
/// belongs to the whole line.
List<String> _translationsOf(XmlElement paragraph) {
  final translations = <String>[];
  for (final span in paragraph.descendants.whereType<XmlElement>()) {
    if (_ttmRole(span) != 'x-translation') {
      continue;
    }
    final text = _normalizeWhitespace(_elementText(span, includeMeta: true)).trim();
    if (text.isNotEmpty) {
      translations.add(text);
    }
  }
  return translations;
}

/// The inline romanisation of [paragraph] (`ttm:role="x-roman"`), joined in
/// document order. AMLL files put one span per line; other producers may split
/// it, so the pieces are joined with a space.
List<String> _romanizationsOf(XmlElement paragraph) {
  final pieces = <String>[];
  for (final span in paragraph.descendants.whereType<XmlElement>()) {
    if (_ttmRole(span) != 'x-roman') {
      continue;
    }
    final text = _normalizeWhitespace(_elementText(span, includeMeta: true)).trim();
    if (text.isNotEmpty) {
      pieces.add(text);
    }
  }
  return pieces;
}

/// Collects the timed leaf spans of a TTML element in document order: a
/// span with a `begin` attribute whose descendants carry no timing becomes
/// one token, so nested spans (e.g. background-vocal wrappers) are
/// flattened to their innermost timed children without duplicating text.
List<LyricToken> _collectTimedTokens(XmlElement node) {
  final tokens = <LyricToken>[];

  for (final child in node.children.whereType<XmlElement>()) {
    if (child.name.local == 'br' || _isMetaSpan(child)) {
      continue;
    }
    final beginAttr = child.getAttribute('begin');
    if (child.name.local == 'span' && beginAttr != null) {
      final begin = parseTtmlTime(beginAttr);
      if (begin == null) {
        continue;
      }
      final nested = _collectTimedTokens(child);
      if (nested.isNotEmpty) {
        tokens.addAll(nested);
        continue;
      }
      final text = _normalizeWhitespace(_elementText(child));
      if (text.trim().isEmpty) {
        continue;
      }
      final endAttr = child.getAttribute('end');
      tokens.add(
        LyricToken(
          begin,
          text,
          endAttr != null ? parseTtmlTime(endAttr) : null,
        ),
      );
    } else {
      tokens.addAll(_collectTimedTokens(child));
    }
  }

  return tokens;
}

/// Version marker of the cached lyric for a streamed source.
///
/// Older caches hold a line-level LRC built before the Navidrome native lyric
/// path existed, and would hide the translations forever. A cache without the
/// marker is treated as a miss once, refetched and rewritten with it. A cached
/// TTML (written by the TTML apply path) is trusted without the marker.
const lyricCacheMarker = '//lain-lyric-cache:3';

String lyricCacheText(String lyrics) => '$lyricCacheMarker\n$lyrics';

/// Whether [text] is a TTML with timed word spans (not just timed lines).
bool _isWordTimedTtml(String text) => RegExp(r'<span[^>]*\bbegin=').hasMatch(text);

Future<String?> _readLyricCache(File file) async {
  try {
    if (!await file.exists()) {
      return null;
    }
    final raw = await file.readAsString();
    final text = raw.startsWith(lyricCacheMarker)
        ? raw.substring(lyricCacheMarker.length).trimLeft()
        : null;
    if (text != null) {
      return text.trim().isEmpty ? null : text;
    }
    // A TTML applied by the app lives in the same cache file. Only a
    // word-timed one is trusted without the marker: older builds cached a
    // line-level TTML rebuilt from Navidrome's plain structured response,
    // which would otherwise hide the per-word cues this version fetches.
    return looksLikeTtml(raw) && _isWordTimedTtml(raw) ? raw : null;
  } catch (_) {
    return null;
  }
}

Future<void> setParsedLyrics(MyAudioMetadata song) async {
  if (song.parsedLyrics != null) {
    return;
  }
  ParsedLyrics result = ParsedLyrics();

  String lyrics = '';

  if (sourceType == .navidrome || sourceType == .feiniu) {
    final lycFile = File(song.lrcPath!);
    final cached = await _readLyricCache(lycFile);
    if (cached != null) {
      lyrics = cached;
    } else {
      lyrics = await streamClient?.getLyricsById(song.id) ?? '';
      if (lyrics.isNotEmpty) {
        await lycFile.create(recursive: true);
        await lycFile.writeAsString(lyricCacheText(lyrics));
      }
    }
  } else if (sourceType == .emby) {
    // The TTML chosen for this song is also written to the lyric cache, so a
    // cached TTML wins over the server's (older, line-level) lyric.
    final cached = song.lrcPath == null
        ? null
        : await _readIfExists(File(song.lrcPath!));
    lyrics = cached != null && looksLikeTtml(cached)
        ? cached
        : (song.lyrics ?? '');
  } else if (sourceType == .webdav) {
    final cached = song.lrcPath == null
        ? null
        : await _readIfExists(File(song.lrcPath!));
    if (cached != null && looksLikeTtml(cached)) {
      lyrics = cached;
    } else if (song.lyrics != null && song.lyrics!.isNotEmpty) {
      lyrics = song.lyrics!;
    } else {
      lyrics = await _readSidecarLyrics(song);
    }
  } else {
    // A `.ttml` sidecar wins over the embedded tag. The TTML is the word-level
    // copy the user chose (or wrote with the word editor); an embedded tag may
    // still be the old line-level lyric without translations, and reading it
    // first made the TTML's translations look like they had been lost.
    final ttmlSidecar = _localTtmlSidecar(song.path);
    final ttmlText = ttmlSidecar == null
        ? null
        : await _readIfExists(ttmlSidecar);
    final chosen = chooseLocalLyrics(
      embedded: song.lyrics,
      ttmlSidecar: ttmlText,
    );
    if (chosen != null && chosen.trim().isNotEmpty) {
      lyrics = chosen;
    } else {
      lyrics = await _readSidecarLyrics(song);
    }
  }

  final l10n = getAppLocalizations();

  if (looksLikeTtml(lyrics)) {
    applyTtmlParsing(
      result,
      lyrics,
      noLyricsMessage: l10n.noLyrics,
      parseFailedMessage: l10n.lyricsParseFailed,
      songDuration: song.duration,
    );
  } else {
    applyLrcParsing(
      result,
      lyrics.split(RegExp(r'\r?\n')),
      noLyricsMessage: l10n.noLyrics,
      parseFailedMessage: l10n.lyricsParseFailed,
      songDuration: song.duration,
    );
  }

  song.parsedLyrics = result;
  lyricsRevisionNotifier.value++;

  // Every source is offered to the auto word-timing switch: a line-level TTML
  // (Navidrome's line lyrics, a plain TTML sidecar) has no word spans either,
  // and skipping it was why the switch did nothing on an online source. The
  // service itself refuses a lyric that already has real word timing.
  await autoKaraokeService.decorate(song);
}

/// Picks the lyric text for a local song.
///
/// A TTML sidecar wins over an embedded lyric tag: it is the word-level copy
/// the user chose, while the tag may still be the old line-level lyric without
/// translations. Anything else falls back to the embedded tag, then to the
/// `.lrc`/`.xml` sidecar reader.
String? chooseLocalLyrics({String? embedded, String? ttmlSidecar}) {
  final ttml = ttmlSidecar?.trim() ?? '';
  if (ttml.isNotEmpty && looksLikeTtml(ttml)) {
    return ttmlSidecar;
  }
  final tag = embedded?.trim() ?? '';
  if (tag.isNotEmpty) {
    return embedded;
  }
  return null;
}

/// The `.ttml` sidecar for a local audio path, or null when the path has no
/// extension.
File? _localTtmlSidecar(String? audioPath) {
  final path = audioPath?.trim() ?? '';
  final dot = path.lastIndexOf('.');
  if (path.isEmpty || dot <= 0) {
    return null;
  }
  return File('${path.substring(0, dot)}.ttml');
}

Future<String?> _readIfExists(File file) async {
  try {
    if (await file.exists()) {
      final text = await file.readAsString();
      if (text.trim().isNotEmpty) {
        return text;
      }
    }
  } catch (_) {
    // An unreadable sidecar is a miss; the embedded tag is the fallback.
  }
  return null;
}

/// Reads the lyric sidecar for a local/WebDAV song, trying `.lrc`, `.ttml`
/// and `.xml` in order and treating empty content as a miss.
Future<String> _readSidecarLyrics(MyAudioMetadata song) async {
  final path = song.path!;
  final base = path.substring(0, path.lastIndexOf('.'));

  for (final ext in const ['.lrc', '.ttml', '.xml']) {
    late File file;
    if (sourceType == .webdav) {
      file = File(song.lrcPath!);
      if (!await file.exists()) {
        final downloaded =
            await webdavClient?.download(
              remotePath: '$base$ext',
              localPath: file.path,
            ) ??
            false;
        if (!downloaded || !await file.exists()) {
          continue;
        }
      }
    } else {
      file = File('$base$ext');
      if (!file.existsSync()) {
        continue;
      }
    }

    final lyrics = await _readFileWithEncodingFallback(file);
    if (lyrics.trim().isNotEmpty) {
      return lyrics;
    }
  }

  return '';
}

Future<String> _readFileWithEncodingFallback(File file) async {
  try {
    return await file.readAsString();
  } catch (e) {
    logger.output(e.toString());
    try {
      return await file.readAsString(encoding: gbk);
    } catch (e) {
      logger.output(e.toString());
    }
  }
  return '';
}

/// What kind of lyric text a string is.
enum LyricsFormat { plain, lrc, enhancedLrc, ttml }

/// Detects the format of [text] so the UI can label it instead of guessing.
///
/// * TTML is recognised by its `<tt>` root (with optional XML declaration and
///   namespace prefix);
/// * a line with two or more timestamps is word-level (Enhanced LRC);
/// * a line starting with one timestamp is line-level LRC;
/// * anything else is plain text (an empty string included).
LyricsFormat detectLyricsFormat(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return LyricsFormat.plain;
  }
  if (looksLikeTtml(trimmed)) {
    return LyricsFormat.ttml;
  }
  final stamp = lrcTimestampTag;
  final lineStart = lrcAnyLineTimestamp;
  if (!lineStart.hasMatch(trimmed)) {
    return LyricsFormat.plain;
  }
  for (final line in trimmed.split(RegExp(r'\r?\n'))) {
    if (stamp.allMatches(line).length >= 2) {
      return LyricsFormat.enhancedLrc;
    }
  }
  return LyricsFormat.lrc;
}

/// The l10n key suffix for [format], used by the pages that label the text.
String lyricsFormatName(LyricsFormat format) => switch (format) {
  LyricsFormat.plain => 'Plain',
  LyricsFormat.lrc => 'Lrc',
  LyricsFormat.enhancedLrc => 'EnhancedLrc',
  LyricsFormat.ttml => 'Ttml',
};

/// Whether [raw] carries any lyric text at all.
///
/// An LRC file can exist and still have no lyrics in it: only metadata tags
/// (`[ar:]`, `[ti:]`), timestamp tags or whitespace. That is "no lyrics", not
/// a parse failure. Only text that is genuinely unparseable (plain prose with
/// no timestamps, malformed XML) is reported as a failure.
bool hasLyricText(String raw) {
  final withoutTags = raw
      .replaceAll('\uFEFF', '')
      // LRC metadata and line timestamps: [ar:...], [00:01.23]
      .replaceAll(RegExp(r'\[[^\]]*\]'), '')
      // Enhanced LRC word timestamps and stray angle-bracket tags.
      .replaceAll(RegExp(r'<[^>]*>'), '');
  return withoutTags.trim().isNotEmpty;
}

/// Fills in [result] from already-fetched raw LRC lines: parses word/line
/// timestamps, detects karaoke (multiple timed tokens per line) and
/// translation lines (a second line sharing the same timestamp as the one
/// before it), and falls back to [noLyricsMessage]/[parseFailedMessage]
/// placeholders when there's nothing to show. Split out from
/// [setParsedLyrics] so the parsing itself can be unit tested without a
/// network/file round trip.
void applyLrcParsing(
  ParsedLyrics result,
  List<String> rawLines, {
  required String noLyricsMessage,
  required String parseFailedMessage,
  Duration? songDuration,
}) {
  if (!hasLyricText(rawLines.join('\n'))) {
    result.lines.add(LyricLine(Duration.zero, noLyricsMessage, []));
    return;
  }
  final lines = List<String>.from(rawLines)..removeWhere((e) => e.isEmpty);
  if (lines.isEmpty) {
    result.lines.add(LyricLine(Duration.zero, noLyricsMessage, []));
    return;
  }

  final lineTimeRegex = lrcLineTimestamp;
  final wordRegex = RegExp('$lrcTimestampPattern([^\\[<]*)');

  // Dart's sort is unstable, so ties are broken deterministically: lines
  // carrying per-word timestamps are the originals and come first, plain
  // lines sharing the timestamp are translations and follow them, then by
  // written order.
  bool isWordTimed(String line) {
    var timedTokens = 0;
    for (final match in wordRegex.allMatches(line)) {
      if (match.group(4)!.isNotEmpty) {
        timedTokens++;
      }
    }
    return timedTokens > 1;
  }

  final indexedLines = List.generate(
    lines.length,
    (i) => MapEntry(i, lines[i]),
  );
  indexedLines.sort((a, b) {
    final timeA = lineTimeRegex.firstMatch(a.value);
    final timeB = lineTimeRegex.firstMatch(b.value);

    if (timeA == null || timeB == null) return 0;

    final cmp = parseTime(timeA).compareTo(parseTime(timeB));
    if (cmp != 0) return cmp;
    final wordA = isWordTimed(a.value);
    final wordB = isWordTimed(b.value);
    if (wordA != wordB) return wordA ? -1 : 1;
    return a.key.compareTo(b.key);
  });

  for (var line in indexedLines.map((e) => e.value)) {
    final lineMatch = lineTimeRegex.firstMatch(line);
    if (lineMatch == null) continue;

    final lineStart = parseTime(lineMatch);

    final lastLyric = result.lines.isNotEmpty ? result.lines.last : null;
    bool isTranslate = lastLyric?.start == lineStart;

    if (lastLyric?.tokens.last.end == null && !isTranslate) {
      lastLyric?.tokens.last.end = lineStart;
    }

    final tokenMatches = wordRegex.allMatches(line);

    final tokens = <LyricToken>[];
    final textBuffer = StringBuffer();

    for (final match in tokenMatches) {
      final start = parseTime(match);
      final token = match.group(4)!;

      if (tokens.isNotEmpty) {
        tokens.last.end = start;
      }

      if (token.isNotEmpty) {
        tokens.add(LyricToken(start, token));
        textBuffer.write(token);
      }
    }
    if (tokens.isNotEmpty) {
      if (tokens.length == 1 && tokens[0].text.trim().isEmpty) {
        continue;
      }
      if (tokens.length > 1) {
        result.isKaraoke = true;
      }
      if (isTranslate) {
        lastLyric!.translates.add(textBuffer.toString());
      } else {
        result.lines.add(LyricLine(lineStart, textBuffer.toString(), tokens));
      }
    }
  }
  if (result.lines.isEmpty) {
    result.lines.add(LyricLine(Duration.zero, parseFailedMessage, []));
  } else {
    if (result.lines.last.tokens.last.end == null) {
      result.lines.last.tokens.last.end = songDuration;
    }
  }
}

/// Fills in [result] from raw TTML text: each `<p>` becomes a line, timed
/// `<span>` children become word tokens (nested spans are flattened to
/// their timed leaves), lines sharing a `begin` become translations of the
/// line before them, and the same [noLyricsMessage]/[parseFailedMessage]
/// placeholders apply as in [applyLrcParsing]. Split out from
/// [setParsedLyrics] so the parsing itself can be unit tested without a
/// network/file round trip.
void applyTtmlParsing(
  ParsedLyrics result,
  String rawTtml, {
  required String noLyricsMessage,
  required String parseFailedMessage,
  Duration? songDuration,
}) {
  if (rawTtml.trim().isEmpty) {
    result.lines.add(LyricLine(Duration.zero, noLyricsMessage, []));
    return;
  }

  XmlDocument document;
  try {
    document = XmlDocument.parse(rawTtml);
  } catch (_) {
    result.lines.add(LyricLine(Duration.zero, parseFailedMessage, []));
    return;
  }

  // Local-name matching so both plain <p> and prefixed <tt:p> are found.
  final paragraphs = document.findAllElements('p', namespaceUri: '*').toList();

  final parsedParagraphs =
      <
        ({
          Duration begin,
          Duration? end,
          String text,
          List<LyricToken> tokens,
          List<String> translations,
          List<String> romanizations,
          bool isTranslation,
        })
      >[];
  for (final paragraph in paragraphs) {
    final tokens = _collectTimedTokens(paragraph);
    final beginAttr = paragraph.getAttribute('begin');
    var begin = beginAttr != null ? parseTtmlTime(beginAttr) : null;
    begin ??= tokens.isNotEmpty ? tokens.first.start : null;
    if (begin == null) {
      continue;
    }
    final endAttr = paragraph.getAttribute('end');
    final isTranslation = _ttmRole(paragraph) == 'x-translation';
    parsedParagraphs.add((
      begin: begin,
      end: endAttr != null ? parseTtmlTime(endAttr) : null,
      // A translation paragraph keeps its text even though it lives inside the
      // meta spans the normal extraction skips.
      text: _normalizeWhitespace(
        isTranslation
            ? _elementText(paragraph, includeMeta: true)
            : _elementText(paragraph),
      ).trim(),
      tokens: tokens,
      translations: _translationsOf(paragraph),
      romanizations: _romanizationsOf(paragraph),
      isTranslation: isTranslation,
    ));
  }

  // Dart's sort is unstable, so ties are broken deterministically:
  // paragraphs with per-word spans are the originals and come first, plain
  // paragraphs sharing the begin are translations and follow them, then by
  // written order.
  final order = List<int>.generate(parsedParagraphs.length, (i) => i);
  order.sort((a, b) {
    final cmp = parsedParagraphs[a].begin.compareTo(parsedParagraphs[b].begin);
    if (cmp != 0) return cmp;
    final wordA = parsedParagraphs[a].tokens.length > 1;
    final wordB = parsedParagraphs[b].tokens.length > 1;
    if (wordA != wordB) return wordA ? -1 : 1;
    // A translation-only paragraph (ttm:role="x-translation") must follow the
    // sung paragraph it translates, never lead it.
    if (parsedParagraphs[a].isTranslation !=
        parsedParagraphs[b].isTranslation) {
      return parsedParagraphs[a].isTranslation ? 1 : -1;
    }
    return a.compareTo(b);
  });

  for (final i in order) {
    final paragraph = parsedParagraphs[i];
    if (paragraph.text.isEmpty) {
      continue;
    }

    final lastLyric = result.lines.isNotEmpty ? result.lines.last : null;
    final isTranslate =
        paragraph.isTranslation || lastLyric?.start == paragraph.begin;

    if (!isTranslate && lastLyric?.tokens.last.end == null) {
      lastLyric?.tokens.last.end = paragraph.begin;
    }

    var tokens = paragraph.tokens;
    if (tokens.isEmpty) {
      tokens = [LyricToken(paragraph.begin, paragraph.text, paragraph.end)];
    }
    for (var j = 1; j < tokens.length; j++) {
      if (tokens[j - 1].end == null) {
        tokens[j - 1].end = tokens[j].start;
      }
    }
    if (tokens.last.end == null) {
      tokens.last.end = paragraph.end;
    }
    if (tokens.length > 1) {
      result.isKaraoke = true;
    }

    if (isTranslate) {
      if (lastLyric != null && paragraph.text.isNotEmpty) {
        lastLyric.translates.add(paragraph.text);
      }
    } else {
      result.lines.add(
        LyricLine(paragraph.begin, paragraph.text, tokens)
          ..translates.addAll(paragraph.translations)
          ..romanization = paragraph.romanizations.isEmpty
              ? null
              : paragraph.romanizations.join(' '),
      );
    }
  }

  if (result.lines.isEmpty) {
    // The document parsed but contains no usable lyric paragraph: that is an
    // empty lyric file, not a parse failure.
    result.lines.add(LyricLine(Duration.zero, noLyricsMessage, []));
  } else {
    if (result.lines.last.tokens.last.end == null) {
      result.lines.last.tokens.last.end = songDuration;
    }
  }
}
