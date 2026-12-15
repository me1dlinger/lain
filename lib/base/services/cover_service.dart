import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/cover_setting.dart';
import 'package:lain/base/services/cover_client.dart';

/// Client side of the cover service (`lain-cover-api`).
///
/// The service keys covers by artist and album instead of by track, so one
/// uploaded image is shared by every recording of the same record. The app
/// asks it for a URL before it announces a track: a hit costs one lookup, a
/// miss uploads the image the app already has (local disk for a local library,
/// the streamed cover URL otherwise).
///
/// Everything here fails quietly. The cover service is an optimisation of the
/// car-facing artwork: when it is off, unconfigured, unreachable or slow, the
/// caller keeps whatever artwork it had and playback is untouched.
class CoverService {
  CoverService({
    this.maxEntries = 2000,
    this.saveDelay = const Duration(seconds: 2),
    String? filePath,
  }) : _filePath = filePath;

  /// Bumped when the on-disk shape changes; older files are ignored as empty.
  static const int coverUrlCacheVersion = 1;

  /// How long a remembered URL is trusted before it is looked up again. The
  /// service's storage can be wiped, so a year-old path is not worth trusting
  /// forever; a month keeps the common case free of network calls.
  static const Duration coverUrlMaxAge = Duration(days: 30);

  /// How long an artist/album that failed stays out of the way. A failing
  /// service must not add a request per track; five minutes is short enough to
  /// recover when the user fixes the address.
  static const _failureBackoff = Duration(minutes: 5);

  /// How many remembered URLs are kept on disk, across all servers. Oldest
  /// first is evicted, so a huge library keeps the albums it played recently.
  final int maxEntries;

  /// How long a resolved URL waits before it is written, so a burst of tracks
  /// from one album costs one small file write instead of one per track.
  final Duration saveDelay;

  final String? _filePath;

  /// Resolved URLs per server id and artist/album key. Keeping the server in
  /// the key means switching servers back and forth does not throw away work.
  final _servers = <String, Map<String, _CoverUrl>>{};

  File? _file;
  bool _loaded = false;
  bool _dirty = false;
  Future<void>? _loading;
  Timer? _saveTimer;
  Future<void> _flushChain = Future.value();

  String get _path => _filePath ?? '${appSupportDir.path}/cover_url_cache.json';

  File get _cacheFile => _file ??= File(_path);

  /// In-flight lookups, so a burst of track changes asks once.
  final _pending = <String, Future<String?>>{};

  /// Artist/album keys that failed, with the time of the failure.
  final _failed = <String, DateTime>{};

  /// The cached service URL for [artist]/[album], if one was resolved and is
  /// still fresh enough to trust. Synchronous on purpose: the caller decides
  /// whether to publish the URL before the track is announced.
  String? cachedUrlFor(String artist, String album) {
    final serverId = activeCoverServer?.id;
    if (serverId == null || serverId.isEmpty) {
      return null;
    }
    final entry = _servers[serverId]?[keyFor(artist, album)];
    if (entry == null) {
      return null;
    }
    final age = DateTime.now().millisecondsSinceEpoch - entry.savedAt;
    if (age > coverUrlMaxAge.inMilliseconds) {
      _servers[serverId]?.remove(keyFor(artist, album));
      _dirty = true;
      _scheduleSave();
      return null;
    }
    return entry.url;
  }

