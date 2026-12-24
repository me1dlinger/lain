import 'dart:io';
import 'package:corner_radius_plugin/corner_radius_plugin.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gamepads/flutter_gamepads.dart';
import 'package:liquid_glass_widgets/liquid_glass_setup.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/proxy_service.dart';
import 'package:lain/base/services/keyboard.dart';
import 'package:lain/base/services/local_scan_scheduler.dart';
import 'package:lain/base/services/my_tray_listener.dart';
import 'package:lain/base/services/my_window_listener.dart';
import 'package:lain/base/services/single_instance.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/l10n/generated/app_localizations_en.dart';
import 'package:lain/base/data/theme_customization.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/portrait_view/custom_page_transition_builder.dart';
import 'package:lain/view_entry.dart';
import 'dart:async';
import 'package:path_provider/path_provider.dart';
import 'package:smooth_corner/smooth_corner.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'base/audio_handler.dart';
import 'package:lain/base/services/download_manager.dart';

TextStyle? _shiftedTextStyle(TextStyle? style, int delta) {
  if (style == null) {
    return null;
  }
  final current = style.fontWeight?.value ?? FontWeight.w400.value;
  final value = (current + delta * 100).clamp(100, 900);
  final weight = FontWeight.values.firstWhere(
    (candidate) => candidate.value == value,
  );
  return style.copyWith(fontWeight: weight);
}

