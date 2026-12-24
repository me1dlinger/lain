import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/lyrics_display_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/my_switch.dart';
import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/base/widgets/cover_backdrop.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/base/utils/font_weight_utils.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// Independent theme configuration page. Every edit applies immediately so the
/// preview at the top and the app behind it follow the controls without a save
/// button or confirmation toast.
class ThemeSettingsPage extends StatelessWidget {
  const ThemeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.theme,
      body: const _ThemeSettingsBody(),
    );
  }
}

class _ThemeSettingsBody extends StatelessWidget {
  const _ThemeSettingsBody();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        mainPageThemeNotifier,
        lyricsPageThemeNotifier,
        mainLightBackgroundNotifier,
        mainLightTextNotifier,
        mainDarkBackgroundNotifier,
        mainDarkTextNotifier,
        lyricsLightBackgroundNotifier,
        lyricsLightTextNotifier,
        lyricsDarkBackgroundNotifier,
        lyricsDarkTextNotifier,
        mainVividPastelRatioNotifier,
        lyricsVividPastelRatioNotifier,
        mainVividCoverBlendNotifier,
        lyricsVividCoverBlendNotifier,
        mainTextScaleNotifier,
        lyricsTextScaleNotifier,
        mainFontWeightNotifier,
        lyricsFontWeightNotifier,
        lyricsFullscreenFontWeightNotifier,
        currentSongNotifier,
        currentCoverColorNotifier,
        isPremiumNotifier,
      ]),
      builder: (context, _) {
        final mainTheme = mainPageThemeNotifier.value;
        final lyricsTheme = lyricsPageThemeNotifier.value;

        return ListView(
          padding: EdgeInsets.only(
            top: 8,
            bottom: contentBottomInset(context, base: 48),
          ),
          children: [
            _PreviewArea(l10n: l10n),
            appleSectionTitle(l10n.mainPageTheme),
            AppleFormSection(
              children: [
                appleSegmented<ThemeType>(
                  const [ThemeType.light, ThemeType.dark, ThemeType.vivid],
                  (value) => _themeLabel(l10n, value),
                  mainTheme,
                  (value) => _selectMainTheme(context, value),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _MainThemeDetail(theme: mainTheme),
            const SizedBox(height: 12),
            const _MainTypography(),
            appleSectionTitle(l10n.lyricsPageTheme),
            AppleFormSection(
              children: [
                appleSegmented<ThemeType>(
                  const [ThemeType.light, ThemeType.dark, ThemeType.vivid],
                  (value) => _themeLabel(l10n, value),
                  lyricsTheme,
                  (value) => _selectLyricsTheme(value),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _LyricsThemeDetail(theme: lyricsTheme),
            const SizedBox(height: 12),
            const _LyricsTypography(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
              child: Center(
                child: TextButton(
                  onPressed: () => _confirmReset(context),
                  child: Text(l10n.resetThemeCustomization),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _selectMainTheme(BuildContext context, ThemeType value) {
    if (value == ThemeType.vivid && !isPremiumNotifier.value) {
      showPremiumDialog(context);
      return;
    }
    mainPageThemeNotifier.value = value;
    applyThemeCustomization();
    setting.save();
  }

  void _selectLyricsTheme(ThemeType value) {
    lyricsPageThemeNotifier.value = value;
    applyThemeCustomization();
    setting.save();
  }

  Future<void> _confirmReset(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showConfirmDialog(
      context,
      l10n.resetThemeCustomization,
      subtitle: l10n.resetThemeCustomizationConfirm,
    );
    if (!confirmed) {
      return;
    }
    resetThemeCustomization();
    applyThemeCustomization();
    layersManager.updateBackground();
    layersManager.refreshVividOverlay();
    setting.save();
  }
}

String _themeLabel(AppLocalizations l10n, ThemeType theme) {
  return switch (theme) {
    ThemeType.light => l10n.lightMode,
    ThemeType.dark => l10n.darkMode,
    ThemeType.vivid => l10n.vividMode,
    ThemeType.custom => l10n.customMode,
  };
}

class _MainThemeDetail extends StatelessWidget {
  const _MainThemeDetail({required this.theme});

  final ThemeType theme;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    switch (theme) {
      case ThemeType.vivid:
        return AppleFormSection(
          children: [
            _SliderRow(
              label: l10n.pastelRatio,
              value: mainVividPastelRatioNotifier.value,
              min: minPastelRatio,
              max: maxPastelRatio,
              valueLabel:
                  '${(mainVividPastelRatioNotifier.value * 100).round()}%',
              onChanged: (value) {
                mainVividPastelRatioNotifier.value = value;
                applyThemeCustomization();
              },
              onChangeEnd: (_) {
                layersManager.updateBackground();
                setting.save();
              },
            ),
            _SliderRow(
              label: l10n.coverBlend,
              value: mainVividCoverBlendNotifier.value,
              min: minCoverBlend,
              max: maxCoverBlend,
              valueLabel:
                  '${(mainVividCoverBlendNotifier.value * 100).round()}%',
              onChanged: (value) {
                mainVividCoverBlendNotifier.value = value;
                applyThemeCustomization();
              },
              onChangeEnd: (_) {
                layersManager.refreshVividOverlay();
                setting.save();
              },
            ),
          ],
        );
      case ThemeType.light:
        return _ColorRows(
          background: mainLightBackgroundNotifier,
          text: mainLightTextNotifier,
        );
      case ThemeType.dark:
        return _ColorRows(
          background: mainDarkBackgroundNotifier,
          text: mainDarkTextNotifier,
        );
      case ThemeType.custom:
        return const SizedBox.shrink();
    }
  }
}

class _LyricsThemeDetail extends StatelessWidget {
  const _LyricsThemeDetail({required this.theme});

  final ThemeType theme;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    switch (theme) {
      case ThemeType.vivid:
        return AppleFormSection(
          children: [
            _SliderRow(
              label: l10n.pastelRatio,
              value: lyricsVividPastelRatioNotifier.value,
              min: minPastelRatio,
              max: maxPastelRatio,
              valueLabel:
                  '${(lyricsVividPastelRatioNotifier.value * 100).round()}%',
              onChanged: (value) {
                lyricsVividPastelRatioNotifier.value = value;
                applyThemeCustomization();
              },
              onChangeEnd: (_) => setting.save(),
            ),
            _SliderRow(
              label: l10n.coverBlend,
              value: lyricsVividCoverBlendNotifier.value,
              min: minCoverBlend,
              max: maxCoverBlend,
              valueLabel:
                  '${(lyricsVividCoverBlendNotifier.value * 100).round()}%',
              onChanged: (value) {
                lyricsVividCoverBlendNotifier.value = value;
                applyThemeCustomization();
              },
              onChangeEnd: (_) => setting.save(),
            ),
            _SwitchRow(
              label: l10n.meshGradient,
              notifier: lyricsMeshGradientNotifier,
              onChangeEnd: () => setting.save(),
            ),
          ],
        );
      case ThemeType.light:
        return _ColorRows(
          background: lyricsLightBackgroundNotifier,
          text: lyricsLightTextNotifier,
        );
      case ThemeType.dark:
        return _ColorRows(
          background: lyricsDarkBackgroundNotifier,
          text: lyricsDarkTextNotifier,
        );
      case ThemeType.custom:
        return const SizedBox.shrink();
    }
  }
}

class _MainTypography extends StatelessWidget {
  const _MainTypography();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        mainTextScaleNotifier,
        mainFontWeightNotifier,
      ]),
      builder: (context, _) {
        return AppleFormSection(
          children: [
            _SliderRow(
              label: l10n.textSize,
              value: mainTextScaleNotifier.value,
              min: minAppTextScale,
              max: maxAppTextScale,
              valueLabel: '${(mainTextScaleNotifier.value * 100).round()}%',
              onChanged: (value) {
                mainTextScaleNotifier.value = value;
                notifyThemeCustomizationChanged();
              },
              onChangeEnd: (_) => setting.save(),
            ),
            _fontWeightRow(l10n, mainFontWeightNotifier.value, (weight) {
              mainFontWeightNotifier.value = weight;
              notifyThemeCustomizationChanged();
            }, () => setting.save()),
          ],
        );
      },
    );
  }
}

class _LyricsTypography extends StatelessWidget {
  const _LyricsTypography();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        lyricsTextScaleNotifier,
        lyricsFontWeightNotifier,
        lyricsFullscreenFontWeightNotifier,
      ]),
      builder: (context, _) {
        final weight = lyricsFontWeightNotifier.value;
        return AppleFormSection(
          children: [
            _SliderRow(
              label: l10n.textSize,
              value: lyricsTextScaleNotifier.value,
              min: minAppTextScale,
              max: maxAppTextScale,
              valueLabel: '${(lyricsTextScaleNotifier.value * 100).round()}%',
              onChanged: (value) {
                lyricsTextScaleNotifier.value = value;
                notifyThemeCustomizationChanged();
              },
              onChangeEnd: (_) => setting.save(),
            ),
            _fontWeightRow(l10n, weight, (next) {
              lyricsFontWeightNotifier.value = next;
              lyricsFullscreenFontWeightNotifier.value = next;
            }, () => setting.save()),
          ],
        );
      },
    );
  }
}

Widget _fontWeightRow(
  AppLocalizations l10n,
  int weight,
  ValueChanged<int> onChanged,
  VoidCallback? onChangeEnd,
) {
  final normalized = normalizeFontWeightValue(weight);
  final index = fontWeightValues.indexOf(normalized);
  return _SliderRow(
    label: l10n.fontWeight,
    value: (index < 0 ? 6 : index).toDouble(),
    min: 0,
    max: (fontWeightValues.length - 1).toDouble(),
    divisions: fontWeightValues.length - 1,
    valueLabel: '$normalized',
    onChanged: (value) => onChanged(fontWeightValues[value.round()]),
    onChangeEnd: (_) => onChangeEnd?.call(),
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.label,
    required this.notifier,
    required this.onChangeEnd,
  });

  final String label;
  final ValueNotifier<bool> notifier;
  final VoidCallback onChangeEnd;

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
              onToggleCallBack: onChangeEnd,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColorRows extends StatelessWidget {
  const _ColorRows({required this.background, required this.text});

  final ValueNotifier<Color> background;
  final ValueNotifier<Color> text;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppleFormSection(
      children: [
        _ColorRow(label: l10n.backgroundColor, notifier: background),
        _ColorRow(label: l10n.textColor, notifier: text),
      ],
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.label, required this.notifier});

  final String label;
  final ValueNotifier<Color> notifier;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    final color = notifier.value;
    final hex = color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2);

    return InkWell(
      onTap: () => _pickColor(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 15, color: textColor),
              ),
            ),
            Text(
              '#${hex.toUpperCase()}',
              style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.4,
                color: textColor.withAlpha(160),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: textColor.withAlpha(55)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickColor(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: _ColorPickerSheet(
            label: label,
            initial: notifier.value,
            onChanged: (color) {
              notifier.value = color;
              applyThemeCustomization();
              setting.save();
            },
          ),
        );
      },
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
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
            width: 44,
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

