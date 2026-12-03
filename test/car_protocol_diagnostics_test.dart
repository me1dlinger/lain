import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/car_protocol_diagnostics.dart';

void main() {
  CarSessionSnapshot snapshot({
    bool hasArtwork = false,
    String? artworkCachePath,
    String? artworkUri,
    int publishCount = 0,
    int dedupedCount = 0,
  }) {
    return CarSessionSnapshot(
      playing: true,
      processingState: 'ready',
      title: 'Track',
      artist: 'Artist',
      album: 'Album',
      lyric: 'line',
      hasArtwork: hasArtwork,
      artworkCachePath: artworkCachePath,
      artworkUri: artworkUri,
      queueIndex: 1,
      queueLength: 10,
      classicRoute: true,
      classicForced: false,
      classicPublisher: true,
      publishCount: publishCount,
      dedupedCount: dedupedCount,
      lastPublishKind: 'track',
      lastPublishAt: DateTime(2026, 1, 1, 12, 0, 0),
      announceCount: 2,
      lastAnnounceAt: DateTime(2026, 1, 1, 12, 0, 1),
      lastAnnounceReason: 'play',
    );
  }

  test('describe reports the route, the item and the counters', () {
    final text = snapshot(publishCount: 4, dedupedCount: 2).describe();
    expect(text, contains('publisher=classic'));
    expect(text, contains('playing=true processing=ready queue=1/10'));
    expect(text, contains('title="Track"'));
    expect(text, contains('count=4 deduped=2 last=track'));
    expect(text, contains('announce: count=2 reason=play'));
  });

  test('artworkText names the shape that is actually published', () {
    expect(snapshot().artworkText, 'none');
    expect(
      snapshot(hasArtwork: true, artworkCachePath: '/tmp/cover.jpg').artworkText,
      'bitmap',
    );
    expect(
      snapshot(hasArtwork: true, artworkUri: 'content://cover').artworkText,
      'uri',
    );
  });
}
