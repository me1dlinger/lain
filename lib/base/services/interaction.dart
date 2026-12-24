import 'dart:io';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/data/comment_setting.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/download_manager.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/zoom_page_route.dart';
import 'package:lain/base/widgets/cache_badge.dart';
import 'package:lain/base/widgets/comment_page.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/custom_text_field.dart';
import 'package:lain/base/widgets/edit_metadata.dart';
import 'package:lain/base/widgets/my_divider.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/base/widgets/action_menu.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/base/widgets/playlist_widgets.dart';
import 'package:lain/base/widgets/selectable_song_list_page.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/base/widgets/library_organize_page.dart';
import 'package:lain/base/widgets/song_list.dart';
import 'package:lain/base/services/local_song_actions.dart';
import 'package:lain/big_picture_view/panels/big_single_album_panel.dart';
import 'package:lain/big_picture_view/panels/big_single_artist_panel.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:path/path.dart' as p;
import 'package:smooth_corner/smooth_corner.dart';

DateTime? _lastShowTime;

void showCenterMessage(String message, {int duration = 2000}) {
  final now = DateTime.now();
  if (_lastShowTime != null &&
      now.difference(_lastShowTime!) < const Duration(seconds: 2)) {
    return;
  }
  _lastShowTime = now;

  final overlay = globalNavigatorKey.currentState?.overlay;
  if (overlay == null) return;
  final overlayEntry = OverlayEntry(
    builder: (context) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Material(
          color: Colors.black,
          shape: SmoothRectangleBorder(
            smoothness: 1,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              message,
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
          ),
        ),
      ),
    ),
  );

  overlay.insert(overlayEntry);

  Future.delayed(Duration(milliseconds: duration), () {
    overlayEntry.remove();
  });
}

OverlayEntry? _centerOverlayEntry;

