import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/services/home_widget_service.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/playlist_portability.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:smooth_corner/smooth_corner.dart';

class Add2PlaylistPanel extends StatefulWidget {
  final List<MyAudioMetadata> songList;
  const Add2PlaylistPanel({super.key, required this.songList});

  @override
  State<StatefulWidget> createState() => _Add2PlaylistPanelState();
}

class _Add2PlaylistPanelState extends State<Add2PlaylistPanel> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([
        lyricsPageForegroundColor.valueNotifier,
        miniViewForegroundColor.valueNotifier,
      ]),
      builder: (context, _) {
        final specificTextColor = colorManager.getSpecificTextColor();

        return Column(
          children: [
            ListTile(
              leading: SmoothClipRRect(
                smoothness: 1,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  color: Colors.white30,
                  child: ImageIcon(
                    addImage,
                    size: 40,
                    color: colorManager.getSpecificIconColor(),
                  ),
                ),
              ),
              title: Text(
                l10n.createPlaylist,
                style: TextStyle(fontSize: 14, color: specificTextColor),
              ),
              onTap: () async {
                if (await showCreatePlaylistDialog(context)) {
                  setState(() {});
                }
              },
            ),
            SizedBox(height: 5),
            Divider(
              height: 1,
              thickness: 0.5,
              color: colorManager.getSpecificDividerColor(),
            ),
            SizedBox(height: 5),
            Expanded(
              child: ListView.builder(
                itemCount: playlistManager.playlists.length,
                itemExtent: 54,
                itemBuilder: (_, index) {
                  final playlist = playlistManager.getPlaylistByIndex(index);
                  return ListTile(
                    leading: CoverArtWidget(
                      size: 40,
                      borderRadius: 4,
                      picture: playlist.picture,
                    ),
                    title: Text(
                      index == 0 ? l10n.favorites : playlist.name,
                      style: TextStyle(fontSize: 14, color: specificTextColor),
                    ),

                    onTap: () {
                      playlist.add(widget.songList);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

Future<bool> showCreatePlaylistDialog(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  if (Loader.busy) {
    showCenterMessage(l10n.syncingTryLater);
    return false;
  }

  final result = await getInputTextDialog(context, l10n.createPlaylist);
  if (result != '') {
    await playlistManager.createPlaylist(result);
    return true;
  }
  return false;
}

/// Writes a playlist to `Download/<name>.txt`.
///
/// A local playlist keeps its file paths, which is the most exact match when
/// the file is imported again. A stream playlist has no usable path, so its
/// lines carry title, artist and album instead; the local importer matches
/// those against the local library. Both shapes start with [playlistFileMagic]
/// so the importer can tell them apart from the old path-only files.
Future<void> exportPlaylist(Playlist playlist) async {
  final l10n = getAppLocalizations();

  if (Platform.isAndroid) {
    if (await Permission.manageExternalStorage.request() == .denied) {
      showCenterMessage(l10n.exportFailed, duration: 3000);
      return;
    }
  }

  final lines = <String>[playlistFileMagic];
  for (final song in playlist.songList) {
    lines.add(playlistLineFor(song, includePath: isNotStreamSource));
  }

  if (playlist.songList.isEmpty) {
    showCenterMessage(l10n.exportFailed, duration: 3000);
    return;
  }

  final displayName = playlist.isFavorite ? l10n.favorites : playlist.name;
  var name = displayName.replaceAll(RegExp(r'[\/:*?"<>|]'), '_').trim();
  if (name.isEmpty) {
    name = 'playlist';
  }

  try {
    final dir = Platform.isAndroid
        ? Directory('/storage/emulated/0/Download')
        : appDocsDir;
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final file = File('${dir.path}${Platform.pathSeparator}$name.txt');
    await file.writeAsString(lines.join('\n'));

    showCenterMessage('${l10n.exported} Download/$name.txt', duration: 4000);
  } catch (e) {
    logger.output('[export] $e');
    showCenterMessage(l10n.exportFailed, duration: 3000);
  }
}

Future<void> showImportPlaylistDialog(BuildContext context) async {
  final l10n = AppLocalizations.of(context);

  if (Loader.busy) {
    showCenterMessage(l10n.syncingTryLater);
    return;
  }

  // The system picker: the user chooses the file, no path to type.
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['txt'],
  );
  if (files.isEmpty) {
    return;
  }

  final chosen = files.first.path;
  if (chosen == null || chosen.isEmpty) {
    return;
  }

  final file = File(chosen);
  if (!await file.exists()) {
    showCenterMessage(l10n.fileNotFound);
    return;
  }

  final content = await file.readAsString();
  final entries = parsePlaylistText(content);

  final songs = matchPlaylistEntries(entries, library.songList);
  if (songs.isEmpty) {
    showCenterMessage(l10n.noMatchingSongs);
    return;
  }

  var name = file.uri.pathSegments.last;
  final dot = name.lastIndexOf('.');
  if (dot > 0) {
    name = name.substring(0, dot);
  }

  final playlist =
      playlistManager.playlistMap[name] ?? Playlist(name: name, id: null);
  if (playlistManager.playlistMap[name] == null) {
    playlistManager.addPlaylist(playlist);
    // Writes the playlist's name into the stored name list, which is what the
    // manager reads back on start-up; without it the playlist (and its songs)
    // would be lost the next time the app launches.
    playlistManager.update();
  }

  // Reversed: a playlist keeps its newest song first, and add() inserts each
  // one at the front. Adding the file backwards therefore ends up in the same
  // order the file was written.
  await playlist.add(songs.reversed.toList());

  showCenterMessage('${l10n.importedSongs} ${songs.length}');
}

void showAddPlaylistDialog(
  BuildContext context,
  List<MyAudioMetadata> songList,
) async {
  await showAnimationDialog(
    context: context,
    child: OrientationBuilder(
      builder: (context, orientation) {
        final size = MediaQuery.of(context).size;
        final shortSide = size.shortestSide;

        bool isPhone = shortSide < 600;
        return SizedBox(
          height: max(350, size.height * 0.7),
          width: isPhone ? 300 : 400,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: Add2PlaylistPanel(songList: songList),
          ),
        );
      },
    ),
  );
}

Widget reorderablePlaylistsView(BuildContext context) {
  return ReorderableListView.builder(
    header: MediaQuery.removePadding(
      context: context,
      removeLeft: true, // for mobile
      removeRight: true,
      child: _playlistListTile(playlistManager.playlists[0]),
    ),
    buildDefaultDragHandles: false,
    onReorderItem: (oldIndex, newIndex) {
      final item = playlistManager.playlists.removeAt(oldIndex + 1);
      playlistManager.playlists.insert(newIndex + 1, item);
      playlistManager.update();
      HomeWidgetService.updatePlaylistsWidget();
    },
    onReorderStart: (_) {
      tryVibrate();
    },
    onReorderEnd: (_) {
      tryVibrate();
    },
    proxyDecorator: (Widget child, int index, Animation<double> animation) {
      return Material(color: Colors.transparent, child: child);
    },
    itemCount: playlistManager.playlists.length - 1,
    itemBuilder: (context, index) {
      final playlist = playlistManager.getPlaylistByIndex(index + 1);
      return MediaQuery.removePadding(
        key: ValueKey(index),
        context: context,
        removeLeft: true, // for mobile
        removeRight: true,
        child: Row(
          children: [
            Expanded(child: _playlistListTile(playlist)),

            SizedBox(
              width: 60,
              child: ReorderableDragStartListener(
                index: index,
                child: Container(
                  // must set color to make area valid
                  color: Colors.transparent,
                  child: Row(
                    children: [
                      SizedBox(width: 10),
                      ImageIcon(reorderImage, color: iconColor.value),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget _playlistListTile(Playlist playlist) {
  return Material(
    color: Colors.transparent,
    child: ListTile(
      contentPadding: EdgeInsets.fromLTRB(20, 0, 0, 0),
      visualDensity: const VisualDensity(horizontal: 0, vertical: -1),

      leading: CoverArtWidget(
        size: 50,
        borderRadius: 5,
        picture: playlist.picture,
      ),
      title: Text(playlist.name),
      subtitle: Builder(
        builder: (context) {
          return Text(
            AppLocalizations.of(context).songCount(playlist.totalCount),
          );
        },
      ),
    ),
  );
}