/// Applies the main-page weight setting to the Material text theme. Custom
/// widgets that omit a weight inherit these styles; explicit design weights
/// (titles, labels) still keep their relative emphasis.
TextTheme _applyFontWeight(TextTheme theme, int delta) {
  return theme.copyWith(
    displayLarge: _shiftedTextStyle(theme.displayLarge, delta),
    displayMedium: _shiftedTextStyle(theme.displayMedium, delta),
    displaySmall: _shiftedTextStyle(theme.displaySmall, delta),
    headlineLarge: _shiftedTextStyle(theme.headlineLarge, delta),
    headlineMedium: _shiftedTextStyle(theme.headlineMedium, delta),
    headlineSmall: _shiftedTextStyle(theme.headlineSmall, delta),
    titleLarge: _shiftedTextStyle(theme.titleLarge, delta),
    titleMedium: _shiftedTextStyle(theme.titleMedium, delta),
    titleSmall: _shiftedTextStyle(theme.titleSmall, delta),
    bodyLarge: _shiftedTextStyle(theme.bodyLarge, delta),
    bodyMedium: _shiftedTextStyle(theme.bodyMedium, delta),
    bodySmall: _shiftedTextStyle(theme.bodySmall, delta),
    labelLarge: _shiftedTextStyle(theme.labelLarge, delta),
    labelMedium: _shiftedTextStyle(theme.labelMedium, delta),
    labelSmall: _shiftedTextStyle(theme.labelSmall, delta),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A startup step that throws used to end main() before runApp, leaving the
  // Android launch window's white background on screen forever - with no log
  // and no way out but clearing the app data. Every step below is guarded and
  // logged, and an uncaught error from an isolate is logged instead of killing
  // the process.
  _installErrorHandlers();

  // The three directory handles are independent platform-channel calls, so
  // they are asked for together instead of one after the other.
  final dirs = await Future.wait([
    getApplicationDocumentsDirectory(),
    getApplicationSupportDirectory(),
    getTemporaryDirectory(),
  ]);
  appDocsDir = dirs[0];
  appSupportDir = dirs[1];
  tmpDir = dirs[2];

  if (isTV) {
    viewModeNotifier.value = .bigPicture;
  } else {
    final viewModeFile = File("${appSupportDir.path}/viewMode.json");
    String viewMode = 'normal';
    try {
      if (viewModeFile.existsSync()) {
        viewMode = viewModeFile.readAsStringSync();
      }
    } catch (e) {
      _startupLog('[startup] view mode unreadable: $e');
    }
    viewModeNotifier.value = ViewMode.values.firstWhere(
      (e) => e.name == viewMode,
      orElse: () => .normal,
    );
    viewModeNotifier.addListener(() {
      viewModeFile.writeAsString(viewModeNotifier.value.name);
    });
  }

  await _guarded('logger', logger.init);

  // Everything that only has to be ready before the first frame runs at the
  // same time: the radius/widget platform channels, the proxy, and the source
  // + settings read. Awaiting these one by one used to leave the launch
  // window's blank background on screen for the sum of all of them.
  final startup = <Future<void>>[
    if (isMobile) ...[
      _startScreenRadius(),
      _step(
        'home widget group',
        () => HomeWidget.setAppGroupId('group.com.meidlinger.lain'),
        timeout: const Duration(seconds: 3),
      ),
    ] else
      _setupDesktop(),
    _step('system proxy', initSystemProxy, timeout: const Duration(seconds: 5)),
    _step('loader init', Loader.init, timeout: const Duration(seconds: 15)),
  ];

  _registerLicenses();
  await Future.wait(startup);

  // Imported fonts, the media service and the glass shaders are independent of
  // each other and of the source load above; starting them together hides the
  // slowest of the three instead of paying for all three one after another.
  await Future.wait<void>([
    _step('fonts', Loader.loadFonts, timeout: const Duration(seconds: 5)),
    _step(
      'audio service',
      initAudioService,
      timeout: const Duration(seconds: 10),
    ),
    _step(
      'liquid glass',
      LiquidGlassWidgets.initialize,
      timeout: const Duration(seconds: 5),
    ),
  ]);
  if (isTV) {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  } else if (viewModeNotifier.value != .bigPicture && !firstLaunch) {
    layersManager.switchRootLayer('home');
  }

  runApp(
    ListenableBuilder(
      listenable: Listenable.merge([
        localeNotifier,
        fontFamilyNotifier,
        mainPageThemeNotifier,
        lightHoverFocusColorNotifier,
        themeCustomizationRevisionNotifier,
        mainTextScaleNotifier,
        mainFontWeightNotifier,
      ]),
      builder: (context, child) {
        final themeBrightness = mainPageThemeNotifier.value == .dark
            ? Brightness.dark
            : Brightness.light;
        final baseScheme = grayColorScheme(themeBrightness);
        final themeScheme = mainPageThemeNotifier.value == .vivid
            ? baseScheme
            : baseScheme.copyWith(
                surface: pageBackgroundColor.value,
                onSurface: textColor.value,
              );
        final mainWeight = mainFontWeightNotifier.value;
        final weightDelta = ((mainWeight.value - FontWeight.w400.value) / 100)
            .round();
        if (!immersiveWideLayoutNotifier.value) {
          WidgetsBinding.instance.addPersistentFrameCallback((_) {
            SystemChrome.setSystemUIOverlayStyle(
              const SystemUiOverlayStyle(
                statusBarIconBrightness: Brightness.light,
              ),
            );
          });
        }
        return MaterialApp(
          locale: localeNotifier.value,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          navigatorKey: globalNavigatorKey,
          title: 'Lain',
          theme: ThemeData(
            brightness: themeBrightness,
            colorScheme: themeScheme,
            primaryColor: themeScheme.primary,
            focusColor: lightHoverFocusColorNotifier.value
                ? Colors.white.withAlpha(20)
                : Colors.black.withAlpha(20),
            hoverColor: lightHoverFocusColorNotifier.value
                ? Colors.white.withAlpha(20)
                : Colors.black.withAlpha(15),
            textTheme: _applyFontWeight(
              Theme.of(context).textTheme.apply(
                fontFamily: fontFamilyNotifier.value,
                bodyColor: textColor.value,
                displayColor: textColor.value,
              ),
              weightDelta,
            ),
            appBarTheme: AppBarTheme(
              titleTextStyle: TextStyle(
                color: textColor.value,
                fontSize: 24,
                fontFamily: fontFamilyNotifier.value,
                fontWeight: mainWeight,
              ),
              iconTheme: IconThemeData(
                color: iconColor.value,
                weight: mainWeight.value.toDouble(),
              ),
            ),

            iconTheme: IconThemeData(
              color: iconColor.value,
              weight: mainWeight.value.toDouble(),
            ),
            listTileTheme: ListTileThemeData(
              iconColor: iconColor.value,
              textColor: textColor.value,
            ),

            // adjust magnifier color
            cupertinoOverrideTheme: Platform.isIOS
                ? CupertinoThemeData(primaryColor: textColor.value)
                : null,
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {TargetPlatform.android: CustomPageTransitionBuilder()},
            ),

            splashColor: isMobile ? null : Colors.transparent,
            highlightColor: isMobile ? null : Colors.transparent,

            iconButtonTheme: IconButtonThemeData(
              style: IconButton.styleFrom(
                enabledMouseCursor: SystemMouseCursors.click,
              ),
            ),

            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                enabledMouseCursor: SystemMouseCursors.click,
              ),
            ),

            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                enabledMouseCursor: SystemMouseCursors.click,
                elevation: 1,
                foregroundColor: textColor.value,
                shadowColor: Colors.black12,
                shape: SmoothRectangleBorder(
                  smoothness: 1,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),

            textSelectionTheme: TextSelectionThemeData(
              selectionColor: textColor.value.withAlpha(50),
              cursorColor: textColor.value,
              selectionHandleColor: textColor.value,
            ),
          ),
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(
                textScaler: TextScaler.linear(mainTextScaleNotifier.value),
              ),
              child: PlayerInsetScope(child: child ?? const SizedBox.shrink()),
            );
          },
          home: child,
        );
      },
      child: Builder(
        builder: (context) {
          return GamepadControl(
            shortcuts: {
              GamepadActivatorButton.a(): const ActivateIntent(),
              GamepadActivatorButton.b(): const DismissIntent(),
              GamepadActivatorButton.leftBumper(): const DirectionalFocusIntent(
                TraversalDirection.left,
              ),
              GamepadActivatorButton.rightBumper():
                  const DirectionalFocusIntent(TraversalDirection.right),

              GamepadActivatorButton.dpadUp(): const DirectionalFocusIntent(
                TraversalDirection.up,
              ),
              GamepadActivatorButton.dpadDown(): const DirectionalFocusIntent(
                TraversalDirection.down,
              ),
              GamepadActivatorButton.dpadLeft(): const DirectionalFocusIntent(
                TraversalDirection.left,
              ),
              GamepadActivatorButton.dpadRight(): const DirectionalFocusIntent(
                TraversalDirection.right,
              ),

              GamepadActivatorAxis.leftStickUp(): const DirectionalFocusIntent(
                TraversalDirection.up,
              ),
              GamepadActivatorAxis.leftStickDown():
                  const DirectionalFocusIntent(TraversalDirection.down),
              GamepadActivatorAxis.leftStickLeft():
                  const DirectionalFocusIntent(TraversalDirection.left),
              GamepadActivatorAxis.leftStickRight():
                  const DirectionalFocusIntent(TraversalDirection.right),

              GamepadActivatorAxis.rightStickUp(): const ScrollIntent(
                direction: AxisDirection.up,
              ),
              GamepadActivatorAxis.rightStickDown(): const ScrollIntent(
                direction: AxisDirection.down,
              ),
              GamepadActivatorAxis.rightStickLeft(): const ScrollIntent(
                direction: AxisDirection.left,
              ),
              GamepadActivatorAxis.rightStickRight(): const ScrollIntent(
                direction: AxisDirection.right,
              ),
            },
            repeatIntents: {
              // add your new intents for hold repeat
              const DirectionalFocusIntent(TraversalDirection.up),
              const DirectionalFocusIntent(TraversalDirection.down),
              const DirectionalFocusIntent(TraversalDirection.left),
              const DirectionalFocusIntent(TraversalDirection.right),
              // keep old ones if you still use them
              const PreviousFocusIntent(),
              const NextFocusIntent(),

              const ScrollIntent(direction: AxisDirection.up),
              const ScrollIntent(direction: AxisDirection.down),
              const ScrollIntent(direction: AxisDirection.left),
              const ScrollIntent(direction: AxisDirection.right),
            },
            onBeforeIntent: (p0, p1) {
              FocusManager.instance.highlightStrategy =
                  FocusHighlightStrategy.alwaysTraditional;

              if (p1 is DismissIntent) {
                Navigator.of(context).maybePop();
                return false;
              }
              return true;
            },
            child: MediaQuery.removePadding(
              context: context,
              removeLeft: true, // for mobile
              removeRight: true,
              child: ViewEntry(),
            ),
          );
        },
      ),
    ),
  );
  logger.output('App start');
  // The home page never needed the media permissions; asking after the first
  // frame keeps the permission dialog off the launch window.
  unawaited(Loader.requestStartupPermissions());
  await Loader.load();
  LocalScanScheduler.instance.start();
  // A failed download queue waiting for Wi-Fi continues as soon as the app is
  // opened with one.
  unawaited(downloadManager.resumeWaitingForWifi());
}

