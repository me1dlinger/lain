import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/folder_scan_settings.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/bookmark_service.dart';
import 'package:lain/base/services/file_time.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/webdav_client.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:path/path.dart';

final Set<String> _loftySupportedExts = {
  '.mp2',
  '.mp3',
  '.flac',
  '.m4a',
  '.m4b',
  '.m4r',
  '.mp4',
  '.aac',
  '.wav',
  '.aiff',
  '.aif',
  '.ogg',
  '.opus',
  '.ape',
  '.mpc',
  '.wv',
  '.spx',
};

class Folder {
  final String id;
  final String path;
  late Directory? _dir;
  bool isWebdav;
  late File _songIdListFile;

  List<MyAudioMetadata> songList = [];

  /// Ids kept in this folder's stored list although the songs are currently
  /// hidden from the library. They stay on disk and come back on restore.
  final Set<String> _keptHiddenIds = {};

  Map<String, DateTime> pathAndModified = {};

  /// Local only: file creation ("added") time per path.
  Map<String, DateTime> pathAndCreated = {};

  /// Key of this folder's remembered sort order, shared with the song list page
  /// (see [songSortTypeNotifier]).
  String get sortKey => 'folder:$id';

  /// The songs in the order chosen for this folder. A copy, since the stored
  /// list is scanned in place.
  List<MyAudioMetadata> get sortedSongList {
    final songs = List<MyAudioMetadata>.from(songList);
    sortSongList(songSortTypeNotifier(sortKey).value, songs);
    return songs;
  }

  /// Cover of the folder: the first song as the chosen order shows them.
  MyPicture? get picture => getFirstSong(sortedSongList)?.picture;

  final changeNotifier = ValueNotifier(0);

  bool canModify = false;

  Folder(this.id, this.path, {this.isWebdav = false}) {
    if (!isWebdav) {
      _dir = Directory(path);
    }
    _songIdListFile = File(
      "${getFolderConfigPath(isWebdav ? .webdav : .local)}/${md5.convert(utf8.encode(id)).toString()}.json",
    );
    if (!_songIdListFile.existsSync()) {
      initFile(_songIdListFile, true);
    }
  }

  static Future<Folder> from(String id, bool isWebdav) async {
    String path = id;

    if (!isWebdav && Platform.isIOS) {
      if (id.startsWith('Lain')) {
        path =
            '${appDocsDir.parent.path}/${id.replaceFirst('Lain', 'Documents')}';
      } else {
        path = await BookmarkService.getUrlById(id) ?? '';
        setIOSFileProviderStorageIfNeed(path);
      }
    }

    return Folder(id, path, isWebdav: isWebdav);
  }

  static Future<Folder> create(String id, bool isWebdav) async {
    String path = id;

    if (!isWebdav && Platform.isIOS) {
      if (id.startsWith('Lain')) {
        path =
            '${appDocsDir.parent.path}/${id.replaceFirst('Lain', 'Documents')}';
      } else {
        path = iosFileProviderStorage! + id;
        if (!await BookmarkService.saveDirectoryAndActive(id, path)) {
          path = '';
        }
      }
    }

    return Folder(id, path, isWebdav: isWebdav);
  }

  Future<void> setFileAndModified() async {
    final scanSubdirectories = folderScansSubdirectories(id);
    if (isWebdav) {
      final files = await webdavClient!.listRecursive(
        path,
        recursive: scanSubdirectories,
      );
      for (final file in files) {
        if (file.isDirectory) {
          continue;
        }
        final ext = extension(file.path).toLowerCase();

        if (!_loftySupportedExts.contains(ext)) {
          continue;
        }
        // A server may leave getlastmodified out for one entry. Dropping that
        // file would lose a song; a zero time means "unknown", and the file is
        // still read and stored.
        pathAndModified[file.path] =
            file.modified ?? DateTime.fromMillisecondsSinceEpoch(0);
        final created = file.created ?? file.modified;
        if (created != null) {
          pathAndCreated[file.path] = created;
        }
      }
    } else {
      final paths = <String>[];
      await for (final file in _dir!.list(recursive: scanSubdirectories)) {
        if (file is File) {
          if (isBlockedFolderPath(file.path)) {
            continue;
          }
          final ext = extension(file.path).toLowerCase();

          if (!_loftySupportedExts.contains(ext)) {
            continue;
          }
          pathAndModified.addEntries([
            MapEntry(file.path, (await file.stat()).modified),
          ]);
          paths.add(file.path);
        }
      }
      pathAndCreated.addAll(await fileCreationTimes.resolve(paths));
    }
  }

