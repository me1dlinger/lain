import 'dart:async';

import 'package:dio/dio.dart';
import 'package:lain/base/data/cloud_play_queue.dart';
import 'package:lain/base/services/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/server_stats.dart';
import 'package:lain/base/data/stream_quality.dart';
import 'package:lain/base/my_audio_metadata.dart';

StreamClient? streamClient;

abstract class StreamClient {
  /// Mutable: a server may be reachable at two addresses and the app switches
  /// to the other one when this one stops answering.
  String baseUrl;
  final String username;
  final String password;

  /// The same server's other address (public vs LAN), tried when a request
  /// fails because the current address is not reachable.
  String? alternativeBaseUrl;

  /// Called when the client moves to the alternative address, so the server
  /// record and the settings page can name the address actually in use.
  void Function(String url)? onAddressChanged;

  @protected
  late final Dio dio;

  StreamClient({
    required this.baseUrl,
    required this.username,
    required this.password,
  });

  @protected
  List<Map<String, dynamic>>? normalize(dynamic data) {
    if (data == null) {
      return null;
    }
    return (data as List).cast();
  }

  /// Address as the client's own requests should use it; clients that rewrite
  /// the stored address (Feiniu appends its API path) override this.
  String normalizeBaseUrl(String url) => url;

  /// Switches to the server's other address. False when there is none left.
  bool switchToAlternative() {
    final other = alternativeBaseUrl;
    if (other == null || other.isEmpty || other == baseUrl) {
      return false;
    }
    final normalized = normalizeBaseUrl(other);
    alternativeBaseUrl = baseUrl;
    baseUrl = normalized;
    dio.options.baseUrl = normalized;
    return true;
  }

