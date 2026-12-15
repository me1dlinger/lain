import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/setting.dart';

/// Master switch of the cover service. On by default: a cover service is
/// purely additive - when none is configured or reachable the app falls back
/// to the cover it already has, so there is nothing to lose by leaving it on.
final coverSwitchNotifier = ValueNotifier<bool>(true);

/// The configured cover servers, in the order they were added.
final coverServers = <CoverServer>[];

/// Id of the server lookups and uploads go to, or null when none is selected.
final coverActiveServerIdNotifier = ValueNotifier<String?>(null);

/// Whether the stored settings have been read into the notifiers above.
///
/// Until they have, every assignment is just `Setting.load()` putting a
/// default or a read value in place; writing the file then would overwrite it
/// with a half-filled snapshot. `Setting.load()` turns this on at its end.
bool coverSettingsLoaded = false;

bool _saveScheduled = false;

/// Writes the settings once the current microtask queue drains, so a burst of
/// changes - a switch flipped twice, a page assigning a few settings - costs a
/// single whole-file write instead of one per assignment.
///
/// The last value wins: the file is built from the notifiers when the write
/// happens, not from the values at the time each change was reported.
void _scheduleCoverSave() {
  if (!coverSettingsLoaded || _saveScheduled) {
    return;
  }
  _saveScheduled = true;
  scheduleMicrotask(() {
    _saveScheduled = false;
    if (coverSettingsLoaded) {
      setting.save();
    }
  });
}

/// Turns on automatic saving of the two notifiers.
///
/// Called by `Setting.load()` once the stored values are in place: a listener
/// registered earlier would fire for every value it puts in place and write
/// the file before it has been read.
void watchCoverSettings() {
  if (coverSettingsLoaded) {
    return;
  }
  coverSettingsLoaded = true;
  coverSwitchNotifier.addListener(_scheduleCoverSave);
  coverActiveServerIdNotifier.addListener(_scheduleCoverSave);
}

/// The server lookups and uploads go to.
///
/// Falls back to the only server there is when the stored id is missing or
/// names a server that has since been deleted, so a list of one does not need
/// to be selected by hand.
CoverServer? get activeCoverServer {
  final id = coverActiveServerIdNotifier.value;
  if (id != null) {
    for (final server in coverServers) {
      if (server.id == id) {
        return server;
      }
    }
  }
  if (coverServers.length == 1) {
    return coverServers.first;
  }
  return null;
}

/// Records that [baseUrl] answered [server], so the next request asks it first
/// and a move between home and away does not probe both addresses.
void markCoverServerAlive(CoverServer server, String baseUrl) {
  final url = baseUrl.trim();
  if (url.isEmpty) {
    return;
  }
  server.lastGoodUrl = url;
  setting.save();
}

/// Adds [server], or replaces the stored one with the same id, keeping its
/// place in the list. Selects it when [activate] is set.
Future<void> upsertCoverServer(
  CoverServer server, {
  bool activate = true,
}) async {
  final index = coverServers.indexWhere((e) => e.id == server.id);
  if (index < 0) {
    coverServers.add(server);
  } else {
    coverServers[index] = server;
  }
  if (activate) {
    coverActiveServerIdNotifier.value = server.id;
  }
  setting.save();
  await Future<void>.value();
}

/// Removes the server with [id]. When that was the active one, the first of
/// the remaining servers takes over, or nothing does when none is left.
Future<void> deleteCoverServer(String id) async {
  coverServers.removeWhere((e) => e.id == id);
  if (coverActiveServerIdNotifier.value == id) {
    coverActiveServerIdNotifier.value = coverServers.isEmpty
        ? null
        : coverServers.first.id;
  }
  setting.save();
  await Future<void>.value();
}
