import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/car_broadcast_settings.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/offline_setting.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/emby_client.dart';
import 'package:lain/base/services/feiniu_client.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/song_list.dart';
import 'package:lain/base/services/keyboard.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/navidrome_client.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/system_ui_service.dart';
import 'package:lain/base/services/taskbar_service.dart';
import 'package:lain/base/utils/media_query.dart';
import 'package:lain/base/utils/source_type.dart';
import 'package:lain/base/widgets/server_manager.dart';
import 'package:lain/base/widgets/manage_music_folders.dart';
import 'package:lain/big_picture_view/big_picture_view.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/landscape_view/landscape_view.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/layer/settings_layer.dart';
import 'package:lain/mini_view/mini_view.dart';
import 'package:lain/portrait_view/portrait_view.dart';

class ViewEntry extends StatefulWidget {
  const ViewEntry({super.key});

  @override
  State<StatefulWidget> createState() => _ViewEntryState();
}

class _ViewEntryState extends State<ViewEntry> with WidgetsBindingObserver {
  // Bumped to rebuild the PopScope, so it keeps handling the back gesture.
  int keyValue = 0;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addObserver(this);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (Platform.isIOS) {
        if (!firstLaunch) {
          await Future.delayed(Duration(milliseconds: 500));
          await NativeMenu.init();
        }
        await NativeMenu.initIcons();
      } else if (Platform.isMacOS) {
        await NativeMenu.initIcons();
      } else if (Platform.isWindows) {
        setupTaskbar();
      }
    });
  }

  @override
  void dispose() {
    if (Platform.isAndroid) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (Platform.isAndroid) {
      if (state == .resumed) {
        applySystemUiMode(forceApply: true);
        // rebuild PopScope to allow it to handle pop
        setState(() {
          keyValue++;
        });
      } else if (isTV && state == .paused) {
        audioHandler.pause();
      }
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        unawaited(playbackJournal.flush());
      }
      if (state == AppLifecycleState.detached) {
        logger.markCleanExit();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isAndroid) {
      return view();
    }
    return PopScope(
      canPop: false,
      key: ValueKey(keyValue),
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || isTyping || isTV) {
          return;
        }

        // Leaving selection is the first step back: the list stays where it is,
        // and only a second back leaves the page.
        final exitSelection = songListSelectionExit.value;
        if (exitSelection != null) {
          exitSelection();
          return;
        }

        // 1) A detail page (album, artist, playlist, folder) is open: go back to
        //    the list it was opened from. This never reaches the exit flow.
        if (await layersManager.popDetail(currentRootLabel.value)) {
          return;
        }

        // 2) A route pushed inside the settings navigator (a category page, the
        //    server list, the report) goes back one level. Checked with our own
        //    counter: the layer navigator always has an extra blank Android
        //    page, so canPop() is true even on the settings root.
        if (currentRootLabel.value == 'settings' && hasSettingsPushedPage) {
          settingsKey.currentState?.pop();
          return;
        }

        // 3) A root page other than home (the hub switches root layers): go back
        //    to the page we came from. On home itself "back" means leaving the
        //    app, never stepping back into whatever page was open before.
        if (currentRootLabel.value != 'home' && layersManager.popRootLayer()) {
          return;
        }

        // 4) A page other than home that could not be popped: fall back to
        //    home rather than leaving, so a stuck stack cannot trap the user.
        if (currentRootLabel.value != 'home') {
          layersManager.switchRootLayer('home');
          return;
        }

        // 5) On home itself there is nothing left to go back to: leave the app
        //    straight away, with no "tap again" prompt.
        SystemNavigator.pop();
      },
      child: view(),
    );
  }

  Widget view() {
    if (firstLaunch) {
      return firstLaunchView();
    }
    return ValueListenableBuilder(
      valueListenable: viewModeNotifier,
      builder: (context, viewMode, child) {
        if (viewMode == .mini) {
          return MiniView();
        }
        if (viewMode == .bigPicture) {
          applyWideLayoutSystemUiMode();

          if (immersiveWideLayoutNotifier.value) {
            return BigPictureView();
          }
          SystemChrome.setSystemUIOverlayStyle(
            const SystemUiOverlayStyle(
              statusBarIconBrightness: Brightness.light,
            ),
          );
          return SafeArea(child: BigPictureView());
        }
        if (isTooNarrow(context)) {
          applySystemUiMode(mode: .manual);
          return PortraitView();
        }
        // immersiveSticky：上滑临时显示的系统栏是透明浮层、不派发 insets
        // 变化也会自动隐藏，全面屏手势可正常完成；immersive 被唤出后会常驻
        applyWideLayoutSystemUiMode();

        if (immersiveWideLayoutNotifier.value) {
          return LandscapeView();
        }
        SystemChrome.setSystemUIOverlayStyle(
          const SystemUiOverlayStyle(statusBarIconBrightness: Brightness.light),
        );
        return SafeArea(child: LandscapeView());
      },
    );
  }

  Widget firstLaunchView() {
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 650),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 650;

              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.only(
                      left: 20,
                      right: 20,
                      top: MediaQuery.of(context).padding.top == 0
                          ? 20
                          : MediaQuery.of(context).padding.top,
                      bottom: 20,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        Center(
                          child: Text(
                            l10n.chooseMusicSource,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 24,
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),

                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 30),
                    sliver: SliverGrid(
                      delegate: SliverChildListDelegate([
                        _buildSourceCard(
                          thisSourceType: .local,
                          color: iconColor.value,
                        ),
                        _buildSourceCard(
                          thisSourceType: .webdav,
                          color: iconColor.value,
                        ),
                        _buildSourceCard(thisSourceType: .navidrome),
                        _buildSourceCard(thisSourceType: .emby),
                        _buildSourceCard(thisSourceType: .feiniu),
                      ]),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: isCompact ? 2 : 4,
                        mainAxisSpacing: 5,
                        crossAxisSpacing: 5,
                      ),
                    ),
                  ),

                  const SliverToBoxAdapter(child: SizedBox(height: 10)),

                  if (sourceType != .local) ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 30),
                      sliver: SliverToBoxAdapter(
                        child: Card(
                          child: ListTile(
                            leading: Image(
                              image: getSourceTypeImage(sourceType),
                              width: 28,
                              height: 28,
                            ),
                            title: Text(l10n.servers),
                            subtitle: Text(
                              config.serversOf(sourceType).isEmpty
                                  ? l10n.addServer
                                  : config
                                        .serversOf(sourceType)
                                        .map((server) => server.name)
                                        .join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 16,
                            ),
                            onTap: () => globalNavigatorKey.currentState?.push(
                              applePageRoute<void>(
                                () => const ServerListPage(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 10)),
                  ],

                  if (isNotStreamSource) ...[
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 30),
                      sliver: SliverToBoxAdapter(
                        child: Card(
                          child: ManageMusicFolders(key: ValueKey(sourceType)),
                        ),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 10)),
                  ],

                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 30),
                    sliver: SliverToBoxAdapter(
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          mouseCursor: SystemMouseCursors.click,
                          onTap: () async {
                            if (isStreamSource &&
                                streamClient == null &&
                                !await showConfirmDialog(
                                  context,
                                  "${getSourceTypeDisplayName(l10n, sourceType)} ${l10n.notConnected}",
                                )) {
                              return;
                            }
                            setState(() {
                              firstLaunch = false;
                            });

                            if (Platform.isIOS) {
                              WidgetsBinding.instance.addPostFrameCallback((
                                _,
                              ) async {
                                await NativeMenu.init();
                              });
                            }

                            config.save();
                            await Loader.firstSync();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                            child: Center(child: Text(l10n.getStart)),
                          ),
                        ),
                      ),
                    ),
                  ),

                  SliverToBoxAdapter(child: SizedBox(height: 40)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSourceCard({required SourceType thisSourceType, Color? color}) {
    return AspectRatio(
      aspectRatio: 1,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: () async {
            if (offlineModeNotifier.value && thisSourceType != .local) {
              showCenterMessage(
                AppLocalizations.of(context).offlineModeBlocked,
              );
              return;
            }
            final existing = config.serversOf(thisSourceType);
            if (existing.isNotEmpty) {
              // Reuse the server already configured for this kind: it probes its
              // addresses and connects to the one that answers.
              await config.activateServer(existing.first);
            } else {
              sourceType = thisSourceType;
              isStreamSource =
                  sourceType == .navidrome ||
                  sourceType == .emby ||
                  sourceType == .feiniu;
              isNotStreamSource = !isStreamSource;
              applyCarBroadcastForSource(sourceType);
              streamClient = null;
              config.activeServerId = null;
              await config.save();
            }
            library = Library();
            if (isNotStreamSource) {
              await library.initFolders();
            }
            if (mounted) {
              setState(() {});
            }
          },
          child: Stack(
            children: [
              Transform.scale(
                scale: 0.6,
                child: Center(
                  child: Column(
                    children: [
                      Expanded(
                        child: Image(
                          image: getSourceTypeImage(thisSourceType),
                          color: color,
                        ),
                      ),
                      Text(
                        getSourceTypeDisplayName(
                          AppLocalizations.of(context),
                          thisSourceType,
                        ),
                        style: .new(fontSize: 22),
                      ),
                    ],
                  ),
                ),
              ),

              if (sourceType == thisSourceType)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Icon(Icons.check_circle, color: Colors.black),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
