import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/ttml_lyrics.dart';

void main() {
  test('local TTML sidecar replaces only the extension', () {
    expect(
      localTtmlSidecarPath('/music/Album/01 Song.flac'),
      '/music/Album/01 Song.ttml',
    );
    expect(localTtmlSidecarPath('/music/a.b.c.mp3'), '/music/a.b.c.ttml');
  });

  test('a path without an extension has no sidecar', () {
    expect(localTtmlSidecarPath(null), isNull);
    expect(localTtmlSidecarPath(''), isNull);
    expect(localTtmlSidecarPath('/music/song'), isNull);
  });
}
