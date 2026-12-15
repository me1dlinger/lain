import 'dart:async';
import 'dart:io';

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
  CoverService._();

  /// How long an artist/album that failed stays out of the way. A failing
  /// service must not add a request per track; five minutes is short enough to
  /// recover when the user fixes the address.
  static const _failureBackoff = Duration(minutes: 5);

  /// Uploads one cover at most once per artist/album per app run.
  final _urls = <String, String>{};

  /// In-flight lookups, so a burst of track changes asks once.
  final _pending = <String, Future<String?>>{};

  /// Artist/album keys that failed, with the time of the failure.
  final _failed = <String, DateTime>{};

  /// The cached service URL for [artist]/[album], if one was resolved.
  String? cachedUrlFor(String artist, String album) =>
      _urls[keyFor(artist, album)];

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
    final cached = _urls[key];
    if (cached != null) {
      return Future.value(cached);
    }
    final failed = _failed[key];
    if (failed != null &&
        DateTime.now().difference(failed) < _failureBackoff) {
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
        _urls[key] = hit;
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
      _urls[key] = url;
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
    final path = parsed.hasQuery ? '${parsed.path}?${parsed.query}' : parsed.path;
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
      if (rune == 0x200B || rune == 0x200C || rune == 0x200D || rune == 0xFEFF) {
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

/// The app-wide cover service instance.
final coverService = CoverService._();
