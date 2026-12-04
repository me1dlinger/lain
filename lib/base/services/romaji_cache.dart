import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:lain/base/app.dart';

/// Bump when the romaji algorithm or the on-disk shape changes. Entries written
/// by an older version are ignored and replaced on the next save.
const int romajiCacheVersion = 1;

/// The romaji of one lyric line.
///
/// [text] is the whole line, which is what non-karaoke lines show. [words] is
/// the per-token pronunciation of a word-timed (karaoke) line and is aligned to
/// `LyricLine.tokens`; it is empty for line-level lyrics.
class RomajiLine {
  final String? text;
  final List<String?> words;

  const RomajiLine({this.text, this.words = const []});

  bool get hasText => text != null && text!.trim().isNotEmpty;

  bool get hasWords =>
      words.any((word) => word != null && word.trim().isNotEmpty);

  bool get isEmpty => !hasText && !hasWords;

  Map<String, dynamic> toJson() => {'t': text, 'w': words};

  static RomajiLine? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final text = raw['t'];
    if (text != null && text is! String) {
      return null;
    }
    final rawWords = raw['w'];
    final words = <String?>[];
    if (rawWords is List) {
      for (final word in rawWords) {
        words.add(word is String ? word : null);
      }
    }
    return RomajiLine(text: text as String?, words: words);
  }
}

/// A hash of everything about a song's lyric text that can change its romaji:
/// the line text and, for word-timed lyrics, the token boundaries and token
/// texts. Any edit (including re-timing a word) produces a new signature and
/// therefore a cache miss.
String romajiContentSignature(
  List<String> lineTexts, [
  List<List<String>> tokenTexts = const [],
]) {
  final buffer = StringBuffer();
  for (var i = 0; i < lineTexts.length; i++) {
    buffer.write(lineTexts[i]);
    buffer.write('\u0001');
    if (i < tokenTexts.length) {
      buffer.write(tokenTexts[i].join('\u0002'));
    }
    buffer.write('\u0003');
  }
  return md5.convert(utf8.encode(buffer.toString())).toString();
}

/// A hash of the song information that influences the conversion (title,
/// artist and album feed the "is this a Japanese song" hint). Updating a tag
/// changes the key and forces a re-conversion.
String romajiSongInfoSignature(String info) =>
    md5.convert(utf8.encode(info)).toString();

/// The persistent cache key of one song version. It deliberately combines the
/// song id, the lyric content signature, the song-info signature and the
/// Japanese preference, so none of the four can collide with an older entry.
String romajiCacheKey({
  required String songId,
  required String contentSignature,
  required String infoSignature,
  required bool preferJapanese,
}) {
  final raw = [
    romajiCacheVersion,
    songId,
    contentSignature,
    infoSignature,
    preferJapanese,
  ].join('\u0000');
  return md5.convert(utf8.encode(raw)).toString();
}

class _RomajiCacheEntry {
  final String songId;
  final List<RomajiLine?> lines;
  int usedAt;

  _RomajiCacheEntry({
    required this.songId,
    required this.lines,
    required this.usedAt,
  });

  Map<String, dynamic> toJson() => {
    'song': songId,
    'used': usedAt,
    'lines': [for (final line in lines) line?.toJson()],
  };

  static _RomajiCacheEntry? fromJson(Object? raw, {required int fallbackUsed}) {
    if (raw is! Map) {
      return null;
    }
    final songId = raw['song'];
    final rawLines = raw['lines'];
    if (songId is! String || rawLines is! List) {
      return null;
    }
    final lines = <RomajiLine?>[
      for (final line in rawLines) RomajiLine.fromJson(line),
    ];
    final used = raw['used'];
    return _RomajiCacheEntry(
      songId: songId,
      lines: lines,
      usedAt: used is int ? used : fallbackUsed,
    );
  }
}

/// Song-level romaji cache with an in-memory LRU and a JSON file on disk.
///
/// The cache is an optimisation only: every read and write is best-effort and
/// a missing, corrupted or unwritable file simply falls back to recomputing.
/// Entries are keyed by [romajiCacheKey] and carry their song id so that a
/// metadata or lyric update replaces the song's old entries instead of leaving
/// stale variants behind.
class RomajiCache {
  RomajiCache({
    this.maxSongs = 200,
    this.maxMemoryEntries = 8,
    String? filePath,
    this.saveDelay = const Duration(seconds: 2),
  }) : _filePath = filePath;

  /// How many songs are kept on disk. The least recently used entry is evicted
  /// first.
  final int maxSongs;

  /// How many songs are kept in memory. Small on purpose: the disk file already
  /// serves the "switch back to a song" case.
  final int maxMemoryEntries;

  final Duration saveDelay;

  final String? _filePath;

  final _memory = <String, _RomajiCacheEntry>{};
  final _disk = <String, _RomajiCacheEntry>{};

