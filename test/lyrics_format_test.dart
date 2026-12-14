import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric.dart';

void main() {
  test('empty and untimed text is plain', () {
    expect(detectLyricsFormat(''), LyricsFormat.plain);
    expect(detectLyricsFormat('just some prose'), LyricsFormat.plain);
  });

  test('line timestamps are LRC', () {
    expect(
      detectLyricsFormat('[00:01.00]first line\n[00:05.00]second line'),
      LyricsFormat.lrc,
    );
  });

  test('two or more timestamps on a line is Enhanced LRC', () {
    expect(
      detectLyricsFormat(
        '[00:01.000]<00:01.000>Hel<00:01.500>lo\n[00:05.000]next',
      ),
      LyricsFormat.enhancedLrc,
    );
    expect(
      detectLyricsFormat('[00:01.000][00:01.000]你[00:01.300]好'),
      LyricsFormat.enhancedLrc,
    );
  });

  test('a TTML document is detected regardless of prefix or declaration', () {
    expect(
      detectLyricsFormat('<?xml version="1.0"?><tt xmlns="x"><body/></tt>'),
      LyricsFormat.ttml,
    );
    expect(
      detectLyricsFormat('<tt:tt xmlns:tt="x"><tt:body/></tt:tt>'),
      LyricsFormat.ttml,
    );
  });

  test('a range suffix on the timestamp still reads as LRC', () {
    expect(
      detectLyricsFormat(
        '[00:00.00-1] 作词 : Beni Single\n[00:00.00-1] 作曲 : Beni Single',
      ),
      LyricsFormat.lrc,
    );
    expect(
      detectLyricsFormat('[00:01.00-1]Hel<00:01.50-1>lo'),
      LyricsFormat.enhancedLrc,
    );
  });
}
