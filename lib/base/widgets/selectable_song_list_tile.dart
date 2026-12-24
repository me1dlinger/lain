import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/utils/font_weight_utils.dart';
import 'package:lain/base/utils/metadata_utils.dart';

class SelectableSongListTile extends StatelessWidget {
  final int index;
  final List<MyAudioMetadata> source;
  final ValueNotifier<bool> isSelected;
  final ValueNotifier<int> selectedNumNotifier;
  final bool reorderable;
  final bool isFrequently;

  const SelectableSongListTile({
    super.key,
    required this.index,
    required this.source,
    required this.isSelected,
    required this.selectedNumNotifier,
    this.reorderable = false,
    this.isFrequently = false,
  });

  @override
  Widget build(BuildContext context) {
    final song = source[index];

    return Row(
      children: [
        ValueListenableBuilder(
          valueListenable: isSelected,
          builder: (context, value, child) {
            return Checkbox(
              value: value,
              activeColor: iconColor.value,
              onChanged: (value) {
                isSelected.value = value!;
                selectedNumNotifier.value += value ? 1 : -1;
              },
              shape: const CircleBorder(),
              side: BorderSide(color: iconColor.value.withAlpha(128)),
            );
          },
        ),
        Expanded(
          child: GestureDetector(
            child: ListTile(
              contentPadding: EdgeInsets.fromLTRB(0, 0, 0, 0),
              leading: CoverArtWidget(
                size: 40,
                borderRadius: 4,
                picture: song.picture,
              ),
              title: ListenableBuilder(
                listenable: Listenable.merge([
                  currentSongNotifier,
                  highlightTextColor.valueNotifier,
                  mainFontWeightNotifier,
                ]),
                builder: (context, _) {
                  final focused = song == currentSongNotifier.value;
                  final weightSetting = mainFontWeightNotifier.value;
                  final base = TextStyle(
                    color: focused ? highlightTextColor.value : textColor.value,
                  );
                  final style = usesReducedListWeight(weightSetting)
                      ? withFontWeightValue(
                          base,
                          listTextWeight(weightSetting, focused: focused),
                        )
                      : base.copyWith(
                          fontWeight: focused ? FontWeight.bold : null,
                        );
                  return Text(
                    getTitle(song),
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  );
                },
              ),

              subtitle: Row(
                children: [
                  ValueListenableBuilder(
                    valueListenable: song.isFavoriteNotifier,
                    builder: (_, value, _) {
                      return value
                          ? SizedBox(
                              width: 20,
                              child: Icon(
                                Icons.favorite_rounded,
                                color: Colors.red,
                                size: 15,
                              ),
                            )
                          : SizedBox();
                    },
                  ),
                  Expanded(
                    child: ValueListenableBuilder<int>(
                      valueListenable: mainFontWeightNotifier,
                      builder: (context, weightSetting, _) {
                        final base = const TextStyle(fontSize: 12);
                        return Text(
                          "${getArtist(song)} - ${getAlbum(song)}",
                          overflow: TextOverflow.ellipsis,
                          style: usesReducedListWeight(weightSetting)
                              ? withFontWeightValue(
                                  base,
                                  listTextWeight(weightSetting, focused: false),
                                )
                              : base,
                        );
                      },
                    ),
                  ),
                ],
              ),
              visualDensity: const VisualDensity(horizontal: 0, vertical: -4),
            ),
            onTap: () {
              isSelected.value = !isSelected.value;
              selectedNumNotifier.value += isSelected.value ? 1 : -1;
            },
          ),
        ),

        if (isFrequently && sourceType != .emby)
          SizedBox(
            width: 60,
            child: Row(
              children: [
                Spacer(),
                ImageIcon(playOutlinedImage, size: 15, color: iconColor.value),
                Text(song.playCount.toString()),
              ],
            ),
          ),

        reorderable
            ? SizedBox(
                width: 60,
                height: 50,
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
              )
            : SizedBox(width: 20),
      ],
    );
  }
}
