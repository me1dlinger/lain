import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/mesh_gradient_background.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/buttons.dart';
import 'package:lain/base/widgets/breathing_cover.dart';
import 'package:lain/base/data/player_cover_style.dart';
import 'package:lain/base/widgets/vinyl_disc.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/landscape_view/speaker.dart';
import 'package:lain/landscape_view/title_bar.dart';
import 'package:lain/landscape_view/volume_bar.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';
import 'package:lain/base/widgets/lyrics_style_sheet.dart';
import 'package:lain/base/widgets/seekbar.dart';
import 'package:lain/portrait_view/pages/driving_mode_page.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:text_scroll/text_scroll.dart';

class LandscapeLyricsPage extends StatefulWidget {
  const LandscapeLyricsPage({super.key});

  @override
  State<StatefulWidget> createState() => _LandscapeLyricsPageState();
}

class _LandscapeLyricsPageState extends State<LandscapeLyricsPage> {
  Timer? immersiveModeTimer;
  final ValueNotifier<bool> _controlsVisibleNotifier = ValueNotifier(false);

  @override
  void dispose() {
    immersiveModeTimer?.cancel();
    _controlsVisibleNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    immersiveModeTimer?.cancel();
    immersiveModeTimer = Timer(const Duration(milliseconds: 5000), () {
      _controlsVisibleNotifier.value = true;
    });
    final mediaQueryData = MediaQuery.of(context);
    final pageWidth = mediaQueryData.size.width;
    final pageHight =
        mediaQueryData.size.height -
        mediaQueryData.padding.top -
        mediaQueryData.padding.bottom;
    return ValueListenableBuilder(
      valueListenable: _controlsVisibleNotifier,
      builder: (context, value, child) {
        return MouseRegion(
          cursor: value ? SystemMouseCursors.none : MouseCursor.defer,
          onHover: (event) {
            _controlsVisibleNotifier.value = false;
            immersiveModeTimer?.cancel();
            immersiveModeTimer = Timer(const Duration(milliseconds: 5000), () {
              _controlsVisibleNotifier.value = true;
            });
          },
          child: child,
        );
      },
      child: immersiveModeNotifier.value
          ? content(pageWidth, pageHight)
          : SafeArea(child: content(pageWidth, pageHight)),
    );
  }

