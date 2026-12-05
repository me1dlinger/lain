import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/library.dart';

void main() {
  setUpAll(() {
    appSupportDir = Directory.systemTemp.createTempSync('lain_test');
  });

  test('a file whose tags cannot be read still becomes a song', () {
    final dir = Directory.systemTemp.createTempSync('placeholder');
    final file = File('${dir.path}/Artist - Song Name.mp3')
      ..writeAsBytesSync(List<int>.filled(128, 0));
    final modified = DateTime(2026, 1, 2, 3, 4, 5);
    final song = localPlaceholderSong(file.path, modified);
    expect(song, isNotNull);
    expect(song!.id, file.path);
    expect(song.path, file.path);
    expect(song.title, 'Artist - Song Name');
    expect(song.modified, modified);
    expect(song.size, 128);
    expect(song.duration, isNull);
  });

  test('a missing or empty file is not invented', () {
    final dir = Directory.systemTemp.createTempSync('placeholder-empty');
    final empty = File('${dir.path}/empty.flac')..writeAsBytesSync([]);
    expect(localPlaceholderSong(empty.path, DateTime.now()), isNull);
    expect(
      localPlaceholderSong('${dir.path}/missing.mp3', DateTime.now()),
      isNull,
    );
  });
}
