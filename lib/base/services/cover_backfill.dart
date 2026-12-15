import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:lain/base/app.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/services/cover_service.dart';
import 'package:lain/base/services/media_art.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/metadata_utils.dart';

/// How far a library-wide cover sync has got.
class CoverBackfillProgress {
  const CoverBackfillProgress({
    required this.done,
    required this.total,
    required this.uploaded,
  });

  final int done;
  final int total;
  final int uploaded;
}

/// What a finished sync added to the service.
class CoverBackfillReport {
  const CoverBackfillReport({required this.total, required this.uploaded});

  final int total;
  final int uploaded;
}

final coverBackfill = CoverBackfill();

/// Fills the cover service with the albums of the local library, without
/// waiting for each of them to be played.
///
/// Playback already resolves the cover of the current and the neighbouring
/// tracks, so a library fills itself over time. This is the explicit version:
/// one pass over the albums of the library, uploading the broadcast-sized copy
/// of each cover that the service does not have yet. It is what makes the very
/// first play of an album a cache hit instead of a lookup plus an upload.
class CoverBackfill {
  CoverBackfill();

  bool _running = false;
  bool get running => _running;

  /// Null unless a sync is going on; a page can show the progress.
  final progress = ValueNotifier<CoverBackfillProgress?>(null);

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
      progress.value = CoverBackfillProgress(
        done: 0,
        total: targets.length,
        uploaded: 0,
      );
      var uploaded = 0;
      for (final album in targets) {
        if (!coverService.enabled) {
          break;
        }
        final first = album.songList.first;
        final artist = getArtist(first);
        final name = getAlbum(first);
        if (artist.trim().isEmpty && name.trim().isEmpty) {
          continue;
        }
        // An album the service already has is not touched at all: no cover
        // extraction, no re-encode, no request.
        if (coverService.cachedUrlFor(artist, name) != null) {
          continue;
        }
        // Cache first: the album cover is usually already on disk (it is what
        // the lists show), and only a library whose cache was cleared has to
        // extract it from the audio file's tags.
        final cover = album.albumCoverPicture;
        if (!cover.isExist || cover.path.isEmpty) {
          try {
            await loadPictureSafe(cover);
          } catch (_) {}
        }
        final coverPath = cover.path;
        String? imagePath;
        if (coverPath.isNotEmpty && File(coverPath).existsSync()) {
          // The sharp upload copy, not the broadcast thumbnail: the service
          // stores one image and serves every size from it.
          imagePath =
              mediaArt.readyPath(coverPath, maxSide: MediaArt.uploadSide) ??
              await mediaArt.smallFor(
                coverPath,
                maxSide: MediaArt.uploadSide,
                maxBytes: MediaArt.maxUploadBytes,
              );
        }
        try {
          await coverService.resolve(
            artist: artist,
            album: name,
            localPath: imagePath ?? (coverPath.isNotEmpty ? coverPath : null),
          );
        } catch (_) {}
        if (coverService.cachedUrlFor(artist, name) != null) {
          uploaded++;
        }
        final done = (progress.value?.done ?? 0) + 1;
        progress.value = CoverBackfillProgress(
          done: done,
          total: targets.length,
          uploaded: uploaded,
        );
        // The service answers one request at a time; a short gap keeps the
        // sync from being the reason the phone feels busy.
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      return CoverBackfillReport(total: targets.length, uploaded: uploaded);
    } finally {
      _running = false;
      progress.value = null;
    }
  }
}
