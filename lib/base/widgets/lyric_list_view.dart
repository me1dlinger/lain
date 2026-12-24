import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/lyrics_display_settings.dart';
import 'package:lain/base/data/romaji_setting.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/romaji.dart';
import 'package:lain/base/services/romaji_cache.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:lain/base/services/lyric_scroll.dart';
import 'package:lain/base/utils/font_weight_utils.dart';
import 'package:lain/base/widgets/mesh_gradient_background.dart';
import 'package:smooth_corner/smooth_corner.dart';

export 'package:lain/base/data/lyrics_display_settings.dart';

final updateLyricsNotifier = ValueNotifier(0);

/// Whether the current karaoke line draws one reading under each token.
///
/// Only a TTML that brought its own romanisation (`LyricLine.romanization`)
/// qualifies: a computed reading is a whole phrase whose syllables were split
/// over per-character tokens only as a fallback, and drawing those fragments
/// under single characters reads as misaligned noise.
bool showWordRomajiFor({
  required bool isCurrent,
  required bool isKaraoke,
  required bool wordTimed,
  required bool autoTimed,
  required String? romanization,
  required bool hasWords,
}) => isCurrent &&
    isKaraoke &&
    wordTimed &&
    !autoTimed &&
    romanization != null &&
    hasWords;

class LyricsListView extends StatefulWidget {
  final bool expanded;
  final List<LyricLine> lines;
  final bool isKaraoke;
  const LyricsListView({
    super.key,
    required this.expanded,
    required this.lines,
    required this.isKaraoke,
  });

  @override
  State<LyricsListView> createState() => LyricsListViewState();
}

