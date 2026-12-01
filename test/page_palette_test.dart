import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/color_manager.dart';

void main() {
  testWidgets('the top-most page decides the palette', (tester) async {
    expect(currentPagePalette, PagePalette.main);

    final main = enterPagePalette(PagePalette.main);
    expect(colorManager.getSpecificTextColor(), textColor.value);

    // A player opened on top of a main-page route gets the lyrics palette.
    final lyrics = enterPagePalette(PagePalette.lyrics);
    expect(
      colorManager.getSpecificTextColor(),
      lyricsPageForegroundColor.value,
    );

    // Closing it returns to the page underneath, not to the palette default.
    leavePagePalette(lyrics);
    expect(colorManager.getSpecificTextColor(), textColor.value);

    leavePagePalette(main);
    expect(currentPagePalette, PagePalette.main);
  });

  testWidgets('a dialog on the player uses the main-page palette', (
    tester,
  ) async {
    final lyrics = enterPagePalette(PagePalette.lyrics);

    enterMainPagePalette();
    expect(colorManager.getSpecificTextColor(), textColor.value);

    leaveMainPagePalette();
    expect(
      colorManager.getSpecificTextColor(),
      lyricsPageForegroundColor.value,
    );

    leavePagePalette(lyrics);
  });
}