int _previewShiftWeight(int base, int pageWeight) {
  return normalizeFontWeightValue(base + (pageWeight - 400), fallback: base);
}

class _PreviewArea extends StatelessWidget {
  const _PreviewArea({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final mainTheme = mainPageThemeNotifier.value;
    final lyricsTheme = lyricsPageThemeNotifier.value;
    final coverColor = currentCoverColorNotifier.value;
    final picture = currentSongNotifier.value?.picture;

    final mainBackground = switch (mainTheme) {
      ThemeType.light => mainLightBackgroundNotifier.value,
      ThemeType.dark => mainDarkBackgroundNotifier.value,
      ThemeType.vivid => vividCoverTint(
        coverColor,
        ratio: mainVividPastelRatioNotifier.value,
      ),
      ThemeType.custom => pageBackgroundColor.value,
    };
    final mainForeground = switch (mainTheme) {
      ThemeType.light => mainLightTextNotifier.value,
      ThemeType.dark => mainDarkTextNotifier.value,
      ThemeType.vivid => const Color(0xFF1E1E1E),
      ThemeType.custom => textColor.value,
    };
    final lyricsBackground = switch (lyricsTheme) {
      ThemeType.light => lyricsLightBackgroundNotifier.value,
      ThemeType.dark => lyricsDarkBackgroundNotifier.value,
      ThemeType.vivid => vividCoverTint(
        coverColor,
        ratio: lyricsVividPastelRatioNotifier.value,
      ),
      ThemeType.custom => lyricsPageBackgroundColor.value,
    };
    final lyricsForeground = switch (lyricsTheme) {
      ThemeType.light => lyricsLightTextNotifier.value,
      ThemeType.dark => lyricsDarkTextNotifier.value,
      ThemeType.vivid => const Color(0xFF1E1E1E),
      ThemeType.custom => lyricsPageForegroundColor.value,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colorManager.getSpecificTextColor().withAlpha(18),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: _PreviewTile(
                label: l10n.themePreviewMain,
                background: mainBackground,
                foreground: mainForeground,
                l10n: l10n,
                lyrics: false,
                picture: mainTheme == ThemeType.vivid ? picture : null,
                overlayAlpha: mainTheme == ThemeType.vivid
                    ? vividCoverOverlayAlpha(mainVividCoverBlendNotifier.value)
                    : null,
                sampleWeight: _previewShiftWeight(
                  600,
                  mainFontWeightNotifier.value,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _PreviewTile(
                label: l10n.themePreviewLyrics,
                background: lyricsBackground,
                foreground: lyricsForeground,
                l10n: l10n,
                lyrics: true,
                picture: lyricsTheme == ThemeType.vivid ? picture : null,
                overlayAlpha: lyricsTheme == ThemeType.vivid
                    ? vividCoverOverlayAlpha(
                        lyricsVividCoverBlendNotifier.value,
                      )
                    : null,
                sampleWeight: lyricsFontWeightNotifier.value,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewTile extends StatelessWidget {
  const _PreviewTile({
    required this.label,
    required this.background,
    required this.foreground,
    required this.l10n,
    required this.lyrics,
    required this.sampleWeight,
    this.picture,
    this.overlayAlpha,
  });

  final String label;
  final Color background;
  final Color foreground;
  final AppLocalizations l10n;
  final bool lyrics;
  final int sampleWeight;
  final MyPicture? picture;
  final int? overlayAlpha;

  @override
  Widget build(BuildContext context) {
    final hint = colorManager.getSpecificTextColor().withAlpha(160);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: lyrics ? _lyricsPreview() : _mainPreview(),
    );
    final surface = Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: background),
        if (picture != null)
          Positioned.fill(child: CoverBackdrop(picture: picture)),
        if (overlayAlpha != null)
          Positioned.fill(
            child: ColoredBox(color: background.withAlpha(overlayAlpha!)),
          ),
        Positioned.fill(child: content),
      ],
    );
    Widget tile = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox(height: 108, width: double.infinity, child: surface),
    );
    if (lyrics) {
      tile = MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(lyricsTextScaleNotifier.value),
        ),
        child: tile,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 7),
          child: Text(label, style: TextStyle(fontSize: 12, color: hint)),
        ),
        tile,
      ],
    );
  }

  Widget _mainPreview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: foreground.withAlpha(36),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Container(
                height: 7,
                decoration: BoxDecoration(
                  color: foreground.withAlpha(165),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: foreground.withAlpha(36),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: foreground.withAlpha(32),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.themePreviewText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: withFontWeightValue(
                      TextStyle(fontSize: 10, color: foreground),
                      sampleWeight,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    height: 5,
                    width: 46,
                    decoration: BoxDecoration(
                      color: foreground.withAlpha(110),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Container(
          height: 18,
          decoration: BoxDecoration(
            color: foreground.withAlpha(22),
            borderRadius: BorderRadius.circular(7),
          ),
        ),
      ],
    );
  }

  Widget _lyricsPreview() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          l10n.themePreviewText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 9, color: foreground.withAlpha(120)),
        ),
        const SizedBox(height: 7),
        Text(
          l10n.themePreviewLyric,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: withFontWeightValue(
            TextStyle(fontSize: 11, color: foreground),
            sampleWeight,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          l10n.themePreviewText,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 9, color: foreground.withAlpha(120)),
        ),
      ],
    );
  }
}

