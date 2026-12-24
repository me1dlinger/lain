import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/widgets/cache_tasks_page.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The songs whose audio or lyrics are on disk, as a full page.
///
/// A streamed source caches lyrics separately from the audio, so a song can be
/// listed here only because of its lyric. The search field exists for exactly
/// that: finding a row (usually a small lyric-only row at the bottom) to delete
/// its cache after the lyric source changed.
class SongCachePage extends StatefulWidget {
  const SongCachePage({super.key});

  @override
  State<SongCachePage> createState() => _SongCachePageState();
}

class _SongCachePageState extends State<SongCachePage> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(CachedSong cached) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) {
      return true;
    }
    final song = cached.song;
    if (song == null) {
      return false;
    }
    final haystack = [
      getTitle(song),
      getArtist(song),
      getAlbum(song),
      song.path ?? '',
      song.compareTitle,
      song.compareArtist,
    ].join(' ').toLowerCase();
    return haystack.contains(query);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();

    return settingsPageSurface(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                // Both sides carry the same width (one 48px button vs two), so
                // the title is centred against the screen padding.
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: textColor,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    // Balances the second button on the right-hand group.
                    const SizedBox(width: 48),
                    Expanded(
                      child: Text(
                        l10n.cacheSongs,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.list_alt_rounded, color: textColor),
                      onPressed: () {
                        pushSettingsPage<void>(
                          context,
                          settingsPageRoute<void>(() => const CacheTasksPage()),
                        );
                      },
                    ),
                    IconButton(
                      tooltip: l10n.clearCache,
                      icon: Icon(Icons.delete_outline, color: textColor),
                      onPressed: () async {
                        // Two steps: clearing the audio cache is not reversible.
                        if (!await showConfirmDialog(
                          context,
                          l10n.clearCacheConfirm,
                        )) {
                          return;
                        }
                        if (!context.mounted) {
                          return;
                        }
                        if (!await showConfirmDialog(
                          context,
                          l10n.clearCacheConfirmAgain,
                        )) {
                          return;
                        }
                        await library.clearCache();
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: TextField(
                  controller: _searchController,
                  style: TextStyle(fontSize: 14, color: textColor),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                    hintText: l10n.cacheSearchHint,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
              Expanded(
                child: ValueListenableBuilder(
                  valueListenable: cacheEntriesNotifier,
                  builder: (context, entries, child) {
                    final songs = groupCacheBySong(
                      entries,
                    ).where(_matches).toList();
                    if (songs.isEmpty) {
                      return Center(
                        child: Text(
                          _query.trim().isEmpty
                              ? l10n.cacheEmpty
                              : l10n.noResults,
                          style: TextStyle(color: textColor.withAlpha(160)),
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: EdgeInsets.only(
                        top: 4,
                        bottom: contentBottomInset(context, base: 30),
                      ),
                      itemCount: songs.length,
                      itemBuilder: (context, index) {
                        return _row(context, songs[index], textColor);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, CachedSong cached, Color textColor) {
    final l10n = AppLocalizations.of(context);
    final song = cached.song;
    final size = '${(cached.size / (1024 * 1024)).toStringAsFixed(1)}MB';
    final hasLyric =
        cached.lyric != null || (song?.lrcPath?.isNotEmpty ?? false);
    return ListTile(
      leading: CoverArtWidget(
        size: 44,
        borderRadius: 5,
        picture: song?.picture,
      ),
      title: Text(
        getTitle(song),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 15, color: textColor),
      ),
      subtitle: Text(
        '${getArtist(song)} - ${getAlbum(song)}'
        '${hasLyric ? ' · ${l10n.lyrics}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: textColor.withAlpha(160)),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            size,
            style: TextStyle(fontSize: 11, color: textColor.withAlpha(160)),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert_rounded, size: 20, color: textColor),
            onSelected: (value) async {
              if (song == null) {
                return;
              }
              if (value == 'song') {
                await library.deleteCachedSong(cached);
              } else if (value == 'lyric') {
                await library.deleteCachedLyrics(song);
                if (context.mounted) {
                  showCenterMessage(l10n.deleteLyricCacheDone);
                }
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(value: 'song', child: Text(l10n.deleteSongCache)),
              if (hasLyric)
                PopupMenuItem(
                  value: 'lyric',
                  child: Text(l10n.deleteLyricCache),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
