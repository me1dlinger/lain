import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/scrape_server.dart';
import 'package:lain/base/data/setting.dart';

/// Master switch of the external scrape service. On by default: the service
/// is optional infrastructure, and when it is unset or unreachable the caller
/// falls back to the built-in sources, so an untouched switch costs nothing.
final scrapeSwitchNotifier = ValueNotifier<bool>(true);

/// The configured scrape servers, in the order they were added.
final scrapeServers = <ScrapeServer>[];

/// Id of the server the scrape path asks, or null when none is selected.
final scrapeActiveServerIdNotifier = ValueNotifier<String?>(null);

/// Whether the stored settings have been read into the notifiers above.
///
/// Until they have, every assignment is just `Setting.load()` putting a
/// default or a read value in place; writing the file then would overwrite it
/// with a half-filled snapshot. `Setting.load()` turns this on at its end.
bool scrapeSettingsLoaded = false;

bool _saveScheduled = false;

/// Writes the settings once the current microtask queue drains, so a burst of
/// changes - a switch flipped twice, a page assigning a few settings - costs a
/// single whole-file write instead of one per assignment.
///
/// The last value wins: the file is built from the notifiers when the write
/// happens, not from the values at the time each change was reported.
void _scheduleScrapeSave() {
  if (!scrapeSettingsLoaded || _saveScheduled) {
    return;
  }
  _saveScheduled = true;
  scheduleMicrotask(() {
    _saveScheduled = false;
    if (scrapeSettingsLoaded) {
      setting.save();
    }
  });
}

/// Turns on automatic saving of the two notifiers.
///
/// Called by `Setting.load()` once the stored values are in place: a listener
/// registered earlier would fire for every value it puts in place and write
/// the file before it has been read.
void watchScrapeSettings() {
  if (scrapeSettingsLoaded) {
    return;
  }
  scrapeSettingsLoaded = true;
  scrapeSwitchNotifier.addListener(_scheduleScrapeSave);
  scrapeActiveServerIdNotifier.addListener(_scheduleScrapeSave);
}

/// The server the scrape path asks.
///
/// Falls back to the only server there is when the stored id is missing or
/// names a server that has since been deleted, so a list of one does not need
/// to be selected by hand.
ScrapeServer? get activeScrapeServer {
  final id = scrapeActiveServerIdNotifier.value;
  if (id != null) {
    for (final server in scrapeServers) {
      if (server.id == id) {
        return server;
      }
    }
  }
  if (scrapeServers.length == 1) {
    return scrapeServers.first;
  }
  return null;
}

/// Records that [baseUrl] answered [server], so the next request asks it first
/// and a move between home and away does not probe both addresses.
void markScrapeServerAlive(ScrapeServer server, String baseUrl) {
  final url = baseUrl.trim();
  if (url.isEmpty) {
    return;
  }
  server.lastGoodUrl = url;
  setting.save();
}

/// Adds [server], or replaces the stored one with the same id, keeping its
/// place in the list. Selects it when [activate] is set.
Future<void> upsertScrapeServer(
  ScrapeServer server, {
  bool activate = true,
}) async {
  final index = scrapeServers.indexWhere((e) => e.id == server.id);
  if (index < 0) {
    scrapeServers.add(server);
  } else {
    scrapeServers[index] = server;
  }
  if (activate) {
    scrapeActiveServerIdNotifier.value = server.id;
  }
  setting.save();
  await Future<void>.value();
}

/// Removes the server with [id]. When that was the active one, the first of
/// the remaining servers takes over, or nothing does when none is left.
Future<void> deleteScrapeServer(String id) async {
  scrapeServers.removeWhere((e) => e.id == id);
  if (scrapeActiveServerIdNotifier.value == id) {
    scrapeActiveServerIdNotifier.value = scrapeServers.isEmpty
        ? null
        : scrapeServers.first.id;
  }
  setting.save();
  await Future<void>.value();
}
