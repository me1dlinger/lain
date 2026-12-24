import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/setting.dart';
import 'package:lain/base/data/ttml_server.dart';
import 'package:lain/base/data/offline_setting.dart';

/// The configured TTML lyric servers, in the order they were added.
///
/// A TTML server is optional: with none configured the app behaves exactly as
/// before and the "search TTML" entries explain that a server has to be added.
final ttmlServers = <TtmlServer>[];

/// Id of the server `搜索 TTML 歌词` asks, or null when none is selected.
final ttmlActiveServerIdNotifier = ValueNotifier<String?>(null);

/// Whether the TTML service is switched on.
///
/// Off means the app never asks the server, the same way the comment, cover,
/// scrape and romaji services behave; the entries that would search TTML are
/// hidden or explained instead.
final ttmlSwitchNotifier = ValueNotifier<bool>(true);

/// Whether the stored settings have been read into the notifiers above.
bool ttmlSettingsLoaded = false;

bool _saveScheduled = false;

void _scheduleTtmlSave() {
  if (!ttmlSettingsLoaded || _saveScheduled) {
    return;
  }
  _saveScheduled = true;
  scheduleMicrotask(() {
    _saveScheduled = false;
    if (ttmlSettingsLoaded) {
      setting.save();
    }
  });
}

/// Turns on automatic saving once `Setting.load()` has filled the list.
void watchTtmlSettings() {
  if (ttmlSettingsLoaded) {
    return;
  }
  ttmlSettingsLoaded = true;
  ttmlActiveServerIdNotifier.addListener(_scheduleTtmlSave);
  ttmlSwitchNotifier.addListener(_scheduleTtmlSave);
}

/// The server the lyric search uses, falling back to the only server there is.
TtmlServer? get activeTtmlServer {
  final id = ttmlActiveServerIdNotifier.value;
  if (id != null) {
    for (final server in ttmlServers) {
      if (server.id == id) {
        return server;
      }
    }
  }
  if (ttmlServers.length == 1) {
    return ttmlServers.first;
  }
  return null;
}

/// Whether a TTML search can run right now: the switch is on and a server is
/// configured.
bool get ttmlServiceAvailable =>
    !offlineModeNotifier.value &&
    ttmlSwitchNotifier.value &&
    activeTtmlServer != null;

void markTtmlServerAlive(TtmlServer server, String baseUrl) {
  final url = baseUrl.trim();
  if (url.isEmpty) {
    return;
  }
  server.lastGoodUrl = url;
  setting.save();
}

Future<void> upsertTtmlServer(TtmlServer server, {bool activate = true}) async {
  final index = ttmlServers.indexWhere((e) => e.id == server.id);
  if (index < 0) {
    ttmlServers.add(server);
  } else {
    ttmlServers[index] = server;
  }
  if (activate) {
    ttmlActiveServerIdNotifier.value = server.id;
  }
  setting.save();
  await Future<void>.value();
}

Future<void> deleteTtmlServer(String id) async {
  ttmlServers.removeWhere((e) => e.id == id);
  if (ttmlActiveServerIdNotifier.value == id) {
    ttmlActiveServerIdNotifier.value =
        ttmlServers.isEmpty ? null : ttmlServers.first.id;
  }
  setting.save();
  await Future<void>.value();
}
