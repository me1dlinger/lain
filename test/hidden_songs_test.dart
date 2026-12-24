import 'dart:convert';
import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/source_type.dart';

void main() {
  late Directory support;
  final sourceTypeWas = sourceType;
  final serverWas = config.activeServerId;
  var serverCounter = 0;

  setUpAll(() async {
    support = await Directory.systemTemp.createTemp('lain_hidden_test');
    appSupportDir = support;
  });

  final streamWas = isStreamSource;
  final notStreamWas = isNotStreamSource;

  setUp(() {
    sourceType = SourceType.navidrome;
    config.activeServerId = 'server-${++serverCounter}';
    isStreamSource = true;
    isNotStreamSource = false;
  });

  tearDownAll(() async {
    sourceType = sourceTypeWas;
    config.activeServerId = serverWas;
    isStreamSource = streamWas;
    isNotStreamSource = notStreamWas;
    await support.delete(recursive: true);
  });

  MyAudioMetadata song(String id, String title) => MyAudioMetadata(
    AudioMetadata(title: title, artist: 'Artist', album: 'Album'),
    id: id,
  );

  String hiddenPath() =>
      '${support.path}/navidrome/${config.activeServerId}/hidden_songs.json';

  test('hidden ids are kept per library scope and survive a restart', () async {
    final file = File(hiddenPath());
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'version': 1,
        'ids': ['hidden-1'],
      }),
    );

    final library = Library();
    expect(library.isHiddenSong('hidden-1'), true);
    expect(library.isHiddenSong('other'), false);
  });

  test(
    'hiding removes a song from the library and restoring brings it back',
    () async {
      final library = Library();
      final first = song('a', 'First');
      final second = song('b', 'Second');
      library.songList.addAll([first, second]);
      library.id2Song.addAll({'a': first, 'b': second});

      await library.hideSongs([first]);
      expect(library.isHiddenSong('a'), true);
      expect(library.songList.any((item) => item.id == 'a'), false);
      expect(library.id2Song.containsKey('a'), false);
      expect(library.hiddenSongList.single.id, 'a');
      final saved = jsonDecode(await File(hiddenPath()).readAsString());
      expect(saved['ids'], ['a']);

      await library.restoreHiddenSongs([first]);
      expect(library.isHiddenSong('a'), false);
      expect(library.songList.any((item) => item.id == 'a'), true);
      expect(library.id2Song['a'], same(first));
      expect(library.hiddenSongList, isEmpty);
    },
  );
}
