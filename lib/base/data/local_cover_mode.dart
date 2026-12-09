import 'package:material_ui/material_ui.dart';

/// How a local track's cover is handed to the head unit.
///
/// Every variant keeps the adaptive bitmap in the item: that is what the phone's
/// notification/lock-screen art needs on every lyric update, and omitting it is
/// what made some earlier modes lose the phone cover. The variants differ only
/// in the extra URI published for a head unit that does not use the bitmap.
enum LocalCoverMode {
  /// The historical shape: the bitmap plus the cover file's own file:// URI.
  legacyFile,

  /// The adaptive bitmap only.
  bitmap,

  /// The adaptive bitmap plus a content:// (or file://) URI and the relay URL.
  bitmapUri,

  /// The adaptive bitmap plus the LAN relay URL as the item's art URI. A car
  /// app that reads artUri/icon URI can fetch the cover itself; the bitmap
  /// keeps the phone's notification correct.
  bitmapRelay,

  /// The adaptive bitmap made at 256 px only; for a unit that rejects a larger
  /// AVRCP image.
  bitmapSmall,
}

final localCoverModeNotifier = ValueNotifier<LocalCoverMode>(
  LocalCoverMode.bitmapUri,
);

LocalCoverMode localCoverModeFromName(Object? name) =>
    LocalCoverMode.values.asNameMap()['$name'] ?? LocalCoverMode.bitmapUri;
