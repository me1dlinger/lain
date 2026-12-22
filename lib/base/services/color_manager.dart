import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/picture_service.dart';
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

MyPicture? backgroundPicture;
Color backgroundCoverArtColor = Colors.grey;
Color currentCoverArtColor = Colors.grey;

/// The playing cover's colour as a listenable, for surfaces opened over the
/// player (sheets and dialogs): they have no page context of their own to read
/// a [BackdropTintScope] from.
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
  if ((_lyricsPagePalette && lyricsPageThemeNotifier.value == .vivid) ||
      viewModeNotifier.value == .mini) {
    double r = currentCoverArtColor.r;
    double g = currentCoverArtColor.g;
    double b = currentCoverArtColor.b;
    final luminance = 0.299 * r + 0.587 * g + 0.114 * b;

    lightHoverFocusColorNotifier.value = luminance < 0.5;
  } else {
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

/// Whether the page being built uses the lyrics palette. A dialog's temporary
/// main-page override wins over the page stack, as it does today.
bool get _lyricsPagePalette =>
    !_mainPagePalette && currentPagePalette == PagePalette.lyrics;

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
  }

  void updateLyricsPageColors() {
    for (final color in myLyricsPageColors) {
      color.updateColor();
    }
  }

  void updateMiniViewColors() {
    for (final color in myMiniViewColors) {
      color.updateColor();
    }
  }

  void updateBigPictureRelatedColors(MyPicture? picture) {
    backgroundPicture = picture;
    backgroundCoverArtColor = backgroundPicture?.color ?? Colors.grey;
    searchFieldColor.updateColor();
    buttonColor.updateColor();
    dividerColor.updateColor();
    selectedItemColor.updateColor();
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
        ? picture == null
              ? Colors.grey
              : picture.color
        : isMobile
        ? pageBackgroundColor.value
        : panelColor.value;
  }

  Color? getSpecificMainPageSearchFieldColorForm(MyPicture? picture) {
    return mainPageThemeNotifier.value == .vivid
        ? picture == null
              ? Colors.grey.withAlpha(75)
              : picture.color?.withAlpha(75)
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
        ? currentCoverArtColor
        : lyricsPageBackgroundColor.value;
  }

  Color getSpecificBgBaseColor() {
    if (_mainPagePalette) {
      return backgroundCoverArtColor;
    }
    return viewModeNotifier.value == .mini || _lyricsPagePalette
        ? currentCoverArtColor
        : backgroundCoverArtColor;
  }

  Color getSpecificBgColor() {
    if (_mainPagePalette) {
      return isMobile ? pageBackgroundColor.value : panelColor.value;
    }
    return viewModeNotifier.value == .mini
        ? Colors.transparent
        : _lyricsPagePalette
        ? lyricsPageBackgroundColor.value
        : isMobile
        ? pageBackgroundColor.value
        : panelColor.value;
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
    if (_mainPagePalette) {
      return textColor.value;
    }
    return viewModeNotifier.value == .mini
        ? miniViewForegroundColor.value
        : _lyricsPagePalette
        ? lyricsPageForegroundColor.value
        : textColor.value;
  }

  Color getSpecificHighlightTextColor() {
    if (_mainPagePalette) {
      return highlightTextColor.value;
    }
    return viewModeNotifier.value == .mini
        ? miniViewHighlightTextColor.value
        : _lyricsPagePalette
        ? lyricsPageHighlightTextColor.value
        : highlightTextColor.value;
  }

  Color getSpecificIconColor() {
    if (_mainPagePalette) {
      return iconColor.value;
    }
    return viewModeNotifier.value == .mini
        ? miniViewForegroundColor.value
        : _lyricsPagePalette
        ? lyricsPageForegroundColor.value
        : iconColor.value;
  }

  Color getSpecificButtonColor() {
    if (_mainPagePalette) {
      return buttonColor.value;
    }
    return viewModeNotifier.value == .mini
        ? miniViewButtonColor.value
        : _lyricsPagePalette
        ? lyricsPageButtonColor.value
        : buttonColor.value;
  }

  Color getSpecificDividerColor() {
    if (_mainPagePalette) {
      return dividerColor.value;
    }
    return viewModeNotifier.value == .mini
        ? miniViewDividerColor.value
        : _lyricsPagePalette
        ? lyricsPageDividerColor.value
        : dividerColor.value;
  }

  Color getSpecificSelectedItemColor() {
    if (_mainPagePalette) {
      return selectedItemColor.value;
    }
    return viewModeNotifier.value == .mini
        ? miniViewSelectedItemColor.value
        : _lyricsPagePalette
        ? lyricsPageSelectedItemColor.value
        : selectedItemColor.value;
  }

  Color getSpecificMenuColor() {
    if (viewModeNotifier.value == .mini) {
      return miniViewMenuColor.value;
    }
    return _lyricsPagePalette ? lyricsPageMenuColor.value : menuColor.value;
  }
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