  Widget content(double pageWidth, double pageHight) {
    return ValueListenableBuilder(
      valueListenable: currentSongNotifier,
      builder: (context, currentSong, child) {
        final coverArtSize = min(
          pageWidth * (isMobile ? 0.35 : 0.3),
          pageHight * (isMobile ? 0.7 : 0.6),
        );

        return Material(
          color: Colors.transparent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (lyricsPageThemeNotifier.value == .vivid) ...[
                Positioned.fill(
                  child: ColoredBox(
                    color: colorManager
                        .getSpecificLyricsPageCoverArtBaseColor(),
                  ),
                ),
                Positioned.fill(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: pageWidth * 0.03,
                      sigmaY: pageHight * 0.03,
                    ),
                    child: CoverArtWidget(
                      picture: currentSong?.picture,
                      color: colorManager
                          .getSpecificLyricsPageCoverArtBaseColor(),
                    ),
                  ),
                ),
                ValueListenableBuilder<Color?>(
                  valueListenable: playerBackdropTint,
                  builder: (context, tint, child) => RepaintBoundary(
                    child: AnimatedContainer(
                      duration: Duration(milliseconds: 300),
                      curve: Curves.easeInOutCubic,
                      color:
                          (tint ?? lyricsVividCoverTint(currentCoverArtColor))
                              .withAlpha(lyricsVividOverlayAlpha()),
                    ),
                  ),
                ),
              ],

              ValueListenableBuilder(
                valueListenable: lyricsPageBackgroundColor.valueNotifier,
                builder: (context, value, child) {
                  return PlayerBackgroundSurface(
                    color: value,
                    child: child ?? const SizedBox.shrink(),
                  );
                },
                child: Row(
                  children: [
                    Spacer(),
                    Column(
                      children: [
                        if (pageHight >= 600) SizedBox(height: 75),
                        Spacer(),
                        ValueListenableBuilder<PlayerCoverStyle>(
                          valueListenable: playerCoverStyleNotifier,
                          builder: (context, style, child) {
                            final hero = Hero(
                              tag: 'cover',
                              flightShuttleBuilder:
                                  (
                                    flightContext,
                                    animation,
                                    flightDirection,
                                    fromHeroContext,
                                    toHeroContext,
                                  ) => FittedBox(child: toHeroContext.widget),
                              child: GestureDetector(
                                onVerticalDragEnd: (details) {
                                  if (isMobile &&
                                      (details.primaryVelocity ?? 0) > 500) {
                                    Navigator.pop(context);
                                  }
                                },
                                child: style == PlayerCoverStyle.vinyl
                                    ? VinylDisc(
                                        picture: currentSong?.picture,
                                        size: coverArtSize,
                                      )
                                    : CoverArtWidget(
                                        size: coverArtSize,
                                        borderRadius: coverArtSize * 0.05,
                                        picture: currentSong?.picture,
                                        elevation: 15,
                                        color: colorManager
                                            .getSpecificLyricsPageCoverArtBaseColor(),
                                        useResize: false,
                                      ),
                              ),
                            );
                            return style == PlayerCoverStyle.vinyl
                                ? hero
                                : BreathingCover(child: hero);
                          },
                        ),
                        if (pageHight >= 600) ...[
                          information(coverArtSize, pageHight, currentSong),
                          playControls(coverArtSize, pageHight, currentSong),
                        ],

                        Spacer(),
                      ],
                    ),
                    SizedBox(width: pageWidth * 0.05),
                    SizedBox(
                      width: pageWidth * 0.45,
                      child: Column(
                        children: [
                          if (!isMobile) SizedBox(height: 75),

                          if (pageHight < 600) ...[
                            SizedBox(height: 15),

                            information(
                              pageWidth * 0.4,
                              pageHight,
                              currentSong,
                            ),
                          ],

                          Expanded(
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(
                                context,
                              ).copyWith(scrollbars: false),
                              child: currentSong == null
                                  ? const SizedBox.shrink()
                                  : ValueListenableBuilder<int>(
                                      valueListenable: lyricsRevisionNotifier,
                                      builder: (context, _, child) {
                                        final parsed = currentSong.parsedLyrics;
                                        return LyricsListView(
                                          key: ValueKey(currentSong),
                                          expanded: pageHight < 600
                                              ? false
                                              : true,
                                          lines: parsed?.lines ?? const [],
                                          isKaraoke: parsed?.isKaraoke ?? false,
                                        );
                                      },
                                    ),
                            ),
                          ),

                          if (pageHight < 600) ...[
                            playControls(
                              pageWidth * 0.45,
                              pageHight,
                              currentSong,
                            ),
                            SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(width: pageWidth * 0.05),
                  ],
                ),
              ),

              Positioned(
                right: pageHight < 600 ? pageWidth * 0.05 : 60,
                bottom: 100,
                child: ValueListenableBuilder(
                  valueListenable: _controlsVisibleNotifier,
                  builder: (context, value, child) {
                    List<Widget> children = [
                      IconButton(
                        color: lyricsPageForegroundColor.value,
                        onPressed: () {
                          tryVibrate();
                          showLyricsStyleSheet(
                            context,
                            fullscreen: pageHight >= 600,
                          );
                        },
                        icon: const Icon(Icons.text_fields_rounded, size: 20),
                      ),
                      IconButton(
                        color: lyricsPageForegroundColor.value,
                        onPressed: () {
                          lyricsFontSizeOffsetNotifier.value += 2;
                          setting.save();
                        },
                        icon: Icon(Icons.text_increase_rounded, size: 20),
                      ),
                      IconButton(
                        color: lyricsPageForegroundColor.value,
                        onPressed: () {
                          if (lyricsFontSizeOffsetNotifier.value < -2) {
                            return;
                          }
                          lyricsFontSizeOffsetNotifier.value -= 2;
                          setting.save();
                        },
                        icon: Icon(Icons.text_decrease_rounded, size: 18),
                      ),
                      // The full screen driving page is reachable from the
                      // landscape lyrics page too, not only from the portrait
                      // menu.
                      IconButton(
                        color: lyricsPageForegroundColor.value,
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              fullscreenDialog: true,
                              builder: (_) => const DrivingModePage(),
                            ),
                          );
                        },
                        icon: const Icon(
                          Icons.directions_car_rounded,
                          size: 20,
                        ),
                      ),
                    ];
                    return Offstage(
                      offstage: value,
                      child: pageHight <= 600
                          ? Column(children: children)
                          : Row(children: children),
                    );
                  },
                ),
              ),

              if (!isMobile)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _controlsVisibleNotifier,
                    builder: (context, value, child) {
                      return Offstage(offstage: value, child: child);
                    },
                    child: TitleBar(isMainPage: false),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget information(
    double width,
    double pageHight,
    MyAudioMetadata? currentSong,
  ) {
    return Column(
      children: [
        SizedBox(height: pageHight * 0.01),
        SizedBox(
          width: width - 30,
          height: 36,
          child: Center(
            child: ValueListenableBuilder(
              valueListenable: lyricsPageHighlightTextColor.valueNotifier,
              builder: (context, value, child) {
                return TextScroll(
                  key: UniqueKey(),
                  getTitle(currentSong),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 20,
                    color: value,
                  ),
                  velocity: const .new(pixelsPerSecond: .new(40, 0)),
                  intervalSpaces: 10,
                  pauseBetween: Duration(seconds: 2),
                );
              },
            ),
          ),
        ),

        SizedBox(
          width: width - 30,
          height: 28,
          child: Center(
            child: ValueListenableBuilder(
              valueListenable: lyricsPageForegroundColor.valueNotifier,
              builder: (context, value, child) {
                return TextScroll(
                  key: UniqueKey(),
                  '${getArtist(currentSong)} - ${getAlbum(currentSong)}',
                  style: TextStyle(fontSize: 14, color: value),
                  velocity: const .new(pixelsPerSecond: .new(40, 0)),
                  intervalSpaces: 10,
                  pauseBetween: Duration(seconds: 2),
                );
              },
            ),
          ),
        ),

        SizedBox(height: pageHight * 0.01),
      ],
    );
  }

  Widget playControls(
    double width,
    double pageHight,
    MyAudioMetadata? currentSong,
  ) {
    return ValueListenableBuilder(
      valueListenable: lyricsPageForegroundColor.valueNotifier,
      builder: (context, value, child) {
        return Column(
          children: [
            SizedBox(
              width: width - 15,
              child: SeekBar(color: value, widgetHeight: 20, seekBarHeight: 10),
            ),

            SizedBox(
              width: width,
              child: Row(
                children: [
                  playModeButton(25, iconColor: value),
                  Spacer(),

                  if (isTV) rewindButton(25, iconColor: value),

                  skip2PreviousButton(25, iconColor: value),

                  playOrPauseButton(35, iconColor: value),

                  skip2NextButton(25, iconColor: value),

                  if (isTV) forwardButton(25, iconColor: value),

                  Spacer(),
                  showPlayQueueButton(25, iconColor: value),
                ],
              ),
            ),
            if (!isMobile)
              SizedBox(
                width: width,
                child: Row(
                  children: [
                    Spacer(),

                    SizedBox(width: 40, child: Speaker(color: value)),
                    SizedBox(
                      height: 10,
                      width: width * 0.5,
                      child: VolumeBar(activeColor: value),
                    ),
                    SizedBox(
                      width: 40,
                      child: IconButton(
                        onPressed: () async {
                          showCenterMessage('Desktop lyrics has been removed');
                        },
                        icon: const ImageIcon(desktopLyricsImage, size: 25),

                        color: value,
                      ),
                    ),
                    Spacer(),
                  ],
                ),
              ),
            SizedBox(height: pageHight * 0.02),
          ],
        );
      },
    );
  }
}
