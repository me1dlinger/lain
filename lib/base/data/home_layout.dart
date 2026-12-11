import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';

/// What the home page shows, and in which order.
///
/// Each group is stored as an order plus a set of hidden entries, so hiding
/// something does not move it: it comes back where it was.

/// The buttons in the row at the very top of the home page.
enum HomeButton {
  artists,
  albums,
  songs,
  playlists,
  favorites,
  dailyMix,
  sessionDiary,
  listeningReport,
}

/// The shelves below it.
///
/// [HomeShelf.stats] is the library statistics card. Navidrome fills it from
/// its server snapshot; every other source - the local library included -
/// counts it from the songs already loaded.
enum HomeShelf {
  continuePlayback,
  albums,
  frequently,
  rediscovery,
  recentlyAdded,
  recently,
  playlists,
  randomSongs,
  stats,
}

final homeButtonOrder = ValueNotifier<List<HomeButton>>(
  List.of(HomeButton.values),
);

final homeButtonHidden = ValueNotifier<Set<HomeButton>>({});

final homeShelfOrder = ValueNotifier<List<HomeShelf>>(
  List.of(HomeShelf.values),
);

final homeShelfHidden = ValueNotifier<Set<HomeShelf>>({});

/// One source type's home arrangement: the buttons and the shelves, each an
/// order plus the hidden entries. Hidden entries keep their place, so showing
/// one again does not move it.
///
/// A local library and a streamed one hold different kinds of rows, so the
/// arrangement that suits one rarely suits the other; every source keeps its
/// own entry (see [homeLayoutsBySource]).
class HomeLayout {
  List<HomeButton> buttons;
  Set<HomeButton> buttonsHidden;
  List<HomeShelf> shelves;
  Set<HomeShelf> shelvesHidden;

  HomeLayout({
    List<HomeButton>? buttons,
    Set<HomeButton>? buttonsHidden,
    List<HomeShelf>? shelves,
    Set<HomeShelf>? shelvesHidden,
  }) : buttons = buttons ?? List.of(HomeButton.values),
       buttonsHidden = buttonsHidden ?? <HomeButton>{},
       shelves = shelves ?? List.of(HomeShelf.values),
       shelvesHidden = shelvesHidden ?? <HomeShelf>{};

  /// The arrangement the notifiers hold right now: the one being displayed and
  /// edited.
  factory HomeLayout.ofCurrent() => HomeLayout(
    buttons: List.of(homeButtonOrder.value),
    buttonsHidden: Set.of(homeButtonHidden.value),
    shelves: List.of(homeShelfOrder.value),
    shelvesHidden: Set.of(homeShelfHidden.value),
  );

  HomeLayout copy() => HomeLayout(
    buttons: List.of(buttons),
    buttonsHidden: Set.of(buttonsHidden),
    shelves: List.of(shelves),
    shelvesHidden: Set.of(shelvesHidden),
  );

  Map<String, Object?> toJson() => {
    'buttons': [for (final button in buttons) button.name],
    'buttonsHidden': [for (final button in buttonsHidden) button.name],
    'shelves': [for (final shelf in shelves) shelf.name],
    'shelvesHidden': [for (final shelf in shelvesHidden) shelf.name],
  };

  /// Reads one source's arrangement back. Unknown names are dropped and entries
  /// the stored copy does not mention - a newer build's - are appended, so
  /// updating the app cannot lose the arrangement.
  static HomeLayout fromJson(Object? raw) {
    if (raw is! Map) {
      return HomeLayout();
    }
    return HomeLayout(
      buttons: restoredHomeOrder(raw['buttons'], HomeButton.values),
      buttonsHidden: restoredHomeHidden(
        raw['buttonsHidden'],
        HomeButton.values,
      ),
      shelves: restoredHomeShelfOrder(raw['shelves']),
      shelvesHidden: restoredHomeHidden(raw['shelvesHidden'], HomeShelf.values),
    );
  }
}

/// Every source type's arrangement. Entries are created lazily; the defaults
/// show everything in the order the enums declare.
final Map<SourceType, HomeLayout> homeLayoutsBySource = {};

HomeLayout homeLayoutFor(SourceType type) =>
    homeLayoutsBySource.putIfAbsent(type, () => HomeLayout());

/// The source whose arrangement the four notifiers currently hold. Null until
/// the settings have been read: nothing may be captured before that, so a save
/// cannot overwrite a stored entry with the defaults.
SourceType? _homeLayoutSource;

bool _applyingHomeLayout = false;

/// Makes [type]'s arrangement the one the notifiers - and so the home page -
/// show.
void applyHomeLayoutForSource(SourceType type) {
  final layout = homeLayoutFor(type);
  _applyingHomeLayout = true;
  try {
    homeButtonOrder.value = List.of(layout.buttons);
    homeButtonHidden.value = Set.of(layout.buttonsHidden);
    homeShelfOrder.value = List.of(layout.shelves);
    homeShelfHidden.value = Set.of(layout.shelvesHidden);
  } finally {
    _applyingHomeLayout = false;
  }
  _homeLayoutSource = type;
}