  /// Reads the on-disk cache once. The caller awaits this before the first
  /// frame so [cachedUrlFor] can answer synchronously for the first track.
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
        if (raw is Map && raw['version'] == coverUrlCacheVersion) {
          final servers = raw['servers'];
          if (servers is Map) {
            servers.forEach((serverId, rawEntries) {
              if (serverId is! String || rawEntries is! Map) {
                return;
              }
              final bucket = _servers.putIfAbsent(serverId, () => {});
              rawEntries.forEach((key, rawEntry) {
                if (key is! String) {
                  return;
                }
                final entry = _CoverUrl.fromJson(rawEntry);
                if (entry != null) {
                  bucket[key] = entry;
                }
              });
            });
          }
        }
      }
    } catch (_) {
      // A missing or corrupted cache is just an empty cache.
    } finally {
      _loaded = true;
      _loading = null;
    }
    _trim();
  }

  /// Stores [url] for the active server the way a successful resolve does.
  /// Exposed for tests that check the file round-trip without a server.
  @visibleForTesting
  void rememberForTesting(String artist, String album, String url) {
    final serverId = activeCoverServer?.id;
    if (serverId == null || serverId.isEmpty) {
      return;
    }
    _remember(serverId, keyFor(artist, album), url);
  }

  void _remember(String serverId, String key, String url) {
    _servers.putIfAbsent(serverId, () => {})[key] = _CoverUrl(
      url,
      DateTime.now().millisecondsSinceEpoch,
    );
    _trim();
    _dirty = true;
    _scheduleSave();
  }

  void _trim() {
    var total = 0;
    for (final bucket in _servers.values) {
      total += bucket.length;
    }
    if (total <= maxEntries) {
      return;
    }
    final all = <(String, String, _CoverUrl)>[];
    _servers.forEach((serverId, bucket) {
      bucket.forEach((key, entry) => all.add((serverId, key, entry)));
    });
    all.sort((a, b) => a.$3.savedAt.compareTo(b.$3.savedAt));
    for (final entry in all.take(total - maxEntries)) {
      _servers[entry.$1]?.remove(entry.$2);
    }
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

  /// Writes pending entries now. The loader does not call it: a track change
  /// schedules the usual debounce, and the write is tiny.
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
      final payload = <String, Object?>{
        'version': coverUrlCacheVersion,
        'servers': {
          for (final bucket in _servers.entries)
            bucket.key: {
              for (final entry in bucket.value.entries)
                entry.key: entry.value.toJson(),
            },
        },
      };
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(payload));
      await temp.rename(file.path);
    } catch (_) {
      // Losing the cache only costs one lookup per album.
    }
  }

  /// The public URL a car head unit can reach for [artist]/[album].
  ///
  /// A head unit has no route into the home network, so a LAN address is
  /// useless there. Only a configured public address qualifies; with none the
  /// caller keeps its bitmap-only announcement.
  String? carUrlFor(String artist, String album) {
    final url = cachedUrlFor(artist, album);
    if (url == null) {
      return null;
    }
    final server = activeCoverServer;
    if (server == null) {
      return null;
    }
    return _withPublicOrigin(server, url);
  }

  /// Whether the cover service should be consulted at all.
  bool get enabled => coverSwitchNotifier.value && activeCoverServer != null;

  /// Resolves the service URL for a cover, uploading it when the service does
  /// not have it yet.
  ///
  /// [localPath] is the image already on disk (local library), [remoteUrl] the
  /// streamed cover the app would otherwise show; [bytes] can supply the image
  /// directly when the caller has it in memory. The first source that yields
  /// an image wins.
  ///
  /// Returns the URL as the service reports it (host = the address that
  /// answered), or null when nothing could be resolved. Never throws.
  Future<String?> resolve({
    required String artist,
    required String album,
    String? localPath,
    String? remoteUrl,
    Future<List<int>?> Function()? bytes,
  }) {
    if (!enabled) {
      return Future.value(null);
    }
    final key = keyFor(artist, album);
    final cached = _urlsFor(activeCoverServer?.id)?[key]?.url;
    if (cached != null) {
      return Future.value(cached);
    }
    final failed = _failed[key];
    if (failed != null && DateTime.now().difference(failed) < _failureBackoff) {
      return Future.value(null);
    }
    final running = _pending[key];
    if (running != null) {
      return running;
    }
    final future = _resolveOnce(
      key: key,
      artist: artist,
      album: album,
      localPath: localPath,
      remoteUrl: remoteUrl,
      bytes: bytes,
    ).whenComplete(() => _pending.remove(key));
    _pending[key] = future;
    return future;
  }

  Future<String?> _resolveOnce({
    required String key,
    required String artist,
    required String album,
    String? localPath,
    String? remoteUrl,
    Future<List<int>?> Function()? bytes,
  }) async {
    final server = activeCoverServer;
    if (server == null) {
      return null;
    }
    CoverClient.rememberAddress = markCoverServerAlive;
    final client = CoverClient(server);
    try {
      final hit = await client.lookupUrl(artist: artist, album: album);
      if (hit != null && hit.isNotEmpty) {
        _remember(server.id, key, hit);
        return hit;
      }
      final image = await _imageBytes(
        client: client,
        localPath: localPath,
        remoteUrl: remoteUrl,
        bytes: bytes,
      );
      if (image == null || image.isEmpty) {
        _fail(key);
        return null;
      }
      final contentType = _sniffContentType(image);
      if (contentType == null) {
        _fail(key);
        return null;
      }
      final url = await client.upload(
        artist: artist,
        album: album,
        bytes: image,
        contentType: contentType,
      );
      if (url == null || url.isEmpty) {
        _fail(key);
        return null;
      }
      _remember(server.id, key, url);
      _failed.remove(key);
      return url;
    } catch (_) {
      _fail(key);
      return null;
    }
  }

  Future<List<int>?> _imageBytes({
    required CoverClient client,
    String? localPath,
    String? remoteUrl,
    Future<List<int>?> Function()? bytes,
  }) async {
    final inMemory = await bytes?.call();
    if (inMemory != null && inMemory.isNotEmpty) {
      return inMemory;
    }
    final path = localPath;
    if (path != null && path.isNotEmpty) {
      try {
        final file = File(path);
        if (file.existsSync()) {
          final data = await file.readAsBytes();
          if (data.isNotEmpty) {
            return data;
          }
        }
      } catch (_) {}
    }
    final url = remoteUrl;
    if (url != null && url.isNotEmpty) {
      try {
        return await client.fetchImage(url);
      } catch (_) {}
    }
    return null;
  }

  Map<String, _CoverUrl>? _urlsFor(String? serverId) {
    if (serverId == null || serverId.isEmpty) {
      return null;
    }
    return _servers[serverId];
  }

  void _fail(String key) {
    _failed[key] = DateTime.now();
  }

  /// Replaces the origin of [url] with the configured public address.
  ///
  /// The service answers with the host the request used, so a LAN lookup yields
  /// a LAN URL. Cars live outside that network; this swaps in the public base
  /// address while keeping the content-addressed path and query.
  String? _withPublicOrigin(CoverServer server, String url) {
    final publicOrigin = server.publicOrigin;
    if (publicOrigin == null) {
      return null;
    }
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.host.isEmpty) {
      return null;
    }
    final path = parsed.hasQuery
        ? '${parsed.path}?${parsed.query}'
        : parsed.path;
    return '$publicOrigin$path';
  }

  /// Normalises a key the same way the service does, so the app's cache and the
  /// service's storage agree on identity.
  static String keyFor(String artist, String album) =>
      '${_normalizeKeyPart(artist)}\u0000${_normalizeKeyPart(album)}';

  static String _normalizeKeyPart(String value) {
    final buffer = StringBuffer();
    var pendingSpace = false;
    for (final rune in value.runes) {
      if (rune == 0x200B ||
          rune == 0x200C ||
          rune == 0x200D ||
          rune == 0xFEFF) {
        continue;
      }
      if (rune == 0x20 || rune == 0x09 || rune == 0xA0 || rune == 0x3000) {
        pendingSpace = true;
        continue;
      }
      if (pendingSpace && buffer.isNotEmpty) {
        buffer.writeCharCode(0x20);
      }
      pendingSpace = false;
      buffer.writeCharCode(rune);
    }
    return buffer.toString().trim().toLowerCase();
  }

  static String? _sniffContentType(List<int> bytes) {
    if (bytes.length < 12) {
      return null;
    }
    if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
      return 'image/jpeg';
    }
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    final riff = String.fromCharCodes(bytes.sublist(0, 4));
    final webp = String.fromCharCodes(bytes.sublist(8, 12));
    if (riff == 'RIFF' && webp == 'WEBP') {
      return 'image/webp';
    }
    return null;
  }
}

/// One remembered cover URL: the path the service returned and when it was
/// resolved, so stale entries can be dropped without a lookup.
class _CoverUrl {
  const _CoverUrl(this.url, this.savedAt);

  final String url;
  final int savedAt;

  Map<String, Object?> toJson() => {'u': url, 't': savedAt};

  static _CoverUrl? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final url = raw['u'];
    final savedAt = raw['t'];
    if (url is! String || url.isEmpty || savedAt is! int) {
      return null;
    }
    return _CoverUrl(url, savedAt);
  }
}

/// The app-wide cover service instance.
final coverService = CoverService();
