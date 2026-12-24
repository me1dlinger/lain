import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/cover_palette.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/utils/contrast_color_generator.dart';
import 'package:lain/layer/lyrics_page_layer.dart';

/// The app's Material colour scheme. It is deliberately neutral: grey and
/// black instead of Material's default purple seed, with the light/dark pair
/// following the current page theme. Every default control - buttons, progress
/// indicators, switches, focus rings - inherits from it, so a new page cannot
/// introduce the old violet accent by accident.
ColorScheme grayColorScheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final seed = ColorScheme.fromSeed(
    seedColor: Colors.grey,
    brightness: brightness,
  );
  final primary = dark ? Colors.grey.shade300 : Colors.grey.shade900;
  return seed.copyWith(
    primary: primary,
    onPrimary: dark ? Colors.black : Colors.white,
    primaryContainer: dark ? Colors.grey.shade800 : Colors.grey.shade200,
    onPrimaryContainer: dark ? Colors.grey.shade100 : Colors.grey.shade900,
    secondary: dark ? Colors.grey.shade400 : Colors.grey.shade700,
    onSecondary: dark ? Colors.black : Colors.white,
    surface: dark ? Colors.grey.shade900 : Colors.white,
    onSurface: dark ? Colors.grey.shade200 : Colors.grey.shade900,
    outline: dark ? Colors.grey.shade600 : Colors.grey.shade400,
  );
}

final colorManager = ColorManager();

/// The light surface is pure white, the dark one nearly black, and dark-theme
/// text/icons almost white. These replace the old grey approximations requested
/// for the palette (#f5f4f6 / #333233 / #bebcbe).
const Color lightSurfaceColor = Color(0xFFFFFFFF);
const Color darkSurfaceColor = Color(0xFF2D2C2F);
const Color darkForegroundColor = Color(0xFFC0BFC0);

/// The vivid theme always paints a bright, lightly tinted surface, whatever
/// the cover's own brightness is. A dark/brown cover used to tint the whole
/// page dark (white text on brown); instead we keep the cover's hue but lift
/// it to a high-lightness pastel, so bright and dark albums both read as a
/// harmonious light paper with dark text, like the reference design.
Color vividCoverTint(Color cover, {double ratio = defaultPastelRatio}) {
  final hsl = HSLColor.fromColor(cover);
  final hasHue = hsl.saturation >= 0.04;
  final hue = hasHue ? hsl.hue : 210.0;
  final saturation = hasHue
      ? (hsl.saturation * 0.9).clamp(0.10, 0.32)
      : 0.05;
  // ratio 0.90 (the default) keeps the previous 0.90 lightness; lowering it
  // brings the cover's own tone back (less pastel), raising it washes lighter.
  final t = ratio.clamp(minPastelRatio, maxPastelRatio);
  final lightness = (0.35 + 0.611 * t).clamp(0.35, 0.96);
  return HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
}

/// Vivid surface tint of the playing cover, using the lyrics theme's pastel
/// setting (the player backdrop and surfaces opened from it share it).
Color vividPlayerTint() => vividCoverTint(
  currentCoverArtColor,
  ratio: lyricsVividPastelRatioNotifier.value,
);

/// The vivid tint for main-page surfaces (home, album/artist pages, mini
/// view), following the main page's pastel ratio.
Color mainVividCoverTint(Color cover) => vividCoverTint(
  cover,
  ratio: mainVividPastelRatioNotifier.value,
);

/// The vivid tint for player/lyrics surfaces, following the lyrics page's
/// pastel ratio.
Color lyricsVividCoverTint(Color cover) => vividCoverTint(
  cover,
  ratio: lyricsVividPastelRatioNotifier.value,
);

/// The alpha of the pastel wash laid over the blurred cover. Lower alpha lets
/// the artwork's own colour variation through.
int vividCoverOverlayAlpha(double blend) {
  final visible = blend.clamp(minCoverBlend, maxCoverBlend);
  return ((1 - visible) * 255).round().clamp(0, 255);
}

int mainVividOverlayAlpha() =>
    vividCoverOverlayAlpha(mainVividCoverBlendNotifier.value);

