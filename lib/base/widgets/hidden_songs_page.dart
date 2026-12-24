import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:smooth_corner/smooth_corner.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// Lists the songs kept out of the library (per source scope) and lets them
/// be restored one by one or in a batch.
class HiddenSongsPage extends StatelessWidget {
  const HiddenSongsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.hiddenSongs,
      body: const _HiddenSongsBody(),
    );
  }
}

class _HiddenSongsBody extends StatefulWidget {
  const _HiddenSongsBody();

  @override
  State<_HiddenSongsBody> createState() => _HiddenSongsBodyState();
}

class _HiddenSongsBodyState extends State<_HiddenSongsBody> {
  bool _selecting = false;
  final Set<String> _selectedIds = {};

  void _enterSelection([MyAudioMetadata? song]) {
    tryVibrate();
    setState(() {
      _selecting = true;
      _selectedIds.clear();
      if (song != null) {
        _selectedIds.add(song.id);
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
  }

  void _toggle(MyAudioMetadata song) {
    setState(() {
      if (!_selectedIds.remove(song.id)) {
        _selectedIds.add(song.id);
      }
    });
  }

  void _toggleSelectAll(List<MyAudioMetadata> songs) {
    final all =
        songs.isNotEmpty &&
        songs.every((song) => _selectedIds.contains(song.id));
    setState(() {
      _selectedIds.clear();
      if (!all) {
        _selectedIds.addAll(songs.map((song) => song.id));
      }
    });
  }

  Future<void> _restore(List<MyAudioMetadata> songs) async {
    if (songs.isEmpty) {
      return;
    }
    try {
      await library.restoreHiddenSongs(songs);
      if (!mounted) {
        return;
      }
      final l10n = AppLocalizations.of(context);
      showCenterMessage(l10n.songsRestored(songs.length));
    } catch (e) {
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        showCenterMessage('${l10n.operationFailed}: $e');
      }
    }
    if (mounted) {
      _exitSelection();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        library.hiddenChangeNotifier,
        library.changeNotifier,
        mainPageThemeNotifier,
        layersManager.backgroundChangeNotifier,
        pageBackgroundColor.valueNotifier,
        panelColor.valueNotifier,
      ]),
      builder: (context, child) {
        final l10n = AppLocalizations.of(context);
        final songs = List<MyAudioMetadata>.from(library.hiddenSongList);
        final textColor = colorManager.getSpecificTextColor();
        if (songs.isEmpty) {
          return _emptyView(l10n, textColor);
        }
        final selectedCount = songs
            .where((song) => _selectedIds.contains(song.id))
            .length;
        return Column(
          children: [
            if (_selecting)
              _selectionHeader(l10n, songs, selectedCount, textColor)
            else
              _header(l10n, songs.length, textColor),
            Expanded(
              child: ListView.builder(
                padding: EdgeInsets.only(
                  bottom: contentBottomInset(context, base: 16),
                ),
                itemExtent: 66,
                itemCount: songs.length,
                itemBuilder: (context, index) {
                  final song = songs[index];
                  final selected = _selectedIds.contains(song.id);
                  return _songRow(l10n, song, selected, textColor);
                },
              ),
            ),
            if (_selecting)
              _restoreBar(context, l10n, songs, selectedCount, textColor),
          ],
        );
      },
    );
  }

  Widget _emptyView(AppLocalizations l10n, Color textColor) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_off_outlined,
              size: 48,
              color: textColor.withAlpha(80),
            ),
            const SizedBox(height: 14),
            Text(
              l10n.hiddenSongsEmpty,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.hiddenSongsHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: textColor.withAlpha(140),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(AppLocalizations l10n, int count, Color textColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.hiddenSongCount(count),
              style: TextStyle(fontSize: 13, color: textColor.withAlpha(150)),
            ),
          ),
          TextButton(
            onPressed: _enterSelection,
            style: TextButton.styleFrom(
              foregroundColor: iconColor.value,
              visualDensity: VisualDensity.compact,
            ),
            child: Text(l10n.select),
          ),
        ],
      ),
    );
  }

  Widget _selectionHeader(
    AppLocalizations l10n,
    List<MyAudioMetadata> songs,
    int selectedCount,
    Color textColor,
  ) {
    final all =
        songs.isNotEmpty &&
        songs.every((song) => _selectedIds.contains(song.id));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      child: Row(
        children: [
          InkResponse(
            onTap: () => _toggleSelectAll(songs),
            radius: 22,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(
                all
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 22,
                color: all ? iconColor.value : textColor.withAlpha(140),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(l10n.selectAll, style: const TextStyle(fontSize: 15)),
          const Spacer(),
          Text(
            l10n.selectedCount(selectedCount),
            style: TextStyle(fontSize: 13, color: textColor.withAlpha(150)),
          ),
          const SizedBox(width: 4),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: l10n.complete,
            onPressed: _exitSelection,
            icon: Icon(Icons.done_rounded, size: 24, color: iconColor.value),
          ),
        ],
      ),
    );
  }

  Widget _songRow(
    AppLocalizations l10n,
    MyAudioMetadata song,
    bool selected,
    Color textColor,
  ) {
    final subtitle = '${getArtist(song)} - ${getAlbum(song)}';
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 20, right: 12),
      visualDensity: const VisualDensity(horizontal: 0, vertical: -2),
      leading: CoverArtWidget(
        size: 42,
        borderRadius: 5,
        picture: song.picture,
        color: colorManager.getSpecificMainPageCoverArtBaseColorForm(
          song.picture,
        ),
      ),
      title: Text(
        getTitle(song),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, color: textColor),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: textColor.withAlpha(140)),
      ),
      trailing: _selecting
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 23,
                color: selected ? iconColor.value : textColor.withAlpha(130),
              ),
            )
          : IconButton(
              tooltip: l10n.restore,
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.restore_rounded, color: iconColor.value),
              onPressed: () => _restore([song]),
            ),
      onTap: () {
        if (_selecting) {
          _toggle(song);
        } else {
          unawaited(_restore([song]));
        }
      },
      onLongPress: () {
        if (_selecting) {
          _toggle(song);
        } else {
          _enterSelection(song);
        }
      },
    );
  }

  Widget _restoreBar(
    BuildContext context,
    AppLocalizations l10n,
    List<MyAudioMetadata> songs,
    int selectedCount,
    Color textColor,
  ) {
    final tint = surfaceTintOf(context);
    final coverTint = tint?.value;
    final background =
        mainPageThemeNotifier.value == .vivid && coverTint != null
        ? Color.alphaBlend(colorManager.getSpecificBgColor(), coverTint)
        : colorManager.getSpecificOpaqueBgColor();
    return Material(
      color: background,
      clipBehavior: Clip.antiAlias,
      shape: SmoothRectangleBorder(
        smoothness: 1,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Center(
            child: TextButton.icon(
              onPressed: selectedCount > 0
                  ? () {
                      final selected = [
                        for (final song in songs)
                          if (_selectedIds.contains(song.id)) song,
                      ];
                      unawaited(_restore(selected));
                    }
                  : null,
              style: TextButton.styleFrom(
                foregroundColor: colorManager.getSpecificHighlightTextColor(),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              icon: const Icon(Icons.restore_rounded),
              label: Text(l10n.restoreSelected(selectedCount)),
            ),
          ),
        ),
      ),
    );
  }
}
