import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/car_display.dart';

void main() {
  List<String> localLines({required CarDisplayConfig config}) {
    return composeCarLinesForLocalSource(
      config: config,
      classic: true,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      lyric: 'original',
      translation: 'translation',
      lyricsEnabled: true,
      lyricOnPrimaryLine: true,
    );
  }

  test('the local broadcast is the upstream fixed shape', () {
    expect(localLines(config: defaultCarDisplayConfig()), [
      'original translation',
      'Artist - Song',
      'Album',
    ]);
  });

  test('a configured layout is ignored for a local track', () {
    final config = defaultCarDisplayConfig()
      ..lineCount = 2
      ..lines[0].tokens = [CarDisplayToken.artist, CarDisplayToken.title]
      ..lines[0].separator = '/'
      ..lines[1].tokens = [
        CarDisplayToken.lyricOriginal,
        CarDisplayToken.lyricTranslation,
      ];
    expect(localLines(config: config), [
      'original translation',
      'Artist - Song',
      'Album',
    ]);
  });

  test('a local line without a lyric falls back to the title and artist', () {
    final lines = composeCarLinesForLocalSource(
      config: defaultCarDisplayConfig(),
      classic: true,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      lyric: '',
      translation: '',
      lyricsEnabled: false,
      lyricOnPrimaryLine: true,
    );
    expect(lines, ['Song', 'Artist', 'Album']);
  });
}
