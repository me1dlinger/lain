import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/home_widget_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/home_widget_service.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/my_switch.dart';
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

  void _apply() {
    setting.save();
    unawaited(HomeWidgetService.updateWidgetSettings());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        homeWidgetThemeNotifier,
        homeWidgetShowCoverNotifier,
        homeWidgetShowTitleNotifier,
        homeWidgetShowArtistNotifier,
        homeWidgetShowLyricNotifier,
        homeWidgetShowControlsNotifier,
        currentSongNotifier,
        currentLyricsIndexNotifier,
        currentCoverColorNotifier,
        isPlayingNotifier,
      ]),
      builder: (context, _) {
        final theme = homeWidgetThemeNotifier.value;
        final colors = homeWidgetColorsFor(
          theme,
          currentCoverColorNotifier.value,
        );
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
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 2),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                decoration: BoxDecoration(
                  color: colorManager.getSpecificTextColor().withAlpha(18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = _previewSize == _WidgetPreviewSize.compact
                          ? math.min(constraints.maxWidth * 0.64, 220.0)
                          : constraints.maxWidth;
                      final height = _previewSize == _WidgetPreviewSize.compact
                          ? width
                          : width / 2.22;
                      final baseWidth =
                          _previewSize == _WidgetPreviewSize.compact
                          ? 140.0
                          : 280.0;
                      final baseHeight =
                          _previewSize == _WidgetPreviewSize.compact
                          ? 140.0
                          : 126.0;
                      return SizedBox(
                        width: width,
                        height: height,
                        child: FittedBox(
                          fit: BoxFit.contain,
                          child: SizedBox(
                            width: baseWidth,
                            height: baseHeight,
                            child: _WidgetPreviewCard(
                              size: _previewSize,
                              colors: colors,
                              picture: song?.picture,
                              title: title,
                              artist: artist,
                              lyric: lyric,
                              showCover: homeWidgetShowCoverNotifier.value,
                              showTitle: homeWidgetShowTitleNotifier.value,
                              showArtist: homeWidgetShowArtistNotifier.value,
                              showLyric: homeWidgetShowLyricNotifier.value,
                              showControls:
                                  homeWidgetShowControlsNotifier.value,
                              isPlaying: isPlayingNotifier.value,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            AppleFormSection(
              children: [
                appleSegmented<_WidgetPreviewSize>(
                  const [_WidgetPreviewSize.compact, _WidgetPreviewSize.wide],
                  (size) => size == _WidgetPreviewSize.compact ? '2×2' : '4×2',
                  _previewSize,
                  (size) => setState(() => _previewSize = size),
                ),
              ],
            ),
            appleSectionTitle(l10n.widgetTheme),
            AppleFormSection(
              children: [
                appleSegmented<HomeWidgetTheme>(
                  const [
                    HomeWidgetTheme.light,
                    HomeWidgetTheme.dark,
                    HomeWidgetTheme.vivid,
                  ],
                  (theme) => _themeLabel(l10n, theme),
                  theme,
                  (next) {
                    homeWidgetThemeNotifier.value = next;
                    _apply();
                  },
                ),
              ],
            ),
            appleSectionTitle(l10n.widgetElements),
            AppleFormSection(
              children: [
                _ToggleRow(
                  label: l10n.widgetShowCover,
                  notifier: homeWidgetShowCoverNotifier,
                  onChanged: _apply,
                ),
                _ToggleRow(
                  label: l10n.widgetShowTitle,
                  notifier: homeWidgetShowTitleNotifier,
                  onChanged: _apply,
                ),
                _ToggleRow(
                  label: l10n.widgetShowArtist,
                  notifier: homeWidgetShowArtistNotifier,
                  onChanged: _apply,
                ),
                _ToggleRow(
                  label: l10n.widgetShowLyric,
                  notifier: homeWidgetShowLyricNotifier,
                  onChanged: _apply,
                ),
                _ToggleRow(
                  label: l10n.widgetShowControls,
                  notifier: homeWidgetShowControlsNotifier,
                  onChanged: _apply,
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

String _themeLabel(AppLocalizations l10n, HomeWidgetTheme theme) {
  return switch (theme) {
    HomeWidgetTheme.light => l10n.lightMode,
    HomeWidgetTheme.dark => l10n.darkMode,
    HomeWidgetTheme.vivid => l10n.vividMode,
  };
}

class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.label,
    required this.notifier,
    required this.onChanged,
  });

  final String label;
  final ValueNotifier<bool> notifier;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 50,
            child: MySwitch(
              valueNotifier: notifier,
              onToggleCallBack: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetPreviewCard extends StatelessWidget {
  const _WidgetPreviewCard({
    required this.size,
    required this.colors,
    required this.picture,
    required this.title,
    required this.artist,
    required this.lyric,
    required this.showCover,
    required this.showTitle,
    required this.showArtist,
    required this.showLyric,
    required this.showControls,
    required this.isPlaying,
  });

  final _WidgetPreviewSize size;
  final HomeWidgetColors colors;
  final MyPicture? picture;
  final String title;
  final String artist;
  final String lyric;
  final bool showCover;
  final bool showTitle;
  final bool showArtist;
  final bool showLyric;
  final bool showControls;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    final compact = size == _WidgetPreviewSize.compact;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.backgroundStart, colors.backgroundEnd],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(24),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: EdgeInsets.all(compact ? 6 : 10),
      child: compact ? _compactContent() : _wideContent(),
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
    final hasInfo = showCover || showTitle || showArtist;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (hasInfo)
          Row(
            children: [
              if (showCover) _cover(52),
              if (showCover) const SizedBox(width: 8),
              if (showTitle || showArtist)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showTitle)
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                            height: 1.15,
                          ),
                        ),
                      if (showArtist)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: colors.textSecondary,
                              height: 1.15,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        if (showControls)
          Padding(
            padding: EdgeInsets.only(top: hasInfo ? 4 : 0),
            child: _controls(compact: true),
          ),
      ],
    );
  }

  Widget _wideContent() {
    final hasText = showTitle || showArtist || showLyric || showControls;
    return Row(
      children: [
        if (showCover) _cover(76),
        if (showCover && hasText) const SizedBox(width: 12),
        if (hasText)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showTitle)
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      height: 1.15,
                    ),
                  ),
                if (showArtist)
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textPrimary,
                        height: 1.15,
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
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        height: 1.15,
                      ),
                    ),
                  ),
                if (showControls)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: _controls(compact: false),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _controls({required bool compact}) {
    final toggleSide = compact ? 40.0 : 38.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.skip_previous_rounded,
          size: compact ? 22 : 21,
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
            size: compact ? 24 : 23,
            color: colors.buttonGlyph,
          ),
        ),
        const SizedBox(width: 6),
        Icon(
          Icons.skip_next_rounded,
          size: compact ? 22 : 21,
          color: colors.textPrimary,
        ),
      ],
    );
  }
}
