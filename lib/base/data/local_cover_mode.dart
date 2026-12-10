import 'package:material_ui/material_ui.dart';

/// How a local track's cover is handed to the head unit.
///
/// Research into the Android Bluetooth stack (AOSP `AvrcpCoverArtService` /
/// `CoverArt`) and real car behaviour shaped these modes:
///
/// * Classic Bluetooth cover art travels as a **bitmap inside the media-session
///   metadata**. The phone's AVRCP target re-encodes it to a 200x200 JPEG and
///   pushes it to the unit over BIP/OBEX; the unit cannot fetch an arbitrary URL.
///   So the bitmap is the mechanism that actually works, and it is present in
///   **every** mode (it is also what the phone's notification/lock-screen art
///   needs on every lyric update).
/// * The metadata crosses a 1 MB binder buffer. A multi-megabyte original cover
///   decoded at full resolution can overflow it and silently drop the artwork,
///   so the default publishes a small adaptive JPEG, never the original.
/// * Some phone stacks (notably Xiaomi HyperOS) misbehave when an **art URI** is
///   set in the metadata for a local file - the cover drops or Bluetooth even
///   disconnects. The bitmap-only modes therefore publish **no URI at all**;
///   the URI-carrying modes exist only as alternatives to switch-test on a unit
///   that reads a URI (smart-link / Android Auto style).
///
/// The modes differ only in the bitmap size and the extra URI published next to
/// it; the lyric/info publish shape is identical across all of them.
enum LocalCoverMode {
  /// Adaptive broadcast JPEG (<=512 px, <=150 KiB) as the session bitmap only.
  /// No URI. The default and the safest shape for a classic-Bluetooth car.
  bitmap,

  /// A 200x200 JPEG only - exactly the thumbnail the AVRCP target re-encodes to,
  /// and the smallest binder payload. For a unit that rejects a larger image.
  tiny,

  /// The bitmap plus a content:// (FileProvider) URI and a thumbnail hint, for a
  /// stack that reads DISPLAY_ICON_URI instead of the bitmap.
  content,

  /// The bitmap plus this phone's LAN relay HTTP URL, for a smart-link car app
  /// that fetches the artwork itself.
  relay,

  /// The bitmap plus every URI at once (content + relay + file). A catch-all to
  /// switch-test when nothing else shows.
  full,

  /// The original cover file as the bitmap, no downscale and no URI. Reproduces
  /// the historical shape for comparison; a large original may overflow the
  /// binder buffer, so this is a diagnostic, not the default.
  original,
}

final localCoverModeNotifier = ValueNotifier<LocalCoverMode>(
  LocalCoverMode.bitmap,
);

/// Longest side of the bitmap this mode publishes. 0 means "the original file".
int localCoverBitmapSide(LocalCoverMode mode) => switch (mode) {
  LocalCoverMode.tiny => 200,
  LocalCoverMode.original => 0,
  _ => 512,
};

/// Whether the mode publishes a content:// URI next to the bitmap.
bool localCoverWantsContentUri(LocalCoverMode mode) =>
    mode == LocalCoverMode.content || mode == LocalCoverMode.full;

/// Whether the mode publishes the LAN relay HTTP URL next to the bitmap.
bool localCoverWantsRelayUri(LocalCoverMode mode) =>
    mode == LocalCoverMode.relay || mode == LocalCoverMode.full;

/// Whether the mode publishes the cover file's own file:// URI.
bool localCoverWantsFileUri(LocalCoverMode mode) => mode == LocalCoverMode.full;

/// Reads a persisted mode, migrating the names used by earlier builds so an
/// existing install keeps a sensible shape instead of falling back blindly.
LocalCoverMode localCoverModeFromName(Object? name) {
  const migrated = <String, LocalCoverMode>{
    'legacyFile': LocalCoverMode.full,
    'bitmapUri': LocalCoverMode.content,
    'bitmapRelay': LocalCoverMode.relay,
    'bitmapSmall': LocalCoverMode.tiny,
  };
  final key = '$name';
  return LocalCoverMode.values.asNameMap()[key] ??
      migrated[key] ??
      LocalCoverMode.bitmap;
}