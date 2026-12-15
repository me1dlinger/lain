import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:lain/base/app.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/services/cover_service.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/media_art.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/metadata_utils.dart';

/// How far a library-wide cover sync has got.
class CoverBackfillProgress {
  const CoverBackfillProgress({
    required this.done,
    required this.total,
    required this.uploaded,
    this.failed = 0,
  });

  final int done;
  final int total;
  final int uploaded;
  final int failed;
}

/// What a finished sync added to the service.
class CoverBackfillReport {
  const CoverBackfillReport({
    required this.total,
    required this.uploaded,
    required this.failed,
    this.stopped = false,
  });

  final int total;
  final int uploaded;
  final int failed;
  final bool stopped;
}

final coverBackfill = CoverBackfill();

/// Fills the cover service with the albums of the local library, without
/// waiting for each of them to be played.
///
/// Playback already resolves the cover of the current and the neighbouring
/// tracks, so a library fills itself over time. This is the explicit version:
/// one pass over the albums of the library, uploading the sharp copy of each
/// cover that the service does not have yet. It is what makes the very first
/// play of an album a cache hit instead of a lookup plus an upload.
class CoverBackfill {
  CoverBackfill();

  bool _running = false;
  bool get running => _running;

  bool _stopRequested = false;

  /// How long a single album may take. A cover that cannot be prepared or
  /// uploaded in this window is counted as failed instead of freezing the
  /// whole pass.
  static const Duration _albumTimeout = Duration(seconds: 25);

  /// Null unless a sync is going on; a page can show the progress.
  final progress = ValueNotifier<CoverBackfillProgress?>(null);

  /// Asks the running sync to stop after the album it is working on.
  void stop() {
    if (!_running) {
      return;
    }
    _stopRequested = true;
  }

  /// Syncs up to [limit] albums of the current local library.
  ///
  /// Only the local source is handled: its covers are on disk, so each upload
  /// costs a downscale instead of a network fetch. Returns null when the sync
  /// cannot run (service off, another source selected, or one already running).
  Future<CoverBackfillReport?> syncLocalLibrary({int limit = 400}) async {
    if (_running ||
        !coverService.enabled ||
        !isMobile ||
        sourceType != .local) {
      return null;
    }
    _running = true;
    _stopRequested = false;
    try {
      // One entry per artist+album: a compilation would otherwise be looked up
      // once per track it contains.
      final albums = <String, Album>{};
      for (final album in artistAlbumManager.albumList) {
        if (album.songList.isEmpty) {
          continue;
        }
        final first = album.songList.first;
        final key = CoverService.keyFor(getArtist(first), getAlbum(first));
        albums.putIfAbsent(key, () => album);
      }
      final targets = albums.values.take(limit).toList();
      logger.output('[cover sync] ${targets.length} albums');
      progress.value = CoverBackfillProgress(
        done: 0,
        total: targets.length,
        uploaded: 0,
      );
      var uploaded = 0;
      var failed = 0;
      var stopped = false;
      for (var i = 0; i < targets.length; i++) {
        if (_stopRequested || !coverService.enabled) {
          stopped = _stopRequested;
          logger.output(
            '[cover sync] stopped after $i of ${targets.length} '
            '(uploaded $uploaded, failed $failed)',
          );
          break;
        }
        final album = targets[i];
        final first = album.songList.first;
        final artist = getArtist(first);
        final name = getAlbum(first);
        try {
          if (await _syncAlbum(album, artist, name).timeout(_albumTimeout)) {
            uploaded++;
          }
        } catch (error) {
          // A broken album must not end the pass: the old version hung on it
          // and every later album was never reached.
          failed++;
          logger.output(
            '[cover sync] ${artist.trim()} - ${name.trim()}: $error',
          );
        }
        // Always advance, even when the album was skipped or failed: the old
        // version only counted successful ones, so a library whose covers were
        // already cached sat at "0 of n" the whole time.
        progress.value = CoverBackfillProgress(
          done: i + 1,
          total: targets.length,
          uploaded: uploaded,
          failed: failed,
        );
        // The service answers one request at a time; a short gap keeps the
        // sync from being the reason the phone feels busy.
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
      logger.output(
        '[cover sync] done: uploaded $uploaded, failed $failed, '
        'stopped $stopped, total ${targets.length}',
      );
      return CoverBackfillReport(
        total: targets.length,
        uploaded: uploaded,
        failed: failed,
        stopped: stopped,
      );
    } finally {
      _running = false;
      _stopRequested = false;
      progress.value = null;
    }
  }

  /// Uploads the cover of one album. Returns true when the service now has it.
  Future<bool> _syncAlbum(Album album, String artist, String name) async {
    if (artist.trim().isEmpty && name.trim().isEmpty) {
      return false;
    }
    // An album the service already has is not touched at all: no cover
    // extraction, no re-encode, no request.
    if (coverService.cachedUrlFor(artist, name) != null) {
      return true;
    }
    // Cache first: the album cover is usually already on disk (it is what the
    // lists show), and only a library whose cache was cleared has to extract it
    // from the audio file's tags.
    final cover = album.albumCoverPicture;
    if (!cover.isExist || cover.path.isEmpty) {
      try {
        await loadPictureSafe(cover);
      } catch (_) {}
    }
    final coverPath = cover.path;
    String? imagePath;
    if (coverPath.isNotEmpty && File(coverPath).existsSync()) {
      // The sharp upload copy, not the broadcast thumbnail: the service stores
      // one image and serves every size from it.
      imagePath =
          mediaArt.readyPath(coverPath, maxSide: MediaArt.uploadSide) ??
          await mediaArt.smallFor(
            coverPath,
            maxSide: MediaArt.uploadSide,
            maxBytes: MediaArt.maxUploadBytes,
          );
    }
    await coverService.resolve(
      artist: artist,
      album: name,
      localPath: imagePath ?? (coverPath.isNotEmpty ? coverPath : null),
    );
    return coverService.cachedUrlFor(artist, name) != null;
  }
}