class _ColorPickerSheet extends StatefulWidget {
  const _ColorPickerSheet({
    required this.label,
    required this.initial,
    required this.onChanged,
  });

  final String label;
  final Color initial;
  final ValueChanged<Color> onChanged;

  @override
  State<_ColorPickerSheet> createState() => _ColorPickerSheetState();
}

const _colorSwatches = <Color>[
  Color(0xFFFFFFFF),
  Color(0xFFF7F4EF),
  Color(0xFFF1F3F5),
  Color(0xFFEAF2EC),
  Color(0xFFF7ECEF),
  Color(0xFFEAF1FA),
  Color(0xFFEDE9F5),
  Color(0xFF1C1B1F),
  Color(0xFF2D2C2F),
  Color(0xFF3A3A3C),
  Color(0xFF212121),
  Color(0xFF5F6368),
  Color(0xFFC0BFC0),
  Color(0xFFE0E0E0),
  Color(0xFF8C6B54),
  Color(0xFF4F6B57),
  Color(0xFF3D5A80),
  Color(0xFF7A5A76),
  Color(0xFFC75C5C),
  Color(0xFFD89B4A),
];

class _ColorPickerSheetState extends State<_ColorPickerSheet> {
  late Color _selected;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
    _hexController = TextEditingController(text: _hexOf(_selected));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  String _hexOf(Color color) {
    return color
        .toARGB32()
        .toRadixString(16)
        .padLeft(8, '0')
        .substring(2)
        .toUpperCase();
  }

