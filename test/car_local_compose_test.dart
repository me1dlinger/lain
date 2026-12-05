import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/car_display.dart';

void main() {
  test('the default local layout keeps the lyric + translation line', () {
    final lines = composeCarLinesForLocalSource(
      config: defaultCarDisplayConfig(),
      classic: true,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      lyric: 'original',
      translation: 'translation',
      lyricsEnabled: true,
      lyricOnPrimaryLine: true,
    );
    expect(lines, ['original translation', 'Artist - Song', 'Album']);
  });

  test('the default local layout falls back to the title without lyrics', () {
    final lines = composeCarLinesForLocalSource(
      config: defaultCarDisplayConfig(),
      classic: true,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      lyric: 'original',
      translation: '',
      lyricsEnabled: false,
      lyricOnPrimaryLine: true,
    );
    expect(lines, ['Song', 'Artist', 'Album']);
  });

  test('a configured local layout is composed exactly as configured', () {
    final config = defaultCarDisplayConfig()
      ..lineCount = 2
      ..lines[0].tokens = [CarDisplayToken.artist, CarDisplayToken.title]
      ..lines[0].separator = '/'
      ..lines[1].tokens = [
        CarDisplayToken.lyricOriginal,
        CarDisplayToken.lyricTranslation,
      ];
    final lines = composeCarLinesForLocalSource(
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
    expect(lines, ['Artist / Song', 'original - translation']);
  });
}
