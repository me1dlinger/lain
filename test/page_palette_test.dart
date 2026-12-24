import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/color_manager.dart';

void main() {
  testWidgets('the top-most page is still tracked for route-scoped colours', (
    tester,
  ) async {
    expect(currentPagePalette, PagePalette.main);

    final main = enterPagePalette(PagePalette.main);
    expect(currentPagePalette, PagePalette.main);

    final lyrics = enterPagePalette(PagePalette.lyrics);
    expect(currentPagePalette, PagePalette.lyrics);

    leavePagePalette(lyrics);
    expect(currentPagePalette, PagePalette.main);

    leavePagePalette(main);
    expect(currentPagePalette, PagePalette.main);
  });

  testWidgets('a player route does not leak its palette into main surfaces', (
    tester,
  ) async {
    final main = enterPagePalette(PagePalette.main);
    final lyrics = enterPagePalette(PagePalette.lyrics);

    // Settings pages, menus and sheets that rebuild while the player route is
    // above them must keep the main-page colours instead of the lyrics
    // foreground/background, which read as white text or a dark filter. The
    // player itself paints with the explicit lyricsPage* colours.
    expect(colorManager.getSpecificTextColor(), textColor.value);
    expect(colorManager.getSpecificIconColor(), iconColor.value);
    expect(colorManager.getSpecificHighlightTextColor(), highlightTextColor.value);
    expect(
      colorManager.getSpecificBgColor(),
      isMobile ? pageBackgroundColor.value : panelColor.value,
    );
    expect(colorManager.getSpecificBgBaseColor(), backgroundCoverArtColor);

    // The explicit player colours remain available.
    expect(
      colorManager.getSpecificLyricsPageCoverArtBaseColor(),
      vividCoverTint(currentCoverArtColor),
    );

    leavePagePalette(lyrics);
    leavePagePalette(main);
  });
}
