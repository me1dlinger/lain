import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/color_manager.dart';

/// Marks everything below it as a page with [palette] while it is mounted.
///
/// A route pushed on top of the player does not dispose the lyrics page, so
/// the player's "lyrics palette" flag stays set. The colour getters cannot
/// tell which of the two routes is on screen; this scope supplies that
/// information per route, and the top-most scope wins. Main-page surfaces
/// (album, artist, search, settings) use [PagePalette.main]; only the lyrics
/// page itself uses [PagePalette.lyrics].
class PagePaletteScope extends StatefulWidget {
  const PagePaletteScope({
    super.key,
    required this.palette,
    required this.child,
  });

  final PagePalette palette;
  final Widget child;

  @override
  State<PagePaletteScope> createState() => _PagePaletteScopeState();
}

class _PagePaletteScopeState extends State<PagePaletteScope> {
  late final PagePaletteScopeToken _token;

  @override
  void initState() {
    super.initState();
    // Entered before the page below is built, so its first frame already reads
    // the right palette instead of repainting one frame later.
    _token = enterPagePalette(widget.palette);
  }

  @override
  void dispose() {
    leavePagePalette(_token);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