class LyricsListViewState extends State<LyricsListView>
    with WidgetsBindingObserver {
  final ItemScrollController itemScrollController = ItemScrollController();
  bool userDragging = false;

  List<LyricLine> lines = [];
  bool jump = true;
  Timer? timer;

  double? _lastParentHeight;
  bool _initialScrollDone = false;

  /// Line index -> romaji. Null while romaji is off, not generated yet, or
  /// when the song has no Japanese text. Word-timed lines also carry one
  /// reading per token; the karaoke view renders those under each word.
  List<RomajiLine?>? _romaji;
  int _romajiGeneration = 0;

  /// Which lyric text the current [_romaji] belongs to. A parent rebuild that
  /// hands over an equal-but-not-identical line list must not clear the
  /// readings and start over.
  String? _romajiSignature;

  /// The song whose metadata/lyrics the cached romaji was computed from. A
  /// metadata write bumps its [MyAudioMetadata.updateNotifier], which forces a
  /// re-conversion because the cache key includes the song info.
  MyAudioMetadata? _trackedSong;
  ValueNotifier<int>? _trackedSongUpdate;

  void scroll2CurrentIndex() async {
    final currentIndex = currentLyricsIndexNotifier.value;
    if (userDragging || loadingSong) {
      return;
    }
    if (currentIndex < 0 || currentIndex >= lines.length) {
      return;
    }
    if (!itemScrollController.isAttached) {
      return;
    }

    final alignment = widget.expanded ? 0.25 : 0.4;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (jump || reduceMotion) {
      jump = false;
      itemScrollController.jumpTo(
        index: currentIndex + 1,
        alignment: alignment,
      );
      return;
    }

    // Move towards the next line over this line's own duration, so the list
    // drifts continuously instead of stepping once per line. The next line
    // arrives at its alignment exactly when it becomes current.
    final nextIndex = currentIndex + 1;
    final nextStart = nextIndex < lines.length ? lines[nextIndex].start : null;
    final plan = planLyricScroll(
      position: audioHandler.getPosition(),
      lineStart: lines[currentIndex].start,
      nextLineStart: nextStart,
    );
    itemScrollController.scrollTo(
      index: nextStart == null ? currentIndex + 1 : nextIndex + 1,
      duration: plan.duration,
      curve: plan.curve,
      alignment: alignment,
    );
  }

  void _onRomajiSettingChanged() {
    _loadRomaji();
  }

  void _onCurrentSongChanged() {
    _trackSong();
    _loadRomaji();
  }

  void _onSongInfoUpdated() {
    // The title/artist/album feed the Japanese hint and the cache key, so a tag
    // write has to rebuild the readings for this song.
    _loadRomaji();
  }

  void _trackSong() {
    final song = currentSongNotifier.value;
    if (identical(song, _trackedSong)) {
      return;
    }
    _trackedSongUpdate?.removeListener(_onSongInfoUpdated);
    _trackedSong = song;
    _trackedSongUpdate = song?.updateNotifier;
    _trackedSongUpdate?.addListener(_onSongInfoUpdated);
  }

  void _loadRomaji() {
    final generation = ++_romajiGeneration;
    if (lines.isEmpty) {
      if (_romaji != null) {
        setState(() => _romaji = null);
      }
      return;
    }

    final song = currentSongNotifier.value;
    final hintText = [
      song?.title ?? '',
      song?.artist ?? '',
      song?.album ?? '',
    ].join(' ');
    final lineTexts = [for (final line in lines) line.text];
    // Per-token readings only make sense for word-timed lines; a line with one
    // token is a normal line and uses its whole-line reading.
    final tokenTexts = <List<String>>[
      for (final line in lines)
        line.tokens.length > 1 && !line.autoTimed
            ? [for (final token in line.tokens) token.text]
            : const <String>[],
    ];
    final signature = _linesSignature(lines);
    final preferJapanese = hasJapaneseKana(hintText);
    final embedded = _embeddedRomaji();
    if (embedded != null && _allRomanized(embedded)) {
      // The TTML brought its own romanisation: show it directly, never compute
      // or cache a reading for this song.
      _installRomaji(const [], signature, embedded: embedded);
      return;
    }
    // Without a service the line readings cannot be produced, but a TTML that
    // carries its own romanisation (above) still shows - it costs a request
    // nobody has to make.
    if (!romajiService.enabled) {
      if (_romaji != null) {
        setState(() => _romaji = null);
      }
      return;
    }
    // A finished conversion is kept in memory, so switching back to a known
    // song installs the readings in this same frame instead of waiting for the
    // disk cache and showing a blank line in between.
    final sync = romajiService.peekSong(
      songId: song?.id ?? '',
      lines: lineTexts,
      tokenTexts: tokenTexts,
      songInfo: hintText,
      preferJapanese: preferJapanese,
    );
    if (sync != null) {
      _installRomaji(sync, signature, embedded: embedded);
      return;
    }
    unawaited(
      romajiService
          .convertSong(
            songId: song?.id ?? '',
            lines: lineTexts,
            tokenTexts: tokenTexts,
            songInfo: hintText,
            preferJapanese: preferJapanese,
          )
          .then((result) {
            if (!mounted || generation != _romajiGeneration) {
              return;
            }
            _installRomaji(result, signature, embedded: embedded);
          }),
    );
  }

  /// A cheap identity of the displayed lyric: the text and the token
  /// boundaries. Song info changes are handled by the song's updateNotifier.
  String _linesSignature(List<LyricLine> lines) {
    final buffer = StringBuffer();
    for (final line in lines) {
      buffer
        ..write(line.text)
        ..write('\u0001')
        ..write(line.autoTimed ? '1' : '0')
        ..write(line.romanization ?? '')
        ..write('\u0002')
        ..write(line.tokens.map((token) => token.text).join('\u0002'))
        ..write('\u0003');
    }
    return buffer.toString();
  }

  void _installRomaji(
    List<RomajiLine?> result,
    String signature, {
    List<RomajiLine?>? embedded,
  }) {
    if (!mounted) {
      return;
    }
    final converted = <RomajiLine?>[
      for (var i = 0; i < lines.length; i++)
        _firstNonEmpty([
          if (embedded != null && i < embedded.length) embedded[i],
          if (i < result.length) result[i],
        ]),
    ];
    setState(() {
      _romaji = converted.any((line) => line != null) ? converted : null;
      _romajiSignature = signature;
    });
  }

  RomajiLine? _firstNonEmpty(List<RomajiLine?> candidates) {
    for (final candidate in candidates) {
      if (candidate != null && !candidate.isEmpty) {
        return candidate;
      }
    }
    return null;
  }

  /// Readings a TTML already carries (`ttm:role="x-roman"`), turned into the
  /// same per-token shape the computed ones use.
  ///
  /// The files that carry them put the whole line's romaji in one span, so it
  /// is distributed over the line's tokens by their Japanese weight: the
  /// current karaoke line then shows one reading under each word even though
  /// nothing was computed.
  List<RomajiLine?>? _embeddedRomaji() {
    final result = <RomajiLine?>[];
    for (final line in lines) {
      final text = line.romanization?.trim() ?? '';
      if (text.isEmpty) {
        result.add(null);
        continue;
      }
      final tokenTexts = line.tokens.length > 1 && !line.autoTimed
          ? [for (final token in line.tokens) token.text]
          : const <String>[];
      result.add(
        RomajiLine(
          text: text,
          words: tokenTexts.isEmpty
              ? const <String?>[]
              : distributeRomajiAcrossTokens(text, tokenTexts),
        ),
      );
    }
    return result.any((line) => line != null) ? result : null;
  }

  bool _allRomanized(List<RomajiLine?> embedded) {
    for (var i = 0; i < lines.length; i++) {
      final text = lines[i].text.trim();
      if (text.isEmpty || !isLyricContentLine(text)) {
        // Empty and credit lines need no reading; a TTML that romanises only
        // the sung lines is still complete.
        continue;
      }
      if (i >= embedded.length || embedded[i] == null) {
        return false;
      }
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    lines = widget.lines;
    currentLyricsIndexNotifier.addListener(scroll2CurrentIndex);
    romajiSwitchNotifier.addListener(_onRomajiSettingChanged);
    romajiActiveServerIdNotifier.addListener(_onRomajiSettingChanged);
    currentSongNotifier.addListener(_onCurrentSongChanged);
    _trackSong();
    _loadRomaji();
    if (currentLyricsIndexNotifier.value >= 0) {
      // The list is created aligned to the current line below, so it never
      // paints the top of the lyrics first and jumps back.
      _initialScrollDone = true;
    }
  }

  @override
  void didUpdateWidget(covariant LyricsListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lines, widget.lines) ||
        oldWidget.expanded != widget.expanded) {
      lines = widget.lines;
      _initialScrollDone = false;
      jump = true;
      final signature = _linesSignature(lines);
      if (signature != _romajiSignature) {
        // The old readings belong to the old lines; never show them against
        // the new ones while the new conversion is running.
        _romaji = null;
        _romajiSignature = null;
        if (romajiService.enabled) {
          _loadRomaji();
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    currentLyricsIndexNotifier.removeListener(scroll2CurrentIndex);
    romajiSwitchNotifier.removeListener(_onRomajiSettingChanged);
    romajiActiveServerIdNotifier.removeListener(_onRomajiSettingChanged);
    currentSongNotifier.removeListener(_onCurrentSongChanged);
    _trackedSongUpdate?.removeListener(_onSongInfoUpdated);
    _trackedSongUpdate = null;
    _trackedSong = null;
    _romajiGeneration++;

    timer?.cancel();
    timer = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        jump = true;
        scroll2CurrentIndex();
        currentLyricsIndexNotifier.addListener(scroll2CurrentIndex);
        break;
      case AppLifecycleState.paused:
        currentLyricsIndexNotifier.removeListener(scroll2CurrentIndex);
        break;
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final parentHeight = constraints.maxHeight; // height of the parent
        final heightChanged =
            _lastParentHeight != null &&
            (parentHeight - _lastParentHeight!).abs() > 0.5;
        _lastParentHeight = parentHeight;

        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) {
            return;
          }
          // A resize (rotation, window snap) or the first layout of a song
          // that is already playing needs an immediate alignment; every
          // ordinary line change animates instead.
          if (heightChanged ||
              (!_initialScrollDone && currentLyricsIndexNotifier.value >= 0)) {
            _initialScrollDone = true;
            jump = true;
            scroll2CurrentIndex();
          }
        });

        final currentIndex = currentLyricsIndexNotifier.value;
        final alignment = widget.expanded ? 0.25 : 0.4;
        final initialIndex = currentIndex >= 0
            ? min(currentIndex + 1, lines.length + 1)
            : 0;

        return NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (notification.direction != ScrollDirection.idle) {
              userDragging = true;
              timer?.cancel();
              timer = null;
            } else {
              timer ??= Timer(const Duration(milliseconds: 2000), () {
                userDragging = false;
                timer = null;
              });
            }
            return false;
          },
          child: ScrollablePositionedList.builder(
            // A new lyric list (late parse or a new track) starts a fresh
            // positioned list so initialScrollIndex lands on the current line
            // on its first layout.
            key: ObjectKey(lines),
            physics: ClampingScrollPhysics(),
            itemCount: lines.length + 2,
            initialScrollIndex: initialIndex,
            initialAlignment: alignment,
            itemScrollController: itemScrollController,
            itemBuilder: (context, index) {
              if (index == 0) {
                return SizedBox(
                  height: widget.expanded
                      ? parentHeight * 0.25
                      : parentHeight * 0.4,
                );
              } else if (index == lines.length + 1) {
                return SizedBox(
                  height: widget.expanded
                      ? parentHeight * 0.65
                      : parentHeight * 0.45,
                );
              }
              return LyricLineWidget(
                index: index - 1,
                line: lines[index - 1],
                expanded: widget.expanded,
                isKaraoke: widget.isKaraoke,
                romaji: _romaji != null && index - 1 < _romaji!.length
                    ? _romaji![index - 1]
                    : null,
              );
            },
          ),
        );
      },
    );
  }
}

