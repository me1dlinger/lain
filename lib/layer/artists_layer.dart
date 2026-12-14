import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/collection_list.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/base/asset_images.dart';

final GlobalKey<NavigatorState> artistsKey = GlobalKey();
final artistsVisibleNotifier = ValueNotifier(true);

/// The years the artist's songs cover, "2016–2024", or the single year when
/// only one is known. Null when no track carries a year, so the row simply
/// leaves that figure out.
String? _yearSpanOf(Artist artist) {
  int? oldest;
  int? newest;
  for (final song in artist.songList) {
    final year = song.year;
    if (year == null) {
      continue;
    }
    if (oldest == null || year < oldest) {
      oldest = year;
    }
    if (newest == null || year > newest) {
      newest = year;
    }
  }
  if (oldest == null) {
    return null;
  }
  return oldest == newest ? '$oldest' : '$oldest–$newest';
}

class ArtistsLayer extends CollectionList {
  const ArtistsLayer({super.key});

  @override
  State<StatefulWidget> createState() => _ArtistsLayerState();
}

class _ArtistsLayerState extends CollectionListState {
  @override
  bool get autoRevealScrollbar => true;

  @override
  GlobalKey<NavigatorState> get globalKey => artistsKey;

  @override
  ValueNotifier<bool> get visibleNotifier => artistsVisibleNotifier;

  @override
  AssetImage get image => artistImage;

  @override
  String Function(int) get countFunction =>
      AppLocalizations.of(context).artistCount;

  @override
  String get label => 'artists';

  @override
  void updateCurrentList() {
    preparing = !artistAlbumManager.done;

    final value = textController.text;
    final list = artistAlbumManager.artistList
        .where((e) => (e.name.toLowerCase().contains(value.toLowerCase())))
        .toList();
    // Shuffled order is not offered for artists; see the album list.
    currentPictureList = list.map((e) => e.picture).toList();
    // A singer without an artist image uses one of their album covers; the
    // music note is never shown.
    currentFallbackPictureList = list.map((e) => e.albumCoverPicture).toList();
    currentTextList = list.map((e) => e.name).toList();
    currentOnTapList = list
        .map(
          (e) => () {
            // No waiting for the artwork: an artist whose cover has not loaded
            // (or has none) still opens.
            layersManager.pushDetail('artists', e);
          },
        )
        .toList();
    // Second line: the artist's albums and songs. Third line: plays and the
    // years the songs cover, both left out when the library does not know them.
    final l10n = AppLocalizations.of(context);
    currentRowInfoList = list.map((e) {
      final cells = <CollectionInfoCell>[];
      if (e.playCount > 0) {
        cells.add(
          CollectionInfoCell('${e.playCount}', icon: playOutlinedImage),
        );
      }
      final years = _yearSpanOf(e);
      if (years != null) {
        cells.add(CollectionInfoCell(years));
      }
      final counts = <String>[];
      if (e.albumCount > 0) {
        counts.add(l10n.albumCount(e.albumCount));
      }
      counts.add(l10n.songCount(e.songList.length));
      return CollectionRowInfo(
        subtitle: counts.join(' · '),
        cells: cells,
        starredNotifier: e.starredNotifier,
        onStarTap: () => toggleEntityFavorite(e),
      );
    }).toList();
    // Long-pressing an avatar drops that artist's cached biography and image
    // and fetches them again. Only Navidrome can refresh an artist image; the
    // other sources have nothing to ask.
    currentOnLongPressList = sourceType == .navidrome
        ? list
              .map(
                (e) => () async {
                  vibrateGestureFeedback();
                  final hasImage = await refreshArtistCache(e);
                  updateCurrentList();
                  showCenterMessage(
                    hasImage
                        ? l10n.artistCacheRefreshed
                        : l10n.artistCacheNoImage,
                  );
                },
              )
              .toList()
        : null;

    changeNotifier.value++;
  }

  @override
  void initState() {
    super.initState();

    randomizeNotifier = artistAlbumManager.getRandomizeNotifier(true);
    isAscendingNotifier = artistAlbumManager.getIsAscendingNotifier(true);
    useLargePictureNotifier = artistAlbumManager.getUseLargePictureNotifier(
      true,
    );

    isListViewNotifier = artistsIsListViewNotifier;

    sortKeyNotifier = artistsSortKeyNotifier;
    sortKeyOptions = () {
      final l10n = AppLocalizations.of(context);
      return [
        (l10n.sortByName, 0),
        (l10n.sortByAlbumCount, 1),
        (l10n.sortBySongCount, 2),
        (l10n.sortBySize, 3),
        (l10n.sortByPlayCount, 4),
        (l10n.sortByFavorite, 5),
        (l10n.sortByAddedTime, 6),
      ];
    };

    updateCurrentList();

    artistAlbumManager.updateNotifier.addListener(updateCurrentList);
  }

  @override
  void dispose() {
    artistAlbumManager.updateNotifier.removeListener(updateCurrentList);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    title = l10n.artists;
    searchHint = l10n.searchArtists;
    return super.build(context);
  }
}