  static bool isNetworkFailure(Object error) {
    if (error is! DioException) {
      return false;
    }
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      default:
        return false;
    }
  }

  /// Sends a GET request. When the current address fails, the same request is
  /// tried against the server's other address and the app only moves there if
  /// *that* request actually succeeds.
  ///
  /// Switching on the bare failure - as this used to - meant one flaky timeout
  /// against a perfectly good public address moved the whole app back to the
  /// LAN address, where the next request failed and moved it again.
  @protected
  Future<Response<dynamic>> getWithFailover(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    try {
      return await dio.get(
        path,
        queryParameters: queryParameters,
        options: options,
      );
    } catch (error) {
      final other = alternativeBaseUrl;
      if (!isNetworkFailure(error) ||
          other == null ||
          other.isEmpty ||
          other == baseUrl) {
        rethrow;
      }

      final otherUrl = normalizeBaseUrl(other);
      final probe = Dio(
        BaseOptions(
          baseUrl: otherUrl,
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 15),
        ),
      );
      final Response<dynamic> response;
      try {
        response = await probe.get(
          path,
          queryParameters: queryParameters,
          options: options,
        );
      } catch (_) {
        // The other address does not answer either: this is not an address
        // problem, so keep the current one and let the caller see the error.
        rethrow;
      }

      alternativeBaseUrl = baseUrl;
      baseUrl = otherUrl;
      dio.options.baseUrl = otherUrl;
      onAddressChanged?.call(otherUrl);
      logger.output('[${runtimeType}] switched to $baseUrl');
      return response;
    }
  }

  Future<bool> ping();

  Future<int> getSongCount() async {
    return 0;
  }

  Future<List<MyAudioMetadata>?> getSongs(int size, int offset);

  /// Fetches one song's current metadata from the server, when the source can
  /// answer for a single id. Used by the "refresh tag cache" action.
  Future<MyAudioMetadata?> getSongById(String songId) async => null;

  Future<List<MyAudioMetadata>?> getStarredSongs();

  Future<bool> updateStarredSongs(List<String> songIds);

  Future<List<Playlist>?> getPlaylists();

  Future<String?> createPlaylist(String name);

  Future<bool> deletePlaylist(String playlistId);

  Future<List<MyAudioMetadata>?> getPlaylistSongs(String playlistId);

  Future<bool> updatePlaylistSongs(String playlistId, List<String> songIds);

  String getStreamUrl(String id);

  Map<String, String>? get headers => null;

  Future<Uint8List?> getPictureBytes(String songId, {int size = 600});

  /// A URL anyone on the network can fetch to get the cover art, or null when
  /// the source cannot expose one (local files, header-authenticated servers).
  /// System media UIs and car head units read this from the media session
  /// metadata, so it must not require request headers.
  String? getPictureUrl(String songId) => null;

  Future<String> getLyricsById(String songId);

  /// Fetches the song to [savePath]. [onProgress] receives bytes received and
  /// the expected total (zero when the server sends no length); sources that
  /// cannot report a transfer must leave it uncalled rather than guess.
  Future<bool> downloadSong(
    String songId,
    String savePath, {
    CancelToken? cancelToken,
    StreamQuality? quality,
    void Function(int received, int total)? onProgress,
  });

  /// Fetches the song as the server stores it, for the user to keep - unlike
  /// [downloadSong], which is what the offline cache holds and may be a
  /// transcoded copy. Sources without a "give me the original" endpoint inherit
  /// this.
  Future<bool> downloadOriginal(
    String songId,
    String savePath, {
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) => downloadSong(
    songId,
    savePath,
    cancelToken: cancelToken,
    onProgress: onProgress,
  );

  Future<bool> scrobble(String songId);

  /// A fresh random selection from the server's whole library, or null when
  /// the source has no such endpoint.
  Future<List<MyAudioMetadata>?> getRandomSongs(int count) async => null;

  /// Keeps the server's "now playing" entry in step with the phone: the track,
  /// how far it has played and whether it is paused. Sources without such an
  /// endpoint simply ignore it.
  Future<void> reportPlaybackProgress(
    String songId,
    Duration position, {
    bool paused = false,
    double speed = 1.0,
  }) async {}

  /// Whether this source can star a whole album or artist (as opposed to single
  /// songs only). Local libraries answer true through their own store.
  bool get supportsEntityFavorites => false;

  /// Stars or unstars an album or an artist.
  Future<bool> setStarred(String id, bool starred) async => false;

  /// Ids of the starred albums, or of the starred artists, each with the time it
  /// was starred (null when the server does not report one).
  Future<Map<String, DateTime?>> getStarredIds({
    required bool isArtist,
  }) async => {};

  /// The album's description/notes, or null when the source has none.
  Future<String?> getAlbumNotes(String albumId) async => null;

  /// The album's description from the source's own API, for a server that keeps
  /// one its Subsonic endpoint does not expose. Null when there is none.
  Future<String?> getAlbumDescription(String albumId) async => null;

  /// Biography and image URL for an artist, or null when the source has none.
  Future<({String? biography, String? imageUrl})?> getArtistInfo(
    String artistId,
  ) async => null;

  /// Artists the source considers similar, by name. Empty when unsupported.
  Future<List<({String name, String? id})>> getSimilarArtists(
    String artistId,
  ) async => const [];

  /// An artist's own image presence and external image URL from the source's
  /// native API, for a server that reports them outside its Subsonic endpoint.
  /// Null when the source cannot answer.
  Future<({String? imageUrl, bool hasImage})?> getArtistImageInfo(
    String artistId,
  ) async => null;

  /// Every artist with its id, whether the server has an image for it, and its
  /// biography, from the source's own list API. Null when unsupported.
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
  getArtistSummaries() async => null;

  /// The newest songs of the library (added on the server, whatever the local
  /// cache still holds), newest first, or null when the source cannot answer.
  /// Used to refresh the recently-added list without a full sync.
  Future<List<MyAudioMetadata>?> getNewestSongs(int count) async => null;

  /// The most played songs, most played first, or null when unsupported.
  Future<List<MyAudioMetadata>?> getMostPlayedSongs(int count) async => null;

  /// A snapshot of the server and its library for the stats card and the
  /// server status page, or null when the source has no such endpoint.
  Future<ServerLibraryStats?> libraryStats({bool forceRefresh = false}) async =>
      null;

  /// Asks the server to rescan its library. False when the source cannot, or
  /// the server refused.
  Future<bool> startScan() async => false;

  /// Whether this source has an OpenSubsonic play queue shared between
  /// devices. Sources without one keep everything local.
  bool get supportsCloudPlayQueue => false;

  /// Confirms with the server that it answers the play-queue endpoints. A
  /// source that cannot is never asked again for this session.
  Future<bool> probeCloudPlayQueue() async => supportsCloudPlayQueue;

  /// The queue the server holds for this user, or null when it cannot be read.
  Future<CloudPlayQueue?> getPlayQueue() async => null;

  /// Replaces the server's queue with [songIds], pointing at [currentId] and
  /// [position].
  Future<bool> savePlayQueue(
    List<String> songIds, {
    required String? currentId,
    Duration position = Duration.zero,
  }) async => false;
}
