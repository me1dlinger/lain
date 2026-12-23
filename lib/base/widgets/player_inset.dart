import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/utils/media_query.dart';

/// Height of the floating play bar's glass container.
const double playBarHeight = 64;

/// Gap between the floating play bar and the window's bottom edge.
const double playBarBottomGap = 8;

/// How far the floating play bar reaches up from the window's bottom edge.
///
/// The bar is a [playBarHeight] glass container placed [playBarBottomGap]
/// above the bottom edge (see `PlayBar` in `portrait_view.dart` and
/// `themed_route.dart`), so its top edge is exactly [playBarOverlayHeight]
/// above the bottom of the window.
const double playBarOverlayHeight = playBarHeight + playBarBottomGap;

/// Whether a song list is currently in multi-selection mode. While it is,
/// the portrait view hides the floating play bar because the selection panel
/// carries its own play row (see `selectionBottomPanel`).
final songListSelectionPanelActive = ValueNotifier<bool>(false);

/// Publishes whether the floating play bar is currently on screen, together
/// with the window's own bottom safe-area inset (before any page-level
/// `SafeArea` consumes it).
///
/// Install this above the Navigator (see `MaterialApp.builder` in
/// `main.dart`) so that every route — root layers, settings sub-pages and
/// routes pushed with `themedRoute` — can ask [contentBottomInset] how much
/// room its scroll surface needs.
class PlayerInsetScope extends StatelessWidget {
  const PlayerInsetScope({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: currentSongNotifier,
      builder: (context, _) {
        return _PlayerInsetData(
          songLoaded: currentSongNotifier.value != null,
          safeBottom: MediaQuery.viewPaddingOf(context).bottom,
          child: child,
        );
      },
    );
  }
}

class _PlayerInsetData extends InheritedWidget {
  const _PlayerInsetData({
    required this.songLoaded,
    required this.safeBottom,
    required super.child,
  });

  final bool songLoaded;
  final double safeBottom;

  static _PlayerInsetData? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_PlayerInsetData>();
  }

  @override
  bool updateShouldNotify(_PlayerInsetData oldWidget) {
    return songLoaded != oldWidget.songLoaded ||
        safeBottom != oldWidget.safeBottom;
  }
}

/// The bottom inset a scrollable page needs so its last row is never hidden
/// under the floating play bar, while keeping the page's own bottom spacing
/// ([base]) when nothing is playing.
///
/// * nothing playing / wide window / big-picture mode → exactly [base];
/// * bar visible → [base] plus the part of the bar that reaches above the
///   page's viewport (a page inside `SafeArea` already stops above the system
///   inset, so only the remainder has to be padded).
///
/// Pages that use this rebuild automatically when playback starts or stops,
/// because the value is published through [PlayerInsetScope].
double contentBottomInset(BuildContext context, {double base = 0}) {
  // The bar only floats over narrow portrait-style windows in normal view
  // mode; wide windows show a side panel / the big-picture layout has its own
  // inline bar, so their pages need no extra room.
  if (!isTooNarrow(context) || viewModeNotifier.value != ViewMode.normal) {
    return base;
  }

  final scope = _PlayerInsetData.maybeOf(context);
  final songLoaded = scope?.songLoaded ?? (currentSongNotifier.value != null);
  if (!songLoaded) {
    return base;
  }

  // The scope captured the window's bottom inset above the Navigator, before
  // a page-level SafeArea removed it. Fall back to the local value for tests
  // or widgets built outside the scope.
  final windowBottom =
      scope?.safeBottom ?? MediaQuery.viewPaddingOf(context).bottom;
  final viewportBottom = MediaQuery.paddingOf(context).bottom;
  final consumed = (windowBottom - viewportBottom).clamp(0.0, windowBottom);
  final clearance = (playBarOverlayHeight - consumed).clamp(
    0.0,
    playBarOverlayHeight,
  );
  return base + clearance;
}

/// Backwards-compatible name for [contentBottomInset] with the old default
/// base of 30.
double playBarBottomInset(BuildContext context, {double base = 30}) {
  return contentBottomInset(context, base: base);
}
