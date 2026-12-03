import 'package:flutter/foundation.dart';

/// One reading of what the media session is publishing, collected for the car
/// protocol check page.
///
/// Plain data: the page shows it, and the same text can be copied into a bug
/// report. Nothing here is guessed from the player - every field is either a
/// value the app itself published (item, publish counters) or a route flag it
/// already tracks for the broadcast behaviour.
@immutable
class CarSessionSnapshot {
  const CarSessionSnapshot({
    required this.playing,
    required this.processingState,
    required this.title,
    required this.artist,
    required this.album,
    required this.lyric,
    required this.hasArtwork,
    required this.artworkCachePath,
    required this.artworkUri,
    required this.queueIndex,
    required this.queueLength,
    required this.classicRoute,
    required this.classicForced,
    required this.classicPublisher,
    required this.publishCount,
    required this.dedupedCount,
    required this.lastPublishKind,
    required this.lastPublishAt,
    required this.announceCount,
    required this.lastAnnounceAt,
    required this.lastAnnounceReason,
  });

  /// What the session reports right now.
  final bool playing;
  final String processingState;

  /// The item currently published to the session.
  final String title;
  final String artist;
  final String album;
  final String lyric;
  final bool hasArtwork;
  final String? artworkCachePath;
  final String? artworkUri;

  final int queueIndex;
  final int queueLength;

  /// Route classification used by the broadcast behaviour.
  final bool classicRoute;
  final bool classicForced;
  final bool classicPublisher;

  /// Publishing diagnostics from the broadcast gate.
  final int publishCount;
  final int dedupedCount;
  final String? lastPublishKind;
  final DateTime? lastPublishAt;

  /// Head-unit rebind announcements (the pause/play transition that makes a
  /// stuck unit re-read the session).
  final int announceCount;
  final DateTime? lastAnnounceAt;
  final String? lastAnnounceReason;

  /// Whether the item carries artwork at all.
  String get artworkText {
    if (!hasArtwork) {
      return 'none';
    }
    final path = artworkCachePath;
    if (path != null && path.isNotEmpty) {
      return 'bitmap';
    }
    return artworkUri == null || artworkUri!.isEmpty ? 'none' : 'uri';
  }

  /// A stable text form, used by "copy diagnostics".
  String describe() {
    String time(DateTime? value) => value == null
        ? '-'
        : '${value.toIso8601String().substring(11, 19)}'
              '${value.millisecondsSinceEpoch}';
    return [
      'route: classicRoute=$classicRoute forced=$classicForced '
          'publisher=${classicPublisher ? 'classic' : 'adaptive'}',
      'session: playing=$playing processing=$processingState '
          'queue=$queueIndex/$queueLength',
      'item: title="${title.trim()}" artist="${artist.trim()}" '
          'album="${album.trim()}" lyric="${lyric.trim()}"',
      'art: $artworkText cache=${artworkCachePath ?? '-'} '
          'uri=${artworkUri ?? '-'}',
      'publish: count=$publishCount deduped=$dedupedCount '
          'last=${lastPublishKind ?? '-'} at=${time(lastPublishAt)}',
      'announce: count=$announceCount reason=${lastAnnounceReason ?? '-'} '
          'at=${time(lastAnnounceAt)}',
    ].join('\n');
  }
}
