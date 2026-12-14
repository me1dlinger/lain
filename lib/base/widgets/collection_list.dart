import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/my_gird_delegate.dart';
import 'package:lain/base/widgets/auto_reveal_scrollbar.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/my_navigator.dart';
import 'package:lain/base/widgets/my_scaffold.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/base/widgets/skeleton.dart';
import 'package:lain/base/widgets/sort_sheet.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/landscape_view/title_bar.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/widgets/my_divider.dart';
import 'package:lain/base/widgets/my_switch.dart';
import 'package:lain/base/widgets/morph_icon.dart';
import 'package:lain/portrait_view/my_search_field.dart';

part '../../landscape_view/panels/collection_list_panel.dart';
part '../../portrait_view/pages/collection_list_page.dart';

/// One quiet figure in a list row's information line. [icon] marks a figure
/// that needs a hint - plays, the date added - while a year or a size reads on
/// its own.
class CollectionInfoCell {
  const CollectionInfoCell(this.text, {this.icon});

  final String text;
  final AssetImage? icon;
}

/// What a list row shows under its title, assembled by the layer so the row
/// widget stays unaware of albums and artists. A layer that has only a title
/// (and at most a song count) leaves [CollectionListState.currentRowInfoList]
/// null and keeps the shorter two-line row.
class CollectionRowInfo {
  const CollectionRowInfo({
    this.subtitle,
    this.cells = const [],
    this.starredNotifier,
    this.onStarTap,
  });

  /// Second line: an album's artist, an artist's album and song counts. Null or
  /// empty leaves the line out; a row never shows a placeholder.
  final String? subtitle;

  /// Third line: the figure that explains the current order, then the year and
  /// the size on disk. Empty leaves the line out.
  final List<CollectionInfoCell> cells;

  /// Favourite state at the right edge. Null for a layer whose source cannot
  /// star the entity as a whole.
  final ValueListenable<bool>? starredNotifier;

  /// Toggles [starredNotifier] when the heart itself is tapped. Null keeps the
  /// heart a plain indicator (the row's own tap target still opens the entity).
  final VoidCallback? onStarTap;
}

abstract class CollectionList extends StatefulWidget {
  const CollectionList({super.key});
}

abstract class CollectionListState extends State<CollectionList> {
  /// Extra entries for this layer's "more" sheet; layers that need none leave
  /// it alone.
  List<Widget> sheetExtras(BuildContext context) => const [];
  final GlobalKey<NavigatorState> globalKey = GlobalKey();
  final visibleNotifier = ValueNotifier(true);

  List<MyPicture?> currentPictureList = [];
  List<String> currentTextList = [];

  /// Artwork to show when a row's own picture has none. The artist list uses
  /// an album cover here, so a missing artist image never turns into a music
  /// note. Layers that never fall back leave this empty.
  List<MyPicture?> currentFallbackPictureList = [];

  MyPicture? fallbackPictureAt(int index) =>
      index < currentFallbackPictureList.length
      ? currentFallbackPictureList[index]
      : null;

  List<int>? currentSubCountList;

  /// Subtitle of each row in list view, when the layer shows more than a song
  /// count (an artist's albums / songs / plays). Takes precedence over
  /// [currentSubCountList].
  List<String>? currentSubtitleList;

  /// Facts for each row's information line in list view, built by a layer that
  /// has more to say than a title (albums and artists). Null for the other
  /// layers, whose rows keep the simple two-line layout.
  List<CollectionRowInfo>? currentRowInfoList;

  List<Function> currentOnTapList = [];

  /// Optional long-press action per row, for a layer that offers one (the
  /// artist list refreshes that artist's cache).
  List<Function>? currentOnLongPressList;

  final textController = TextEditingController();

  final ScrollController scrollController = ScrollController();

  /// Whether the list view gets the auto-revealing scrollbar.
  ///
  /// The artists and albums layers can hold thousands of rows and are the
  /// layers the user scrolls through for a long time; the other layers keep
  /// the plain list. Enabling it always attaches [scrollController] to the
  /// list, which dragging the thumb needs.
  bool get autoRevealScrollbar => false;

  ValueNotifier<bool>? randomizeNotifier;
  ValueNotifier<bool>? isAscendingNotifier;

  /// Key of the list's own order (name, added time, play count, ...). When set
  /// together with [sortKeyOptions] the "more" sheet offers it.
  ValueNotifier<int>? sortKeyNotifier;
  List<(String, int)> Function()? sortKeyOptions;
  ValueNotifier<bool> useLargePictureNotifier = ValueNotifier(false);

  final changeNotifier = ValueNotifier(0);

  ValueNotifier<bool>? isListViewNotifier;

  String title = '';
  String searchHint = '';

  // for hero tag
  String label = '';

  /// The Hero tag a row's cover flies with. A layer whose detail page keys its
  /// cover differently (a playlist follows its own tag) overrides this.
  String heroTagAt(int index) =>
      (currentPictureList[index]?.id ?? '') + label + currentTextList[index];

  late final AssetImage image;

  late final String Function(int) countFunction;

  bool preparing = true;

  void updateCurrentList();

  /// "Sort by" entry of the settings sheet: the keys, then ascending and
  /// descending, in the same sheet every list uses. Nothing is hidden when the
  /// order changes, and the sheet stays open so another choice can be made.
  Widget sortKeyTile(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final notifier = sortKeyNotifier!;
    final options = sortKeyOptions!();
    return ListenableBuilder(
      listenable: Listenable.merge([notifier, isAscendingNotifier]),
      builder: (context, child) {
        final current = options.firstWhere(
          (option) => option.$2 == notifier.value,
          orElse: () => options.first,
        );
        final orderLabel = (isAscendingNotifier?.value ?? true)
            ? l10n.ascending
            : l10n.descending;
        return ListTile(
          leading: ImageIcon(sequenceImage),
          title: Text(
            l10n.sortType,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text('${current.$1} - $orderLabel'),
          visualDensity: const VisualDensity(horizontal: 0, vertical: -4),
          onTap: () {
            // Close the settings sheet first, then open the sort sheet, so the
            // two are not stacked.
            Navigator.pop(context);
            showSortSheet(
              context,
              title: l10n.selectSortingType,
              entries: [
                for (final option in options) SortEntry(option.$1, option.$2),
              ],
              selected: notifier,
              ascending: isAscendingNotifier,
              onSelected: (value) {
                notifier.value = value;
                randomizeNotifier?.value = false;
                // Favourites read best most-recently-starred first, so picking
                // it flips to descending.
                if (value == 5) {
                  isAscendingNotifier?.value = false;
                }
                setting.save();
              },
            );
          },
        );
      },
    );
  }

  void onSearch() {
    if (preparing) {
      return;
    }
    updateCurrentList();
  }

  @override
  void initState() {
    super.initState();

    isAscendingNotifier?.addListener(updateCurrentList);
    sortKeyNotifier?.addListener(updateCurrentList);
    // The shuffle switch lives in the sort dialog for albums and artists, so
    // nothing else rebuilt the list when it was turned on.
    randomizeNotifier?.addListener(updateCurrentList);
    textController.addListener(onSearch);
  }

  @override
  void dispose() {
    isAscendingNotifier?.removeListener(updateCurrentList);
    sortKeyNotifier?.removeListener(updateCurrentList);
    randomizeNotifier?.removeListener(updateCurrentList);
    textController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return myNavigator(
      key: globalKey,
      visibleNotifier: visibleNotifier,
      pageViewBuilder: () => pageView(context),
      panelViewBuilder: () => panelView(context),
    );
  }
}
