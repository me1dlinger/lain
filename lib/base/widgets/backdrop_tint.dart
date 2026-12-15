import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/layer/lyrics_page_layer.dart';

/// The cover colour of the page a dialog or a sheet was opened from.
///
/// Surfaces such as the song action sheet, the song information dialog and the
/// lyric sheets paint themselves with a blurred cover tint. Reading
/// [backgroundCoverArtColor] made them reuse whatever the last page painted -
/// opening a sheet from an artist page while a dark playlist was underneath
/// gave the playlist's colour. A page publishes its own cover colour here and
/// the surfaces opened from it use [surfaceTintOf] instead.
class BackdropTintScope extends InheritedWidget {
  final ValueListenable<Color?> tint;

  const BackdropTintScope({
    super.key,
    required this.tint,
    required super.child,
  });

  static BackdropTintScope? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BackdropTintScope>();

  @override
  bool updateShouldNotify(BackdropTintScope oldWidget) =>
      tint != oldWidget.tint;
}

/// The tint for a surface opened from [context].
///
/// Modal routes (sheets, dialogs) are built above the page, so their own
/// context cannot see a [BackdropTintScope]; callers capture this from the
/// page context before showing them. While the player covers the app its own
/// cover is the surface underneath, which is why the player tint is the
/// fallback for surfaces opened from the player.
ValueListenable<Color?>? surfaceTintOf(BuildContext context) {
  final scope = BackdropTintScope.maybeOf(context);
  if (scope != null) {
    return scope.tint;
  }
  return fallbackSurfaceTint();
}

/// The tint for a surface that has no page context: the sheet or dialog it
/// belongs to, or the player's cover while the player covers the app.
ValueListenable<Color?>? fallbackSurfaceTint() {
  final sheet = activeSheetTint.value;
  if (sheet != null) {
    return sheet;
  }
  final dialog = activeDialogTint.value;
  if (dialog != null) {
    return dialog;
  }
  if (displayLyricsPage) {
    return playerBackdropTint;
  }
  return null;
}

/// The tint of the dialog that is open right now, if any.
///
/// A page pushed from inside a dialog (the lyric editor opened from the song
/// information dialog) has no page of its own underneath: the dialog lends it
/// the cover colour it was opened with, so the editor does not fall back to the
/// main page's colour.
final activeDialogTint = ValueNotifier<ValueListenable<Color?>?>(null);

/// The tint of the sheet that is open right now, if any.
///
/// Dialogs opened from a sheet only get a navigator context, so they cannot
/// look up the page they belong to; the sheet lends them its own tint instead.
final activeSheetTint = ValueNotifier<ValueListenable<Color?>?>(null);

/// The colour of the sheet's page while it is open, as a plain [Color].
Color? get activeSheetTintColor => activeSheetTint.value?.value;