  void _select(Color color) {
    if (color.toARGB32() == _selected.toARGB32()) {
      return;
    }
    setState(() => _selected = color);
    _hexController.text = _hexOf(color);
    _hexController.selection = TextSelection.collapsed(
      offset: _hexController.text.length,
    );
    widget.onChanged(color);
  }

  void _onHexChanged(String text) {
    final trimmed = text.trim().replaceFirst('#', '');
    if (trimmed.length != 6) {
      return;
    }
    final color = colorFromSetting(trimmed);
    if (color == null || color.toARGB32() == _selected.toARGB32()) {
      return;
    }
    setState(() => _selected = color);
    widget.onChanged(color);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([
        textColor.valueNotifier,
        pageBackgroundColor.valueNotifier,
      ]),
      builder: (context, _) {
        final textColorNow = colorManager.getSpecificTextColor();
        final onPreview = _selected.computeLuminance() > 0.5
            ? const Color(0xFF1C1B1F)
            : Colors.white;

        return MySheet(
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.label,
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                            color: textColorNow,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close_rounded, color: textColorNow),
                        tooltip: l10n.close,
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  Divider(
                    color: textColorNow.withAlpha(40),
                    thickness: 0.5,
                    height: 1,
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 66,
                    width: double.infinity,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _selected,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: textColorNow.withAlpha(45)),
                    ),
                    child: Text(
                      'Aa  ${l10n.themePreviewLyric}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: onPreview,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final color in _colorSwatches)
                        _Swatch(
                          color: color,
                          selected: color.toARGB32() == _selected.toARGB32(),
                          onTap: () => _select(color),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _hexController,
                    onChanged: _onHexChanged,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 6,
                    style: TextStyle(fontSize: 14, color: textColorNow),
                    decoration: InputDecoration(
                      counterText: '',
                      prefixText: '#',
                      prefixStyle: TextStyle(
                        fontSize: 14,
                        color: textColorNow.withAlpha(140),
                      ),
                      hintText: l10n.customColorHint,
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: textColorNow.withAlpha(110),
                      ),
                      filled: true,
                      fillColor: textColorNow.withAlpha(22),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          wrapContent: true,
          maxHeightFactor: 0.9,
        );
      },
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    final checkColor = color.computeLuminance() > 0.5
        ? const Color(0xFF1C1B1F)
        : Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? textColor.withAlpha(220)
                : textColor.withAlpha(60),
            width: selected ? 2 : 1,
          ),
        ),
        child: selected
            ? Icon(Icons.check_rounded, size: 20, color: checkColor)
            : null,
      ),
    );
  }
}