int lyricsVividOverlayAlpha() =>
    vividCoverOverlayAlpha(lyricsVividCoverBlendNotifier.value);

MyPicture? backgroundPicture;
Color backgroundCoverArtColor = Colors.grey;
Color currentCoverArtColor = Colors.grey;

/// Notifies listeners when the playing cover's average colour is (re)computed,
/// so previews that are not tied to the player route follow a track change.
final currentCoverColorNotifier = ValueNotifier<Color>(Colors.grey);

void setCurrentCoverArtColor(Color color) {
  currentCoverArtColor = color;
  if (currentCoverColorNotifier.value != color) {
    currentCoverColorNotifier.value = color;
  }
}

/// The playing cover's vivid surface tint as a listenable, for surfaces opened
/// over the player (sheets and dialogs): they have no page context of their own
/// to read a [BackdropTintScope] from. It is the bright pastel tint, not the
/// raw cover colour, so dark covers still give light sheets.
final playerBackdropTint = ValueNotifier<Color?>(null);

bool useCurrentSongForBg = true;

ContrastColorTextTheme contrastColorTheme = ContrastColorGenerator.generate(
  currentCoverArtColor,
);

final lightHoverFocusColorNotifier = ValueNotifier(false);

/// Leaves the player palette as soon as the player route starts closing, not
/// when its reverse animation has finished. Pages underneath read this flag in
/// their colour getters; without it the home hub or a settings page could
/// repaint with the player's foreground and stay wrong until the next tap.
void leavePlayerPalette() {
  displayLyricsPageNotifier.value = false;
}

void updateHoverFocusColor() {
  if (viewModeNotifier.value == .mini) {
    lightHoverFocusColorNotifier.value =
        mainVividCoverTint(currentCoverArtColor).computeLuminance() < 0.5;
  } else {
    // Focus/hover tints follow the main-page theme only. The player route and
    // its sheets use the main-page palette too, so opening the player no
    // longer flips a global theme value and rebuilds unrelated pages.
    lightHoverFocusColorNotifier.value = mainPageThemeNotifier.value == .dark;
  }
}

final MyColor pageBackgroundColor = MyColor(
  vividModeValue: Color.fromARGB(100, 245, 245, 245),
  lightModeValue: lightSurfaceColor,
  darkModeValue: darkSurfaceColor,
);

final MyColor iconColor = MyColor(
  vividModeValue: Colors.black,
  lightModeValue: Colors.black,
  darkModeValue: darkForegroundColor,
);

final MyColor textColor = MyColor(
  vividModeValue: Colors.grey.shade900,
  lightModeValue: Colors.grey.shade900,
  darkModeValue: darkForegroundColor,
);

final MyColor highlightTextColor = MyColor(
  vividModeValue: Colors.black,
  lightModeValue: Colors.black,
  darkModeValue: Color.fromARGB(255, 230, 230, 230),
);

final MyColor switchColor = MyColor(
  vividModeValue: Colors.black87,
  lightModeValue: Colors.black87,
  darkModeValue: Color.fromARGB(221, 0, 0, 0),
);

final MyColor glassColor = MyColor(
  vividModeValue: Color.fromARGB(75, 255, 255, 255),
  lightModeValue: Color.fromARGB(128, 255, 255, 255),
  darkModeValue: Color.fromARGB(128, 30, 30, 30),
);

final MyColor panelColor = MyColor(
  vividModeValue: Color.fromARGB(100, 245, 245, 245),
  lightModeValue: Colors.white,
  darkModeValue: darkSurfaceColor,
);

final MyColor sidebarColor = MyColor(
  vividModeValue: Color.fromARGB(100, 238, 238, 238),
  lightModeValue: lightSurfaceColor,
  darkModeValue: Color.fromARGB(255, 55, 55, 55),
);

final MyColor bottomColor = MyColor(
  vividModeValue: Color.fromARGB(100, 250, 250, 250),
  lightModeValue: lightSurfaceColor,
  darkModeValue: Color.fromARGB(255, 60, 60, 60),
);

