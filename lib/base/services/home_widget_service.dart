import 'dart:io';
import 'dart:typed_data';

import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/home_widget_settings.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/metadata_utils.dart';

class HomeWidgetService {
  static int _signedColor(Color color) => color.toARGB32().toSigned(32);

  /// Pushes the widget theme, element switches and the resolved palette the
  /// Android renderer draws with. Kept separate so changing a switch or the
  /// theme can refresh placed widgets without waiting for playback.
  static Future<void> _saveWidgetAppearance() async {
    try {
      if (!Platform.isAndroid) {
        return;
      }
      final theme = homeWidgetThemeNotifier.value;
      final colors = homeWidgetColorsFor(
        theme,
        currentCoverColorNotifier.value,
      );
      await HomeWidget.saveWidgetData('widgetTheme', theme.name);
      await HomeWidget.saveWidgetData(
        'widgetBgStart',
        _signedColor(colors.backgroundStart),
      );
      await HomeWidget.saveWidgetData(
        'widgetBgEnd',
        _signedColor(colors.backgroundEnd),
      );
      await HomeWidget.saveWidgetData(
        'widgetTextPrimary',
        _signedColor(colors.textPrimary),
      );
      await HomeWidget.saveWidgetData(
        'widgetTextSecondary',
        _signedColor(colors.textSecondary),
      );
      await HomeWidget.saveWidgetData(
        'widgetButtonFill',
        _signedColor(colors.buttonFill),
      );
      await HomeWidget.saveWidgetData(
        'widgetButtonGlyph',
        _signedColor(colors.buttonGlyph),
      );
      await HomeWidget.saveWidgetData(
        'widgetCoverPlaceholder',
        _signedColor(colors.coverPlaceholder),
      );
      await HomeWidget.saveWidgetData(
        'widgetShowCover',
        homeWidgetShowCoverNotifier.value,
      );
      await HomeWidget.saveWidgetData(
        'widgetShowTitle',
        homeWidgetShowTitleNotifier.value,
      );
      await HomeWidget.saveWidgetData(
        'widgetShowArtist',
        homeWidgetShowArtistNotifier.value,
      );
      await HomeWidget.saveWidgetData(
        'widgetShowLyric',
        homeWidgetShowLyricNotifier.value,
      );
      await HomeWidget.saveWidgetData(
        'widgetShowControls',
        homeWidgetShowControlsNotifier.value,
      );
    } catch (error) {
      logger.output("widget appearance save error: $error");
    }
  }

  /// Applies the widget settings page edits to widgets already on the home
  /// screen right away.
  static Future<void> updateWidgetSettings() async {
    if (!Platform.isAndroid) {
      return;
    }
    await _saveWidgetAppearance();
    await reloadNowPlayingWidget();
  }

  /// Android home screen widgets, addressed by fully qualified class name: the
  /// home_widget plugin resolves `androidName` against the application id, and
  /// these providers live in a sub-package.
  static const _androidPlayerProviders = [
    'com.meidlinger.lain.widget.PlayerWidget2x2Provider',
    'com.meidlinger.lain.widget.PlayerWidget4x2Provider',
  ];

  static Future<void> reloadNowPlayingWidget() async {
    try {
      if (Platform.isIOS) {
        await HomeWidget.updateWidget(iOSName: 'NowPlayingWidget');
        return;
      }
      if (Platform.isAndroid) {
        for (final provider in _androidPlayerProviders) {
          await HomeWidget.updateWidget(qualifiedAndroidName: provider);
        }
      }
    } catch (error) {
      // The platform names cannot be resolved on the other platforms, and a
      // widget that is not on the home screen must never break playback.
      logger.output("widget reload error: $error");
    }
  }

  static Future<void> reloadPlaylistsWidget() async {
    try {
      if (Platform.isIOS) {
        await HomeWidget.updateWidget(iOSName: 'PlaylistsWidget');
      }
    } catch (error) {
      logger.output("widget reload error: $error");
    }
  }