  void clearPathAndModified() {
    pathAndModified.clear();
    pathAndCreated.clear();
  }

  Future<void> load() async {
    final List<dynamic> songIdList = jsonDecode(
      await _songIdListFile.readAsString(),
    );
    for (final id in songIdList) {
      if (library.isHiddenSong(id)) {
        _keptHiddenIds.add(id);
        continue;
      }
      final song = library.id2Song[id];
      if (song != null) {
        songList.add(song);
      }
    }

    canModify = true;
    changeNotifier.value++;
    layersManager.updateBackground();
  }

  Future<void> _saveSongIdList() async {
    await _songIdListFile.writeAsString(
      jsonEncode([
        ...songList.map((e) => e.id),
        ..._keptHiddenIds,
      ]),
    );
  }

  /// Takes hidden songs out of the visible folder list while remembering they
  /// belong here.
  Future<void> hideSongs(Set<String> ids) async {
    final removed = [
      for (final song in songList)
        if (ids.contains(song.id)) song.id,
    ];
    if (removed.isEmpty) {
      return;
    }
    songList.removeWhere((song) => ids.contains(song.id));
    _keptHiddenIds.addAll(removed);
    changeNotifier.value++;
    layersManager.updateBackground();
    await _saveSongIdList();
  }

  /// Puts restored songs back where they were before being hidden.
  Future<void> restoreSongs(Set<String> ids) async {
    var changed = false;
    for (final id in ids) {
      if (!_keptHiddenIds.remove(id)) {
        continue;
      }
      final song = library.id2Song[id];
      if (song != null && !songList.any((item) => item.id == id)) {
        songList.add(song);
        changed = true;
      }
    }
    if (!changed) {
      return;
    }
    changeNotifier.value++;
    layersManager.updateBackground();
    await _saveSongIdList();
  }

  /// Replaces [oldId] with [newId] in this folder's list and on disk.
  ///
  /// A folder stores songs by id, and a local id is the file path, so moving a
  /// file has to be carried through here or the folder page loses the song.
  Future<void> replaceSongId(String oldId, String newId) async {
    if (oldId == newId) {
      return;
    }
    final song = library.id2Song[newId];
    var changed = false;
    for (var i = 0; i < songList.length; i++) {
      if (songList[i].id != oldId) {
        continue;
      }
      changed = true;
      if (song == null) {
        songList.removeAt(i);
        i--;
      } else {
        songList[i] = song;
      }
    }
    if (!changed) {
      return;
    }
    changeNotifier.value++;
    layersManager.updateBackground();
    await _saveSongIdList();
  }

  void shuffle() {
    songList.shuffle();
    update();
  }

  Future<void> update() async {
    changeNotifier.value++;
    layersManager.updateBackground();
    await _saveSongIdList();
  }

  void delete() {
    try {
      _songIdListFile.deleteSync();
    } catch (e) {
      logger.output(e.toString());
    }
  }

  Future<void> sync() async {
    canModify = false;
    final songIdList = await readJsonListFile(_songIdListFile);

    for (final id in songIdList) {
      if (id is String && library.isHiddenSong(id)) {
        _keptHiddenIds.add(id);
        continue;
      }
      final song = library.id2Song[id];

      if (song != null) {
        songList.add(song);
        String path = song.path!;
        if (isWebdav) {
          path = path.substring(webdavClient!.cleanBaseUrl.length);
        }

        pathAndModified.remove(path);
      }
    }

    for (final entry in pathAndModified.entries) {
      String path = entry.key;
      String id = path;

      if (isWebdav) {
        id = webdavClient!.cleanBaseUrl + path;
      } else if (Platform.isIOS) {
        id = convertIOSPath(path);
      }

      if (library.isHiddenSong(id)) {
        _keptHiddenIds.add(id);
        continue;
      }
      final song = library.id2Song[id];
      if (song != null) {
        songList.add(song);
      }
    }

    await update();

    canModify = true;
    changeNotifier.value++;
  }
}