final MyColor searchFieldColor = MyColor(
  getVividValue: () {
    final tmpColor =
        backgroundPicture?.lowerLuminance ?? backgroundCoverArtColor;
    return tmpColor.withAlpha(75);
  },
  lightModeValue: Colors.grey.shade200,
  darkModeValue: Colors.grey.shade700,
);

final MyColor buttonColor = MyColor(
  getVividValue: () {
    final tmpColor =
        backgroundPicture?.lowerLuminance ?? backgroundCoverArtColor;
    return tmpColor.withAlpha(75);
  },
  lightModeValue: Colors.grey.shade200,
  darkModeValue: Colors.grey.shade700,
);

final MyColor dividerColor = MyColor(
  getVividValue: () {
    return backgroundPicture?.lowerLuminance ?? backgroundCoverArtColor;
  },
  lightModeValue: Colors.grey,
  darkModeValue: Colors.grey.shade700,
);

final MyColor selectedItemColor = MyColor(
  getVividValue: () {
    final tmpColor =
        backgroundPicture?.lowerLuminance ?? backgroundCoverArtColor;
    return tmpColor.withAlpha(75);
  },
  lightModeValue: Colors.grey.shade200,
  darkModeValue: Colors.grey.shade700,
);

final MyColor menuColor = MyColor(
  vividModeValue: Colors.white54,
  lightModeValue: lightSurfaceColor,
  darkModeValue: Colors.grey.shade800,
);

final MyColor seekBarColor = MyColor(
  vividModeValue: Colors.black,
  lightModeValue: Colors.black,
  darkModeValue: Colors.grey.shade400,
);

final MyColor volumeBarColor = MyColor(
  vividModeValue: Colors.black,
  lightModeValue: Colors.black,
  darkModeValue: Colors.grey.shade400,
);

final MyColor lyricsPageBackgroundColor = MyColor(
  vividModeValue: Colors.transparent,
  lightModeValue: Colors.grey.shade200,
  darkModeValue: darkSurfaceColor,
  pageType: 1,
);

final MyColor lyricsPageForegroundColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular;
  },
  lightModeValue: Colors.grey.shade900,
  darkModeValue: Colors.grey.shade300,
  pageType: 1,
);

final MyColor lyricsPageHighlightTextColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.accent;
  },
  lightModeValue: Colors.black,
  darkModeValue: Colors.grey.shade200,
  pageType: 1,
);

final MyColor lyricsPageButtonColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular.withAlpha(50);
  },
  lightModeValue: Colors.white70,
  darkModeValue: Colors.grey.shade700,
  pageType: 1,
);

final MyColor lyricsPageDividerColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular;
  },
  lightModeValue: Colors.grey,
  darkModeValue: Colors.grey.shade700,
  pageType: 1,
);

final MyColor lyricsPageSelectedItemColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular.withAlpha(50);
  },
  lightModeValue: Colors.white,
  darkModeValue: Colors.grey.shade700,
  pageType: 1,
);

final MyColor lyricsPageMenuColor = MyColor(
  vividModeValue: Colors.white10,
  lightModeValue: lightSurfaceColor,
  darkModeValue: Colors.grey.shade800,
  pageType: 1,
);

final MyColor miniViewForegroundColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular;
  },
  pageType: 2,
);

final MyColor miniViewHighlightTextColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.accent;
  },

  pageType: 2,
);

final MyColor miniViewButtonColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular.withAlpha(50);
  },
  pageType: 2,
);

final MyColor miniViewDividerColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular;
  },
  pageType: 2,
);

final MyColor miniViewSelectedItemColor = MyColor(
  getVividValue: () {
    return contrastColorTheme.regular.withAlpha(50);
  },

  pageType: 2,
);

final MyColor miniViewMenuColor = MyColor(
  vividModeValue: Colors.white10,
  pageType: 2,
);

