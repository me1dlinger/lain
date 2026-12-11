import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/home_layout.dart';

/// Switches the active source the way the app does: the global source first,
/// then its arrangement into the notifiers.
void useSource(SourceType type) {
  sourceType = type;
  applyHomeLayoutForSource(type);
}

/// Back to the state a fresh install starts from, so one test's edits cannot
/// leak into the next.
void resetHomeLayout() {
  sourceType = .local;
  homeButtonOrder.value = List.of(HomeButton.values);
  homeButtonHidden.value = {};
  homeShelfOrder.value = List.of(HomeShelf.values);
  homeShelfHidden.value = {};
  loadHomeLayoutsFromJson(null);
  useSource(.local);
}

void main() {
  setUp(resetHomeLayout);

  test('each source keeps its own arrangement', () {
    useSource(.local);
    homeButtonHidden.value = {HomeButton.artists};
    homeShelfOrder.value = [
      HomeShelf.randomSongs,
      for (final shelf in HomeShelf.values)
        if (shelf != HomeShelf.randomSongs) shelf,
    ];
    captureHomeLayoutForSource(.local);

    // Another source still has the defaults, and its edits stay its own.
    useSource(.navidrome);
    expect(homeButtonHidden.value, isEmpty);
    expect(visibleHomeShelves.first, HomeShelf.continuePlayback);
    homeShelfHidden.value = {HomeShelf.stats};
    captureHomeLayoutForSource(.navidrome);

    useSource(.local);
    expect(visibleHomeButtons, isNot(contains(HomeButton.artists)));
    expect(visibleHomeShelves.first, HomeShelf.randomSongs);

    useSource(.navidrome);
    expect(visibleHomeShelves.first, HomeShelf.continuePlayback);
    expect(visibleHomeShelves, isNot(contains(HomeShelf.stats)));

    // The local edits survived being switched away from and back.
    expect(homeLayoutFor(.local).buttonsHidden, {HomeButton.artists});
    expect(homeLayoutFor(.local).shelves.first, HomeShelf.randomSongs);
  });

  test(
    'a file with only the global keys migrates the same layout to every source',
    () {
      // What setting.load puts into the notifiers from the old global keys.
      homeButtonOrder.value = [
        HomeButton.songs,
        for (final button in HomeButton.values)
          if (button != HomeButton.songs) button,
      ];
      homeButtonHidden.value = {HomeButton.artists, HomeButton.sessionDiary};
      homeShelfOrder.value = [
        HomeShelf.randomSongs,
        HomeShelf.continuePlayback,
        for (final shelf in HomeShelf.values)
          if (shelf != HomeShelf.randomSongs &&
              shelf != HomeShelf.continuePlayback)
            shelf,
      ];
      homeShelfHidden.value = {HomeShelf.stats};

      // No `homeLayouts` key in the file yet.
      loadHomeLayoutsFromJson(null);

      for (final type in SourceType.values) {
        applyHomeLayoutForSource(type);
        expect(homeButtonOrder.value.first, HomeButton.songs);
        expect(homeButtonHidden.value, {
          HomeButton.artists,
          HomeButton.sessionDiary,
        });
        expect(homeShelfOrder.value.first, HomeShelf.randomSongs);
        expect(homeShelfHidden.value, {HomeShelf.stats});
      }

      // Every source got a copy, not the same lists and sets.
      useSource(.local);
      homeButtonHidden.value = {};
      captureHomeLayoutForSource(.local);
      expect(homeLayoutFor(.emby).buttonsHidden, {
        HomeButton.artists,
        HomeButton.sessionDiary,
      });
    },
  );

  test('an arrangement survives the saved json', () {
    useSource(.webdav);
    homeButtonHidden.value = {HomeButton.dailyMix};
    homeShelfHidden.value = {HomeShelf.recently};
    captureHomeLayoutForSource(.webdav);
    final stored = homeLayoutsToJson();

    loadHomeLayoutsFromJson(stored);
    useSource(.webdav);
    expect(visibleHomeButtons, isNot(contains(HomeButton.dailyMix)));
    expect(visibleHomeShelves, isNot(contains(HomeShelf.recently)));
    expect(visibleHomeShelves.first, HomeShelf.continuePlayback);
  });

  test('switching the active source applies that source arrangement', () {
    useSource(.local);
    homeButtonHidden.value = {HomeButton.favorites};
    captureHomeLayoutForSource(.local);

    sourceType = .navidrome;
    syncHomeLayoutSource();
    expect(homeButtonHidden.value, isEmpty);

    sourceType = .local;
    syncHomeLayoutSource();
    expect(homeButtonHidden.value, {HomeButton.favorites});
  });

  test('reading follows the active source even before an apply', () {
    useSource(.local);
    homeShelfHidden.value = {HomeShelf.frequently};
    captureHomeLayoutForSource(.local);

    // An offline launch can change the source after the settings were read;
    // nothing applied the new one yet, and the page must still read its layout.
    sourceType = .feiniu;
    expect(visibleHomeShelves, contains(HomeShelf.frequently));
    expect(visibleHomeShelves.first, HomeShelf.continuePlayback);
    // The local arrangement - the notifiers - is untouched until an apply.
    expect(homeShelfHidden.value, {HomeShelf.frequently});
    expect(homeLayoutFor(.local).shelvesHidden, {HomeShelf.frequently});
  });

  test('a capture cannot overwrite a source its notifiers do not hold', () {
    useSource(.local);
    homeButtonHidden.value = {HomeButton.albums};
    captureHomeLayoutForSource(.local);

    // The source changed, but nothing applied it: the notifiers still describe
    // the local library, so this must not write them into emby's entry.
    sourceType = .emby;
    captureHomeLayoutForSource(.emby);
    expect(homeLayoutFor(.emby).buttonsHidden, isEmpty);
    expect(homeLayoutFor(.local).buttonsHidden, {HomeButton.albums});
  });

  test(
    'a shelf order stored before continue-playing existed gets it on top',
    () {
      final shelves = restoredHomeShelfOrder([
        for (final shelf in HomeShelf.values)
          if (shelf != HomeShelf.continuePlayback) shelf.name,
      ]);
      expect(shelves.first, HomeShelf.continuePlayback);
      expect(shelves, containsAll(HomeShelf.values));

      // An order that already mentions it is left as the user arranged it.
      final kept = restoredHomeShelfOrder([
        HomeShelf.albums.name,
        HomeShelf.continuePlayback.name,
        for (final shelf in HomeShelf.values)
          if (shelf != HomeShelf.albums && shelf != HomeShelf.continuePlayback)
            shelf.name,
      ]);
      expect(kept.take(2), [HomeShelf.albums, HomeShelf.continuePlayback]);
    },
  );
}
