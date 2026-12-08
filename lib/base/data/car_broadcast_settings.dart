import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/car_display.dart';
import 'package:lain/base/data/local_cover_mode.dart';

/// One source type's car-broadcast configuration.
///
/// The settings page edits the notifiers; a change is captured into the entry
/// of the source that is active. Switching the active source loads that source's
/// entry back into the notifiers, so a local library can broadcast covers while
/// an online source keeps its own choice (and vice versa).
class CarBroadcastSettings {
  CarDisplayConfig display;
  bool cover;
  bool lyrics;
  LocalCoverMode localCover;

  CarBroadcastSettings({
    CarDisplayConfig? display,
    this.cover = true,
    this.lyrics = false,
    this.localCover = LocalCoverMode.bitmapUri,
  }) : display = display ?? defaultCarDisplayConfig();

  CarBroadcastSettings copy() => CarBroadcastSettings(
    display: display.copy(),
    cover: cover,
    lyrics: lyrics,
    localCover: localCover,
  );

  Map<String, Object?> toJson() => {
    'display': display.toJson(),
    'cover': cover,
    'lyrics': lyrics,
    'localCover': localCover.name,
  };

  static CarBroadcastSettings fromJson(Object? raw) {
    if (raw is! Map) {
      return CarBroadcastSettings();
    }
    return CarBroadcastSettings(
      display: CarDisplayConfig.fromJson(raw['display']),
      cover: raw['cover'] as bool? ?? true,
      lyrics: raw['lyrics'] as bool? ?? false,
      localCover: localCoverModeFromName(raw['localCover']),
    );
  }
}

/// Settings per source type. Entries are created lazily from the legacy
/// single-source values; every source starts with the same defaults so an
/// existing install keeps its current behaviour until the user changes one.
final Map<SourceType, CarBroadcastSettings> carBroadcastBySource = {};

bool _applyingCarBroadcast = false;

CarBroadcastSettings carBroadcastSettingsFor(SourceType type) =>
    carBroadcastBySource.putIfAbsent(type, () => CarBroadcastSettings());

/// Makes [type]'s configuration the active one.
void applyCarBroadcastForSource(SourceType type) {
  final settings = carBroadcastSettingsFor(type);
  _applyingCarBroadcast = true;
  try {
    carDisplayConfigNotifier.value = settings.display.copy();
    broadcastCoverNotifier.value = settings.cover;
    controlCenterLyricsNotifier.value = settings.lyrics;
    localCoverModeNotifier.value = settings.localCover;
  } finally {
    _applyingCarBroadcast = false;
  }
}

/// Records the active notifiers into [type]'s entry. Called before a save so
/// the page's edits belong to the source that is active right now.
void captureCarBroadcastForSource(SourceType type) {
  if (_applyingCarBroadcast) {
    return;
  }
  carBroadcastBySource[type] = CarBroadcastSettings(
    display: carDisplayConfigNotifier.value.copy(),
    cover: broadcastCoverNotifier.value,
    lyrics: controlCenterLyricsNotifier.value,
    localCover: localCoverModeNotifier.value,
  );
}

Map<String, Object?> carBroadcastToJson() => {
  for (final entry in carBroadcastBySource.entries)
    entry.key.name: entry.value.toJson(),
};

/// Loads the per-source map. A source missing from it (an older settings file
/// or a newly supported source) inherits the legacy single-source values that
/// the caller already put into the notifiers.
void loadCarBroadcastFromJson(Object? raw) {
  final legacy = CarBroadcastSettings(
    display: carDisplayConfigNotifier.value.copy(),
    cover: broadcastCoverNotifier.value,
    lyrics: controlCenterLyricsNotifier.value,
    localCover: localCoverModeNotifier.value,
  );
  carBroadcastBySource.clear();
  if (raw is Map) {
    for (final entry in raw.entries) {
      final type = SourceType.values.asNameMap()['${entry.key}'];
      if (type != null) {
        carBroadcastBySource[type] = CarBroadcastSettings.fromJson(entry.value);
      }
    }
  }
  for (final type in SourceType.values) {
    carBroadcastBySource.putIfAbsent(type, () => legacy.copy());
  }
}