/// Which palette the top-most page uses.
///
/// The lyrics page is a route, so it stays mounted (and [displayLyricsPage]
/// stays true) while another page - an artist, an album, a settings page - is
/// pushed on top of it. Deciding the palette from that flag alone painted the
/// player's lyrics foreground onto those pages, whose backdrop is the
/// main-page one: light biography text on a light page, or dark list text on a
/// dark one. A route's palette therefore has to be decided by the route stack,
/// not by whether the player exists somewhere underneath it.
enum PagePalette { main, lyrics }

class PagePaletteScopeToken {
  PagePaletteScopeToken._(this.palette);

  final PagePalette palette;
}

final List<PagePaletteScopeToken> _pagePaletteScopes = [];

PagePalette get currentPagePalette => _pagePaletteScopes.isEmpty
    ? PagePalette.main
    : _pagePaletteScopes.last.palette;

/// Marks the page that is currently being built as a main-page surface. The
/// returned token is passed back to [leavePagePalette] when that page is
/// removed; a stack keeps nested pushes and pops in the right order.
PagePaletteScopeToken enterPagePalette(PagePalette palette) {
  final token = PagePaletteScopeToken._(palette);
  _pagePaletteScopes.add(token);
  _scheduleHoverFocusColorUpdate();
  return token;
}

void leavePagePalette(PagePaletteScopeToken token) {
  _pagePaletteScopes.remove(token);
  _scheduleHoverFocusColorUpdate();
}

/// Scopes enter and leave while the widget tree is building or being torn
/// down. Notifying [lightHoverFocusColorNotifier] synchronously there would
/// mark the app's root widget dirty during build, so the refresh waits for the
/// end of the frame.
void _scheduleHoverFocusColorUpdate() {
  WidgetsBinding.instance.addPostFrameCallback((_) => updateHoverFocusColor());
}

/// While a dialog opened from the player is on screen, its surface and text
/// must use the main-page palette. The player's lyrics palette follows the
/// cover and can be light while the dialog's Material surface is dark (or the
/// other way round), which mixed black and white text in one card.
int _mainPagePaletteDepth = 0;

bool get _mainPagePalette => _mainPagePaletteDepth > 0;

void enterMainPagePalette() => _mainPagePaletteDepth++;

void leaveMainPagePalette() {
  if (_mainPagePaletteDepth > 0) {
    _mainPagePaletteDepth--;
  }
}

class ColorManager {
  late final List<MyColor> myMainPageColors;
  late final List<MyColor> myLyricsPageColors;
  late final List<MyColor> myMiniViewColors;

  ColorManager() {
    myMainPageColors = [
      pageBackgroundColor,
      iconColor,
      textColor,
      highlightTextColor,
      switchColor,
      glassColor,
      panelColor,
      sidebarColor,
      bottomColor,
      searchFieldColor,
      buttonColor,
      dividerColor,
      selectedItemColor,
      menuColor,
      seekBarColor,
      volumeBarColor,
    ];

    myLyricsPageColors = [
      lyricsPageBackgroundColor,
      lyricsPageForegroundColor,
      lyricsPageHighlightTextColor,
      lyricsPageDividerColor,
      lyricsPageButtonColor,
      lyricsPageSelectedItemColor,
      lyricsPageMenuColor,
    ];

    if (!isMobile) {
      myMiniViewColors = [
        miniViewForegroundColor,
        miniViewHighlightTextColor,
        miniViewDividerColor,
        miniViewButtonColor,
        miniViewSelectedItemColor,
        miniViewMenuColor,
      ];
    }
  }

  void updateMainPageColors() {
    for (final color in myMainPageColors) {
      color.updateColor();
    }
    _applyMainCustomColors();
  }

  void updateLyricsPageColors() {
    for (final color in myLyricsPageColors) {
      color.updateColor();
    }
    _applyLyricsCustomColors();
  }

