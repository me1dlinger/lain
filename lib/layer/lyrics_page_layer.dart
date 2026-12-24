import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/utils/media_query.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/base/widgets/page_palette_scope.dart';
import 'package:lain/landscape_view/pages/landscape_lyrics_page.dart';
import 'package:lain/portrait_view/pages/portrait_lyrics_page.dart';

/// Whether the playing page is on screen. Anything that colours itself from
/// the palette by hand has to listen to this: the colour it reads depends on
/// this flag, and nothing is rebuilt while a page is merely revealed underneath.
final displayLyricsPageNotifier = ValueNotifier(false);

bool get displayLyricsPage => displayLyricsPageNotifier.value;

class LyricsPageLayer extends StatefulWidget {
  const LyricsPageLayer({super.key});

  @override
  State<StatefulWidget> createState() => _LyricsPageLayerState();
}

class _LyricsPageLayerState extends State<LyricsPageLayer> {
  @override
  void initState() {
    super.initState();
    // Opening the player is an independent surface/transition: the player
    // paints with its own lyricsPage* colours and the generic colours stay on
    // the main-page palette, so pages underneath do not need to rebuild (or
    // recolor) as the route arrives. Only the "player is up" flag changes,
    // which player-aware surfaces (player sheets, keyboard shortcuts) read.
    displayLyricsPageNotifier.value = true;
    updateHoverFocusColor();
  }

  @override
  void dispose() {
    displayLyricsPageNotifier.value = false;
    updateHoverFocusColor();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The player is the one surface that follows the lyrics palette. This
    // scope also wins over a main-page page that was opened underneath it and
    // is still mounted: reopening the player from an artist page must give the
    // lyrics page its own colours again.
    return ValueListenableBuilder<double>(
      valueListenable: lyricsTextScaleNotifier,
      builder: (context, scale, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(scale)),
          child: child ?? const SizedBox.shrink(),
        );
      },
      child: BackdropTintScope(
        tint: playerBackdropTint,
        child: PagePaletteScope(
          palette: PagePalette.lyrics,
          child: isTooNarrow(context)
              ? PortraitLyricsPage()
              : LandscapeLyricsPage(),
        ),
      ),
    );
  }
}
