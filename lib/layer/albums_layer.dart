import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/widgets/collection_list.dart';
import 'package:lain/base/widgets/rediscovery_stats.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/layer/layers_manager.dart';

final GlobalKey<NavigatorState> albumsKey = GlobalKey();
final albumsVisibleNotifier = ValueNotifier(true);

/// The album's credited artist. The album-artist tag is preferred; a library
/// whose files carry only a track artist still shows who made the album. Empty
/// when neither tag exists, and the row then has no second line.
String _albumArtistOf(Album album) {
  if (album.songList.isEmpty) {
    return '';
  }
  final song = album.songList.first;
  final albumArtist = song.albumArtist?.trim() ?? '';
  if (albumArtist.isNotEmpty) {
    return albumArtist;
  }
  return song.artist?.trim() ?? '';
}

class AlbumsLayer extends CollectionList {
  const AlbumsLayer({super.key});

  @override
  State<StatefulWidget> createState() => _AlbumsLayerState();
}

class _AlbumsLayerState extends CollectionListState {
  @override
  bool get autoRevealScrollbar => true;

  @override
  GlobalKey<NavigatorState> get globalKey => albumsKey;

  @override
  ValueNotifier<bool> get visibleNotifier => albumsVisibleNotifier;

  @override
  AssetImage get image => albumImage;

  @override
  String Function(int) get countFunction =>
      AppLocalizations.of(context).albumCount;

  @override
  String get label => 'albums';

  @override
  void updateCurrentList() {
    preparing = !artistAlbumManager.done;

    final value = textController.text;
    final list = artistAlbumManager.albumList
        .where((e) => (e.name.toLowerCase().contains(value.toLowerCase())))
        .toList();
    // Shuffled order is not offered for albums: the list has its own orders and
    // a random one there is not useful.
    currentPictureList = list.map((e) => e.picture).toList();
    currentTextList = list.map((e) => e.name).toList();

    currentOnTapList = list
        .map(
          (e) => () {
            // No waiting for the artwork; see the artist list.
            layersManager.pushDetail('albums', e);
          },
        )
        .toList();

    // The information line carries the figure that explains the current order
    // (plays, or when it was added), then the year and the size on disk, which
    // explain themselves. A zero or missing value is left out rather than
    // printed as a placeholder.
    final sortKey = albumsSortKeyNotifier.value;
    currentRowInfoList = list.map((e) {
      final cells = <CollectionInfoCell>[];
      if (sortKey == 2) {
        if (e.playCount > 0) {
          cells.add(
            CollectionInfoCell('${e.playCount}', icon: playOutlinedImage),
          );
        }
      } else if (sortKey == 1) {
        final added = e.createdAt;
        if (added != null) {
          cells.add(
            CollectionInfoCell(libraryDateText(added), icon: timerImage),
          );
        }
      }
      final year = e.maxYear;
      if (year != null) {
        cells.add(CollectionInfoCell('$year'));
      }
      final size = formatSize(e.size);
      if (size.isNotEmpty) {
        cells.add(CollectionInfoCell(size));
      }
      return CollectionRowInfo(
        subtitle: _albumArtistOf(e),
        cells: cells,
        starredNotifier: e.starredNotifier,
        onStarTap: () => toggleEntityFavorite(e),
      );
    }).toList();

    changeNotifier.value++;
  }

  @override
  void initState() {
    super.initState();

    randomizeNotifier = artistAlbumManager.getRandomizeNotifier(false);
    isAscendingNotifier = artistAlbumManager.getIsAscendingNotifier(false);
    useLargePictureNotifier = artistAlbumManager.getUseLargePictureNotifier(
      false,
    );
    isListViewNotifier = albumsIsListViewNotifier;
    sortKeyNotifier = albumsSortKeyNotifier;
    sortKeyOptions = () {
      final l10n = AppLocalizations.of(context);
      return [
        (l10n.sortByName, 0),
        (l10n.sortByAddedTime, 1),
        (l10n.sortByPlayCount, 2),
        (l10n.sortBySize, 3),
        (l10n.sortByYear, 4),
        (l10n.sortByFavorite, 5),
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
    title = l10n.albums;
    searchHint = l10n.searchAlbums;
    return super.build(context);
  }
}