  /// Applies the user's light/dark background & text choices on top of the
  /// built-in base palette. The vivid theme stays cover-driven (only its
  /// pastel ratio is customisable).
  void _applyMainCustomColors() {
    final theme = mainPageThemeNotifier.value;
    if (theme != .light && theme != .dark) {
      return;
    }
    final light = theme == .light;
    final background = light
        ? mainLightBackgroundNotifier.value
        : mainDarkBackgroundNotifier.value;
    final foreground = light
        ? mainLightTextNotifier.value
        : mainDarkTextNotifier.value;
    pageBackgroundColor.valueNotifier.value = background;
    panelColor.valueNotifier.value = background;
    sidebarColor.valueNotifier.value = background;
    bottomColor.valueNotifier.value = background;
    menuColor.valueNotifier.value = background;
    textColor.valueNotifier.value = foreground;
    iconColor.valueNotifier.value = foreground;
    highlightTextColor.valueNotifier.value = foreground;
    dividerColor.valueNotifier.value = foreground.withAlpha(80);
    searchFieldColor.valueNotifier.value = foreground.withAlpha(26);
    buttonColor.valueNotifier.value = foreground.withAlpha(34);
    selectedItemColor.valueNotifier.value = foreground.withAlpha(44);
  }

  void _applyLyricsCustomColors() {
    final theme = lyricsPageThemeNotifier.value;
    if (theme != .light && theme != .dark) {
      return;
    }
    final light = theme == .light;
    final background = light
        ? lyricsLightBackgroundNotifier.value
        : lyricsDarkBackgroundNotifier.value;
    final foreground = light
        ? lyricsLightTextNotifier.value
        : lyricsDarkTextNotifier.value;
    lyricsPageBackgroundColor.valueNotifier.value = background;
    lyricsPageForegroundColor.valueNotifier.value = foreground;
    lyricsPageHighlightTextColor.valueNotifier.value = foreground;
    lyricsPageButtonColor.valueNotifier.value = foreground.withAlpha(50);
    lyricsPageDividerColor.valueNotifier.value = foreground.withAlpha(90);
    lyricsPageSelectedItemColor.valueNotifier.value = foreground.withAlpha(50);
    lyricsPageMenuColor.valueNotifier.value =
        Color.lerp(background, foreground, 0.07) ?? background;
  }

  void updateMiniViewColors() {
    for (final color in myMiniViewColors) {
      color.updateColor();
    }
  }

  void updateBigPictureRelatedColors(MyPicture? picture) {
    backgroundPicture = picture;
    backgroundCoverArtColor = mainVividCoverTint(
      backgroundPicture?.color ?? Colors.grey,
    );
    searchFieldColor.updateColor();
    buttonColor.updateColor();
    dividerColor.updateColor();
    selectedItemColor.updateColor();
    _applyMainCustomColors();
  }

  void updateColors() {
    updateMainPageColors();
    updateLyricsPageColors();
    if (!isMobile) {
      updateMiniViewColors();
    }
  }

  Color? getSpecificMainPageCoverArtBaseColorForm(MyPicture? picture) {
    return mainPageThemeNotifier.value == .vivid
        ? mainVividCoverTint(picture?.color ?? Colors.grey)
        : isMobile
        ? pageBackgroundColor.value
        : panelColor.value;
  }

  Color? getSpecificMainPageSearchFieldColorForm(MyPicture? picture) {
    return mainPageThemeNotifier.value == .vivid
        ? mainVividCoverTint(picture?.color ?? Colors.grey).withAlpha(75)
        : searchFieldColor.value;
  }

  Color getSpecificMainPageCoverArtBaseColor() {
    return mainPageThemeNotifier.value == .vivid
        ? backgroundCoverArtColor
        : isMobile
        ? pageBackgroundColor.value
        : panelColor.value;
  }

  Color getSpecificLyricsPageCoverArtBaseColor() {
    return lyricsPageThemeNotifier.value == .vivid
        ? lyricsVividCoverTint(currentCoverArtColor)
        : lyricsPageBackgroundColor.value;
  }