/// Logs a startup message before (or without) the log file being ready.
void _startupLog(String message) {
  try {
    logger.output(message);
  } catch (_) {
    debugPrint(message);
  }
}

/// Logs uncaught errors instead of leaving the app dead with nothing to show.
void _installErrorHandlers() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    _startupLog('[error] ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _startupLog('[error] $error\n$stack');
    return true;
  };
}

/// Runs one startup step with a time limit, logging a failure instead of
/// letting it escape `main()` before `runApp`. Only the steps whose failure
/// leaves the app able to run are guarded here; a step that times out keeps
/// running in the background, so a slow platform channel cannot hold the first
/// frame back forever.
Future<T?> _guarded<T>(
  String label,
  Future<T> Function() step, {
  Duration? timeout,
}) async {
  final stopwatch = Stopwatch()..start();
  try {
    final future = step();
    final result = timeout == null
        ? await future
        : await future.timeout(timeout);
    _startupLog('[startup] $label ${stopwatch.elapsedMilliseconds}ms');
    return result;
  } catch (error) {
    _startupLog(
      '[startup] $label failed after ${stopwatch.elapsedMilliseconds}ms: $error',
    );
    return null;
  }
}

Future<void> _step(
  String label,
  Future<void> Function() step, {
  Duration? timeout,
}) async {
  await _guarded(label, step, timeout: timeout);
}

