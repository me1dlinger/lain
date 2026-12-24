import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/utils/font_weight_utils.dart';
import 'package:lain/base/widgets/buttons.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/utils/metadata_utils.dart';

class PlayQueueSheet extends StatefulWidget {
  const PlayQueueSheet({super.key});

  @override
  State<StatefulWidget> createState() => PlayQueueSheetState();
}

class PlayQueueSheetState extends State<PlayQueueSheet> {
  final scrollController = ScrollController();

  void jumpToCurrentSong() {
    final position = scrollController.position;
    final maxScrollExtent = position.maxScrollExtent;
    final minScrollExtent = position.minScrollExtent;
    scrollController.jumpTo(
      (54.0 * audioHandler.currentIndex).clamp(
        minScrollExtent,
        maxScrollExtent,
      ),
    );
  }

  void updateQueue() {
    jumpToCurrentSong();
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      jumpToCurrentSong();
    });
    playModeNotifier.addListener(updateQueue);
  }

  @override
  void dispose() {
    playModeNotifier.removeListener(updateQueue);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return ValueListenableBuilder(
      valueListenable: currentSongNotifier,
      builder: (context, value, child) {
        final specificTextColor = colorManager.getSpecificTextColor();
        final specificIconColor = colorManager.getSpecificIconColor();
        final specificHighlightText = colorManager
            .getSpecificHighlightTextColor();
        return MySheet(
          Column(
            children: [
              // Optional drag handle
              Container(
                margin: EdgeInsets.fromLTRB(0, 10, 0, 0),
                width: 50,
                height: 3,
                decoration: BoxDecoration(
                  color: specificIconColor,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              SizedBox(
                child: Row(
                  children: [
                    SizedBox(width: 15),
                    Text(
                      l10n.playQueue,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: specificTextColor,
                      ),
                    ),
                    Spacer(),

                    IconButton(
                      color: specificIconColor,
                      onPressed: () {
                        audioHandler.reversePlayQueue();
                        updateQueue();
                      },
                      icon: ImageIcon(reverseImage),
                    ),

                    playModeButton(null, iconColor: specificIconColor),

                    IconButton(
                      color: specificIconColor,
                      onPressed: () {
                        final position = scrollController.position;
                        final maxScrollExtent = position.maxScrollExtent;
                        final minScrollExtent = position.minScrollExtent;
                        scrollController.animateTo(
                          (54.0 * audioHandler.currentIndex).clamp(
                            minScrollExtent,
                            maxScrollExtent,
                          ),
                          duration: Duration(milliseconds: 300),
                          curve: Curves.linear,
                        );
                      },
                      icon: ImageIcon(locationImage),
                    ),
                    IconButton(
                      color: specificIconColor,
                      onPressed: () async {
                        if (await showConfirmDialog(context, l10n.clear)) {
                          await audioHandler.clear();

                          while (context.mounted && Navigator.canPop(context)) {
                            if (context.mounted) {
                              Navigator.pop(context);
                            }
                          }
                        }
                      },
                      icon: const ImageIcon(deleteImage),
                    ),
                  ],
                ),
              ),

              Expanded(
                child: ReorderableListView.builder(
                  scrollController: scrollController,
                  itemExtent: 54,
                  buildDefaultDragHandles: false,
                  onReorderItem: (oldIndex, newIndex) {
                    if (oldIndex == audioHandler.currentIndex) {
                      audioHandler.currentIndex = newIndex;
                    } else if (oldIndex < audioHandler.currentIndex &&
                        newIndex >= audioHandler.currentIndex) {
                      audioHandler.currentIndex -= 1;
                    } else if (oldIndex > audioHandler.currentIndex &&
                        newIndex <= audioHandler.currentIndex) {
                      audioHandler.currentIndex += 1;
                    }
                    final item = playQueue.removeAt(oldIndex);
                    playQueue.insert(newIndex, item);
                    audioHandler.refreshQueueWindow();
                    audioHandler.saveAllStates();
                  },
                  onReorderStart: (_) {
                    tryVibrate();
                  },
                  onReorderEnd: (_) {
                    tryVibrateLight();
                  },
                  proxyDecorator:
                      (Widget child, int index, Animation<double> animation) {
                        return AnimatedBuilder(
                          animation: animation,
                          builder: (context, _) {
                            final lift = Curves.easeOutBack.transform(
                              animation.value.clamp(0.0, 1.0),
                            );
                            return Transform.scale(
                              scale: 1 + 0.035 * lift,
                              alignment: Alignment.centerLeft,
                              child: Material(
                                color: Colors.transparent,
                                elevation: 16 * animation.value,
                                shadowColor: Colors.black.withAlpha(95),
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: colorManager
                                        .getSpecificOpaqueBgColor()
                                        .withAlpha(238),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: specificHighlightText.withAlpha(
                                        (52 * animation.value).round(),
                                      ),
                                    ),
                                  ),
                                  child: child,
                                ),
                              ),
                            );
                          },
                        );
                      },
                  itemCount: playQueue.length,
                  itemBuilder: (_, index) {
                    final song = playQueue[index];

                    return MediaQuery.removePadding(
                      key: ValueKey(song),
                      context: context,
                      removeLeft: true, // for mobile
                      removeRight: true,
                      child: ListTile(
                        contentPadding: EdgeInsets.fromLTRB(15, 0, 0, 0),
                        leading: CoverArtWidget(
                          size: 40,
                          borderRadius: 4,
                          picture: song.picture,
                        ),
                        title: ListenableBuilder(
                          listenable: Listenable.merge([
                            currentSongNotifier,
                            mainFontWeightNotifier,
                          ]),
                          builder: (context, _) {
                            final isCurrent = song == currentSongNotifier.value;
                            final weightSetting = mainFontWeightNotifier.value;
                            final repeatOne =
                                isCurrent && playModeNotifier.value == 2;
                            final base = TextStyle(
                              color: isCurrent
                                  ? specificHighlightText
                                  : specificTextColor,
                            );
                            final style = usesReducedListWeight(weightSetting)
                                ? withFontWeightValue(
                                    base,
                                    listTextWeight(
                                      weightSetting,
                                      focused: isCurrent,
                                    ),
                                  )
                                : base.copyWith(
                                    fontWeight: isCurrent
                                        ? FontWeight.bold
                                        : null,
                                  );
                            return Row(
                              children: [
                                if (repeatOne) ...[
                                  ImageIcon(
                                    repeatImage,
                                    size: 14,
                                    color: specificIconColor,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    getTitle(song),
                                    overflow: TextOverflow.ellipsis,
                                    style: style,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        subtitle: ValueListenableBuilder<int>(
                          valueListenable: mainFontWeightNotifier,
                          builder: (context, weightSetting, _) {
                            final base = TextStyle(
                              fontSize: 12,
                              color: specificTextColor,
                            );
                            return Text(
                              "${getArtist(song)} - ${getAlbum(song)}",
                              overflow: TextOverflow.ellipsis,
                              style: usesReducedListWeight(weightSetting)
                                  ? withFontWeightValue(
                                      base,
                                      listTextWeight(
                                        weightSetting,
                                        focused: false,
                                      ),
                                    )
                                  : base,
                            );
                          },
                        ),
                        visualDensity: VisualDensity(vertical: -4),
                        onTap: () async {
                          audioHandler.currentIndex = index;
                          await audioHandler.load();
                          audioHandler.play();
                        },

                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ReorderableDragStartListener(
                              index: index,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 12,
                                ),
                                child: Icon(
                                  Icons.drag_indicator_rounded,
                                  size: 20,
                                  color: specificIconColor.withAlpha(150),
                                ),
                              ),
                            ),
                            IconButton(
                              color: specificIconColor,

                              onPressed: () async {
                                audioHandler.delete(index);
                                setState(() {});
                                if (index < audioHandler.currentIndex) {
                                  audioHandler.currentIndex -= 1;
                                } else if (index == audioHandler.currentIndex) {
                                  if (playQueue.isEmpty) {
                                    while (Navigator.canPop(context)) {
                                      Navigator.pop(context);
                                    }
                                    await audioHandler.clear();
                                  } else {
                                    if (index == playQueue.length) {
                                      audioHandler.currentIndex = 0;
                                    }
                                    await audioHandler.load();
                                  }
                                }
                                audioHandler.refreshQueueWindow();
                                audioHandler.saveAllStates();
                              },
                              icon: Icon(Icons.clear_rounded, size: 20),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
