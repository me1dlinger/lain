import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_switch/flutter_switch.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/home_widget_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/home_widget_service.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/font_weight_utils.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/cover_backdrop.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

enum _WidgetPreviewSize { compact, wide }

class WidgetSettingsPage extends StatelessWidget {
  const WidgetSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.widgets,
      body: const _WidgetSettingsBody(),
    );
  }
}

class _WidgetSettingsBody extends StatefulWidget {
  const _WidgetSettingsBody();

  @override
  State<_WidgetSettingsBody> createState() => _WidgetSettingsBodyState();
}

class _WidgetSettingsBodyState extends State<_WidgetSettingsBody> {
  _WidgetPreviewSize _previewSize = _WidgetPreviewSize.compact;

  ValueNotifier<HomeWidgetConfig> get _activeNotifier =>
      _previewSize == _WidgetPreviewSize.compact
      ? homeWidgetCompactConfigNotifier
      : homeWidgetWideConfigNotifier;

  HomeWidgetConfig get _config => _activeNotifier.value;

  void _apply() {
    setting.save();
    unawaited(HomeWidgetService.updateWidgetSettings());
  }

  void _update(HomeWidgetConfig next, {bool apply = true}) {
    _activeNotifier.value = next;
    if (apply) {
      _apply();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        homeWidgetCompactConfigNotifier,
        homeWidgetWideConfigNotifier,
        currentSongNotifier,
        currentLyricsIndexNotifier,
        currentCoverColorNotifier,
        isPlayingNotifier,
      ]),
      builder: (context, _) {
        final config = _config;
        final theme = config.theme;
        final cover = currentCoverColorNotifier.value;
        final colors = homeWidgetColorsFor(config, cover);
        final song = currentSongNotifier.value;
        final title = song != null ? getTitle(song) : l10n.widgetEmptyTitle;
        final artist = song != null ? getArtist(song) : 'Lain';
        final lyric = _currentLyric(l10n);

        return ListView(
          padding: EdgeInsets.only(
            top: 8,
            bottom: contentBottomInset(context, base: 48),
          ),
          children: [
            appleSectionTitle(l10n.widgetPreview),
            _PreviewPanel(
              previewSize: _previewSize,
              onSizeChanged: (size) => setState(() => _previewSize = size),
              colors: colors,
              picture: song?.picture,
              title: title,
              artist: artist,
              lyric: lyric,
              showLyric: config.showLyric,
              coverOnEnd: config.layout == HomeWidgetLayout.coverEnd,
              isPlaying: isPlayingNotifier.value,
              vivid: theme == HomeWidgetTheme.vivid,
              textScale: config.textScale,
              fontWeight: config.fontWeight,
              coverSize: config.coverSize,
            ),
            appleSectionTitle(l10n.widgetTheme),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  for (final value in HomeWidgetTheme.values) ...[
                    if (value != HomeWidgetTheme.values.first)
                      const SizedBox(width: 10),
                    Expanded(
                      child: _ThemeCard(
                        label: _themeLabel(l10n, value),
                        colors: homeWidgetColorsFor(
                          config.copyWith(theme: value),
                          cover,
                        ),
                        selected: theme == value,
                        onTap: () => _update(config.copyWith(theme: value)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (theme == HomeWidgetTheme.vivid) ...[
              const SizedBox(height: 12),
              AppleFormSection(
                children: [
                  _WidgetSlider(
                    label: l10n.pastelRatio,
                    value: config.pastelRatio,
                    min: minPastelRatio,
                    max: maxPastelRatio,
                    valueLabel: '${(config.pastelRatio * 100).round()}%',
                    onChanged: (value) {
                      _update(
                        config.copyWith(pastelRatio: value),
                        apply: false,
                      );
                    },
                    onChangeEnd: (_) => _apply(),
                  ),
                  _WidgetSlider(
                    label: l10n.coverBlend,
                    value: config.coverBlend,
                    min: minCoverBlend,
                    max: maxCoverBlend,
                    valueLabel: '${(config.coverBlend * 100).round()}%',
                    onChanged: (value) {
                      _update(config.copyWith(coverBlend: value), apply: false);
                    },
                    onChangeEnd: (_) => _apply(),
                  ),
                ],
              ),
            ],
            appleSectionTitle(l10n.widgetSizing),
            AppleFormSection(
              children: [
                _WidgetSlider(
                  label: l10n.textSize,
                  value: config.textScale,
                  min: minWidgetTextScale,
                  max: maxWidgetTextScale,
                  divisions: 10,
                  valueLabel: '${(config.textScale * 100).round()}%',
                  onChanged: (value) {
                    _update(config.copyWith(textScale: value), apply: false);
                  },
                  onChangeEnd: (_) => _apply(),
                ),
                _WidgetSlider(
                  label: l10n.fontWeight,
                  value: _fontWeightIndex(config.fontWeight).toDouble(),
                  min: 0,
                  max: (fontWeightValues.length - 1).toDouble(),
                  divisions: fontWeightValues.length - 1,
                  valueLabel: '${config.fontWeight}',
                  onChanged: (value) {
                    _update(
                      config.copyWith(
                        fontWeight: fontWeightValues[value.round()],
                      ),
                      apply: false,
                    );
                  },
                  onChangeEnd: (_) => _apply(),
                ),
                _WidgetSlider(
                  label: l10n.widgetCoverSize,
                  value: config.coverSize.clamp(
                    _previewSize == _WidgetPreviewSize.wide
                        ? minWideCoverSize
                        : minCompactCoverSize,
                    _previewSize == _WidgetPreviewSize.wide
                        ? maxWideCoverSize
                        : maxCompactCoverSize,
                  ),
                  min: _previewSize == _WidgetPreviewSize.wide
                      ? minWideCoverSize
                      : minCompactCoverSize,
                  max: _previewSize == _WidgetPreviewSize.wide
                      ? maxWideCoverSize
                      : maxCompactCoverSize,
                  divisions:
                      ((_previewSize == _WidgetPreviewSize.wide
                                  ? maxWideCoverSize
                                  : maxCompactCoverSize) -
                              (_previewSize == _WidgetPreviewSize.wide
                                  ? minWideCoverSize
                                  : minCompactCoverSize))
                          .round(),
                  valueLabel: '${config.coverSize.round()}',
                  onChanged: (value) {
                    _update(config.copyWith(coverSize: value), apply: false);
                  },
                  onChangeEnd: (_) => _apply(),
                ),
              ],
            ),
            appleSectionTitle(l10n.widgetLayout),
            AppleFormSection(
              children: [
                appleSegmented<HomeWidgetLayout>(
                  const [
                    HomeWidgetLayout.coverStart,
                    HomeWidgetLayout.coverEnd,
                  ],
                  (layout) => layout == HomeWidgetLayout.coverStart
                      ? l10n.widgetLayoutStart
                      : l10n.widgetLayoutEnd,
                  config.layout,
                  (layout) => _update(config.copyWith(layout: layout)),
                ),
              ],
            ),
            appleSectionTitle(l10n.widgetElements),
            AppleFormSection(
              children: [
                _LyricToggleRow(
                  label: l10n.widgetShowLyric,
                  value: config.showLyric,
                  onChanged: (value) =>
                      _update(config.copyWith(showLyric: value)),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  String _currentLyric(AppLocalizations l10n) {
    final song = currentSongNotifier.value;
    final lines = song?.parsedLyrics?.lines;
    final index = currentLyricsIndexNotifier.value;
    if (lines != null && index >= 0 && index < lines.length) {
      final text = lines[index].text.trim();
      if (text.isNotEmpty) {
        return text;
      }
    }
    return l10n.themePreviewLyric;
  }
}

int _fontWeightIndex(int weight) {
  final index = fontWeightValues.indexOf(normalizeFontWeightValue(weight));
  return index < 0 ? 4 : index;
}

String _themeLabel(AppLocalizations l10n, HomeWidgetTheme theme) {
  return switch (theme) {
    HomeWidgetTheme.light => l10n.lightMode,
    HomeWidgetTheme.dark => l10n.darkMode,
    HomeWidgetTheme.vivid => l10n.vividMode,
  };
}

class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({
    required this.previewSize,
    required this.onSizeChanged,
    required this.colors,
    required this.picture,
    required this.title,
    required this.artist,
    required this.lyric,
    required this.showLyric,
    required this.coverOnEnd,
    required this.isPlaying,
    required this.vivid,
    required this.textScale,
    required this.fontWeight,
    required this.coverSize,
  });

  final _WidgetPreviewSize previewSize;
  final ValueChanged<_WidgetPreviewSize> onSizeChanged;
  final HomeWidgetColors colors;
  final MyPicture? picture;
  final String title;
  final String artist;
  final String lyric;
  final bool showLyric;
  final bool coverOnEnd;
  final bool isPlaying;
  final bool vivid;
  final double textScale;
  final int fontWeight;
  final double coverSize;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [textColor.withAlpha(24), textColor.withAlpha(10)],
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          children: [
            Center(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = previewSize == _WidgetPreviewSize.compact;
                  final width = compact
                      ? math.min(constraints.maxWidth * 0.64, 220.0)
                      : constraints.maxWidth;
                  final height = compact ? width : width / 2.22;
                  final baseWidth = compact ? 140.0 : 280.0;
                  final baseHeight = compact ? 140.0 : 126.0;
                  return SizedBox(
                    width: width,
                    height: height,
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: baseWidth,
                        height: baseHeight,
                        child: _WidgetPreviewCard(
                          compact: compact,
                          colors: colors,
                          picture: picture,
                          title: title,
                          artist: artist,
                          lyric: lyric,
                          showLyric: showLyric,
                          coverOnEnd: coverOnEnd,
                          isPlaying: isPlaying,
                          vivid: vivid,
                          textScale: textScale,
                          fontWeight: fontWeight,
                          coverSize: coverSize,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            _SizeSwitch(previewSize: previewSize, onChanged: onSizeChanged),
          ],
        ),
      ),
    );
  }
}

class _SizeSwitch extends StatelessWidget {
  const _SizeSwitch({required this.previewSize, required this.onChanged});

  final _WidgetPreviewSize previewSize;
  final ValueChanged<_WidgetPreviewSize> onChanged;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: textColor.withAlpha(22),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          for (final value in _WidgetPreviewSize.values)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: value == previewSize
                        ? textColor.withAlpha(40)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        value == _WidgetPreviewSize.compact
                            ? Icons.crop_square_rounded
                            : Icons.view_agenda_outlined,
                        size: 15,
                        color: textColor.withAlpha(210),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        value == _WidgetPreviewSize.compact ? '2 × 2' : '4 × 2',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: value == previewSize
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: textColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.label,
    required this.colors,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final HomeWidgetColors colors;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pageText = colorManager.getSpecificTextColor();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: 56,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [colors.backgroundStart, colors.backgroundEnd],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? pageText.withAlpha(210)
                    : pageText.withAlpha(40),
                width: selected ? 2 : 1,
              ),
            ),
            child: Stack(
              children: [
                Center(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: colors.buttonFill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 16,
                          color: colors.buttonGlyph,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 24,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colors.textPrimary.withAlpha(190),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 16,
                            height: 3,
                            decoration: BoxDecoration(
                              color: colors.textSecondary.withAlpha(160),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (selected)
                  Positioned(
                    right: 7,
                    top: 7,
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 17,
                      color: colors.textPrimary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: pageText,
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetSlider extends StatelessWidget {
  const _WidgetSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.valueLabel,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 12, 2),
      child: Row(
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          Expanded(
            child: Slider(
              min: min,
              max: max,
              divisions: divisions ?? ((max - min) * 40).round(),
              value: value.clamp(min, max),
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
              activeColor: colorManager.getSpecificIconColor(),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              valueLabel,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                color: textColor.withAlpha(160),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricToggleRow extends StatelessWidget {
  const _LyricToggleRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: textColor.withAlpha(22),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.lyrics_outlined,
              size: 19,
              color: textColor.withAlpha(190),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 16, color: textColor),
            ),
          ),
          const SizedBox(width: 10),
          ListenableBuilder(
            listenable: switchColor.valueNotifier,
            builder: (context, _) {
              return SizedBox(
                width: 50,
                child: FlutterSwitch(
                  width: 45,
                  height: 20,
                  toggleSize: 15,
                  activeColor: switchColor.value,
                  inactiveColor: Colors.grey.shade300,
                  value: value,
                  onToggle: (next) {
                    tryVibrate();
                    onChanged(next);
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _WidgetPreviewCard extends StatelessWidget {
  const _WidgetPreviewCard({
    required this.compact,
    required this.colors,
    required this.picture,
    required this.title,
    required this.artist,
    required this.lyric,
    required this.showLyric,
    required this.coverOnEnd,
    required this.isPlaying,
    required this.vivid,
    required this.textScale,
    required this.fontWeight,
    required this.coverSize,
  });

  final bool compact;
  final HomeWidgetColors colors;
  final MyPicture? picture;
  final String title;
  final String artist;
  final String lyric;
  final bool showLyric;
  final bool coverOnEnd;
  final bool isPlaying;
  final bool vivid;
  final double textScale;
  final int fontWeight;
  final double coverSize;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: EdgeInsets.all(compact ? 6 : 10),
      child: compact ? _compactContent() : _wideContent(),
    );
    final overlayAlpha = (255 * (1 - colors.coverBlend)).round().clamp(0, 255);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(28),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [colors.backgroundStart, colors.backgroundEnd],
                ),
              ),
            ),
            if (vivid && picture != null)
              Positioned.fill(child: CoverBackdrop(picture: picture)),
            if (vivid)
              Positioned.fill(
                child: ColoredBox(
                  color: colors.vividTint.withAlpha(overlayAlpha),
                ),
              ),
            Positioned.fill(child: content),
          ],
        ),
      ),
    );
  }

  Widget _cover(double side) {
    if (picture == null) {
      return Container(
        width: side,
        height: side,
        decoration: BoxDecoration(
          color: colors.coverPlaceholder,
          borderRadius: BorderRadius.circular(10),
        ),
      );
    }
    return CoverArtWidget(
      size: side,
      borderRadius: 10,
      picture: picture,
      useResize: false,
    );
  }

  Widget _compactContent() {
    final textColumn = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: withFontWeightValue(
              TextStyle(
                fontSize: 12 * textScale,
                color: colors.textPrimary,
                height: 1.12,
              ),
              fontWeight,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: withFontWeightValue(
                TextStyle(
                  fontSize: 10 * textScale,
                  color: colors.textSecondary,
                  height: 1.1,
                ),
                fontWeight,
              ),
            ),
          ),
          if (showLyric)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                lyric,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: withFontWeightValue(
                  TextStyle(
                    fontSize: 10 * textScale,
                    color: colors.textSecondary,
                    height: 1.1,
                  ),
                  fontWeight,
                ),
              ),
            ),
        ],
      ),
    );
    final infoChildren = <Widget>[
      if (!coverOnEnd) ...[_cover(coverSize), const SizedBox(width: 8)],
      textColumn,
      if (coverOnEnd) ...[const SizedBox(width: 8), _cover(coverSize)],
    ];
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(children: infoChildren),
        Padding(
          padding: const EdgeInsets.only(top: 7),
          child: _controls(compact: true),
        ),
      ],
    );
  }

  Widget _wideContent() {
    final textColumn = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: withFontWeightValue(
              TextStyle(
                fontSize: 14 * textScale,
                color: colors.textPrimary,
                height: 1.15,
              ),
              fontWeight,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Text(
              artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: withFontWeightValue(
                TextStyle(
                  fontSize: 12 * textScale,
                  color: colors.textPrimary,
                  height: 1.15,
                ),
                fontWeight,
              ),
            ),
          ),
          if (showLyric)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                lyric,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: withFontWeightValue(
                  TextStyle(
                    fontSize: 12 * textScale,
                    color: colors.textSecondary,
                    height: 1.15,
                  ),
                  fontWeight,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: _controls(compact: false),
          ),
        ],
      ),
    );
    return Row(
      children: [
        if (!coverOnEnd) ...[_cover(coverSize), const SizedBox(width: 12)],
        textColumn,
        if (coverOnEnd) ...[const SizedBox(width: 12), _cover(coverSize)],
      ],
    );
  }

  Widget _controls({required bool compact}) {
    final toggleSide = compact ? 34.0 : 38.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.skip_previous_rounded,
          size: compact ? 20 : 21,
          color: colors.textPrimary,
        ),
        const SizedBox(width: 6),
        Container(
          width: toggleSide,
          height: toggleSide,
          decoration: BoxDecoration(
            color: colors.buttonFill,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: compact ? 22 : 23,
            color: colors.buttonGlyph,
          ),
        ),
        const SizedBox(width: 6),
        Icon(
          Icons.skip_next_rounded,
          size: compact ? 20 : 21,
          color: colors.textPrimary,
        ),
      ],
    );
  }
}
