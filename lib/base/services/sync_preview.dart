import 'package:lain/base/app.dart';
import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:pool/pool.dart';
import 'package:lain/base/data/folder_scan_settings.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/tag_reader.dart';
import 'package:lain/base/utils/metadata_utils.dart';

class SyncPreviewItem {
  final String id;
  final String title;
  final String artist;
  final String path;
  final int? size;

  const SyncPreviewItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.path,
    this.size,
  });

  factory SyncPreviewItem.fromSong(MyAudioMetadata song) => SyncPreviewItem(
    id: song.id,
    title: getTitle(song),
    artist: getArtist(song),
    path: song.path ?? '',
    size: song.size,
  );
}

class SyncPreview {
  final int added;
  final int removed;
  final int changed;
  final int unchanged;
  final int cachedRemoved;
  final int playlistRefs;
  final List<SyncPreviewItem> addedSamples;
  final List<SyncPreviewItem> removedSamples;
  final String sourceLabel;

  const SyncPreview({
    required this.added,
    required this.removed,
    required this.changed,
    required this.unchanged,
    required this.cachedRemoved,
    required this.playlistRefs,
    required this.addedSamples,
    required this.removedSamples,
    required this.sourceLabel,
  });

  bool get hasChanges => added > 0 || removed > 0 || changed > 0;
}

/// Computes what a sync would change without touching the library. The actual
/// sync is still the existing Loader.sync(); this preview exists so the user
/// sees the destructive half before it happens.
class SyncPreviewService {
  Future<SyncPreview> build() async {
    final existing = {for (final song in library.songList) song.id: song};
    final found = <String, MyAudioMetadata>{};
    final modifiedById = <String, DateTime>{};
    if (isStreamSource && streamClient != null) {
      const page = 1000;
      for (var offset = 0; ; offset += page) {
        final songs = await streamClient!.getSongs(page, offset);
        if (songs == null) {
          throw StateError('server returned no song page');
        }
        if (songs.isEmpty) {
          break;
        }
        for (final song in songs) {
          if (library.isHiddenSong(song.id)) {
            continue;
          }
          found[song.id] = song;
          if (song.modified != null) {
            modifiedById[song.id] = song.modified!;
          }
        }
        if (songs.length < page) {
          break;
        }
      }
    } else {
      for (final folder in library.folderList) {
        await folder.setFileAndModified();
        for (final entry in folder.pathAndModified.entries) {
          // A file removed from the library is skipped by the sync; offering
          // it as "new" here made the preview permanently disagree with the
          // result of pressing Apply.
          if (library.isExcludedSong(entry.key) ||
              library.isHiddenSong(entry.key)) {
            continue;
          }
          final song = library.id2Song[entry.key];
          found[entry.key] = song ??
              MyAudioMetadata(
                AudioMetadata(
                  title: entry.key.split('/').last,
                  duration: null,
                ),
                id: entry.key,
                path: entry.key,
                modified: entry.value,
              );
          modifiedById[entry.key] = entry.value;
        }
      }
    }

    if (!isStreamSource &&
        (skipShortAudioNotifier.value || skipIncompleteTagsNotifier.value)) {
      // The scan skips these files too; without reading their tags here the
      // preview would offer them as "new" on every visit and Sync would drop
      // them again. Only the not-yet-known files need a read.
      final candidates = [
        for (final id in found.keys)
          if (!existing.containsKey(id)) id,
      ];
      if (candidates.isNotEmpty) {
        final skipped = <String>{};
        final pool = Pool(6);
        await Future.wait([
          for (final id in candidates)
            pool.withResource(() async {
              AudioMetadata? metadata;
              try {
                metadata = await readLocalAudioMetadata(id);
              } catch (_) {
                metadata = null;
              }
              bool empty(String? value) =>
                  value == null || value.trim().isEmpty;
              final missingTags = metadata == null ||
                  empty(metadata.title) ||
                  empty(metadata.artist) ||
                  empty(metadata.album);
              final tooShort = skipShortAudioNotifier.value &&
                  metadata?.duration != null &&
                  metadata!.duration!.inSeconds > 0 &&
                  metadata.duration!.inSeconds < minAudioSecondsNotifier.value;
              if ((skipIncompleteTagsNotifier.value && missingTags) ||
                  tooShort) {
                skipped.add(id);
              }
            }),
        ]);
        await pool.close();
        for (final id in skipped) {
          found.remove(id);
          modifiedById.remove(id);
        }
      }
    }

    var changed = 0;
    var unchanged = 0;
    final addedIds = <String>{};
    final removedIds = <String>{};
    for (final id in found.keys) {
      final old = existing[id];
      if (old == null) {
        addedIds.add(id);
        continue;
      }
      final fresh = found[id]!;
      final freshModified = modifiedById[id] ?? fresh.modified;
      // Match the scan's own threshold: the folder walk and the stored row can
      // differ by sub-second precision, and comparing exactly made every
      // already-synced local song look like a metadata change.
      final modifiedChanged = freshModified != null &&
          (old.modified == null ||
              freshModified.difference(old.modified!).inSeconds.abs() > 1);
      final differs =
          (fresh.title != null && old.title != fresh.title) ||
          (fresh.artist != null && old.artist != fresh.artist) ||
          (fresh.album != null && old.album != fresh.album) ||
          modifiedChanged;
      if (differs) {
        changed++;
      } else {
        unchanged++;
      }
    }
    for (final id in existing.keys) {
      if (!found.containsKey(id)) {
        removedIds.add(id);
      }
    }

    var cachedRemoved = 0;
    for (final id in removedIds) {
      final song = existing[id];
      if (song?.cacheExist == true) {
        cachedRemoved++;
      }
    }
    var playlistRefs = 0;
    for (final playlist in playlistManager.playlists) {
      for (final song in playlist.songList) {
        if (removedIds.contains(song.id)) {
          playlistRefs++;
        }
      }
    }

    final added = [
      for (final id in addedIds.take(100)) SyncPreviewItem.fromSong(found[id]!),
    ];
    final removed = [
      for (final id in removedIds.take(100))
        SyncPreviewItem.fromSong(existing[id]!),
    ];
    return SyncPreview(
      added: addedIds.length,
      removed: removedIds.length,
      changed: changed,
      unchanged: unchanged,
      cachedRemoved: cachedRemoved,
      playlistRefs: playlistRefs,
      addedSamples: added,
      removedSamples: removed,
      sourceLabel: sourceType.name,
    );
  }
}

final syncPreviewService = SyncPreviewService();
