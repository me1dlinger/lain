import 'package:material_ui/material_ui.dart';

/// How a local track's cover is handed to the head unit.
///
/// The cover and the lyric/info broadcast share one media item. A bitmap is
/// decoded by audio_service before the item reaches the session, so publishing
/// one on every lyric line can block the info updates that must stay realtime;
/// these variants let the receiver choose between an inline bitmap, a URI it
/// fetches itself, or a bitmap only at the start of the track.
enum LocalCoverMode {
  /// The adaptive bitmap only.
  bitmap,

  /// The adaptive bitmap plus the URIs below.
  bitmapUri,

  /// No bitmap: content:// (or file://) URI only; the receiver fetches it.
  uri,

  /// No bitmap: the phone's LAN relay URL only. This is the sidecar shape -
  /// cover transfer is independent of the metadata stream.
  relay,

  /// Bitmap + URI on the track's first item, then URI only on lyric updates.
  once,
}

final localCoverModeNotifier = ValueNotifier<LocalCoverMode>(
  LocalCoverMode.bitmapUri,
);

LocalCoverMode localCoverModeFromName(Object? name) =>
    LocalCoverMode.values.asNameMap()['$name'] ?? LocalCoverMode.bitmapUri;