/// Each lyric line listens to currentIndexNotifier
class LyricLineWidget extends StatelessWidget {
  final int index;
  final LyricLine line;
  final bool expanded;
  final bool isKaraoke;
  final RomajiLine? romaji;

  const LyricLineWidget({
    super.key,
    required this.line,
    required this.index,
    required this.expanded,
    required this.isKaraoke,
    this.romaji,
  });

  @override
  Widget build(BuildContext context) {
    double paddingHeight = 15;
    double fontSizeOffset = 0;
    if (!isMobile) {
      final pageHeight = MediaQuery.heightOf(context);
      final pageWidth = MediaQuery.widthOf(context);
      paddingHeight += (pageHeight - 700) * 0.025;
      fontSizeOffset = min(
        (pageHeight - 700) * 0.075,
        (pageWidth - 1050) * 0.025,
      ).clamp(0, double.maxFinite);
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: () {
          // add 1ms offset to avoid seeking to last lyric
          audioHandler.seek(line.start + Duration(milliseconds: 1));
        },
        customBorder: SmoothRectangleBorder(
          smoothness: 1,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: expanded
              ? EdgeInsets.fromLTRB(25, paddingHeight, 30, paddingHeight)
              : const EdgeInsets.symmetric(vertical: 5, horizontal: 15),
          child: ListenableBuilder(
            listenable: Listenable.merge([
              lyricsFontSizeOffsetNotifier,
              lyricsFullscreenFontSizeOffsetNotifier,
              lyricsFontWeightNotifier,
              lyricsFullscreenFontWeightNotifier,
              lyricsTextAlignNotifier,
              lyricsFullscreenTextAlignNotifier,
              fontFamilyNotifier,
              currentLyricsIndexNotifier,
            ]),
            builder: (context, _) {
              final isCurrent = currentLyricsIndexNotifier.value == index;
              final alignSetting = expanded
                  ? lyricsFullscreenTextAlignNotifier.value
                  : lyricsTextAlignNotifier.value;
              final textAlign = lyricsTextAlignFor(
                alignSetting,
                expanded: expanded,
              );
              final centered = textAlign == TextAlign.center;
              final weight = expanded
                  ? lyricsFullscreenFontWeightNotifier.value
                  : lyricsFontWeightNotifier.value;

              double fontSize =
                  16 +
                  (expanded
                      ? lyricsFullscreenFontSizeOffsetNotifier.value
                      : lyricsFontSizeOffsetNotifier.value);

              if (expanded) {
                fontSize += isMobile ? 16 : 8;
              }

              fontSize += fontSizeOffset;

              final textColor = viewModeNotifier.value == .mini
                  ? miniViewForegroundColor.value
                  : lyricsPageForegroundColor.value;
              final fontFamily = fontFamilyNotifier.value;

              final wordTimed = line.tokens.length > 1;
              // The current karaoke line gets one reading under each word; all
              // other lines keep a single reading line below the lyric.
              final showWordRomaji = showWordRomajiFor(
                isCurrent: isCurrent,
                isKaraoke: isKaraoke,
                wordTimed: wordTimed,
                autoTimed: line.autoTimed,
                romanization: line.romanization,
                hasWords: romaji?.hasWords ?? false,
              );
              final showLineRomaji =
                  romaji != null && romaji!.hasText && !showWordRomaji;
              final romajiFontSize = (fontSize * (expanded ? 0.66 : 0.72))
                  .clamp(9.0, 26.0);
              final romajiColor = textColor.withAlpha(isCurrent ? 190 : 110);

              return AnimatedScale(
                scale: isCurrent ? 1.05 : 0.95,
                duration: Duration(milliseconds: 300),
                alignment: centered ? .center : .centerLeft,
                child: Column(
                  crossAxisAlignment: lyricsCrossAxisAlignmentFor(
                    alignSetting,
                    expanded: expanded,
                  ),
                  children: [
                    if (isCurrent && isKaraoke)
                      ValueListenableBuilder(
                        valueListenable: updateLyricsNotifier,
                        builder: (context, value, child) {
                          return KaraokeText(
                            line: line,
                            position: audioHandler.getPosition(),
                            fontSize: fontSize,
                            fontWeightValue: weight,
                            expanded: expanded,
                            textAlign: textAlign,
                            tokenRomaji: showWordRomaji ? romaji!.words : null,
                          );
                        },
                      )
                    else
                      Text(
                        line.text,
                        textAlign: textAlign,
                        style: withFontWeightValue(
                          TextStyle(
                            fontSize: fontSize,
                            fontFamily: fontFamily,
                            color: isCurrent
                                ? textColor
                                : textColor.withAlpha(128),
                          ),
                          weight,
                        ),
                      ),
                    if (showLineRomaji)
                      Padding(
                        padding: EdgeInsets.only(top: expanded ? 2 : 1),
                        child: Text(
                          romaji!.text!,
                          textAlign: textAlign,
                          style: TextStyle(
                            fontSize: romajiFontSize,
                            fontWeight: FontWeight.normal,
                            fontFamily: fontFamily,
                            height: 1.2,
                            letterSpacing: 0.1,
                            color: romajiColor,
                          ),
                        ),
                      ),
                    for (final translate in line.translates)
                      Text(
                        translate,
                        textAlign: textAlign,
                        style: withFontWeightValue(
                          TextStyle(
                            fontSize: fontSize - (expanded ? 8 : 4),
                            fontFamily: fontFamily,
                            color: textColor.withAlpha(128),
                          ),
                          weight,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class KaraokeText extends StatefulWidget {
  final LyricLine line;
  final Duration position;
  final double fontSize;
  final int fontWeightValue;
  final bool expanded;
  final TextAlign textAlign;
  final bool isDesktopLyrics;

  /// One romaji reading per token, aligned to `line.tokens`. When null the
  /// karaoke line is drawn without per-word readings (the caller shows the
  /// whole-line reading instead).
  final List<String?>? tokenRomaji;

  const KaraokeText({
    super.key,
    required this.line,
    required this.position,
    required this.fontSize,
    required this.fontWeightValue,
    required this.expanded,
    this.textAlign = TextAlign.left,
    this.isDesktopLyrics = false,
    this.tokenRomaji,
  });

  @override
  State<KaraokeText> createState() => KaraokeTextState();
}

class KaraokeTextState extends State<KaraokeText>
    with SingleTickerProviderStateMixin {
  late final Ticker ticker;
  late final ValueNotifier<Duration> positionNotifier;

  Duration displayPosition = Duration.zero;
  DateTime lastSyncTime = DateTime.now();

  late Color textColor;

  void _playStateListener() {
    final shouldRun = isPlayingNotifier.value && !meshGradientPausedNotifier.value;
    if (shouldRun) {
      // The player may have been sliding/dragging while the ticker was muted;
      // the track kept playing, so pick the real position back up instead of
      // continuing from where the highlight froze.
      displayPosition = audioHandler.getPosition();
      positionNotifier.value = displayPosition;
      lastSyncTime = DateTime.now();
      if (!ticker.isActive) {
        ticker.start();
      }
    } else {
      if (ticker.isActive) {
        ticker.stop();
      }
    }
  }

  @override
  void initState() {
    super.initState();

    displayPosition = widget.position;
    positionNotifier = ValueNotifier(displayPosition);
    ticker = createTicker((_) {
      final now = DateTime.now();
      final elapsed = now.difference(lastSyncTime);
      lastSyncTime = now;
      displayPosition += elapsed;
      positionNotifier.value = displayPosition;
    });

    isPlayingNotifier.addListener(_playStateListener);
    meshGradientPausedNotifier.addListener(_playStateListener);
    _playStateListener();

    textColor = widget.isDesktopLyrics
        ? Colors.white
        : viewModeNotifier.value == .mini
        ? miniViewHighlightTextColor.value
        : lyricsPageHighlightTextColor.value;
  }

  @override
  void didUpdateWidget(covariant KaraokeText oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A seek or a lyric reload rebuilds the parent with the real position;
    // keep the ticker's clock in sync with it so the highlight does not lag.
    if (!identical(oldWidget.line, widget.line) ||
        oldWidget.position != widget.position) {
      displayPosition = widget.position;
      lastSyncTime = DateTime.now();
      positionNotifier.value = displayPosition;
    }
  }

  @override
  void dispose() {
    isPlayingNotifier.removeListener(_playStateListener);
    meshGradientPausedNotifier.removeListener(_playStateListener);
    ticker.dispose();
    positionNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokenRomaji = widget.tokenRomaji;
    // Smaller than the lyric and clearly subordinate: the reading must fit
    // under a single word without widening the line noticeably.
    final romajiFontSize = (widget.fontSize * 0.46).clamp(8.0, 18.0);
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < widget.line.tokens.length; i++)
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: _KaraokeTokenText(
                token: widget.line.tokens[i],
                position: positionNotifier,
                fontSize: widget.fontSize,
                fontWeightValue: widget.fontWeightValue,
                textColor: textColor,
                isDesktopLyrics: widget.isDesktopLyrics,
                showRomaji: tokenRomaji != null,
                romaji: tokenRomaji != null && i < tokenRomaji.length
                    ? tokenRomaji[i]
                    : null,
                romajiFontSize: romajiFontSize,
              ),
            ),
        ],
      ),
      textAlign: widget.textAlign,
    );
  }
}

/// One timed word. It owns its progress so a ticker frame only rebuilds the
/// word whose fill actually moved, not the whole line or page.
class _KaraokeTokenText extends StatefulWidget {
  final LyricToken token;
  final ValueListenable<Duration> position;
  final double fontSize;
  final int fontWeightValue;
  final Color textColor;
  final bool isDesktopLyrics;
  final bool showRomaji;
  final String? romaji;
  final double romajiFontSize;

  const _KaraokeTokenText({
    required this.token,
    required this.position,
    required this.fontSize,
    required this.fontWeightValue,
    required this.textColor,
    required this.isDesktopLyrics,
    this.showRomaji = false,
    this.romaji,
    this.romajiFontSize = 10,
  });

  @override
  State<_KaraokeTokenText> createState() => _KaraokeTokenTextState();
}

class _KaraokeTokenTextState extends State<_KaraokeTokenText> {
  late double progress;

  @override
  void initState() {
    super.initState();
    progress = _progressAt(widget.position.value);
    widget.position.addListener(_onPosition);
  }

  @override
  void didUpdateWidget(covariant _KaraokeTokenText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.position, widget.position)) {
      oldWidget.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
    final next = _progressAt(widget.position.value);
    if ((next - progress).abs() > 0.001) {
      progress = next;
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    super.dispose();
  }

  void _onPosition() {
    final next = _progressAt(widget.position.value);
    if ((next - progress).abs() < 0.004) {
      return;
    }
    setState(() => progress = next);
  }

  double _progressAt(Duration rawPosition) {
    final position =
        rawPosition +
        Duration(
          milliseconds: currentSongNotifier.value?.lyricsTimeOffset ?? 0,
        );
    final start = widget.token.start;
    if (position <= start) {
      return 0;
    }
    final end = widget.token.end;
    if (end == null || end <= start) {
      // No end time: a timed word is complete once its start has passed.
      return 1;
    }
    if (position >= end) {
      return 1;
    }
    return (position - start).inMicroseconds / (end - start).inMicroseconds;
  }

  @override
  Widget build(BuildContext context) {
    final token = widget.token;
    final fontFamily = fontFamilyNotifier.value;

    final karaoke = Stack(
      children: [
        Text(
          token.text,
          style: withFontWeightValue(
            TextStyle(
              fontSize: widget.fontSize,
              fontFamily: fontFamily,
              color: Colors.transparent,
              shadows: widget.isDesktopLyrics
                  ? [
                      Shadow(
                        offset: Offset(2, 2),
                        blurRadius: isMobile ? 5 : 1,
                        color: isMobile ? Colors.black87 : Colors.black54,
                      ),
                    ]
                  : null,
            ),
            widget.fontWeightValue,
          ),
        ),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            final p = progress.clamp(0.0, 1.0);
            // A soft edge reads as a highlight sweeping through the word; a
            // hard split at `p` looked like the word was cut in half.
            const feather = 0.1;
            final List<Color> colors;
            final List<double> stops;
            if (p <= 0) {
              colors = [
                widget.textColor.withAlpha(128),
                widget.textColor.withAlpha(128),
              ];
              stops = const [0, 1];
            } else if (p >= 1) {
              colors = [widget.textColor, widget.textColor];
              stops = const [0, 1];
            } else {
              colors = [widget.textColor, widget.textColor.withAlpha(128)];
              stops = [
                (p - feather).clamp(0.0, 1.0),
                (p + feather).clamp(0.0, 1.0),
              ];
            }
            return LinearGradient(
              colors: colors,
              stops: stops,
            ).createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height));
          },
          child: Text(
            token.text,
            style: withFontWeightValue(
              TextStyle(
                fontSize: widget.fontSize,
                fontFamily: fontFamily,
                color: widget.textColor,
              ),
              widget.fontWeightValue,
            ),
          ),
        ),
      ],
    );

    if (!widget.showRomaji) {
      return karaoke;
    }

    // The Column keeps the word's text baseline as the baseline of the whole
    // inline placeholder (the parent uses PlaceholderAlignment.baseline), so
    // the extra reading row grows below the line instead of shifting it.
    final romaji = widget.romaji;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        karaoke,
        // Every word reserves the reading row, even punctuation without a
        // reading: an empty Text would otherwise collapse and make the words
        // beside it sit at a different height.
        if (romaji == null || romaji.trim().isEmpty)
          SizedBox(height: widget.romajiFontSize * 1.15)
        else
          Text(
            romaji,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: TextStyle(
              fontSize: widget.romajiFontSize,
              height: 1.15,
              letterSpacing: 0.15,
              fontWeight: FontWeight.normal,
              fontFamily: fontFamily,
              color: widget.textColor.withAlpha(155),
            ),
          ),
      ],
    );
  }
}
