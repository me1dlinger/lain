import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/romaji_server.dart';
import 'package:lain/base/data/setting.dart';

/// Master switch of the external romaji service. On by default: the service
/// is optional infrastructure, and while it is unset or unreachable the caller
/// falls back to the built-in engine, so an untouched switch costs nothing.
final romajiSwitchNotifier = ValueNotifier<bool>(true);

/// The configured romaji servers, in the order they were added.
final romajiServers = <RomajiServer>[];

/// Id of the server the romaji path asks, or null when none is selected.
final romajiActiveServerIdNotifier = ValueNotifier<String?>(null);

/// Whether the stored settings have been read into the notifiers above.
///
/// Until they have, every assignment is just `Setting.load()` putting a
/// default or a read value in place; writing the file then would overwrite it
/// with a half-filled snapshot. `Setting.load()` turns this on at its end.
bool romajiSettingsLoaded = false;

bool _saveScheduled = false;

/// Writes the settings once the current microtask queue drains, so a burst of
/// changes - a switch flipped twice, a page assigning a few settings - costs a
/// single whole-file write instead of one per assignment.
///
/// The last value wins: the file is built from the notifiers when the write
/// happens, not from the values at the time each change was reported.
void _scheduleRomajiSave() {
  if (!romajiSettingsLoaded || _saveScheduled) {
    return;
  }
  _saveScheduled = true;
  scheduleMicrotask(() {
    _saveScheduled = false;
    if (romajiSettingsLoaded) {
      setting.save();
    }
  });
}

/// Turns on automatic saving of the two notifiers.
///
/// Called by `Setting.load()` once the stored values are in place: a listener
/// registered earlier would fire for every value it puts in place and write
/// the file before it has been read.
void watchRomajiSettings() {
  if (romajiSettingsLoaded) {
    return;
  }
  romajiSettingsLoaded = true;
  romajiSwitchNotifier.addListener(_scheduleRomajiSave);
  romajiActiveServerIdNotifier.addListener(_scheduleRomajiSave);
}

/// The server the romaji path asks.
///
/// Falls back to the only server there is when the stored id is missing or
/// names a server that has since been deleted, so a list of one does not need
/// to be selected by hand.
RomajiServer? get activeRomajiServer {
  final id = romajiActiveServerIdNotifier.value;
  if (id != null) {
    for (final server in romajiServers) {
      if (server.id == id) {
        return server;
      }
    }
  }
  if (romajiServers.length == 1) {
    return romajiServers.first;
  }
  return null;
}

/// Records that [baseUrl] answered [server], so the next request asks it first
/// and a move between home and away does not probe both addresses.
void markRomajiServerAlive(RomajiServer server, String baseUrl) {
  final url = baseUrl.trim();
  if (url.isEmpty) {
    return;
  }
  server.lastGoodUrl = url;
  setting.save();
}

/// Adds [server], or replaces the stored one with the same id, keeping its
/// place in the list. Selects it when [activate] is set.
Future<void> upsertRomajiServer(
  RomajiServer server, {
  bool activate = true,
}) async {
  final index = romajiServers.indexWhere((e) => e.id == server.id);
  if (index < 0) {
    romajiServers.add(server);
  } else {
    romajiServers[index] = server;
  }
  if (activate) {
    romajiActiveServerIdNotifier.value = server.id;
  }
  setting.save();
  await Future<void>.value();
}

/// Removes the server with [id]. When that was the active one, the first of
/// the remaining servers takes over, or nothing does when none is left.
Future<void> deleteRomajiServer(String id) async {
  romajiServers.removeWhere((e) => e.id == id);
  if (romajiActiveServerIdNotifier.value == id) {
    romajiActiveServerIdNotifier.value = romajiServers.isEmpty
        ? null
        : romajiServers.first.id;
  }
  setting.save();
  await Future<void>.value();
}