/// Records the notifiers into [type]'s entry. Called on every edit and before a
/// save, so the change belongs to the source that is active right now.
///
/// The notifiers only stand for [type] once its arrangement was applied. When
/// they hold another source's (a switch that nothing applied yet), this does
/// nothing rather than overwriting a stored entry with a different layout.
void captureHomeLayoutForSource(SourceType type) {
  if (_applyingHomeLayout || _homeLayoutSource != type) {
    return;
  }
  homeLayoutsBySource[type] = HomeLayout.ofCurrent();
}

/// Applies the active source's arrangement when the notifiers still hold
/// another source's. Called from wherever the source may have changed - a
/// switch replaces the library but not the home page. It stays cheap and
/// silent when the source is unchanged, so a page rebuild cannot rewrite the
/// notifiers.
void syncHomeLayoutSource() {
  if (_homeLayoutSource != sourceType) {
    applyHomeLayoutForSource(sourceType);
  }
}

Map<String, Object?> homeLayoutsToJson() => {
  for (final entry in homeLayoutsBySource.entries)
    entry.key.name: entry.value.toJson(),
};

/// Loads the per-source map. The notifiers must already hold the arrangement of
/// an older single-source file - or the defaults. A source missing from [raw],
/// either because the file predates this map or because it is newly supported,
/// starts from that arrangement, so upgrading keeps the layout its owner
/// already chose.
void loadHomeLayoutsFromJson(Object? raw) {
  final legacy = HomeLayout.ofCurrent();
  homeLayoutsBySource.clear();
  if (raw is Map) {
    for (final entry in raw.entries) {
      final type = SourceType.values.asNameMap()['${entry.key}'];
      if (type != null) {
        homeLayoutsBySource[type] = HomeLayout.fromJson(entry.value);
      }
    }
  }
  for (final type in SourceType.values) {
    homeLayoutsBySource.putIfAbsent(type, () => legacy.copy());
  }
  _homeLayoutSource = null;
  _applyingHomeLayout = false;
}

/// The arrangement the home page draws. While the notifiers hold the active
/// source they are the truth; a switch nothing has applied yet - an offline
/// launch that picks a cached library after the settings were read - falls back
/// to that source's stored entry instead of drawing the previous source's.
HomeLayout get currentHomeLayout => _homeLayoutSource == sourceType
    ? HomeLayout.ofCurrent()
    : homeLayoutFor(sourceType);

/// The hub buttons to draw, in the user's order.
List<HomeButton> get visibleHomeButtons {
  final layout = currentHomeLayout;
  return [
    for (final button in layout.buttons)
      if (!layout.buttonsHidden.contains(button)) button,
  ];
}

/// The shelves to draw, in the user's order.
List<HomeShelf> get visibleHomeShelves {
  final layout = currentHomeLayout;
  return [
    for (final shelf in layout.shelves)
      if (!layout.shelvesHidden.contains(shelf)) shelf,
  ];
}

/// Reads a stored order back. Names this build does not know are dropped, and
/// entries the stored copy does not mention - a newer build's - are appended,
/// so updating the app cannot lose the arrangement.
List<T> restoredHomeOrder<T extends Enum>(Object? stored, List<T> defaults) {
  final ordered = <T>[];

  if (stored is List) {
    for (final name in stored.map((e) => '$e')) {
      for (final value in defaults) {
        if (value.name == name && !ordered.contains(value)) {
          ordered.add(value);
        }
      }
    }
  }

  for (final value in defaults) {
    if (!ordered.contains(value)) {
      ordered.add(value);
    }
  }

  return ordered;
}

/// Reads a stored set of hidden entries; unknown names are ignored.
Set<T> restoredHomeHidden<T extends Enum>(Object? stored, List<T> defaults) {
  if (stored is! List) {
    return {};
  }

  final names = stored.map((e) => '$e').toSet();

  return {
    for (final value in defaults)
      if (names.contains(value.name)) value,
  };
}

/// Reads a stored shelf order. New shelves are appended by [restoredHomeOrder].
/// Continue-playing is the one that should greet an existing library at the
/// top, not hide at the bottom after an update, so an order stored before that
/// shelf existed gets it on top.
List<HomeShelf> restoredHomeShelfOrder(Object? stored) {
  final shelves = restoredHomeOrder(stored, HomeShelf.values);
  final names = stored is List
      ? stored.map((item) => '$item').toSet()
      : <String>{};
  if (!names.contains(HomeShelf.continuePlayback.name)) {
    shelves
      ..remove(HomeShelf.continuePlayback)
      ..insert(0, HomeShelf.continuePlayback);
  }
  return shelves;
}