Future<void> _startScreenRadius() async {
  final screenRadius = await _guarded(
    'screen radius',
    CornerRadiusPlugin.init,
    timeout: const Duration(seconds: 3),
  );
  if (screenRadius != null) {
    screenTopLeftRadius = screenRadius.topLeft;
    screenTopRightRadius = screenRadius.topRight;
    CornerRadiusPlugin.screenRadiusStream.listen((radius) {
      screenTopLeftRadius = radius.topLeft;
      screenTopRightRadius = radius.topRight;
    });
  }
}

Future<void> _setupDesktop() async {
  if (kReleaseMode) {
    await _guarded('single instance', SingleInstance.start);
  }

  keyboardInit();

  await _guarded('window', _setupWindow, timeout: const Duration(seconds: 5));
  await _guarded('tray', _setupTray, timeout: const Duration(seconds: 5));
}

Future<void> _setupWindow() async {
  myWindowListener = MyWindowListener();
  WindowOptions windowOptions = WindowOptions(
    size: viewModeNotifier.value == .mini ? miniSize : mainSize,
    center: true,
    backgroundColor: Colors.transparent,
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: false,
  );
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.setPreventClose(true);
    await windowManager.show();
    await windowManager.focus();
    if (viewModeNotifier.value == .mini) {
      if (Platform.isWindows) {
        await windowManager.setMinimumSize(Size(325 + 16, 150 + 9));
        await windowManager.setMaximumSize(Size(600 + 16, 950 + 9));
      } else {
        await windowManager.setMinimumSize(Size(325, 150));
        await windowManager.setMaximumSize(Size(600, 950));
      }

      if (miniPosition != null) {
        await windowManager.setPosition(miniPosition!);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          await Future.delayed(Duration(milliseconds: 250));
          miniPosition = await windowManager.getPosition();
        });
      }
      await windowManager.setAlwaysOnTop(true);
    } else {
      // it's weird on linux: it needs 52 extra pixels, and setMinimumSize should be invoked at last
      // windows need 16:9 extra pixels
      await windowManager.setMinimumSize(
        Platform.isLinux
            ? Size(1102, 752)
            : Platform.isWindows
            ? Size(1050 + 16, 700 + 9)
            : Size(1050, 700),
      );
      if (mainPosition != null) {
        await windowManager.setPosition(mainPosition!);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          await Future.delayed(Duration(milliseconds: 250));
          mainPosition = await windowManager.getPosition();
        });
      }
      if (mainMaximized) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          await Future.delayed(Duration(milliseconds: 500));
          await windowManager.maximize();
        });
      }
    }
  });
  windowManager.addListener(myWindowListener);
}

Future<void> _setTrayMemu(Locale locale) async {
  late AppLocalizations l10n;
  try {
    l10n = lookupAppLocalizations(locale);
  } catch (_) {
    l10n = AppLocalizationsEn();
  }
  await trayManager.setContextMenu(
    Menu(
      items: [
        MenuItem(key: 'show', label: l10n.showApp),
        MenuItem.separator(),

        MenuItem(key: 'skipToPrevious', label: l10n.skip2Previous),
        MenuItem(key: 'togglePlay', label: l10n.playOrPause),
        MenuItem(key: 'skipToNext', label: l10n.skip2Next),

        MenuItem.separator(),
        MenuItem(key: 'exit', label: l10n.exit),
      ],
    ),
  );
}

Future<void> _setupTray() async {
  await trayManager.setIcon(
    Platform.isWindows
        ? 'assets/app_icon.ico'
        : Platform.isMacOS
        ? 'assets/mac_tray.png'
        : 'assets/linux_tray.png',
    isTemplate: true,
  );

  if (!Platform.isLinux) {
    await trayManager.setToolTip('临音');
  }

  Locale systemLocale = PlatformDispatcher.instance.locale;
  await _setTrayMemu(systemLocale);

  localeNotifier.addListener(() async {
    Locale? locale = localeNotifier.value;
    locale ??= PlatformDispatcher.instance.locale;
    await _setTrayMemu(locale);
  });

  trayManager.addListener(MyTrayListener());
}

void _registerLicenses() {
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString(
      'assets/licenses/libmpv-license.txt',
    );

    yield LicenseEntryWithLineBreaks(
      ['libmpv'],
      '''
This application uses libmpv from the MPV project.

Source code: https://github.com/mpv-player/mpv

--------------------------------------------------------------

$text
''',
    );
  });

  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString(
      'assets/licenses/ffmpeg-license.txt',
    );

    yield LicenseEntryWithLineBreaks(
      ['FFmpeg'],
      '''
This application uses FFmpeg.

Source code: https://github.com/FFmpeg/FFmpeg

--------------------------------------------------------------

$text
''',
    );
  });
}