  static Future<void> updateNowPlayingWidget() async {
    if (Platform.isAndroid) {
      await _saveWidgetAppearance();
    }
    try {
      final song = currentSongNotifier.value;
      if (song != null) {
        await HomeWidget.saveWidgetData('title', getTitle(song));
        await HomeWidget.saveWidgetData('artist', getArtist(song));
        await HomeWidget.saveWidgetData('album', getAlbum(song));
      } else {
        // use placeholder
        await HomeWidget.saveWidgetData('title', null);
      }

      final pictureFile = File(song?.picture.path ?? '');

      if (await pictureFile.exists()) {
        await HomeWidget.saveFile('coverPath', await pictureFile.readAsBytes());
        await HomeWidget.saveWidgetData(
          'coverColor',
          mainVividCoverTint(currentCoverArtColor).toARGB32(),
        );
        await HomeWidget.saveWidgetData(
          'foregroundColor',
          contrastColorTheme.accent.toARGB32(),
        );
      } else {
        await HomeWidget.saveFile('coverPath', Uint8List(0));
        await HomeWidget.saveWidgetData('coverColor', Colors.white.toARGB32());
        await HomeWidget.saveWidgetData(
          'foregroundColor',
          Colors.black.toARGB32(),
        );
      }

      await HomeWidget.saveWidgetData('is_playing', isPlayingNotifier.value);


      await HomeWidget.saveWidgetData(
        'is_favorite',
        song?.isFavoriteNotifier.value,
      );

      // U+001F (unit separator) binds translations to their line: the
      // widget splits on newline for lines and on U+001F for the
      // translations following the original text, so lyricsIndex keeps
      // pointing at the original line without remapping.
      await HomeWidget.saveWidgetData(
        'lyrics',
        song?.parsedLyrics?.lines
            .map(
              (line) => [
                line.text,
                ...line.translates.where((t) => t.trim().isNotEmpty),
              ].join('\u001F'),
            )
            .toList()
            .join('\n'),
      );

      await HomeWidget.saveWidgetData(
        'lyricsIndex',
        currentLyricsIndexNotifier.value,
      );
    } catch (error) {
      logger.output("widget save error: $error");
    }

    await reloadNowPlayingWidget();
  }

  static Future<void> updateIsFavorite() async {
    try {
      final song = currentSongNotifier.value;
      await HomeWidget.saveWidgetData(
        'is_favorite',
        song?.isFavoriteNotifier.value,
      );
    } catch (error) {
      logger.output("widget save error: $error");
    }

    await reloadNowPlayingWidget();
  }

  static Future<void> updateIsPlaying() async {
    try {
      await HomeWidget.saveWidgetData('is_playing', isPlayingNotifier.value);
    } catch (error) {
      logger.output("widget save error: $error");
    }

    await reloadNowPlayingWidget();
  }

  static Future<void> updateLyricsIndex() async {
    try {
      await HomeWidget.saveWidgetData(
        'lyricsIndex',
        currentLyricsIndexNotifier.value,
      );
    } catch (error) {
      logger.output("widget save error: $error");
    }

    await reloadNowPlayingWidget();
  }

  static Future<void> updatePlaylistsWidget() async {
    final playlists = playlistManager.playlists;
    try {
      await HomeWidget.saveWidgetData('playlistCount', playlists.length);

      for (int i = 0; i < playlists.length; i++) {
        final playlist = playlists[i];

        final picture = playlist.picture;

        if (picture != null) {
          await loadPictureSafe(playlist.picture!);
        }

        File pictureFile = File(picture?.path ?? '');

        if (await pictureFile.exists()) {
          await HomeWidget.saveFile('cover$i', await pictureFile.readAsBytes());
        } else {
          await HomeWidget.saveFile('cover$i', Uint8List(0));
        }

        if (playlist.isFavorite) {
          await HomeWidget.saveWidgetData(
            'name$i',
            getAppLocalizations().favorites,
          );
        } else {
          await HomeWidget.saveWidgetData('name$i', playlist.name);
        }
      }
    } catch (error) {
      logger.output("widget save error: $error");
    }
    await reloadPlaylistsWidget();
  }
}