  // The generic "specific" colours belong to main-page surfaces (settings,
  // menus, sheets, dialogs). They follow the main-page palette and the mini
  // view palette; they must NOT follow the lyrics route scope. The player
  // paints itself with the explicit lyricsPage* colours instead, and a sheet
  // opened over it is styled like any other dialog. Earlier these getters
  // followed currentPagePalette, which is a global route scope stack: while the
  // player route was mounted, main pages underneath that happened to rebuild
  // (the player toggles display/background notifiers as it opens) read the
  // lyrics palette and turned white, and vivid backgrounds turned into a dark
  // cover tint. Keeping the generic getters on the main palette makes every
  // current and future settings page stable regardless of what route is above.
  Color getSpecificBgBaseColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return backgroundCoverArtColor;
    }
    return mainVividCoverTint(currentCoverArtColor);
  }

  Color getSpecificBgColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return isMobile ? pageBackgroundColor.value : panelColor.value;
    }
    return Colors.transparent;
  }

  /// Opaque background for a page that is pushed on top of the app (the report,
  /// the server list). Panel colours are translucent on purpose - they are meant
  /// to sit over the cover-art background of the running app - so painting one
  /// straight onto a pushed route would show the dark navigator behind it and
  /// look much darker than every other page. Compositing the panel colour onto
  /// the base colour it would normally be drawn over gives the same brightness.
  Color getSpecificOpaqueBgColor() {
    // A pushed page (settings, report, server list) is never the lyrics page,
    // so it must not take the player palette just because the player was open
    // for a moment. Using the main-page colours here keeps the page stable even
    // if it repaints before the lyrics layer has fully gone.
    final base = backgroundCoverArtColor;
    final page = isMobile ? pageBackgroundColor.value : panelColor.value;
    return Color.alphaBlend(page, base);
  }

  Color getSpecificTextColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return textColor.value;
    }
    return miniViewForegroundColor.value;
  }

  Color getSpecificHighlightTextColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return highlightTextColor.value;
    }
    return miniViewHighlightTextColor.value;
  }

  Color getSpecificIconColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return iconColor.value;
    }
    return miniViewForegroundColor.value;
  }

  Color getSpecificButtonColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return buttonColor.value;
    }
    return miniViewButtonColor.value;
  }

  Color getSpecificDividerColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return dividerColor.value;
    }
    return miniViewDividerColor.value;
  }

  Color getSpecificSelectedItemColor() {
    if (_mainPagePalette || viewModeNotifier.value != .mini) {
      return selectedItemColor.value;
    }
    return miniViewSelectedItemColor.value;
  }

  Color getSpecificMenuColor() {
    if (viewModeNotifier.value == .mini) {
      return miniViewMenuColor.value;
    }
    return menuColor.value;
  }
}

/// Recomputes the vivid derived colours after a theme customisation change:
/// lyrics text contrast comes from the pastel tint and the player backdrop
/// tint from the sampled dominant hue.
void applyThemeCustomization() {
  final tune = vividPlayerTint();
  contrastColorTheme = ContrastColorGenerator.generate(tune);
  final palette = coverPaletteNotifier.value;
  playerBackdropTint.value = lyricsVividCoverTint(
    palette.colors.isNotEmpty ? palette.colors.first : currentCoverArtColor,
  );
  colorManager.updateColors();
  updateHoverFocusColor();
  notifyThemeCustomizationChanged();
}

class MyColor {
  // fixed
  final Color? vividModeValue;
  // dynamic
  final Color Function()? getVividValue;
  final Color lightModeValue;
  final Color darkModeValue;

  // main: 0, lyrics: 1, mini mode: 2
  final int pageType;

  ValueNotifier<Color> valueNotifier = ValueNotifier(Colors.transparent);

  MyColor({
    this.vividModeValue,
    this.getVividValue,
    this.lightModeValue = Colors.transparent,
    this.darkModeValue = Colors.transparent,
    this.pageType = 0,
  });

  void updateColor() {
    if (pageType == 2) {
      valueNotifier.value = vividModeValue ?? getVividValue!.call();
      return;
    }

    final themeType = pageType == 0
        ? mainPageThemeNotifier.value
        : lyricsPageThemeNotifier.value;
    switch (themeType) {
      case .vivid:
        valueNotifier.value = vividModeValue ?? getVividValue!.call();
        break;
      case .light:
        valueNotifier.value = lightModeValue;
        break;
      default:
        valueNotifier.value = darkModeValue;
    }
  }

  Color get value => valueNotifier.value;
}
