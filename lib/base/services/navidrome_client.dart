import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:lain/base/data/cloud_play_queue.dart';
import 'package:lain/base/data/lan_direct_setting.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/server_stats.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/data/stream_quality.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/stream_client.dart';


class NavidromeClient extends StreamClient {
  NavidromeClient({
    required super.baseUrl,
    required super.username,
    required super.password,
  }) {
    dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 15),
      ),
    );
  }

  /// Client for Navidrome's own (non-Subsonic) API. It carries real timeouts:
  /// a bare `Dio()` has none, so a dead address made every native call hang
  /// until the OS gave up - the seconds-long "connecting" the status page and
  /// the artist images showed.
  Dio? _nativeDioInstance;
  Dio get _nativeDio => _nativeDioInstance ??= Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
        ),
      );

  @protected
  String randomSalt() {
    final rand = Random();
    return List.generate(8, (_) => rand.nextInt(36).toRadixString(36)).join();
  }

  @protected
  Map<String, String> buildParams() {
    final salt = randomSalt();
    final token = md5.convert(utf8.encode(password + salt)).toString();

    return {
      'u': username,
      't': token,
      's': salt,
      'v': '1.16.1',
      'c': 'Lain',
      'f': 'json',
    };
  }

  @protected
  Map<String, dynamic> params([Map<String, dynamic>? extra]) {
    return {...buildParams(), ...?extra};
  }

  @protected
  Future<T?> safeRequest<T>(
    String path, {
    Map<String, dynamic>? query,
    Options? options,
    String errorMessage = '',
    bool showRealError = false,
  }) async {
    try {
      final res = await getWithFailover(
        path,
        queryParameters: params(query),
        options: options,
      );

      if (options?.responseType == .bytes) {
        return res.data;
      }

      final response = res.data['subsonic-response'];

      if (response['status'] != 'ok') {
        final resErrorMessage = response['error']?['message'];
        logger.output(
          '\n[$runtimeType]\n[request]$path\n[query]$query\n[options]$options\n[error]${resErrorMessage ?? 'Unknown error'}',
        );

        if (showRealError && resErrorMessage != null) {
          showCenterMessage(resErrorMessage, duration: 3000);
        }

        return null;
      }

      return response;
    } on DioException catch (e) {
      logger.output(
        '\n[$runtimeType]\n[request]$path\n[query]$query\n[options]$options\n[error]Dio: ${e.message} (${e.response?.statusCode}\n[data]${e.response?.data.toString()})',
      );

      if (errorMessage.isNotEmpty) {
        showCenterMessage(errorMessage, duration: 3000);
      }

      return null;
    } catch (e) {
      logger.output(
        '\n[$runtimeType]\n[request]$path\n[query]$query\n[options]$options\n[error]$e',
      );

      if (errorMessage.isNotEmpty) {
        showCenterMessage(errorMessage, duration: 3000);
      }

      return null;
    }
  }

  @override
  Future<bool> ping() async {
    return await safeRequest('/rest/ping.view', showRealError: true) != null;
  }

  @override
  Future<int> getSongCount() async {
    final response = await safeRequest('/rest/getScanStatus.view');

    if (response == null) {
      return 0;
    }

    return response['scanStatus']['count'];
  }

  /// Asks the server to rescan its library. Subsonic limits this to an admin
  /// account, so a non-admin login reports the server's refusal.
  @override
  Future<bool> startScan() async {
    final response = await safeRequest(
      '/rest/startScan.view',
      showRealError: true,
    );
    return response != null;
  }

  /// The fetch in flight, so the home card and the status page asking at the
  /// same time share one pass over the server instead of racing.
  Future<ServerLibraryStats?>? _libraryStatsFuture;

  /// Library-wide size and duration, summed once per client; see
  /// [_fetchLibraryStats].
  int? _cachedTotalSize;
  int? _cachedTotalDuration;

  /// The library and server snapshot used by the home stats card and the
  /// server status page.
  ///
  /// The total size and duration need one pass over every song, so the result
  /// is cached per client; pass [forceRefresh] to redo the whole snapshot.
  @override
  Future<ServerLibraryStats?> libraryStats({bool forceRefresh = false}) {
    if (forceRefresh) {
      _libraryStatsFuture = null;
    }
    return _libraryStatsFuture ??= _fetchLibraryStats();
  }

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.round();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  /// Row count of a native list endpoint, from its `X-Total-Count` header;
  /// `_end=0` asks for no rows at all.
  Future<int?> _nativeCount(String path, Map<String, String> headers) async {
    try {
      final response = await _nativeDio.get(
        '$_nativeRoot$path',
        queryParameters: {'_start': 0, '_end': 0},
        options: Options(headers: headers),
      );
      return _asInt(response.headers.value('x-total-count'));
    } catch (e) {
      logger.output('[Navidrome] native count $path: $e');
      return null;
    }
  }

  Future<ServerLibraryStats?> _fetchLibraryStats() async {
    // The ping doubles as the latency measure and reports what the server is.
    final stopwatch = Stopwatch()..start();
    final ping = await safeRequest('/rest/ping.view');
    stopwatch.stop();
    if (ping == null) {
      // A failed run must not be cached as "the" result.
      _libraryStatsFuture = null;
      return null;
    }
    final serverType = ping['type']?.toString();
    final serverVersion = ping['serverVersion']?.toString();
    final subsonicVersion = ping['version']?.toString();
    final openSubsonic = ping['openSubsonic'] == true;

    // What this server implements beyond the base Subsonic API. The extension
    // list is the server's own answer, so showing it is a capability report
    // rather than a guess from the app version.
    final extensions = <String>[];
    if (openSubsonic) {
      final extensionResponse = await safeRequest(
        '/rest/getOpenSubsonicExtensions.view',
      );
      final raw = extensionResponse?['openSubsonicExtensions'];
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            final name = item['name']?.toString();
            if (name != null && name.isNotEmpty && !extensions.contains(name)) {
              extensions.add(name);
            }
          }
        }
      }
    }

    // The scan status reports how many songs the library has, whether a scan
    // is running, and when the last one finished.
    int? songCount;
    bool? scanning;
    DateTime? lastScan;
    final scan = await safeRequest('/rest/getScanStatus.view');
    if (scan?['scanStatus'] is Map) {
      final status = scan!['scanStatus'] as Map;
      songCount = _asInt(status['count']);
      scanning = status['scanning'] == true;
      final lastScanRaw = status['lastScan']?.toString();
      if (lastScanRaw != null && lastScanRaw.isNotEmpty) {
        lastScan = DateTime.tryParse(lastScanRaw);
      }
    }

    int? folderCount;
    final folders = await safeRequest('/rest/getMusicFolders.view');
    if (folders?['musicFolders'] is Map) {
      final list = folders!['musicFolders']['musicFolder'];
      folderCount = list is List ? list.length : (list == null ? 0 : 1);
    }

    // Counts of artists and albums, plus the total size and duration, are
    // only available through Navidrome's own API, which needs its own login.
    int? artistCount;
    int? albumCount;
    // The totals are summed song by song - a pass over the whole library that
    // takes ages on a big one. They barely ever change, so they are computed
    // once per client and every later refresh (also the status page's) reuses
    // them and stays fast.
    int? totalSize;
    int? totalDuration;
    final token = await _nativeTokenIfAvailable();
    if (token != null) {
      final headers = {'x-nd-authorization': 'Bearer $token'};
      artistCount = await _nativeCount('/api/artist', headers);
      albumCount = await _nativeCount('/api/album', headers);

      if (_cachedTotalSize != null && _cachedTotalDuration != null) {
        totalSize = _cachedTotalSize;
        totalDuration = _cachedTotalDuration;
      } else {
        // One pass over the songs in pages: the total size and duration have
        // no dedicated endpoint, so they are summed song by song.
        int sizeSum = 0;
        int durationSum = 0;
        const pageSize = 500;
        try {
          for (var start = 0; ; start += pageSize) {
            final response = await _nativeDio.get(
              '$_nativeRoot/api/song',
              queryParameters: {
                '_start': start,
                '_end': start + pageSize,
                '_sort': 'id',
              },
              options: Options(headers: headers),
            );
            final page = response.data;
            if (page is! List || page.isEmpty) {
              break;
            }
            for (final raw in page) {
              if (raw is! Map) {
                continue;
              }
              sizeSum += _asInt(raw['size']) ?? 0;
              durationSum += _asInt(raw['duration']) ?? 0;
            }
            if (page.length < pageSize) {
              break;
            }
          }
        } catch (e) {
          logger.output('[Navidrome] library totals: $e');
        }
        if (sizeSum > 0 || durationSum > 0) {
          _cachedTotalSize = totalSize = sizeSum;
          _cachedTotalDuration = totalDuration = durationSum;
        }
      }
    }

    final stats = ServerLibraryStats(
      latency: stopwatch.elapsed,
      sourceType: 'navidrome',
      serverType: (serverType == null || serverType.isEmpty)
          ? null
          : serverType,
      serverVersion: (serverVersion == null || serverVersion.isEmpty)
          ? null
          : serverVersion,
      subsonicVersion: (subsonicVersion == null || subsonicVersion.isEmpty)
          ? null
          : subsonicVersion,
      openSubsonic: openSubsonic,
      songCount: songCount,
      artistCount: artistCount,
      albumCount: albumCount,
      folderCount: folderCount,
      totalSize: totalSize,
      totalDuration: totalDuration,
      scanning: scanning,
      lastScan: lastScan,
      extensions: extensions,
    );
    return stats;
  }

  @override
  Future<MyAudioMetadata?> getSongById(String songId) async {
    final token = await _nativeTokenIfAvailable();
    if (token == null) {
      return null;
    }
    try {
      final response = await _nativeDio.get(
        '$_nativeRoot/api/song/$songId',
        options: Options(headers: {'x-nd-authorization': 'Bearer $token'}),
      );
      final data = response.data;
      if (data is! Map) {
        return null;
      }
      return _metadataFromNativeSong(data);
    } catch (e) {
      logger.output('[Navidrome] song refresh: $e');
      return null;
    }
  }

  @override
  Future<List<MyAudioMetadata>?> getSongs(int size, int offset) async {
    final response = await safeRequest(
      '/rest/search3.view',
      query: {
        'query': '',
        'albumCount': 0,
        'artistCount': 0,
        'songCount': size,
        'songOffset': offset,
      },
      errorMessage: "Failed to fetch songs",
    );

    if (response == null) {
      return null;
    }
    final songs = (normalize(response['searchResult3']['song']) ?? [])
        .map((e) => MyAudioMetadata.fromMap(e, .navidrome))
        .toList();

    if (songs.isNotEmpty) {
      logger.output('[Navidrome] Fetched ${offset + songs.length} songs...');
    }

    return songs;
  }

  @override
  Future<List<MyAudioMetadata>?> getStarredSongs() async {
    final response = await safeRequest('/rest/getStarred2.view');
    if (response == null) {
      return null;
    }

    // response['starred2'] is not empty but response['starred2']['song'] sometimes is null
    return (normalize(response['starred2']['song']) ?? [])
        .map((e) => MyAudioMetadata.fromMap(e, .navidrome))
        .toList();
  }

  @override
  Future<bool> updateStarredSongs(List<String> songIds) async {
    final response = await safeRequest('/rest/getStarred2.view');
    if (response == null) {
      return false;
    }

    final oldSongIds = (normalize(response['starred2']['song']) ?? [])
        .map((e) => e['id'].toString())
        .toList();

    final songToRemoveIds = [];
    for (int i = 0; i < oldSongIds.length; i++) {
      songToRemoveIds.add(oldSongIds[i]);
      if (songToRemoveIds.length % 100 == 0) {
        final res = await safeRequest(
          '/rest/unstar.view',
          query: {'id': songToRemoveIds},
        );
        if (res == null) {
          return false;
        }
        songToRemoveIds.clear();
      }
    }
    if (songToRemoveIds.isNotEmpty) {
      final res = await safeRequest(
        '/rest/unstar.view',
        query: {'id': songToRemoveIds},
      );

      if (res == null) {
        return false;
      }
    }

    final songToAddIds = [];
    for (int i = songIds.length - 1; i >= 0; i--) {
      songToAddIds.add(songIds[i]);
      if (songToAddIds.length % 100 == 0) {
        final res = await safeRequest(
          '/rest/star.view',
          query: {'id': songToAddIds},
        );
        if (res == null) {
          return false;
        }
        songToAddIds.clear();
      }
    }
    if (songToAddIds.isNotEmpty) {
      return await safeRequest(
            '/rest/star.view',
            query: {'id': songToAddIds},
          ) !=
          null;
    }
    return true;
  }

  @override
  Future<List<MyAudioMetadata>?> getPlaylistSongs(String playlistId) async {
    final response = await safeRequest(
      '/rest/getPlaylist.view',
      query: {'id': playlistId},
    );
    if (response == null) {
      return null;
    }
    final songs = (normalize(response?['playlist']['entry']) ?? [])
        .map((e) => MyAudioMetadata.fromMap(e, .navidrome))
        .toList();

    // The Subsonic answer is the playlist's own order, which is what "added
    // time" means here (a song's place in the playlist, not its file date).
    // The native track endpoint's row ids are playlist positions, so filtering
    // them by id only repeated this order - and its DESC form is the reverse
    // of it, which is what inverted the sort.
    return songs;
  }

  @override
  Future<List<MyAudioMetadata>?> getNewestSongs(int count) {
    return _nativeSongs(
      sort: 'createdAt',
      count: count,
      keep: (song) => true,
    );
  }

  @override
  Future<List<MyAudioMetadata>?> getMostPlayedSongs(int count) {
    return _nativeSongs(
      sort: 'playCount',
      count: count,
      keep: (song) => song.playCount > 0,
    );
  }

  /// The first [count] songs of the whole library in the native API's own
  /// order for [sort] (newest / most played / latest played first), for lists
  /// the Subsonic API has no sorted answer for. Null when the native API is
  /// unavailable; the caller then keeps what it already shows.
  Future<List<MyAudioMetadata>?> _nativeSongs({
    required String sort,
    required int count,
    required bool Function(MyAudioMetadata song) keep,
  }) async {
    final token = await _nativeTokenIfAvailable();
    if (token == null) {
      return null;
    }
    try {
      final response = await _nativeDio.get(
        '$_nativeRoot/api/song',
        queryParameters: {
          '_start': 0,
          '_end': count,
          '_sort': sort,
          '_order': 'DESC',
        },
        options: Options(headers: {'x-nd-authorization': 'Bearer $token'}),
      );
      final page = response.data;
      if (page is! List) {
        return null;
      }
      final songs = <MyAudioMetadata>[];
      for (final raw in page) {
        if (raw is! Map) {
          continue;
        }
        final song = _metadataFromNativeSong(raw);
        if (song != null && keep(song)) {
          songs.add(song);
        }
      }
      return songs;
    } catch (e) {
      logger.output('[Navidrome] native songs ($sort): $e');
      return null;
    }
  }

  /// One song row of the native API, converted to the Subsonic-shaped map the
  /// metadata parser reads (the field names differ), with the fresh dynamic
  /// values written through to the song object the parser hands back - it
  /// reuses the one the library already holds, whose fields it does not touch.
  MyAudioMetadata? _metadataFromNativeSong(Map raw) {
    final id = raw['id']?.toString();
    if (id == null || id.isEmpty) {
      return null;
    }
    final duration = raw['duration'];
    final created = (raw['createdAt'] ?? raw['created'])?.toString();
    final played = (raw['playedAt'] ?? raw['played'])?.toString();
    final song = MyAudioMetadata.fromMap({
      'id': id,
      'title': raw['title'],
      'artist': raw['artist'],
      'album': raw['album'],
      'displayAlbumArtist': raw['displayAlbumArtist'] ?? raw['albumArtist'],
      'genre': raw['genre'],
      'year': raw['year'],
      'track': raw['trackNumber'],
      'discNumber': raw['discNumber'],
      'bitRate': raw['bitRate'],
      'samplingRate': raw['samplingRate'],
      'duration': duration is num ? duration.round() : duration,
      'contentType': raw['contentType'],
      'path': raw['path'],
      'created': created,
      'played': played,
      'playCount': (raw['playCount'] as num?)?.toInt(),
      'size': raw['size'],
      'albumId': raw['albumId'],
      'artistId': raw['artistId'],
    }, .navidrome);
    song.playCount = (raw['playCount'] as num?)?.toInt() ?? song.playCount;
    final playedTime = DateTime.tryParse(played ?? '');
    if (playedTime != null && playedTime.year > 2000) {
      song.lastPlayed = playedTime;
    }
    song.created ??= DateTime.tryParse(created ?? '');
    return song;
  }

  @override
  Future<String?> createPlaylist(String name) async {
    final response = await safeRequest(
      '/rest/createPlaylist.view',
      query: {'name': name},
    );
    return response?['playlist']['id'].toString();
  }

  @override
  Future<bool> deletePlaylist(String playlistId) async {
    return await safeRequest(
          '/rest/deletePlaylist.view',
          query: {'id': playlistId},
        ) !=
        null;
  }

  @override
  Future<List<Playlist>?> getPlaylists() async {
    final response = await safeRequest('/rest/getPlaylists.view');
    return (normalize(
      response?['playlists']['playlist'],
    ))?.map((e) => Playlist(name: e['name'], id: e['id'])).toList();
  }

  @override
  Future<bool> updatePlaylistSongs(
    String playlistId,
    List<String> songIds,
  ) async {
    final oldSongIds = await getPlaylistSongs(playlistId);
    if (oldSongIds == null) {
      return false;
    }
    final songIndexToRemove = [];
    for (int i = oldSongIds.length - 1; i >= 0; i--) {
      songIndexToRemove.add(i);
      if (songIndexToRemove.length % 100 == 0) {
        final res = await safeRequest(
          '/rest/updatePlaylist.view',
          query: {
            'playlistId': playlistId,
            'songIndexToRemove': songIndexToRemove,
          },
        );
        if (res == null) {
          return false;
        }
        songIndexToRemove.clear();
      }
    }
    if (songIndexToRemove.isNotEmpty) {
      final res = await safeRequest(
        '/rest/updatePlaylist.view',
        query: {
          'playlistId': playlistId,
          'songIndexToRemove': songIndexToRemove,
        },
      );

      if (res == null) {
        return false;
      }
    }

    final songToAddIds = [];
    for (int i = 0; i < songIds.length; i++) {
      songToAddIds.add(songIds[i]);
      if (songToAddIds.length % 100 == 0) {
        final res = await safeRequest(
          '/rest/updatePlaylist.view',
          query: {'playlistId': playlistId, 'songIdToAdd': songToAddIds},
        );
        if (res == null) {
          return false;
        }
        songToAddIds.clear();
      }
    }
    if (songToAddIds.isNotEmpty) {
      return await safeRequest(
            '/rest/updatePlaylist.view',
            query: {'playlistId': playlistId, 'songIdToAdd': songToAddIds},
          ) !=
          null;
    }
    return true;
  }

  @override
  String getStreamUrl(String id) {
    // Strings only: `Uri.replace` refuses an int in queryParameters, and this
    // URL is built by hand rather than handed to Dio.
    final query = <String, String>{'id': id};
    // LAN direct hands the stored file over untouched; asking for a transcode
    // would defeat the point of staying on the local network. Without
    // maxBitRate Subsonic serves the original.
    final maxBitRate = lanDirectActive
        ? null
        : streamQualityNotifier.value.maxBitRate;
    if (maxBitRate != null) {
      // Subsonic transcodes on request: cap the bitrate and pick the container.
      query['maxBitRate'] = '$maxBitRate';
      query['format'] = streamFormatNotifier.value.subsonicValue;
    }
    return Uri.parse(baseUrl)
        .resolve('rest/stream.view')
        .replace(queryParameters: params(query))
        .toString();
  }

  @override
  Future<Uint8List?> getPictureBytes(String id, {int size = 600}) async {
    return safeRequest(
      '/rest/getCoverArt.view',
      // Navidrome can render a cover at an asked-for size; without it a
      // playlist cover is a multi-megabyte original that has to be decoded
      // every time it is shown. 600px is ample for most places the app draws
      // one; artist thumbnails ask for less.
      query: {'id': id, 'size': size},
      options: Options(responseType: ResponseType.bytes),
    );
  }

  // Subsonic-style auth travels in the query string, so this URL can be fetched
  // by anything that can reach the server (no request headers needed).
  /// Cover URLs are cached per cover id because the Subsonic auth parameters
  /// contain a fresh random salt on every call. Regenerating the URL for every
  /// metadata update gave the car a new art URI on each lyric line, which made
  /// a head unit's cover flicker; the same URL for the whole session keeps the
  /// artwork stable.
  final Map<String, String> _pictureUrlCache = {};

  @override
  String getPictureUrl(String id) =>
      _pictureUrlCache.putIfAbsent(id, () {
        return Uri.parse(baseUrl)
            .resolve('rest/getCoverArt.view')
            .replace(queryParameters: params({'id': id}))
            .toString();
      });

  @override
  bool get supportsEntityFavorites => true;

  @override
  Future<bool> setStarred(String id, bool starred) async {
    return await safeRequest(
          starred ? '/rest/star.view' : '/rest/unstar.view',
          query: {'id': id},
        ) !=
        null;
  }

  @override
  Future<Map<String, DateTime?>> getStarredIds({required bool isArtist}) async {
    final response = await safeRequest('/rest/getStarred2.view');
    if (response == null) {
      return {};
    }
    final items = normalize(
      response['starred2'][isArtist ? 'artist' : 'album'],
    );
    return {
      for (final item in items ?? [])
        item['id'].toString(): item['starred'] != null
            ? DateTime.tryParse(item['starred'].toString())
            : null,
    };
  }

  @override
  Future<String?> getAlbumNotes(String albumId) async {
    final response = await safeRequest(
      '/rest/getAlbum.view',
      query: {'id': albumId},
    );
    final notes = response?['album']?['notes']?.toString();
    return (notes == null || notes.isEmpty) ? null : notes;
  }

  @override
  Future<({String? biography, String? imageUrl})?> getArtistInfo(
    String artistId,
  ) async {
    final response = await safeRequest(
      '/rest/getArtistInfo.view',
      query: {'id': artistId},
    );
    final info = response?['artistInfo'];
    if (info == null) {
      return null;
    }
    final biography = info['biography']?.toString();
    final imageUrl = (info['largeImageUrl'] ?? info['mediumImageUrl'])
        ?.toString();
    return (
      biography: (biography == null || biography.isEmpty) ? null : biography,
      imageUrl: (imageUrl == null || imageUrl.isEmpty) ? null : imageUrl,
    );
  }

  /// Token of Navidrome's own API, obtained once. It is a different scheme from
  /// Subsonic (a bearer token from /auth/login) and is only needed for the
  /// artist image, which the Subsonic endpoint leaves out when the server has
  /// no local one.
  String? _nativeToken;

  /// Root of the server, without a trailing slash, for the native API paths.
  String get _nativeRoot {
    final url = baseUrl.trim();
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }

  Future<String?> _nativeTokenIfAvailable() async {
    final cached = _nativeToken;
    if (cached != null) {
      return cached;
    }
    try {
      final response = await _nativeDio.post(
        '$_nativeRoot/auth/login',
        data: {'username': username, 'password': password},
        options: Options(contentType: 'application/json'),
      );
      final token = response.data?['token']?.toString();
      _nativeToken = (token == null || token.isEmpty) ? null : token;
    } catch (e) {
      logger.output('[Navidrome] native login: $e');
      _nativeToken = null;
    }
    return _nativeToken;
  }

  @override
  Future<({String? imageUrl, bool hasImage})?> getArtistImageInfo(
    String artistId,
  ) async {
    final token = await _nativeTokenIfAvailable();
    if (token == null) {
      return null;
    }
    try {
      final response = await _nativeDio.get(
        '$_nativeRoot/api/artist/$artistId',
        options: Options(headers: {'x-nd-authorization': 'Bearer $token'}),
      );
      final data = response.data;
      final url = (data?['largeImageUrl'] ?? data?['imageUrl'])?.toString();
      final imageUrl = (url == null || url.isEmpty) ? null : url;
      // The same test the artist list uses: an image hash means the server has
      // its own image, and imageAbsent false means it visibly has one.
      final imageHash = data?['imageHash']?.toString() ?? '';
      final hasImage = imageHash.isNotEmpty || data?['imageAbsent'] == false;
      return (imageUrl: imageUrl, hasImage: hasImage);
    } catch (e) {
      logger.output('[Navidrome] artist image $artistId: $e');
      return null;
    }
  }

  @override
  Future<String?> getAlbumDescription(String albumId) async {
    final token = await _nativeTokenIfAvailable();
    if (token == null) {
      return null;
    }
    try {
      final response = await _nativeDio.get(
        '$_nativeRoot/api/album/$albumId',
        options: Options(headers: {'x-nd-authorization': 'Bearer $token'}),
      );
      final data = response.data;
      final description = data?['description']?.toString();
      final comment = data?['comment']?.toString();
      final value = (description != null && description.trim().isNotEmpty)
          ? description
          : comment;
      return (value == null || value.trim().isEmpty) ? null : value;
    } catch (e) {
      logger.output('[Navidrome] album description $albumId: $e');
      return null;
    }
  }

  @override
  Future<
    List<
      ({
        String id,
        String name,
        bool hasImage,
        String? biography,
        String? imageUrl,
      })
    >?
  >
  getArtistSummaries() async {
    final token = await _nativeTokenIfAvailable();
    if (token == null) {
      return null;
    }

    const pageSize = 500;
    final result =
        <
          ({
            String id,
            String name,
            bool hasImage,
            String? biography,
            String? imageUrl,
          })
        >[];
    try {
      for (var start = 0; ; start += pageSize) {
        final response = await _nativeDio.get(
          '$_nativeRoot/api/artist',
          queryParameters: {
            '_start': start,
            '_end': start + pageSize,
            '_sort': 'name',
            '_order': 'ASC',
          },
          options: Options(headers: {'x-nd-authorization': 'Bearer $token'}),
        );
        final page = response.data;
        if (page is! List || page.isEmpty) {
          break;
        }
        for (final raw in page) {
          if (raw is! Map) {
            continue;
          }
          final id = raw['id']?.toString() ?? '';
          final name = raw['name']?.toString() ?? '';
          if (id.isEmpty || name.isEmpty) {
            continue;
          }
          final imageHash = raw['imageHash']?.toString() ?? '';
          final biography = raw['biography']?.toString();
          final imageUrl = raw['largeImageUrl']?.toString();
          result.add((
            id: id,
            name: name,
            // The list reports imageHash when the server has one, and
            // imageAbsent when it really has none.
            hasImage: imageHash.isNotEmpty || raw['imageAbsent'] == false,
            biography: (biography == null || biography.isEmpty)
                ? null
                : biography,
            imageUrl: (imageUrl == null || imageUrl.isEmpty) ? null : imageUrl,
          ));
        }
        if (page.length < pageSize) {
          break;
        }
      }
    } catch (e) {
      logger.output('[Navidrome] artist summaries: $e');
      return result.isEmpty ? null : result;
    }
    return result;
  }

  /// The `{start, value}` rows of Navidrome's own `/api/song/{id}` lyric.
  ///
  /// The native API keeps the TTML parser's separate lines: an original and its
  /// translation share a `start`, in order. It has no word timing, though.
  Future<List<({int start, String value})>> _nativeLyricRows(
    String songId,
  ) async {
    final token = await _nativeTokenIfAvailable();
    if (token == null) {
      return const [];
    }
    try {
      final response = await _nativeDio.get(
        '$_nativeRoot/api/song/$songId',
        options: Options(headers: {'x-nd-authorization': 'Bearer $token'}),
      );
      final data = response.data;
      if (data is! Map) {
        return const [];
      }
      final raw = data['lyrics'];
      if (raw is! String || raw.trim().isEmpty) {
        return const [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        return const [];
      }
      final lines = <({int start, String value})>[];
      for (final entry in decoded) {
        if (entry is! Map) {
          continue;
        }
        final items = entry['line'];
        if (items is! List) {
          continue;
        }
        for (final item in items) {
          if (item is! Map) {
            continue;
          }
          final start = item['start'];
          final value = item['value'];
          if (start is num && value is String && value.trim().isNotEmpty) {
            lines.add((start: start.toInt(), value: value));
          }
        }
        // Every entry is another language/version of the same lyric; the first
        // one with lines is the one the server would show.
        if (lines.isNotEmpty) {
          break;
        }
      }
      return lines;
    } catch (e) {
      logger.output('[Navidrome] native lyrics: $e');
      return const [];
    }
  }

  /// The enhanced (OpenSubsonic) structured lyrics, where Navidrome exposes the
  /// per-character cues of a word-timed lyric.
  Future<List<NavidromeCueLyric>> _enhancedCueLines(String songId) async {
    final response = await safeRequest(
      '/rest/getLyricsBySongId.view',
      query: {'id': songId, 'enhanced': true},
    );
    if (response == null) {
      return const [];
    }
    final lyricsList = response['lyricsList'];
    if (lyricsList is! Map || lyricsList['structuredLyrics'] is! List) {
      return const [];
    }
    final result = <NavidromeCueLyric>[];
    for (final entry in (lyricsList['structuredLyrics'] as List)) {
      if (entry is! Map) {
        continue;
      }
      final cueLines = entry['cueLine'];
      if (cueLines is! List) {
        continue;
      }
      for (final raw in cueLines) {
        if (raw is! Map) {
          continue;
        }
        final start = raw['start'];
        final value = raw['value'];
        if (start is! num || value is! String) {
          continue;
        }
        final cues = <NavidromeCue>[];
        final rawCues = raw['cue'];
        if (rawCues is List) {
          for (final rawCue in rawCues) {
            if (rawCue is! Map) {
              continue;
            }
            final cueStart = rawCue['start'];
            final cueValue = rawCue['value'];
            if (cueStart is! num || cueValue is! String) {
              continue;
            }
            final cueEnd = rawCue['end'];
            final byteStart = rawCue['byteStart'];
            final byteEnd = rawCue['byteEnd'];
            cues.add(
              NavidromeCue(
                start: cueStart.toInt(),
                end: cueEnd is num ? cueEnd.toInt() : null,
                value: cueValue,
                byteStart: byteStart is num ? byteStart.toInt() : null,
                byteEnd: byteEnd is num ? byteEnd.toInt() : null,
              ),
            );
          }
        }
        if (cues.isEmpty) {
          continue;
        }
        final end = raw['end'];
        result.add(
          NavidromeCueLyric(
            start: start.toInt(),
            end: end is num ? end.toInt() : null,
            value: value,
            cues: cues,
          ),
        );
      }
      if (result.isNotEmpty) {
        break;
      }
    }
    return result;
  }

  @override
  Future<String> getLyricsById(String songId) async {
    // Two server voices have to be combined:
    //  * Navidrome's enhanced structured lyrics carry `cueLine`, the per-word
    //    timing of a word-timed TTML lyric (the plain response drops it);
    //  * the native `/api/song/{id}` lyric keeps the original and translation
    //    as separate rows, which the structured `line.value` glues together
    //    with the romanisation.
    // Rebuilding a TTML from both gives the app real word timing, translations
    // and the server's own romanisation, exactly like a local TTML sidecar.
    final rows = await _nativeLyricRows(songId);
    final cueLines = await _enhancedCueLines(songId);
    if (cueLines.isNotEmpty) {
      final ttml = navidromeCueLyricsToTtml(cueLines, rows);
      if (ttml.trim().isNotEmpty) {
        return ttml;
      }
    }
    if (rows.isNotEmpty) {
      return nativeLyricsToTtml(rows);
    }

    final response = await safeRequest(
      '/rest/getLyricsBySongId.view',
      query: {'id': songId, 'enhanced': true},
    );

    if (response == null) {
      return '';
    }

    final lyricsList = response['lyricsList'];

    if (lyricsList != null && lyricsList['structuredLyrics'] != null) {
      final List structured = lyricsList['structuredLyrics'];

      if (structured.isNotEmpty) {
        return structuredLyricsToLrc(structured);
      }
    }

    final lyrics = response['lyrics'];

    if (lyrics != null) {
      return lyrics['value'] ?? '';
    }

    return '';
  }

  @override
  Future<bool> downloadSong(
    String songId,
    String savePath, {
    CancelToken? cancelToken,
    StreamQuality? quality,
    void Function(int received, int total)? onProgress,
  }) async {
    if (quality != null && !quality.transcodes) {
      // "Original" downloads the stored file instead of a transcoded stream.
      return downloadOriginal(
        songId,
        savePath,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
    if (quality != null) {
      final query = <String, String>{
        'id': songId,
        'maxBitRate': '${quality.maxBitRate}',
        'format': streamFormatNotifier.value.subsonicValue,
      };
      final url = Uri.parse(baseUrl)
          .resolve('rest/stream.view')
          .replace(queryParameters: params(query))
          .toString();
      return _download(
        url,
        savePath,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
    return _download(
      getStreamUrl(songId),
      savePath,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  /// `/rest/download` with `format=raw&bitrate=0` hands over the file itself,
  /// where `/rest/stream` would honour the stream quality settings. A download
  /// is meant to be the original.
  @override
  Future<bool> downloadOriginal(
    String songId,
    String savePath, {
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final url = Uri.parse(baseUrl)
        .resolve('rest/download.view')
        .replace(
          queryParameters: params({
            'id': songId,
            'format': 'raw',
            'bitrate': '0',
          }),
        )
        .toString();
    return _download(
      url,
      savePath,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  Future<bool> _download(
    String url,
    String savePath, {
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    try {
      final response = await dio.download(
        url,
        savePath,
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) =>
            onProgress?.call(received, total),
      );
      return response.statusCode == 200;
    } on DioException catch (e) {
      logger.output('[$runtimeType] Download failed: ${e.message}');
      return false;
    } catch (e) {
      logger.output('[$runtimeType] Download failed: $e');
      return false;
    }
  }

  @override
  Future<List<({String name, String? id})>> getSimilarArtists(
    String artistId,
  ) async {
    final response = await safeRequest(
      '/rest/getArtistInfo2.view',
      query: {'id': artistId},
    );
    final entries = normalize(response?['artistInfo2']?['similarArtist']) ?? [];
    return [
      for (final entry in entries)
        if ((entry['name']?.toString() ?? '').isNotEmpty)
          (
            name: entry['name'].toString(),
            id: entry['id']?.toString(),
          ),
    ];
  }

  @override
  Future<List<MyAudioMetadata>?> getRandomSongs(int count) async {
    final response = await safeRequest(
      '/rest/getRandomSongs.view',
      query: {'size': count},
    );
    if (response == null) {
      return null;
    }
    return (normalize(response['randomSongs']?['song']) ?? [])
        .map((e) => MyAudioMetadata.fromMap(e, .navidrome))
        .toList();
  }

  @override
  Future<bool> scrobble(String songId) async {
    return await safeRequest(
          '/rest/scrobble.view',
          query: {'id': songId},
          errorMessage: 'Failed to scrobble',
        ) !=
        null;
  }

  @override
  Future<void> reportPlaybackProgress(
    String songId,
    Duration position, {
    bool paused = false,
    double speed = 1.0,
  }) async {
    // The OpenSubsonic playback report carries the exact position and state.
    // Servers that predate it answer with an error, so the standard scrobble
    // "now playing" update is used instead.
    final reported = await safeRequest(
      '/rest/reportPlayback.view',
      query: {
        'mediaId': songId,
        'mediaType': 'song',
        'positionMs': position.inMilliseconds,
        'state': paused ? 'paused' : 'playing',
        'playbackRate': speed,
        'ignoreScrobble': true,
      },
    );
    if (reported != null) {
      return;
    }
    await safeRequest(
      '/rest/scrobble.view',
      query: {
        'id': songId,
        'submission': false,
        'position': position.inSeconds,
      },
    );
  }

  /// Tri-state: null until a probe has run, then whether this server answers
  /// the OpenSubsonic play-queue endpoints.
  bool? _cloudPlayQueueSupported;

  @override
  bool get supportsCloudPlayQueue => _cloudPlayQueueSupported != false;

  /// One read of the server's queue that also settles support.
  ///
  /// `status=ok` is the normal answer. Error code 0 is what a server that does
  /// not implement the endpoint returns; code 70 (not found) is how some
  /// servers say the user simply has no queue yet, which is still a working
  /// endpoint. Anything else - a timeout, a login problem - is not cached, so
  /// the next probe can still find the feature.
  Future<({bool supported, CloudPlayQueue? queue})> _readPlayQueue() async {
    try {
      final res = await getWithFailover(
        '/rest/getPlayQueue.view',
        queryParameters: params(),
      );
      final data = res.data;
      final response = data is Map ? data['subsonic-response'] : null;
      if (response is Map && response['status'] == 'ok') {
        _cloudPlayQueueSupported = true;
        return (
          supported: true,
          queue: CloudPlayQueue.fromSubsonic(response['playQueue']),
        );
      }

      final error = response is Map ? response['error'] : null;
      final code = error is Map ? error['code'] : null;
      if (code == 0) {
        _cloudPlayQueueSupported = false;
        return (supported: false, queue: null);
      }
      if (code == 70) {
        _cloudPlayQueueSupported = true;
        return (supported: true, queue: CloudPlayQueue.empty);
      }
    } catch (error) {
      logger.output('[Navidrome] play queue read: $error');
    }

    return (supported: _cloudPlayQueueSupported ?? false, queue: null);
  }

  @override
  Future<bool> probeCloudPlayQueue() async {
    final cached = _cloudPlayQueueSupported;
    if (cached != null) {
      return cached;
    }
    return (await _readPlayQueue()).supported;
  }

  @override
  Future<CloudPlayQueue?> getPlayQueue() async {
    if (_cloudPlayQueueSupported == false) {
      return null;
    }
    return (await _readPlayQueue()).queue;
  }

  @override
  Future<bool> savePlayQueue(
    List<String> songIds, {
    required String? currentId,
    Duration position = Duration.zero,
  }) async {
    if (songIds.isEmpty) {
      return false;
    }
    if (!await probeCloudPlayQueue()) {
      return false;
    }
    final response = await safeRequest(
      '/rest/savePlayQueue.view',
      query: buildSavePlayQueueQuery(
        songIds,
        currentId: currentId,
        position: position,
      ),
    );
    return response != null;
  }
}

/// The query `savePlayQueue` takes. Kept out of the request so the shape the
/// endpoint expects is testable without a server: repeated `id` parameters,
/// the current song's id and the position in milliseconds.
@visibleForTesting
Map<String, dynamic> buildSavePlayQueueQuery(
  List<String> songIds, {
  required String? currentId,
  Duration position = Duration.zero,
}) {
  final positionMs = position.inMilliseconds;
  return {
    'id': List.of(songIds),
    if (currentId != null && currentId.isNotEmpty) 'current': currentId,
    'position': positionMs < 0 ? 0 : positionMs,
  };
}

/// Formats milliseconds as `MM:SS.mmm`, the timestamp shape the LRC parser
/// understands for both line and angle-bracket word timestamps.
String _formatLrcTime(int milliseconds) {
  final minute = (milliseconds ~/ 60000).toString().padLeft(2, '0');
  final second = ((milliseconds % 60000) ~/ 1000).toString().padLeft(2, '0');
  final milli = (milliseconds % 1000).toString().padLeft(3, '0');
  return '$minute:$second.$milli';
}

/// Converts OpenSubsonic structured lyrics into LRC text: plain entries
/// become `[mm:ss.mmm]line` lines (as before), while entries carrying the
/// v2 karaoke extension (`cueLine`/`cue`, served by Navidrome 0.63+ for
/// TTML sidecars) keep their word timing as angle-bracket word timestamps.
/// `kind=translation` entries are emitted as same-timestamp lines so they
/// show up as translations.
@visibleForTesting
String structuredLyricsToLrc(List structured) {
  final entries = structured.whereType<Map>().toList();
  if (entries.isEmpty) {
    return '';
  }

  Map? cuedEntry;
  Map? plainEntry;
  var maxLength = 0;

  for (final entry in entries) {
    final kind = entry['kind'];
    final cueLines = entry['cueLine'];
    final lines = entry['line'];

    if (cuedEntry == null &&
        cueLines is List &&
        cueLines.isNotEmpty &&
        (kind == null || kind == 'main')) {
      cuedEntry = entry;
    }

    if (lines is List && lines.isNotEmpty) {
      final value = lines.first['value'];
      if (value is String && value.length > maxLength) {
        plainEntry = entry;
        maxLength = value.length;
      }
    }
  }

  final buffer = StringBuffer();

  if (cuedEntry != null) {
    _writeCuedEntry(buffer, cuedEntry, entries);
  } else if (plainEntry != null) {
    _writePlainEntry(buffer, plainEntry, entries);
  }

  return buffer.toString();
}

void _writeCuedEntry(StringBuffer buffer, Map entry, List entries) {
  final offset = _intOf(entry['offset']);
  final translations = _translationLines(entries);

  // Agent layers (background vocals etc.) share one index; the main layer
  // comes first per the spec, so its start timestamps the line.
  final layers = <int, List<Map>>{};
  for (final cueLine in (entry['cueLine'] as List).whereType<Map>()) {
    final index = cueLine['index'];
    if (index is num) {
      layers.putIfAbsent(index.toInt(), () => []).add(cueLine);
    }
  }

  final lines = entry['line'] is List ? entry['line'] as List : const [];

  for (final index in layers.keys.toList()..sort()) {
    final cueLines = layers[index]!;
    final lineMeta = index >= 0 && index < lines.length ? lines[index] : null;
    final fallbackStart = lineMeta is Map && lineMeta['start'] is num
        ? lineMeta['start'] as num
        : null;
    final startRaw = cueLines.first['start'];
    final start = startRaw is num ? startRaw : fallbackStart;
    if (start == null) {
      continue;
    }
    final lineStart = start.toInt() + offset;

    final cues = <(int, String)>[];
    for (final cueLine in cueLines) {
      for (final cue
          in ((cueLine['cue'] ?? const []) as List).whereType<Map>()) {
        final cueStart = cue['start'];
        if (cueStart is! num) {
          continue;
        }
        final text = _cueText(cueLine, cue);
        if (text.isEmpty) {
          continue;
        }
        cues.add((cueStart.toInt() + offset, text));
      }
    }
    cues.sort((a, b) => a.$1.compareTo(b.$1));

    buffer.write('[${_formatLrcTime(lineStart)}]');
    for (final (cueStart, text) in cues) {
      buffer.write('<${_formatLrcTime(cueStart)}>$text');
    }
    buffer.write('\n');

    _writeTranslations(buffer, translations, lineStart);
  }
}

void _writePlainEntry(StringBuffer buffer, Map entry, List entries) {
  final offset = _intOf(entry['offset']);
  final translations = _translationLines(entries);

  for (final line in ((entry['line'] ?? const []) as List).whereType<Map>()) {
    final start = line['start'];
    final lineStart = (start is num ? start.toInt() : 0) + offset;
    buffer.write('[${_formatLrcTime(lineStart)}]${line['value'] ?? ''}\n');
    _writeTranslations(buffer, translations, lineStart);
  }
}

Map<int, List<String>> _translationLines(List entries) {
  final translations = <int, List<String>>{};
  for (final entry in entries.whereType<Map>()) {
    if (entry['kind'] != 'translation') {
      continue;
    }
    final offset = _intOf(entry['offset']);
    final lines = entry['line'];
    if (lines is! List) {
      continue;
    }
    for (final line in lines.whereType<Map>()) {
      final start = line['start'];
      final value = line['value'];
      if (start is num && value is String && value.trim().isNotEmpty) {
        translations.putIfAbsent(start.toInt() + offset, () => []).add(value);
      }
    }
  }
  return translations;
}

void _writeTranslations(
  StringBuffer buffer,
  Map<int, List<String>> translations,
  int lineStart,
) {
  for (final text in translations[lineStart] ?? const <String>[]) {
    buffer.write('[${_formatLrcTime(lineStart)}]$text\n');
  }
}

/// Resolves a cue's text: byte offsets into the cueLine value are
/// authoritative and inclusive on both ends per the v2 spec (they preserve
/// exact spacing, e.g. between CJK words), falling back to the cue's own
/// value.
String _cueText(Map cueLine, Map cue) {
  final value = cueLine['value'];
  final byteStart = cue['byteStart'];
  final byteEnd = cue['byteEnd'];
  if (value is String && byteStart is num && byteEnd is num) {
    final bytes = utf8.encode(value);
    final start = byteStart.toInt();
    final end = byteEnd.toInt();
    if (start >= 0 && end < bytes.length && start <= end) {
      return utf8.decode(bytes.sublist(start, end + 1), allowMalformed: true);
    }
  }
  return cue['value'] is String ? cue['value'] as String : '';
}

int _intOf(dynamic raw) => raw is num ? raw.toInt() : 0;


/// Builds a line-level TTML document from Navidrome's native lyric lines,
/// keeping lines that share a `start` with the sung line as translations.
///
/// Navidrome hands a TTML lyric back as `{start, value}` rows in order: the sung
/// line first, then its translation at the same start. Rebuilding a TTML lets
/// the existing parser attach the translation to the line and lets every page
/// (lyrics view, car, editor) keep working unchanged.
@visibleForTesting
String nativeLyricsToTtml(List<({int start, String value})> lines) {
  if (lines.isEmpty) {
    return '';
  }
  final order = <int>[];
  final groups = <int, List<String>>{};
  for (final line in lines) {
    final values = groups.putIfAbsent(line.start, () {
      order.add(line.start);
      return <String>[];
    });
    values.add(line.value);
  }
  order.sort();

  final buffer = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>')
    ..write(
      '<tt xmlns="http://www.w3.org/ns/ttml" '
      'xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>',
    );
  for (var i = 0; i < order.length; i++) {
    final start = order[i];
    final values = groups[start]!;
    final original = values.first.trim();
    if (original.isEmpty) {
      continue;
    }
    final end = i + 1 < order.length ? order[i + 1] : null;
    buffer
      ..write('<p begin="${_ttmlClock(start)}"')
      ..write(end == null ? '' : ' end="${_ttmlClock(end)}"')
      ..write('>')
      ..write(_escapeTtmlText(original));
    for (final value in values.skip(1)) {
      if (!_looksLikeTranslation(value)) {
        continue;
      }
      buffer.write(
        '<span ttm:role="x-translation">${_escapeTtmlText(value.trim())}</span>',
      );
    }
    buffer.write('</p>');
  }
  buffer.write('</div></body></tt>');
  return buffer.toString();
}

bool _looksLikeTranslation(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  final hasKana = RegExp(r'[\u3040-\u30ff]').hasMatch(trimmed);
  final hasHan = RegExp(r'[\u4e00-\u9fff]').hasMatch(trimmed);
  // A second row with Han but no kana is a translation; kana means another
  // Japanese sung layer, and pure latin is a romanisation we compute ourselves.
  return hasHan && !hasKana;
}

String _ttmlClock(int milliseconds) {
  final total = milliseconds < 0 ? 0 : milliseconds;
  final hours = total ~/ 3600000;
  final minutes = (total % 3600000) ~/ 60000;
  final seconds = (total % 60000) ~/ 1000;
  final millis = total % 1000;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(hours)}:${two(minutes)}:${two(seconds)}.'
      '${millis.toString().padLeft(3, '0')}';
}

String _escapeTtmlText(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');


/// One timed character/word cue of an enhanced Navidrome lyric.
class NavidromeCue {
  const NavidromeCue({
    required this.start,
    this.end,
    required this.value,
    this.byteStart,
    this.byteEnd,
  });

  final int start;
  final int? end;
  final String value;

  /// Offsets of this cue inside the line's flattened value. They are UTF-16
  /// byte offsets (the server counts two bytes per code unit).
  final int? byteStart;
  final int? byteEnd;
}

/// One enhanced structured lyric line, with its per-word cues.
class NavidromeCueLyric {
  const NavidromeCueLyric({
    required this.start,
    this.end,
    required this.value,
    required this.cues,
  });

  final int start;
  final int? end;

  /// The flattened server value: original + translation + romanisation.
  final String value;

  final List<NavidromeCue> cues;
}

/// Builds a word-timed TTML from the enhanced cues plus the native rows.
///
/// The enhanced response gives the per-character timing but flattens each
/// line's original, translation and romanisation into one string; the native
/// rows keep the original and translation apart. Both are combined here so the
/// app can parse the same structure it gets from a local `.ttml` sidecar.
String navidromeCueLyricsToTtml(
  List<NavidromeCueLyric> cueLines,
  List<({int start, String value})> nativeRows,
) {
  if (cueLines.isEmpty) {
    return '';
  }
  final rowsByStart = <int, List<String>>{};
  for (final row in nativeRows) {
    rowsByStart.putIfAbsent(row.start, () => []).add(row.value);
  }
  // The native rows and the enhanced cue lines do not always share the same
  // timestamps (one may come from a slightly different lyric variant), but the
  // sung text is the same. Key the translations by that text as well.
  final translationsByStart = <int, List<String>>{};
  final translationsByText = <String, List<String>>{};
  for (final entry in rowsByStart.entries) {
    final original = entry.value.first.trim();
    for (final value in entry.value.skip(1)) {
      if (!_looksLikeTranslation(value)) {
        continue;
      }
      translationsByStart.putIfAbsent(entry.key, () => []).add(value.trim());
      if (original.isNotEmpty) {
        translationsByText
            .putIfAbsent(_normalizedLyricText(original), () => [])
            .add(value.trim());
      }
    }
  }

  final buffer = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>')
    ..write(
      '<tt xmlns="http://www.w3.org/ns/ttml" '
      'xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>',
    );
  for (var i = 0; i < cueLines.length; i++) {
    final line = cueLines[i];
    final original = line.cues.map((cue) => cue.value).join();
    if (original.trim().isEmpty) {
      continue;
    }
    final lineEnd = line.end ?? (i + 1 < cueLines.length ? cueLines[i + 1].start : null);
    buffer
      ..write('<p begin="${_ttmlClock(line.start)}"')
      ..write(lineEnd == null ? '' : ' end="${_ttmlClock(lineEnd)}"')
      ..write('>');
    for (var j = 0; j < line.cues.length; j++) {
      final cue = line.cues[j];
      final cueEnd = cue.end ??
          (j + 1 < line.cues.length ? line.cues[j + 1].start : lineEnd);
      buffer
        ..write('<span begin="${_ttmlClock(cue.start)}"')
        ..write(cueEnd == null ? '' : ' end="${_ttmlClock(cueEnd)}"')
        ..write('>')
        ..write(_escapeTtmlText(cue.value))
        ..write('</span>');
    }

    final valueOriginal = _valueOriginal(line, original);
    var rest = line.value;
    if (rest.startsWith(valueOriginal)) {
      rest = rest.substring(valueOriginal.length);
    } else if (rest.startsWith(original)) {
      rest = rest.substring(original.length);
    } else {
      rest = '';
    }
    // The enhanced value is a TTML paragraph flattened into
    // original + translation + romanisation, with no separator. The original
    // is known from the cues; the rest starts with the translation (CJK) and
    // ends with the romanisation (latin). Splitting there keeps one translation
    // per line even when the same lyric repeats in the song, which native-row
    // matching got wrong (a repeated chorus produced the same text two or three
    // times on one line).
    final split = _splitFlattenedRemainder(rest);
    final nativeTranslations =
        translationsByText[_normalizedLyricText(original)] ??
        translationsByStart[line.start] ??
        const <String>[];
    final translation = split.translation ??
        (nativeTranslations.isEmpty ? null : nativeTranslations.first);
    if (split.romanization != null) {
      buffer.write(
        '<span ttm:role="x-roman">${_escapeTtmlText(split.romanization!)}</span>',
      );
    }
    if (translation != null) {
      buffer.write(
        '<span ttm:role="x-translation">${_escapeTtmlText(translation)}</span>',
      );
    }
    buffer.write('</p>');
  }
  buffer.write('</div></body></tt>');
  return buffer.toString();
}

/// The sung text as it appears inside the flattened line value.
///
/// The native rows sometimes use an ideographic space around a word while the
/// cues do not, so the cue byte ranges into the value are used when available;
/// otherwise the cue text itself is the best guess.
String _valueOriginal(NavidromeCueLyric line, String original) {
  final first = line.cues.first;
  final last = line.cues.last;
  final start = first.byteStart;
  final end = last.byteEnd;
  if (start != null && end != null) {
    final startUnit = start ~/ 2;
    final endUnit = end ~/ 2;
    if (startUnit >= 0 && endUnit > startUnit && endUnit <= line.value.length) {
      final slice = line.value.substring(startUnit, endUnit);
      final normalizedSlice = _normalizedLyricText(slice);
      if (normalizedSlice == _normalizedLyricText(original)) {
        return slice;
      }
    }
  }
  return original;
}

String _normalizedLyricText(String text) =>
    text.replaceAll(RegExp(r'[\s\u3000]+'), '');

/// Splits the part after the sung text into translation (CJK) and
/// romanisation (latin).
///
/// The server concatenates both with no separator, but the boundary is a script
/// change: the translation is CJK and the romanisation is latin.
({String? translation, String? romanization}) _splitFlattenedRemainder(
  String rest,
) {
  final trimmed = rest.trim();
  if (trimmed.isEmpty) {
    return (translation: null, romanization: null);
  }
  final cjk = RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]');
  final latin = RegExp(r"[A-Za-zÀ-ÿ]").firstMatch(trimmed);
  if (latin == null) {
    return (
      translation: cjk.hasMatch(trimmed) ? trimmed : null,
      romanization: null,
    );
  }
  final before = trimmed.substring(0, latin.start).trim();
  final after = trimmed.substring(latin.start).trim();
  return (
    translation: cjk.hasMatch(before) ? before : null,
    romanization: after.isEmpty ? null : after,
  );
}

