import 'dart:io';

import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/metadata_write.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';

/// The TTML sidecar a local song at [audioPath] uses, or null when the path is
/// not a file path.
String? localTtmlSidecarPath(String? audioPath) {
  final path = audioPath?.trim() ?? '';
  final dot = path.lastIndexOf('.');
  if (path.isEmpty || dot <= 0) {
    return null;
  }
  return '${path.substring(0, dot)}.ttml';
}

/// Writes [ttml] as the song's lyrics and reloads them.
///
/// Where the text goes depends on the source, because that is where
/// [setParsedLyrics] reads from:
///
/// * local: a `.ttml` sidecar next to the audio file. An existing `.lrc` is
///   renamed to `.lrc.bak`, because the loader prefers `.lrc` and would
///   otherwise keep showing the old line-level lyrics;
/// * Navidrome / Feiniu: the lyric cache file (`song.lrcPath`);
/// * Emby: the in-memory lyric field (the server owns the stored lyrics);
/// * WebDAV: the lyric cache file plus the in-memory field.
///
/// Returns true when the lyrics were written and parsed.
Future<bool> applyTtmlLyrics(MyAudioMetadata song, String ttml) async {
  final text = ttml.trim();
  if (text.isEmpty) {
    return false;
  }
  try {
    if (sourceType == .navidrome || sourceType == .feiniu) {
      final path = song.lrcPath;
      if (path == null || path.isEmpty) {
        return false;
      }
      final file = File(path);
      await file.parent.create(recursive: true);
      // Marked so the next load trusts this applied TTML instead of treating
      // it as an old server lyric.
      await file.writeAsString(lyricCacheText(text), flush: true);
      song.lyrics = null;
    } else if (sourceType == .emby) {
      // Emby owns the stored lyric, so the in-memory field is the only copy the
      // app controls; caching it keeps the word-level text across reloads.
      final path = song.lrcPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsString(text, flush: true);
      }
      song.lyrics = text;
    } else if (sourceType == .webdav) {
      final path = song.lrcPath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        await file.parent.create(recursive: true);
        await file.writeAsString(text, flush: true);
      }
      song.lyrics = text;
    } else {
      final ttmlPath = localTtmlSidecarPath(song.path);
      if (ttmlPath == null) {
        return false;
      }
      await File(ttmlPath).writeAsString(text, flush: true);
      final stem = ttmlPath.substring(0, ttmlPath.length - '.ttml'.length);
      final existingLrc = File('$stem.lrc');
      if (await existingLrc.exists()) {
        await existingLrc.rename('$stem.lrc.bak');
        logger.output('[ttml] kept the previous line-level lyrics as .lrc.bak');
      }
      // The sidecar alone was not enough: the next load read the old embedded
      // lyric tag first and the TTML (with its translations) disappeared. Write
      // the same text into the tag so both copies agree and survive a reload.
      final tagged = await writeSongTags(
        song: song,
        lyrics: text,
        lyricsChanged: true,
      );
      if (!tagged) {
        logger.output('[ttml] embedded tag write failed; the sidecar stays');
      }
      song.lyrics = text;
    }

    song.parsedLyrics = null;
    await setParsedLyrics(song);

    if (currentSongNotifier.value?.id == song.id) {
      currentLyricsIndexNotifier.value = -1;
      updateLyricsNotifier.value++;
      audioHandler.refreshServiceMediaItem(force: true);
    }
    return true;
  } catch (e) {
    logger.output('[ttml] applying lyrics failed: $e');
    return false;
  }
}
