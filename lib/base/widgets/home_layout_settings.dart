import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/home_layout.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/utils/source_type.dart';
import 'package:lain/base/widgets/my_switch.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// Chooses what the home page shows - the buttons at the very top and the
/// shelves below them - and in which order, for the source that is active. Each
/// source keeps its own arrangement, so this page edits whichever one is in
/// use.
class HomeLayoutSettings extends StatefulWidget {
  const HomeLayoutSettings({super.key});

  @override
  State<HomeLayoutSettings> createState() => _HomeLayoutSettingsState();
}

class _HomeLayoutSettingsState extends State<HomeLayoutSettings> {
  /// One visibility switch per entry, since [MySwitch] drives its own notifier.
  final _visibility = <String, ValueNotifier<bool>>{};

  @override
  void initState() {
    super.initState();
    // The page edits the active source's arrangement. Applying it first shows
    // that source's switches and order even when the source was switched from
    // a place this page cannot observe.
    syncHomeLayoutSource();
  }

  @override
  void dispose() {
    for (final notifier in _visibility.values) {
      notifier.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // The panel colour is translucent by design, so a pushed page composites it
    // into an opaque one instead of showing the navigator underneath.
    return settingsPageSurface(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              _header(l10n),
              Expanded(
                // Let a reorder or a switch redraw the list it belongs to.
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    homeButtonOrder,
                    homeButtonHidden,
                    homeShelfOrder,
                    homeShelfHidden,
                  ]),
                  builder: (context, child) {
                    return ListView(
                      padding: EdgeInsets.only(
                        bottom: contentBottomInset(context, base: 30),
                      ),
                      children: [
                        _sectionTitle(l10n.homeTopButtons),
                        _orderList<HomeButton>(
                          tag: 'button',
                          order: homeButtonOrder,
                          hidden: homeButtonHidden,
                          label: (button) => switch (button) {
                            HomeButton.artists => l10n.artists,
                            HomeButton.albums => l10n.albums,
                            HomeButton.songs => l10n.songs,
                            HomeButton.playlists => l10n.playlists,
                            HomeButton.favorites => l10n.favorites,
                            HomeButton.dailyMix => l10n.dailyMix,
                            HomeButton.sessionDiary => l10n.sessionDiary,
                            HomeButton.listeningReport => l10n.listeningReport,
                          },
                        ),
                        _sectionTitle(l10n.homeSections),
                        _orderList<HomeShelf>(
                          tag: 'shelf',
                          order: homeShelfOrder,
                          hidden: homeShelfHidden,
                          label: (shelf) => switch (shelf) {
                            HomeShelf.continuePlayback => l10n.continuePlayback,
                            HomeShelf.albums => l10n.albums,
                            HomeShelf.frequently => l10n.frequently,
                            HomeShelf.rediscovery => l10n.rediscovery,
                            HomeShelf.recentlyAdded => l10n.recentlyAdded,
                            HomeShelf.recently => l10n.recently,
                            HomeShelf.playlists => l10n.playlists,
                            HomeShelf.randomSongs => l10n.randomSongs,
                            HomeShelf.stats => l10n.statsCard,
                          },
                        ),
                      ],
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

  Widget _header(AppLocalizations l10n) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: Icon(Icons.arrow_back_ios_new_rounded, color: textColor),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Text(
                  l10n.homeLayout,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
          // Every source keeps its own arrangement, so the page says which one
          // it is editing. One quiet line under the title.
          Text(
            getSourceTypeDisplayName(l10n, sourceType),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: textColor.withAlpha(140)),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          color: colorManager.getSpecificTextColor().withAlpha(160),
        ),
      ),
    );
  }

  Widget _orderList<T extends Enum>({
    required String tag,
    required ValueNotifier<List<T>> order,
    required ValueNotifier<Set<T>> hidden,
    required String Function(T item) label,
  }) {
    return ReorderableListView(
      onReorderStart: (_) => vibrateGestureFeedback(),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      onReorder: (oldIndex, newIndex) {
        // The callback reports the index before the item is taken out.
        if (newIndex > oldIndex) {
          newIndex -= 1;
        }
        final rearranged = List<T>.of(order.value);
        rearranged.insert(newIndex, rearranged.removeAt(oldIndex));
        order.value = rearranged;
        _persist();
      },
      children: [
        for (var index = 0; index < order.value.length; index++)
          _row<T>(
            key: ValueKey('$tag-${order.value[index].name}'),
            tag: tag,
            item: order.value[index],
            index: index,
            label: label(order.value[index]),
            hidden: hidden,
          ),
      ],
    );
  }

  Widget _row<T extends Enum>({
    required Key key,
    required String tag,
    required T item,
    required int index,
    required String label,
    required ValueNotifier<Set<T>> hidden,
  }) {
    final textColor = colorManager.getSpecificTextColor();

    return Padding(
      key: key,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Row(
        children: [
          ReorderableDelayedDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: Icon(
                Icons.drag_handle_rounded,
                size: 22,
                color: textColor.withAlpha(150),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
          ),
          SizedBox(
            width: 50,
            child: MySwitch(valueNotifier: _visibleNotifier(tag, item, hidden)),
          ),
        ],
      ),
    );
  }

  /// Whether [item] is shown, wired to the stored set of hidden entries.
  ValueNotifier<bool> _visibleNotifier<T extends Enum>(
    String tag,
    T item,
    ValueNotifier<Set<T>> hidden,
  ) {
    return _visibility.putIfAbsent('$tag-${item.name}', () {
      final notifier = ValueNotifier<bool>(!hidden.value.contains(item));
      notifier.addListener(() {
        final updated = Set<T>.of(hidden.value);
        if (notifier.value) {
          updated.remove(item);
        } else {
          updated.add(item);
        }
        hidden.value = updated;
        _persist();
      });
      return notifier;
    });
  }

  /// Writes the page's edit into the active source's entry before saving. The
  /// notifiers were applied for that source when the page opened, so the
  /// capture names the right one.
  void _persist() {
    captureHomeLayoutForSource(sourceType);
    setting.save();
  }
}
