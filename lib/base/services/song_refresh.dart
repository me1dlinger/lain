import 'dart:io';

import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/media_art.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/widgets/lyric_list_view.dart' show updateLyricsNotifier;

/// Re-reads one streamed song's tags, cover and lyric from the server and
/// overwrites the local cache with what comes back.
///
/// The metadata sheet's "refresh tag cache" action uses this. It is a no-op for
/// a local file, whose tags live in the file itself.
Future<bool> refreshCachedSong(MyAudioMetadata song) async {
  if (!isStreamSource) {
    return false;
  }
  try {
    final fresh = await streamClient?.getSongById(song.id);
    if (fresh != null) {
      song
        ..title = fresh.title
        ..artist = fresh.artist
        ..album = fresh.album
        ..albumArtist = fresh.albumArtist
        ..genre = fresh.genre
        ..year = fresh.year
        ..track = fresh.track
        ..disc = fresh.disc
        ..duration = fresh.duration
        ..bitrate = fresh.bitrate
        ..samplerate = fresh.samplerate;
    }

    // Drop the cached cover and let the picture service fetch it again; the
    // shared MyPicture object still reports the old file otherwise.
    final coverPath = song.picture.path;
    if (coverPath.isNotEmpty) {
      final cover = File(coverPath);
      if (await cover.exists()) {
        await cover.delete();
      }
      final small = File(mediaArt.targetPathFor(coverPath));
      if (await small.exists()) {
        await small.delete();
      }
    }
    MyPicture.forget(song.picture.id);
    song.picture = MyPicture(song.picture.id);
    await loadPictureSafe(song.picture);

    // Drop the cached lyric and refetch it, so a server-side lyric change (a
    // new TTML, a corrected translation) shows up immediately.
    final lrcPath = song.lrcPath;
    if (lrcPath != null && lrcPath.isNotEmpty) {
      final lrc = File(lrcPath);
      if (await lrc.exists()) {
        await lrc.delete();
      }
    }
    song.parsedLyrics = null;
    await setParsedLyrics(song);

    await library.updateMetadata(song);
    song.updateNotifier.value++;
    if (currentSongNotifier.value?.id == song.id) {
      currentLyricsIndexNotifier.value = -1;
      updateLyricsNotifier.value++;
      audioHandler.refreshServiceMediaItem(force: true);
    }
    await library.refreshCache();
    return true;
  } catch (e) {
    logger.output('[song refresh] failed for ${song.id}: $e');
    return false;
  }
}
