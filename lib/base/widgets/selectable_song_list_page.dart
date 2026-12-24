import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/download_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/library_organize_page.dart';
import 'package:lain/base/widgets/metadata_batch_deck_page.dart';
import 'package:lain/base/widgets/playlist_widgets.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/base/data/folder.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/widgets/selectable_song_list_tile.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/data/playlist.dart';

class SelectableSongListPage extends StatelessWidget {
  final List<MyAudioMetadata> songList;
  final Playlist? playlist;
  final Folder? folder;
  final bool isFrequently;
  final bool isRecently;
  final bool isLibrary;
  final bool reorderable;

  final ValueNotifier<bool> allSelected = ValueNotifier(false);
  final ValueNotifier<int> selectedNumNotifier = ValueNotifier(0);

  final Map<MyAudioMetadata, ValueNotifier<bool>> isSelectedNotifierMap;

  SelectableSongListPage({
    super.key,
    required this.songList,
    this.playlist,
    this.folder,
    this.isFrequently = false,
    this.isRecently = false,
    this.isLibrary = false,
    this.reorderable = false,
    required this.isSelectedNotifierMap,
  }) {
    for (final song in songList) {
      if (isSelectedNotifierMap[song]!.value) {
        selectedNumNotifier.value++;
      }
    }
    allSelected.value =
        songList.isNotEmpty && selectedNumNotifier.value == songList.length;
    selectedNumNotifier.addListener(() {
      allSelected.value =
          songList.isNotEmpty && selectedNumNotifier.value == songList.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (immersiveWideLayoutNotifier.value) {
      return content(context);
    }
    return SafeArea(child: content(context));
  }

  Widget content(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Container(
      color: backgroundCoverArtColor,
      child: Scaffold(
        backgroundColor: pageBackgroundColor.value,
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          scrolledUnderElevation: 0,
          systemOverlayStyle: immersiveWideLayoutNotifier.value
              ? mainPageThemeNotifier.value == .dark
                    ? .light
                    : .dark
              : null,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Row(
                children: [
                  ValueListenableBuilder(
                    valueListenable: allSelected,
                    builder: (context, value, child) {
                      return Checkbox(
                        value: value,
                        activeColor: iconColor.value,
                        onChanged: (value) {
                          for (final song in songList) {
                            isSelectedNotifierMap[song]!.value = value!;
                          }
                          selectedNumNotifier.value = value!
                              ? songList.length
                              : 0;
                        },
                        shape: const CircleBorder(),
                        side: BorderSide(color: iconColor.value.withAlpha(128)),
                      );
                    },
                  ),
                  Text(l10n.selectAll, style: TextStyle(fontSize: 16)),
                  Spacer(),
                  // Local-library actions sit next to "complete", and only
                  // exist when there is something selected.
                  if (isLocalLibrary)
                    ValueListenableBuilder(
                      valueListenable: selectedNumNotifier,
                      builder: (context, value, child) {
                        if (value <= 0) {
                          return const SizedBox.shrink();
                        }
                        return GestureDetector(
                          onTap: () => _showLocalActions(context),
                          child: Text(
                            l10n.actions,
                            style: TextStyle(fontSize: 16),
                          ),
                        );
                      },
                    ),
                  if (isLocalLibrary) const SizedBox(width: 16),
                  Transform.translate(
                    offset: Offset(0, -2),
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(context).pop();
                      },
                      child: Text(
                        l10n.complete,
                        style: TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                  SizedBox(width: 20),
                ],
              ),
              Expanded(
                child: ReorderableListView.builder(
                  buildDefaultDragHandles: false,
                  onReorderItem: (oldIndex, newIndex) {
                    if (isLibrary) {
                      final item = library.songList.removeAt(oldIndex);
                      library.songList.insert(newIndex, item);
                      library.update();
                    } else if (folder != null) {
                      final item = folder!.songList.removeAt(oldIndex);
                      folder!.songList.insert(newIndex, item);
                      folder!.update();
                    } else {
                      final item = playlist!.songList.removeAt(oldIndex);
                      playlist!.songList.insert(newIndex, item);
                      playlist!.update();
                    }
                  },
                  onReorderStart: (_) {
                    tryVibrate();
                  },
                  onReorderEnd: (_) {
                    tryVibrate();
                  },
                  proxyDecorator:
                      (Widget child, int index, Animation<double> animation) {
                        return Material(
                          color: Colors.transparent,
                          child: child,
                        );
                      },
                  itemCount: songList.length,
                  itemBuilder: (_, index) {
                    return MediaQuery.removePadding(
                      key: ValueKey(songList[index]),
                      context: context,
                      removeLeft: true, // for mobile
                      removeRight: true,
                      child: SelectableSongListTile(
                        index: index,
                        source: songList,
                        isSelected: isSelectedNotifierMap[songList[index]]!,
                        selectedNumNotifier: selectedNumNotifier,
                        reorderable: reorderable,
                        isFrequently: isFrequently,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: bottomButtons(l10n),
      ),
    );
  }

  void _showLocalActions(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final selected = getSelectedSongList();
    if (selected.isEmpty) {
      return;
    }
    showAnimationDialog<void>(
      context: context,
      child: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.drive_file_move_rounded,
                color: iconColor.value,
              ),
              title: Text(l10n.organizeSelected),
              onTap: () {
                Navigator.of(context, rootNavigator: true).pop();
                Navigator.of(context).push(
                  settingsPageRoute<void>(
                    () => LibraryOrganizePage(songs: selected),
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(Icons.search_rounded, color: iconColor.value),
              title: Text(l10n.batchSearchTags),
              onTap: () {
                Navigator.of(context, rootNavigator: true).pop();
                Navigator.of(context).push(
                  settingsPageRoute<void>(
                    () => MetadataBatchDeckPage(songs: selected),
                  ),
                );
              },
            ),
            if (isStreamSource || sourceType == .webdav)
              ListTile(
                leading: Icon(Icons.download_rounded, color: iconColor.value),
                title: Text(l10n.downloadSelected),
                onTap: () async {
                  Navigator.of(context, rootNavigator: true).pop();
                  await downloadManager.startDownloads(selected);
                },
              ),
            ListTile(
              leading: Icon(Icons.delete_rounded, color: iconColor.value),
              title: Text(l10n.removeFromLibrary),
              onTap: () async {
                Navigator.of(context, rootNavigator: true).pop();
                if (await showConfirmDialog(
                  context,
                  l10n.removeFromLibraryConfirm,
                )) {
                  await library.hideSongs(selected);
                  showCenterMessage(l10n.removedFromLibrary);
                }
              },
            ),
            ListTile(
              title: Text(l10n.cancel, textAlign: TextAlign.center),
              onTap: () {
                Navigator.of(context, rootNavigator: true).pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  List<MyAudioMetadata> getSelectedSongList() {
    final res = <MyAudioMetadata>[];
    for (int i = 0; i < songList.length; i++) {
      final song = songList[i];
      if (isSelectedNotifierMap[song]!.value) {
        res.add(song);
      }
    }
    return res;
  }

  Widget bottomButtons(AppLocalizations l10n) {
    return ValueListenableBuilder(
      valueListenable: selectedNumNotifier,
      builder: (context, value, child) {
        final valid = value > 0;
        final color = valid ? iconColor.value : iconColor.value.withAlpha(128);
        return SizedBox(
          height: 80,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () async {
                        if (valid) {
                          tryVibrate();
                          for (final song in getSelectedSongList().reversed) {
                            audioHandler.insert2Next(song);
                          }
                          showCenterMessage('Added to Play Queue');
                          if (audioHandler.currentIndex == -1) {
                            await audioHandler.skipToNext();
                            audioHandler.play();
                          }

                          audioHandler.saveAllStates();
                        }
                      },
                      icon: Icon(Icons.navigate_next_rounded),
                      color: color,
                    ),

                    _bulkActionLabel(l10n.playNext, color),
                  ],
                ),
              ),

              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () async {
                        if (valid) {
                          tryVibrate();

                          final selectedSongList = getSelectedSongList();
                          for (final song in selectedSongList) {
                            audioHandler.add2Last(song);
                          }
                          showCenterMessage('Added to Play Queue');
                          if (audioHandler.currentIndex == -1) {
                            await audioHandler.skipToNext();
                            audioHandler.play();
                          }

                          audioHandler.saveAllStates();
                        }
                      },
                      icon: Icon(Icons.playlist_add_rounded),
                      color: color,
                    ),

                    _bulkActionLabel(l10n.add2Queue, color),
                  ],
                ),
              ),

              Expanded(
                child: GestureDetector(
                  onTap: () {},
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: () {
                          if (valid) {
                            tryVibrate();

                            showAddPlaylistDialog(
                              context,
                              getSelectedSongList().reversed.toList(),
                            );
                          }
                        },
                        icon: Icon(Icons.add_rounded),
                        color: color,
                      ),

                      _bulkActionLabel(l10n.add2Playlist, color),
                    ],
                  ),
                ),
              ),
              if (isLocalLibrary)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: () {
                          if (valid) {
                            tryVibrate();
                            Navigator.of(context).push(
                              settingsPageRoute<void>(
                                () => MetadataBatchDeckPage(
                                  songs: getSelectedSongList(),
                                ),
                              ),
                            );
                          }
                        },
                        icon: Icon(Icons.search_rounded),
                        color: color,
                      ),
                      _bulkActionLabel(l10n.batchSearchTags, color),
                    ],
                  ),
                ),
              if (playlist != null)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: () async {
                          if (valid) {
                            tryVibrate();
                            if (await showConfirmDialog(
                              context,
                              l10n.removeFromPlaylist,
                            )) {
                              playlist!.remove(getSelectedSongList());
                            }
                          }
                        },
                        icon: Icon(Icons.playlist_remove_rounded),
                        color: color,
                      ),

                      _bulkActionLabel(l10n.removeFromPlaylist, color),
                    ],
                  ),
                ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () async {
                        if (!valid) {
                          return;
                        }
                        tryVibrate();
                        final songs = getSelectedSongList();
                        if (!await showConfirmDialog(
                          context,
                          l10n.removeFromLibraryConfirm,
                        )) {
                          return;
                        }
                        await library.hideSongs(songs);
                        showCenterMessage(l10n.removedFromLibrary);
                        if (context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                      icon: Icon(Icons.delete_rounded),
                      color: color,
                    ),
                    _bulkActionLabel(l10n.removeFromLibrary, color),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A caption under one bulk-selection action. The bar can carry up to five
/// actions on a phone, and Chinese labels such as 添加到播放列表 are wider than
/// the fifth of the screen each column gets; wrapping left them on two lines
/// and pushed the bar out of shape. Scaling the one-line label down keeps every
/// caption readable without changing the row height.
Widget _bulkActionLabel(String text, Color color) {
  return Transform.translate(
    offset: const Offset(0, -10),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(color: color, fontSize: 12),
        ),
      ),
    ),
  );
}
