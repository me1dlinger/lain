import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/playlist_portability.dart';

MyAudioMetadata song(
  String id, {
  String? title,
  String? artist,
  String? album,
  String? path,
}) {
  return MyAudioMetadata(
    AudioMetadata(title: title ?? id, artist: artist, album: album),
    id: id,
    path: path ?? 'test-$id',
  );
}

void main() {
  setUpAll(() {
    appSupportDir = Directory.systemTemp.createTempSync('lain_playlist_test');
  });

  test('a local line keeps its path and a stream line does not', () {
    final item = song(
      'a',
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      path: '/music/a.flac',
    );
    expect(
      playlistLineFor(item, includePath: true),
      'Song\tArtist\tAlbum\t/music/a.flac',
    );
    expect(playlistLineFor(item, includePath: false), 'Song\tArtist\tAlbum');
  });

  test('title, artist and album match across separators and case', () {
    final local = song(
      'local',
      title: 'song',
      artist: 'Artist B / Artist A',
      album: 'album',
    );
    final entries = parsePlaylistText(
      '$playlistFileMagic\nSong\tArtist A, Artist B\tAlbum',
    );
    final matched = matchPlaylistEntries(entries, [local]);
    expect(matched.single.id, 'local');
  });

  test('a path still wins when the tags no longer match', () {
    final local = song('local', title: 'Renamed', path: '/music/a.flac');
    final entries = parsePlaylistText(
      '$playlistFileMagic\nOld Title\tSomeone\tSome Album\t/music/a.flac',
    );
    final matched = matchPlaylistEntries(entries, [local]);
    expect(matched.single.id, 'local');
  });

  test('a legacy path file matches by file name', () {
    final local = song('local', path: '/other/device/a.flac');
    final entries = parsePlaylistText('/music/a.flac\n/music/missing.flac');
    final matched = matchPlaylistEntries(entries, [local]);
    expect(matched.single.id, 'local');
  });

  test('a unique title still matches when artist and album differ', () {
    final local = song(
      'local',
      title: 'Only One',
      artist: 'Local Artist',
      album: 'Local Album',
    );
    final entries = parsePlaylistText(
      '$playlistFileMagic\nOnly One\tServer Artist\tServer Album',
    );
    final matched = matchPlaylistEntries(entries, [local]);
    expect(matched.single.id, 'local');
  });

  test('a title shared by several local songs is not guessed', () {
    final first = song('a', title: 'Same', artist: 'A', album: 'One');
    final second = song('b', title: 'Same', artist: 'B', album: 'Two');
    final entries = parsePlaylistText(
      '$playlistFileMagic\nSame\tUnknown Artist\tUnknown Album',
    );
    expect(matchPlaylistEntries(entries, [first, second]), isEmpty);
  });

  test('the same song appearing twice is added once', () {
    final local = song('local', title: 'Song', artist: 'Artist', album: 'Album');
    final entries = parsePlaylistText(
      '$playlistFileMagic\n'
      'Song\tArtist\tAlbum\n'
      'Song\tArtist\tAlbum',
    );
    expect(matchPlaylistEntries(entries, [local]).length, 1);
  });

  test('tabs and line breaks inside a tag do not split a row', () {
    final item = song(
      'local',
      title: 'Title\twith tab',
      artist: 'Artist\nwith break',
      album: 'Album',
    );
    final line = playlistLineFor(item, includePath: false);
    expect(line.split('\t').length, 3);
  });
}