  File? _file;
  bool _loaded = false;
  bool _dirty = false;
  Future<void>? _loading;
  Future<void> _flushChain = Future.value();
  Timer? _saveTimer;
  int _clock = 0;

  String get _path => _filePath ?? '${appSupportDir.path}/romaji_cache.json';

  int _nextUsedAt() {
    final now = DateTime.now().microsecondsSinceEpoch;
    if (now <= _clock) {
      _clock++;
    } else {
      _clock = now;
    }
    return _clock;
  }

  File get _cacheFile => _file ??= File(_path);

  Future<void> ensureLoaded() {
    if (_loaded) {
      return Future.value();
    }
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final file = _cacheFile;
      if (await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map && raw['version'] == romajiCacheVersion) {
          final entries = raw['entries'];
          if (entries is Map) {
            final fallbackUsed = _nextUsedAt();
            for (final entry in entries.entries) {
              final key = entry.key;
              if (key is! String) {
                continue;
              }
              final parsed = _RomajiCacheEntry.fromJson(
                entry.value,
                fallbackUsed: fallbackUsed,
              );
              if (parsed != null) {
                _disk[key] = parsed;
              }
            }
          }
        }
      }
    } catch (_) {
      // A missing or corrupted cache is just an empty cache.
    } finally {
      _loaded = true;
      _loading = null;
    }
    _trimDisk();
  }

  /// Returns the cached line romaji for [key], or null on a miss. A memory hit
  /// is promoted in the LRU; a disk hit is promoted into memory as well.
  Future<List<RomajiLine?>?> get(String key) async {
    await ensureLoaded();

    final inMemory = _memory.remove(key);
    if (inMemory != null) {
      inMemory.usedAt = _nextUsedAt();
      _memory[key] = inMemory;
      _dirty = true;
      _scheduleSave();
      return inMemory.lines;
    }

    final onDisk = _disk.remove(key);
    if (onDisk == null) {
      return null;
    }
    onDisk.usedAt = _nextUsedAt();
    _disk[key] = onDisk;
    _remember(key, onDisk);
    _dirty = true;
    _scheduleSave();
    return onDisk.lines;
  }

  /// Stores [lines] as the current romaji for [songId] under [key]. Any older
  /// entry belonging to the same song is dropped: only the version matching the
  /// song's current metadata and lyrics is meaningful.
  Future<void> put(String key, String songId, List<RomajiLine?> lines) async {
    await ensureLoaded();
    final entry = _RomajiCacheEntry(
      songId: songId,
      lines: List<RomajiLine?>.unmodifiable(lines),
      usedAt: _nextUsedAt(),
    );
    _disk.removeWhere((existingKey, value) {
      return existingKey != key && value.songId == songId;
    });
    _memory.removeWhere((existingKey, value) {
      return existingKey != key && value.songId == songId;
    });
    _disk[key] = entry;
    _remember(key, entry);
    _trimDisk();
    _dirty = true;
    _scheduleSave();
  }

  void _remember(String key, _RomajiCacheEntry entry) {
    _memory.remove(key);
    _memory[key] = entry;
    while (_memory.length > maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  void _trimDisk() {
    if (_disk.length <= maxSongs) {
      return;
    }
    final oldestFirst = _disk.entries.toList()
      ..sort((a, b) => a.value.usedAt.compareTo(b.value.usedAt));
    final drop = oldestFirst.length - maxSongs;
    for (var i = 0; i < drop; i++) {
      _disk.remove(oldestFirst[i].key);
    }
    _memory.removeWhere((key, _) => !_disk.containsKey(key));
  }

  void _scheduleSave() {
    if (saveDelay <= Duration.zero) {
      unawaited(flush());
      return;
    }
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () {
      _saveTimer = null;
      unawaited(flush());
    });
  }

  /// Writes pending changes immediately. Public so tests (and callers that are
  /// about to exit) can make the cache durable without waiting for the timer.
  /// Concurrent calls are serialised on [_flushChain].
  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    final next = _flushChain.then((_) => _writeNow());
    _flushChain = next.catchError((_) {});
    return next;
  }

  Future<void> _writeNow() async {
    if (!_loaded || !_dirty) {
      return;
    }
    _dirty = false;
    try {
      final file = _cacheFile;
      final parent = file.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      final payload = {
        'version': romajiCacheVersion,
        'entries': {
          for (final entry in _disk.entries) entry.key: entry.value.toJson(),
        },
      };
      await file.writeAsString(jsonEncode(payload));
    } catch (_) {
      // Losing the cache only costs one re-conversion.
    }
  }

  /// Stops the save timer and writes pending changes. Tests must await this so
  /// a temp directory can be removed afterwards.
  Future<void> dispose() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await flush();
  }
}