/// A bottom bar with one action, for something that was just removed and can
/// still be put back. It sits above the mini player and disappears on its own.
void showUndoMessage(
  String message,
  VoidCallback onUndo, {
  int duration = 5000,
}) {
  final overlay = globalNavigatorKey.currentState?.overlay;
  if (overlay == null) {
    return;
  }
  final l10n = getAppLocalizations();
  var closed = false;
  late OverlayEntry entry;
  void close() {
    if (closed) {
      return;
    }
    closed = true;
    entry.remove();
  }

  entry = OverlayEntry(
    builder: (context) {
      final textColor = colorManager.getSpecificTextColor();
      return Positioned(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).padding.bottom + 96,
        child: Material(
          color: colorManager.getSpecificOpaqueBgColor(),
          elevation: 8,
          shape: SmoothRectangleBorder(
            smoothness: 1,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(fontSize: 14, color: textColor),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    close();
                    onUndo();
                  },
                  child: Text(
                    l10n.undo,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: iconColor.value,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  overlay.insert(entry);
  Future.delayed(Duration(milliseconds: duration), close);
}

Future<void> showCenterLoading() async {
  final overlay = globalNavigatorKey.currentState?.overlay;
  if (overlay == null) return;
  _centerOverlayEntry = OverlayEntry(
    builder: (context) => Stack(
      children: [
        const ModalBarrier(dismissible: false, color: Colors.transparent),
        Center(child: CircularProgressIndicator(color: iconColor.value)),
      ],
    ),
  );

  overlay.insert(_centerOverlayEntry!);
}

void removeCenterLoading() {
  _centerOverlayEntry?.remove();
  _centerOverlayEntry = null;
}

Future<bool> showConfirmDialog(BuildContext context, String action) async {
  final l10n = AppLocalizations.of(context);

  final result = await showAnimationDialog<bool>(
    context: context,
    child: Builder(
      builder: (context) {
        return SizedBox(
          width: 300,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                buttonColor.valueNotifier,
                lyricsPageForegroundColor.valueNotifier,
                lyricsPageButtonColor.valueNotifier,
                miniViewForegroundColor.valueNotifier,
              ]),
              builder: (context, _) {
                return Column(
                  mainAxisSize: .min,
                  children: [
                    Align(
                      alignment: .centerLeft,
                      child: Text(
                        action,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: .bold,
                          color: colorManager.getSpecificTextColor(),
                        ),
                      ),
                    ),
                    SizedBox(height: 15),
                    Align(
                      alignment: .centerLeft,
                      child: Text(
                        l10n.continueMsg,
                        style: TextStyle(
                          fontSize: 14,
                          color: colorManager.getSpecificTextColor(),
                        ),
                      ),
                    ),
                    SizedBox(height: 20),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton(
                          autofocus: viewModeNotifier.value == .bigPicture,
                          onPressed: () => Navigator.pop(context, false),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorManager
                                .getSpecificButtonColor(),
                            foregroundColor: colorManager
                                .getSpecificTextColor(),
                          ),
                          child: Text(l10n.cancel),
                        ),
                        const SizedBox(width: 20),
                        ElevatedButton(
                          onPressed: () => Navigator.pop(context, true),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorManager
                                .getSpecificButtonColor(),
                            foregroundColor: Colors.red,
                          ),
                          child: Text(l10n.confirm),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    ),
  );
  return result ?? false;
}

Future<String> getInputTextDialog(
  BuildContext context,
  String title, {
  bool needConfirm = true,
  String initial = '',
}) async {
  final l10n = AppLocalizations.of(context);

  // Prefilled when there is something to edit (a rename), empty when a name is
  // being asked for.
  final controller = TextEditingController(text: initial);

  final result = await showAnimationDialog<String>(
    context: context,
    child: SizedBox(
      width: 300,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 20, 30, 20),
        child: ValueListenableBuilder(
          valueListenable: lyricsPageForegroundColor.valueNotifier,
          builder: (context, value, child) {
            final specificTextcolor = colorManager.getSpecificTextColor();
            return Column(
              mainAxisSize: .min,
              children: [
                Center(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 25, color: specificTextcolor),
                  ),
                ),
                SizedBox(height: 20),
                CustomTextField(
                  null,
                  controller,
                  compact: false,
                  autoFocus: true,
                ),
                SizedBox(height: 30),
                if (needConfirm)
                  Center(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        buttonColor.valueNotifier,
                        lyricsPageButtonColor.valueNotifier,
                      ]),
                      builder: (context, _) {
                        return ElevatedButton(
                          onPressed: () =>
                              Navigator.pop(context, controller.text),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colorManager
                                .getSpecificButtonColor(),
                            foregroundColor: specificTextcolor,
                          ),
                          child: Text(l10n.confirm),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
  if (needConfirm) {
    return result ?? '';
  } else {
    return controller.text;
  }
}

Future<T?> showAnimationDialog<T>({
  required BuildContext context,
  bool barrierDismissible = true,
  required Widget child,
  ValueListenable<Color?>? backdropTint,
}) async {
  // The page's own cover tint: a dialog opened from an artist page must not
  // borrow the darker playlist colour the app painted last. Callers that only
  // have a navigator context to hand over can capture it themselves.
  final tint = backdropTint ?? surfaceTintOf(context);

  Offset offset = Offset.zero;

  final GlobalKey childKey = GlobalKey();
  double childHeight = 0;
  void measureChild() {
    final renderBox = childKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null) {
      final newHeight = renderBox.size.height;
      if (newHeight != childHeight) {
        childHeight = newHeight;
      }
    }
  }

  final previousDialogTint = activeDialogTint.value;
  activeDialogTint.value = tint;
  try {
    return await showGeneralDialog<T>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, _) {
        return StatefulBuilder(
          builder: (context, setState) {
            final mediaQuery = MediaQuery.of(context);
            final screenHeight = mediaQuery.size.height;
            final keyboardHeight = mediaQuery.viewInsets.bottom;
            final isKeyboardOpen = keyboardHeight > 0;
            double getMinOffset() {
              if (childHeight == 0) return double.negativeInfinity;
              return screenHeight / 2 - keyboardHeight - childHeight / 2 - 30;
            }

            WidgetsBinding.instance.addPostFrameCallback((_) {
              measureChild();
              if (!isKeyboardOpen && offset != .zero) {
                setState(() {
                  offset = .zero;
                });
              }
            });

            return Stack(
              children: [
                AnimatedBuilder(
                  animation: animation,
                  builder: (_, _) {
                    return BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: 5 * animation.value,
                        sigmaY: 5 * animation.value,
                      ),
                      child: Container(
                        color: Colors.black.withValues(
                          alpha: 0.3 * animation.value,
                        ),
                      ),
                    );
                  },
                ),

                ModalBarrier(
                  dismissible: barrierDismissible,
                  color: Colors.transparent,
                  onDismiss: () {
                    Navigator.pop(context);
                  },
                ),

                Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOutCubic,
                    transform: Matrix4.translationValues(0, offset.dy, 0),
                    child: GestureDetector(
                      onVerticalDragUpdate: (details) {
                        if (!isKeyboardOpen) return;

                        setState(() {
                          if (offset.dy < getMinOffset() || offset.dy > 0) {
                            offset += Offset(0, details.delta.dy * 0.15);
                          } else {
                            offset += Offset(0, details.delta.dy);
                          }
                        });
                      },

                      onVerticalDragEnd: (_) {
                        if (!isKeyboardOpen) return;

                        final minOffset = getMinOffset();
                        setState(() {
                          if (offset.dy < minOffset) {
                            offset = Offset(0, minOffset);
                          } else if (offset.dy > 0) {
                            offset = .zero;
                          }
                        });
                      },

                      child: SlideTransition(
                        position:
                            Tween<Offset>(
                              begin: const Offset(0, 1),
                              end: Offset.zero,
                            ).animate(
                              CurvedAnimation(
                                parent: animation,
                                curve: Curves.easeInOutCubic,
                              ),
                            ),
                        child: FadeTransition(
                          opacity: animation,
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              layersManager.backgroundChangeNotifier,
                              currentSongNotifier,
                              pageBackgroundColor.valueNotifier,
                              panelColor.valueNotifier,
                              mainPageThemeNotifier,
                              ?tint,
                            ]),
                            builder: (context, _) {
                              return Material(
                                key: childKey,
                                shape: SmoothRectangleBorder(
                                  smoothness: 1,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                color: firstLaunch
                                    ? null
                                    : Color.alphaBlend(
                                        colorManager.getSpecificBgColor(),
                                        _dialogBaseColor(tint),
                                      ),
                                clipBehavior: Clip.antiAliasWithSaveLayer,
                                child: MediaQuery.removePadding(
                                  context: context,
                                  removeLeft: true,
                                  removeRight: true,
                                  removeTop: true,
                                  removeBottom: true,
                                  child: child,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  } finally {
    activeDialogTint.value = previousDialogTint;
  }
}

ValueNotifier<bool> vibrationOnNoitifier = ValueNotifier(true);
void tryVibrate() {
  if (vibrationOnNoitifier.value) {
    HapticFeedback.heavyImpact();
  }
}

/// A softer tick for a list that is being rearranged: the pickup and the drop
/// should be felt without the weight of a button press.
void tryVibrateLight() {
  if (vibrationOnNoitifier.value) {
    HapticFeedback.lightImpact();
  }
}

/// Shows [text] in full, scrollable; tapping anywhere (the text, the pane or
/// the barrier) closes it. Uses the app's animated dialog so it matches the
/// theme (a blurred backdrop, for instance, on the vivid themes).
Future<void> showFullTextDialog(
  BuildContext context,
  String title,
  String text,
) {
  return showAnimationDialog<void>(
    context: context,
    child: SizedBox(
      // 90% of the screen keeps a gap on both sides, so this reads as a card
      // rather than a full-width sheet. Capped on wide screens.
      width: (MediaQuery.sizeOf(context).width * 0.9)
          .clamp(0.0, 720.0)
          .toDouble(),
      child: GestureDetector(
        onTap: () => Navigator.pop(context),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(
                    cleanRichText(text),
                    style: const TextStyle(height: 1.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Adds or removes an album/artist from favourites, on the server for a source
/// that can star a whole album or artist, and in the local store otherwise.
Future<void> toggleEntityFavorite(ArtistAlbumBase entity) async {
  final target = !entity.starredNotifier.value;

  if (isNotStreamSource) {
    final favorites = entity.isArtist
        ? localArtistFavorites
        : localAlbumFavorites;
    if (target) {
      favorites.add(entity.name);
    } else {
      favorites.remove(entity.name);
    }
    setting.save();
    entity.starredNotifier.value = target;
    return;
  }

  final id = entity.sourceId;
  if (id == null || streamClient?.supportsEntityFavorites != true) {
    showCenterMessage(getAppLocalizations().favoriteFailed, duration: 2000);
    return;
  }

  final ok = await streamClient!.setStarred(id, target);
  if (!ok) {
    showCenterMessage(getAppLocalizations().favoriteFailed, duration: 2000);
    return;
  }
  entity.starredNotifier.value = target;
  entity.starredAt = target ? DateTime.now() : null;
}

/// Feedback for a gesture that changed what something does (a long press that
/// switches a button to its other action, say). Deliberately not behind
/// [vibrationOnNoitifier]: that setting is about incidental taps, and without
/// this the user cannot tell the gesture was recognised.
void vibrateGestureFeedback() {
  HapticFeedback.mediumImpact();
}

class MenuItem {
  final IconData? iconData;
  final String? text;
  final void Function()? callback;
  final bool isDivider;

  MenuItem({this.iconData, this.text, this.callback, this.isDivider = false});
}

void showContextMenu(
  BuildContext context,
  List<MenuItem> items,
  Offset globalPosition,
) {
  if (Platform.isIOS) {
    final RenderBox? renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      final Size size = renderBox.size;
      final Offset position = renderBox.localToGlobal(Offset.zero);

      NativeMenu.showForIOS(items, position, size);
    }
    return;
  }

  if (Platform.isMacOS) {
    NativeMenu.show(items);
    return;
  }

  Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, _, _) {
        bool first = true;

        // stack is important to position, I don't know why
        return Stack(
          children: [
            LayoutBuilder(
              builder: (context, _) {
                WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
                  if (first) {
                    first = false;
                    return;
                  }
                  Navigator.of(context).pop();
                });
                return CustomSingleChildLayout(
                  delegate: MenuPositionDelegate(
                    globalPosition,
                    MediaQuery.of(context).size,
                  ),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      layersManager.backgroundChangeNotifier,
                      currentSongNotifier,
                    ]),
                    builder: (context, value) {
                      return Material(
                        color: Color.alphaBlend(
                          colorManager.getSpecificMenuColor(),
                          colorManager.getSpecificBgBaseColor(),
                        ),
                        elevation: 6.0,
                        shape: SmoothRectangleBorder(
                          smoothness: 1,
                          borderRadius: .circular(8),
                        ),

                        child: IntrinsicWidth(
                          child: Padding(
                            padding: const EdgeInsets.all(6.0),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: items.map((item) {
                                if (item.isDivider) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 4,
                                    ),
                                    child: MyDivider(
                                      color: dividerColor,
                                      height: 1,
                                    ),
                                  );
                                }
                                return InkWell(
                                  mouseCursor: SystemMouseCursors.click,
                                  onTap: () {
                                    Navigator.of(context).pop();
                                    item.callback?.call();
                                  },
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: Platform.isAndroid ? 8 : 5,
                                    ),
                                    child: Row(
                                      children: [
                                        if (item.iconData != null) ...[
                                          Icon(
                                            item.iconData,
                                            size: 18,
                                            color: colorManager
                                                .getSpecificIconColor(),
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Text(
                                          item.text!,
                                          style: .new(
                                            color: colorManager
                                                .getSpecificTextColor(),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        );
      },
    ),
  );
}

class MenuPositionDelegate extends SingleChildLayoutDelegate {
  final Offset position;
  final Size screenSize;

  MenuPositionDelegate(this.position, this.screenSize);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    double x = position.dx;
    double y = position.dy;

    if (x + childSize.width > screenSize.width) {
      x -= childSize.width;
    }
    if (y + childSize.height > screenSize.height) {
      y -= childSize.height;
    }

    return Offset(x.clamp(0, screenSize.width), y.clamp(0, screenSize.height));
  }

  @override
  bool shouldRelayout(covariant SingleChildLayoutDelegate oldDelegate) => true;
}

class NativeMenu {
  static const _channel = MethodChannel('com.meidlinger.lain.menu');

  static final Map<IconData, Uint8List> _iconMap = {};

  static Future<void> init() async {
    await _channel.invokeMethod('initNativeMenu');
  }

  static Future<void> initIcons() async {
    await _iconToPng(Icons.vertical_align_top_rounded);
    await _iconToPng(Icons.play_arrow_rounded);
    await _iconToPng(Icons.navigate_next_rounded);
    await _iconToPng(Icons.playlist_add_rounded);
    await _iconToPng(Icons.add_rounded);
    await _iconToPng(Icons.people);
    await _iconToPng(Icons.album_rounded);
    await _iconToPng(Icons.info_outline_rounded);
    await _iconToPng(Icons.edit_rounded);
    await _iconToPng(Icons.delete_rounded);
    await _iconToPng(Icons.navigate_next_rounded);
    await _iconToPng(Icons.close_rounded);
    await _iconToPng(Icons.reorder_rounded);
    await _iconToPng(Icons.delete);
  }

  static Future<void> _iconToPng(IconData icon) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: 96,
          color: Colors.black,
        ),
      ),
    );

    painter.layout();
    painter.paint(canvas, Offset.zero);

    final image = await recorder.endRecording().toImage(
      painter.width.ceil(),
      painter.height.ceil(),
    );

    final data = await image.toByteData(format: ui.ImageByteFormat.png);

    final result = data!.buffer.asUint8List();
    _iconMap[icon] = result;
  }

  static Future<void> show(List<MenuItem> items) async {
    final menuData = items.map((item) {
      return {
        'text': item.text,
        'isDivider': item.isDivider,
        'iconBytes': item.iconData != null ? _iconMap[item.iconData] : null,
      };
    }).toList();

    _channel.setMethodCallHandler((call) async {
      if (call.method == "onMenuItemSelected") {
        final int index = call.arguments;
        items[index].callback?.call();
      }
    });

    await _channel.invokeMethod('showNativeMenu', {'items': menuData});
  }

  static Future<void> showForIOS(
    List<MenuItem> items,
    Offset position,
    Size size,
  ) async {
    final menuData = items.map((item) {
      return {
        'text': item.text,
        'isDivider': item.isDivider,
        'iconBytes': item.iconData != null ? _iconMap[item.iconData] : null,
      };
    }).toList();

    _channel.setMethodCallHandler((call) async {
      if (call.method == "onMenuItemSelected") {
        final int index = call.arguments;
        items[index].callback?.call();
      }
    });

    await _channel.invokeMethod('showNativeMenu', {
      'items': menuData,
      'x': position.dx,
      'y': position.dy,
      'width': size.width,
      'height': size.height,
    });
  }
}

Future<void> showPremiumDialog(BuildContext context) async {
  final l10n = AppLocalizations.of(context);

  await showAnimationDialog(
    context: context,
    child: Builder(
      builder: (context) {
        return SizedBox(
          width: 300,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: ListenableBuilder(
              listenable: Listenable.merge([
                buttonColor.valueNotifier,
                lyricsPageForegroundColor.valueNotifier,
                lyricsPageButtonColor.valueNotifier,
              ]),
              builder: (context, _) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.premiumFeatures,
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                        color: colorManager.getSpecificTextColor(),
                      ),
                    ),

                    const SizedBox(height: 16),

                    Text(
                      l10n.premiumRequiredMessage,
                      style: TextStyle(
                        fontSize: 15,
                        color: colorManager.getSpecificTextColor(),
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      l10n.premiumUnlockHint,
                      style: TextStyle(
                        fontSize: 15,
                        color: colorManager.getSpecificTextColor(),
                      ),
                    ),

                    const SizedBox(height: 24),

                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colorManager
                              .getSpecificButtonColor(),
                          foregroundColor: colorManager.getSpecificTextColor(),
                        ),
                        child: Text(l10n.confirm),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

Widget _optionItem({
  required String text,
  required Icon leading,
  required Function() onTap,
}) {
  return ActionMenuTile(
    icon: leading.icon ?? Icons.circle_outlined,
    label: text,
    onTap: onTap,
  );
}

/// Queues [song] to play right after the current one, and says so when
/// [message] is given. An empty queue has nothing to follow, so the song simply
/// starts; a song that is already the current one cannot be moved and is left
/// alone, message included.
void playSongNext(MyAudioMetadata song, [String? message]) {
  if (playQueue.isEmpty) {
    audioHandler.singlePlay(song);
  } else if (!audioHandler.insert2Next(song)) {
    return;
  }
  audioHandler.saveAllStates();

  if (message != null) {
    showCenterMessage(message);
  }
}

/// The values offered by the song options' copy button.
List<(String, String)> _songCopyEntries(
  MyAudioMetadata song,
  AppLocalizations l10n,
) {
  final entries = <(String, String)>[
    (l10n.title, getTitle(song)),
    (l10n.fileName, _songFileName(song)),
    (l10n.artist, getArtist(song)),
    (l10n.album, getAlbum(song)),
  ];
  if (isLocalLibrary) {
    final path = song.path;
    if (path != null && path.isNotEmpty) {
      entries.add((l10n.filePath, path));
    }
  }
  // A streamed song has no local path; its id or stream URL is not a value a
  // listener copies, so only the tag-derived values are offered.
  return entries;
}

/// `artist - title.ext`, using the real extension of a local file and the
/// format the server reports when there is no path.
String _songFileName(MyAudioMetadata song) {
  var ext = '';
  final path = song.path;
  if (isLocalLibrary && path != null) {
    ext = p.extension(path);
  }
  if (ext.isEmpty) {
    final format = song.format?.trim().toLowerCase() ?? '';
    if (format.isNotEmpty && !format.contains('/')) {
      ext = format.startsWith('.') ? format : '.$format';
    }
  }
  return '${getArtist(song)} - ${getTitle(song)}$ext';
}

/// The quick-copy sheet opened from the song options' copy button.
void showSongCopySheet(BuildContext context, MyAudioMetadata song) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    builder: (context) {
      final l10n = AppLocalizations.of(context);
      final textColor = colorManager.getSpecificTextColor();
      final entries = _songCopyEntries(song, l10n);
      return MySheet(
        height: 420,
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.copyText,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: iconColor.value),
                    tooltip: l10n.close,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            MyDivider(color: dividerColor, thickness: 0.5, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 20),
                children: [
                  for (final entry in entries)
                    ListTile(
                      title: Text(
                        entry.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: textColor),
                      ),
                      subtitle: Text(
                        entry.$1,
                        style: TextStyle(
                          fontSize: 12,
                          color: textColor.withAlpha(150),
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: iconColor.value,
                      ),
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: entry.$2));
                        if (context.mounted) {
                          Navigator.pop(context);
                          showCenterMessage(l10n.copied);
                        }
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Opens the information for [song]: editable for a local file, read-only for
/// a streamed one that has no file to write.
Future<void> showSongInformation(
  BuildContext context,
  MyAudioMetadata song, {
  ValueListenable<Color?>? backdropTint,
}) async {
  enterMainPagePalette();
  try {
    await showAnimationDialog(
      context: context,
      backdropTint: backdropTint,
      child: EditMetadata(song: song, readOnly: !isLocalLibrary),
    );
  } finally {
    leaveMainPagePalette();
  }
}

void showSongOptions({
  required BuildContext context,
  required MyAudioMetadata song,
  void Function()? moveToTop,
  bool includeGoToArtist = false,
  String? excludedArtist,
  bool includeGoToAlbum = false,
  bool includeEdit = false,

  /// Offers "view the cache" for a streamed song; a local one has none.
  bool includeCacheInfo = false,
  Playlist? playlist,
  bool useDialog = false,
}) {
  final l10n = AppLocalizations.of(context);
  // Captured here: the sheet's own context cannot see the page it belongs to.
  final backdropTint = surfaceTintOf(context);

  final options = Builder(
    builder: (context) {
      return ActionMenuSheet(
        title: getTitle(song),
        onClose: () => Navigator.pop(context),
        info: SongMenuInfo(
          song: song,
          onCopy: () {
            final pageContext = Navigator.of(
              context,
              rootNavigator: true,
            ).context;
            Navigator.pop(context);
            showSongCopySheet(pageContext, song);
          },
        ),
        actions: [
          if (moveToTop != null)
            _optionItem(
              leading: Icon(Icons.vertical_align_top_rounded),
              text: l10n.move2Top,
              onTap: () {
                Navigator.pop(context);
                moveToTop.call();
              },
            ),

          _optionItem(
            leading: Icon(Icons.play_arrow_rounded),
            text: l10n.playNow,
            onTap: () {
              Navigator.pop(context);
              audioHandler.singlePlay(song);
              audioHandler.saveAllStates();
            },
          ),

          _optionItem(
            leading: Icon(Icons.navigate_next_rounded),
            text: l10n.playNext,
            onTap: () {
              // Read the wording before the sheet goes away, then report
              // the result on the page underneath.
              final message = AppLocalizations.of(context).added2Next;
              Navigator.pop(context);
              playSongNext(song, message);
            },
          ),

          _optionItem(
            leading: Icon(Icons.playlist_add_rounded),
            text: l10n.add2Queue,
            onTap: () {
              Navigator.pop(context);
              if (playQueue.isEmpty) {
                audioHandler.singlePlay(song);
              } else {
                audioHandler.add2Last(song);
              }
              audioHandler.saveAllStates();
            },
          ),

          if (isStreamSource || sourceType == .webdav)
            _optionItem(
              leading: Icon(Icons.download_rounded),
              text: l10n.download,
              onTap: () {
                Navigator.pop(context);
                downloadManager.startDownload(song);
              },
            ),

          _optionItem(
            leading: Icon(Icons.add_rounded),
            text: l10n.add2Playlist,
            onTap: () {
              Navigator.pop(context);
              if (context.mounted) {
                showAddPlaylistDialog(context, [song]);
              }
            },
          ),

          _optionItem(
            leading: Icon(Icons.visibility_off_outlined),
            text: l10n.hide,
            onTap: () async {
              Navigator.pop(context);
              await library.hideSongs([song]);
              showCenterMessage(l10n.songsHidden(1));
            },
          ),

          if (includeGoToArtist)
            _optionItem(
              leading: Icon(Icons.people),
              text: l10n.go2Artist,
              onTap: () {
                Navigator.pop(context);
                goToArtist(song, context, excludedArtist: excludedArtist);
              },
            ),

          if (includeGoToAlbum)
            _optionItem(
              leading: Icon(Icons.album_rounded),
              text: l10n.go2Album,
              onTap: () {
                Navigator.pop(context);
                goToAlbum(song, context: context);
              },
            ),

          // Same visibility rule as the comment button on the lyrics
          // page: the feature is on and a server can be asked.
          if (commentSwitchNotifier.value && activeCommentServer != null)
            _optionItem(
              leading: Icon(Icons.forum_outlined),
              text: l10n.viewComments,
              onTap: () {
                Navigator.pop(context);
                Navigator.push(context, CommentPageView.route(song));
              },
            ),

          if (includeCacheInfo && (isStreamSource || sourceType == .webdav))
            _optionItem(
              leading: Icon(Icons.offline_pin_outlined),
              text: l10n.viewCache,
              onTap: () {
                Navigator.pop(context);
                showSongCacheDialog(context, song);
              },
            ),

          _optionItem(
            leading: Icon(Icons.info_outline_rounded),
            text: l10n.songInfo,
            onTap: () {
              final pageContext = Navigator.of(
                context,
                rootNavigator: true,
              ).context;
              Navigator.pop(context);
              showSongInformation(
                pageContext,
                song,
                backdropTint: backdropTint,
              );
            },
          ),

          if (isLocalLibrary) ...[
            _optionItem(
              leading: Icon(Icons.drive_file_move_rounded),
              text: l10n.organizeFile,
              onTap: () {
                final pageContext = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                Navigator.pop(context);
                Navigator.of(pageContext).push(
                  settingsPageRoute<void>(
                    () => LibraryOrganizePage(songs: [song]),
                  ),
                );
              },
            ),
            _optionItem(
              leading: Icon(Icons.folder_open_rounded),
              text: l10n.showInFolder,
              onTap: () async {
                final pageContext = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                Navigator.pop(context);
                final opened = await localSongActions.showInFolder(song);
                if (!opened && pageContext.mounted) {
                  showCenterMessage(l10n.showInFolderFailed);
                }
              },
            ),
            _optionItem(
              leading: Icon(Icons.playlist_remove_rounded),
              text: l10n.removeFromLibrary,
              onTap: () async {
                final pageContext = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                Navigator.pop(context);
                if (!pageContext.mounted) {
                  return;
                }
                final confirmed = await showConfirmDialog(
                  pageContext,
                  l10n.removeFromLibraryConfirm,
                );
                if (!confirmed) {
                  return;
                }
                await localSongActions.removeFromLibrary(song);
                showCenterMessage(l10n.removedFromLibrary);
              },
            ),
            _optionItem(
              leading: Icon(Icons.delete_forever_rounded),
              text: l10n.deleteFile,
              onTap: () async {
                final pageContext = Navigator.of(
                  context,
                  rootNavigator: true,
                ).context;
                Navigator.pop(context);
                if (!pageContext.mounted) {
                  return;
                }
                final confirmed = await showConfirmDialog(
                  pageContext,
                  l10n.deleteFileConfirm,
                );
                if (!confirmed) {
                  return;
                }
                try {
                  await localSongActions.deleteFile(song);
                  showCenterMessage(l10n.fileDeleted);
                } catch (e) {
                  showCenterMessage('${l10n.operationFailed}: $e');
                }
              },
            ),
          ],

          if (playlist != null)
            _optionItem(
              leading: Icon(Icons.delete_rounded),
              text: l10n.delete,
              onTap: () async {
                Navigator.pop(context);
                if (await showConfirmDialog(context, l10n.delete)) {
                  playlist.remove([song]);
                }
              },
            ),
        ],
      );
    },
  );

  if (useDialog || !isMobile) {
    final screenWidth = MediaQuery.widthOf(context);
    final width = screenWidth - 40 > 380 ? 380.0 : screenWidth - 40;
    showAnimationDialog(
      context: context,
      child: SizedBox(
        width: width,
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: options,
      ),
    );
  } else {
    showActionMenuSheet(context, options);
  }
}

void showPlayQueueItemOptions(
  BuildContext context,
  MyAudioMetadata song, {
  required void Function() playNextCallback,
  required void Function() removeCallback,
}) {
  final l10n = AppLocalizations.of(context);
  final backdropTint = surfaceTintOf(context);
  showAnimationDialog(
    context: context,
    child: SizedBox(
      width: 300,
      child: ListenableBuilder(
        listenable: Listenable.merge([lyricsPageForegroundColor.valueNotifier]),
        builder: (context, _) {
          final iconColor = colorManager.getSpecificIconColor();
          final textColor = colorManager.getSpecificTextColor();

          return Column(
            mainAxisSize: .min,
            children: [
              SizedBox(height: 10),

              ListTile(
                leading: Icon(Icons.play_arrow_rounded, color: iconColor),
                title: Text(l10n.playNow, style: .new(color: textColor)),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));

                  final index = playQueue.indexOf(song);
                  if (index == audioHandler.currentIndex) {
                    audioHandler.play();
                  } else {
                    audioHandler.currentIndex = index;
                    await audioHandler.load();
                    audioHandler.play();
                  }
                },
              ),
              ListTile(
                leading: Icon(Icons.navigate_next_rounded, color: iconColor),
                title: Text(l10n.playNext, style: .new(color: textColor)),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));

                  playNextCallback.call();
                },
              ),
              ListTile(
                leading: Icon(Icons.playlist_add_rounded, color: iconColor),
                title: Text(l10n.add2Playlist, style: .new(color: textColor)),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));

                  if (context.mounted) {
                    showAddPlaylistDialog(context, [song]);
                  }
                },
              ),

              ListTile(
                leading: Icon(Icons.info_outline_rounded, color: iconColor),
                title: Text(l10n.songInfo, style: .new(color: textColor)),
                onTap: () async {
                  final pageContext = Navigator.of(
                    context,
                    rootNavigator: true,
                  ).context;
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));
                  if (pageContext.mounted) {
                    showSongInformation(
                      pageContext,
                      song,
                      backdropTint: backdropTint,
                    );
                  }
                },
              ),

              ListTile(
                leading: Icon(Icons.close_rounded, color: iconColor),
                title: Text(l10n.remove, style: .new(color: textColor)),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));

                  removeCallback.call();
                },
              ),
              SizedBox(height: 10),
            ],
          );
        },
      ),
    ),
  );
}

void showSongListOptions(BuildContext context, List<MyAudioMetadata> songList) {
  final l10n = AppLocalizations.of(context);
  showAnimationDialog(
    context: context,
    child: SizedBox(
      width: 300,
      child: Builder(
        builder: (context) {
          return Column(
            mainAxisSize: .min,
            children: [
              SizedBox(height: 10),

              ListTile(
                leading: Icon(Icons.play_arrow_rounded),
                title: Text(l10n.playAll),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));
                  audioHandler.setPlayQueue(songList, 0);
                },
              ),
              ListTile(
                leading: ImageIcon(shuffleImage),
                title: Text(l10n.shuffle),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));

                  audioHandler.setPlayQueue(songList, 1);
                },
              ),

              ListTile(
                leading: ImageIcon(selectImage),
                title: Text(l10n.select),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));
                  if (context.mounted) {
                    Navigator.of(context).push(
                      ZoomPageRoute(
                        builder: (_) => SelectableSongListPage(
                          songList: songList,
                          reorderable: false,
                          isSelectedNotifierMap: Map.fromEntries(
                            songList.map(
                              (e) => MapEntry(e, ValueNotifier(false)),
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                },
              ),

              SizedBox(height: 10),
            ],
          );
        },
      ),
    ),
  );
}

void showArtistsAlbumsOptions(BuildContext context, bool isArtist) {
  final l10n = AppLocalizations.of(context);
  showAnimationDialog(
    context: context,
    child: SizedBox(
      width: 300,
      child: Builder(
        builder: (context) {
          final isAscending = artistAlbumManager.getIsAscendingNotifier(
            isArtist,
          );
          return Column(
            mainAxisSize: .min,
            children: [
              SizedBox(height: 10),

              ListTile(
                leading: ImageIcon(sequenceImage),
                title: Text(
                  isAscending.value ? l10n.descending : l10n.ascending,
                ),
                onTap: () async {
                  Navigator.pop(context);
                  await Future.delayed(Duration(milliseconds: 250));

                  isAscending.value = !isAscending.value;
                },
              ),

              SizedBox(height: 10),
            ],
          );
        },
      ),
    ),
  );
}

Future<String?> _selectArtist(
  BuildContext context,
  List<String> artists, {
  String? excludedArtist,
}) async {
  artists.removeWhere((e) => e == excludedArtist);
  if (artists.isEmpty) {
    return null;
  }
  if (artists.length == 1 && excludedArtist == null) {
    return artists.first;
  }

  return showAnimationDialog(
    context: context,
    child: SizedBox(
      width: 300,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: artists.length,
          itemBuilder: (context, index) {
            String name = artists[index];
            final artist = artistAlbumManager.artistMap[name];

            return InkWell(
              mouseCursor: SystemMouseCursors.click,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Row(
                  children: [
                    SizedBox(width: 10),
                    CoverArtWidget(
                      size: 50,
                      borderRadius: 5,
                      picture: artist?.picture,
                      fallbackPicture: artist?.albumCoverPicture,
                    ),
                    SizedBox(width: 10),
                    Text(name, style: .new(overflow: .ellipsis)),
                  ],
                ),
              ),
              onTap: () {
                Navigator.pop(context, name);
              },
            );
          },
        ),
      ),
    ),
  );
}

void goToArtist(
  MyAudioMetadata song,
  BuildContext context, {
  String? excludedArtist,
}) async {
  Artist? artist;
  final artistName = await _selectArtist(
    context,
    getArtists(getArtist(song)),
    excludedArtist: excludedArtist,
  );
  artist = artistAlbumManager.artistMap[artistName];
  if (artist == null) {
    return;
  }

  if (viewModeNotifier.value == .bigPicture) {
    globalNavigatorKey.currentState?.push(
      ZoomPageRoute(
        builder: (context) {
          return BigSingleArtistPanel(artist: artist!);
        },
      ),
    );
  } else {
    // The artist's page opens directly, on top of whatever is showing, so going
    // back returns there exactly (playlist, home, all songs) - no intermediate
    // list, and no page left behind.
    showCenterLoading();
    await Future.delayed(Duration(milliseconds: 250));
    removeCenterLoading();
    pushArtistDetail(artist);
  }
}

void goToAlbum(MyAudioMetadata song, {BuildContext? context}) async {
  await Future.delayed(Duration(milliseconds: 250));

  Album? album;
  album = artistAlbumManager.albumOf(song);
  if (album == null) {
    showCenterMessage('Get album failed');
    return;
  }

  if (viewModeNotifier.value == .bigPicture) {
    showCenterLoading();
    final baseColor = await computeColor(album.picture);
    if (!context!.mounted) {
      return;
    }
    removeCenterLoading();

    Navigator.of(context).push(
      ZoomPageRoute(
        builder: (context) {
          return BigSingleAlbumPanel(album: album!, baseColor: baseColor);
        },
      ),
    );
    return;
  }

  // The album's page opens directly, on top of whatever is showing; see
  // goToArtist.
  showCenterLoading();
  removeCenterLoading();
  pushAlbumDetail(album);
}

/// The cover colour a dialog card paints itself from: the surface it was
/// opened from on a vivid theme, the app-wide cover colour otherwise.
Color _dialogBaseColor(ValueListenable<Color?>? tint) {
  final coverTint = tint?.value;
  if (mainPageThemeNotifier.value == .vivid && coverTint != null) {
    return coverTint;
  }
  return colorManager.getSpecificBgBaseColor();
}
