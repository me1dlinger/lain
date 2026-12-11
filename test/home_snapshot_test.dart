import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/home_snapshot.dart';
import 'package:lain/base/data/home_snapshot_store.dart';
import 'package:lain/base/services/logger.dart';

HomeSongEntry song(
  String id, {
  String? coverId,
  String? title,
  int playCount = 0,
  DateTime? lastPlayed,
  int? duration,
}) => HomeSongEntry(
  id: id,
  coverId: coverId,
  title: title ?? 'Title $id',
  artist: 'Artist $id',
  album: 'Album $id',
  playCount: playCount,
  lastPlayed: lastPlayed,
  duration: duration,
);

HomeSnapshot snapshot({
  String fingerprint = 'navidrome|server-1|alice',
  int version = HomeSnapshot.formatVersion,
  DateTime? savedAt,
}) => HomeSnapshot(
  version: version,
  fingerprint: fingerprint,
  savedAt: savedAt ?? DateTime(2026, 12, 11, 10, 30),
  recentlyAdded: [song('a')],
  recentlyPlayed: [song('b', lastPlayed: DateTime(2026, 12, 10))],
  frequentlyPlayed: [song('c', playCount: 7)],
  rediscovery: [song('d', playCount: 3, lastPlayed: DateTime(2025, 1, 1))],
  randomSongs: [song('e')],
  albums: [
    HomeAlbumEntry(
      name: 'Album a',
      year: 2020,
      song: song('a', coverId: 'ca'),
    ),
  ],
  playlists: [
    HomePlaylistEntry(name: 'Mix', id: 'pl-1', count: 12, songs: [song('a')]),
  ],
  stats: const HomeStatsEntry(
    songCount: 1234,
    albumCount: 56,
    artistCount: 7,
    folderCount: 8,
    totalSize: 1024,
    totalDuration: 3600,
  ),
);

HomeSnapshot decode(Map<String, Object?> json) =>
    HomeSnapshot.fromJson(jsonDecode(jsonEncode(json)))!;

void main() {
  group('fingerprint', () {
    test('is built from source, server and account', () {
      expect(
        HomeSnapshot.fingerprintOf(
          sourceType: 'navidrome',
          serverIdentity: 'server-1',
          username: 'alice',
        ),
        'navidrome|server-1|alice',
      );
      expect(
        HomeSnapshot.fingerprintOf(
          sourceType: 'emby',
          serverIdentity: 'server-1',
          username: 'alice',
        ),
        isNot(
          HomeSnapshot.fingerprintOf(
            sourceType: 'navidrome',
            serverIdentity: 'server-1',
            username: 'alice',
          ),
        ),
      );
      expect(
        HomeSnapshot.fingerprintOf(
          sourceType: 'navidrome',
          serverIdentity: 'server-2',
          username: 'alice',
        ),
        isNot(
          HomeSnapshot.fingerprintOf(
            sourceType: 'navidrome',
            serverIdentity: 'server-1',
            username: 'alice',
          ),
        ),
      );
      // Another account on the same server must not inherit the rows.
      expect(
        HomeSnapshot.fingerprintOf(
          sourceType: 'navidrome',
          serverIdentity: 'server-1',
          username: 'bob',
        ),
        isNot(
          HomeSnapshot.fingerprintOf(
            sourceType: 'navidrome',
            serverIdentity: 'server-1',
            username: 'alice',
          ),
        ),
      );
    });

    test('snapshot is valid only for its own fingerprint and version', () {
      final stored = snapshot();
      expect(stored.isValidFor('navidrome|server-1|alice'), isTrue);
      expect(stored.isValidFor('navidrome|server-2|alice'), isFalse);
      expect(stored.isValidFor('navidrome|server-1|bob'), isFalse);
      expect(stored.isValidFor('emby|server-1|alice'), isFalse);
      expect(
        snapshot(version: 99).isValidFor('navidrome|server-1|alice'),
        isFalse,
      );
    });
  });

  group('serialization', () {
    test('a full snapshot survives a JSON round trip', () {
      final stored = snapshot();
      final restored = decode(stored.toJson());

      expect(restored.version, HomeSnapshot.formatVersion);
      expect(restored.fingerprint, stored.fingerprint);
      expect(restored.savedAt, stored.savedAt);
      expect(restored.recentlyAdded.single.id, 'a');
      expect(restored.recentlyPlayed.single.id, 'b');
      expect(restored.frequentlyPlayed.single.playCount, 7);
      expect(restored.rediscovery.single.lastPlayed, DateTime(2025, 1, 1));
      expect(restored.randomSongs.single.id, 'e');
      expect(restored.albums.single.name, 'Album a');
      expect(restored.albums.single.year, 2020);
      expect(restored.albums.single.song.coverId, 'ca');
      expect(restored.playlists.single.id, 'pl-1');
      expect(restored.playlists.single.count, 12);
      expect(restored.stats!.songCount, 1234);
      expect(restored.stats!.totalDuration, 3600);
    });

    test('encode is plain JSON with the documented keys', () {
      final map = jsonDecode(snapshot().encode()) as Map<String, dynamic>;
      expect(map['v'], HomeSnapshot.formatVersion);
      expect(map['fingerprint'], 'navidrome|server-1|alice');
      expect(map['savedAt'], isA<String>());
      for (final key in [
        'recentlyAdded',
        'recentlyPlayed',
        'frequentlyPlayed',
        'rediscovery',
        'randomSongs',
        'albums',
        'playlists',
      ]) {
        expect(map[key], isA<List<dynamic>>(), reason: key);
      }
    });

    test('absent values are omitted instead of written as null', () {
      final entry = song('a');
      final map = entry.toJson();
      expect(map.containsKey('coverId'), isFalse);
      expect(map.containsKey('lastPlayed'), isFalse);
      expect(map.containsKey('duration'), isFalse);
      expect(map.containsKey('playCount'), isFalse);

      final emptyStats = const HomeStatsEntry(songCount: 1);
      expect(emptyStats.toJson(), {'songCount': 1});
    });
  });

  group('reading a damaged file', () {
    test('a value that is not a snapshot is rejected', () {
      expect(HomeSnapshot.fromJson(null), isNull);
      expect(HomeSnapshot.fromJson('garbage'), isNull);
      expect(HomeSnapshot.fromJson({'v': 1}), isNull);
      expect(HomeSnapshot.fromJson({'fingerprint': ''}), isNull);
      expect(HomeSnapshot.fromJson({'fingerprint': 42}), isNull);
    });

    test('an unreadable row is skipped, the rest is kept', () {
      final restored = decode({
        'v': 1,
        'fingerprint': 'navidrome|server-1|alice',
        'savedAt': 'not a date',
        'recentlyAdded': [
          'not a song',
          {'id': ''},
          {'id': 'good', 'title': 'ok'},
        ],
        'albums': [
          {'name': 'no song'},
          {
            'name': 'ok album',
            'song': {'id': 'x'},
          },
          {'name': 'bad song', 'song': 5},
        ],
        'playlists': [
          {'name': '../escape', 'songs': []},
          {'name': 'C:\\escape', 'songs': []},
          {'name': '..', 'songs': []},
          {
            'name': 'fine',
            'songs': [
              {'id': 'y'},
              'junk',
            ],
          },
        ],
        'stats': 'junk',
      });
      expect(restored.recentlyAdded.map((entry) => entry.id), ['good']);
      expect(restored.albums.map((entry) => entry.name), ['ok album']);
      expect(restored.playlists.map((entry) => entry.name), ['fine']);
      expect(restored.playlists.single.songs.single.id, 'y');
      expect(restored.stats, isNull);
    });

    test('numeric strings and unknown keys are tolerated', () {
      final restored = decode({
        'v': '1',
        'fingerprint': 'navidrome|server-1|alice',
        'savedAt': '2026-12-11T09:00:00.000',
        'recentlyAdded': [
          {
            'id': 'a',
            'year': '1999',
            'playCount': '4',
            'duration': 210.9,
            'unknown': 'ignored',
          },
        ],
        'extra': 'ignored',
      });
      final entry = restored.recentlyAdded.single;
      expect(restored.version, 1);
      expect(entry.year, 1999);
      expect(entry.playCount, 4);
      expect(entry.duration, 210);
      expect(restored.savedAt, DateTime(2026, 12, 11, 9));
    });

    test('an empty file leaves nothing to draw', () {
      final restored = decode({
        'v': 1,
        'fingerprint': 'navidrome|server-1|alice',
        'savedAt': '2026-12-11T09:00:00.000',
      });
      expect(restored.isEmpty, isTrue);
      expect(restored.isValidFor('navidrome|server-1|alice'), isTrue);
    });

    test('stats alone still count as content', () {
      final restored = HomeSnapshot(
        fingerprint: 'navidrome|server-1|alice',
        savedAt: DateTime(2026),
        stats: const HomeStatsEntry(songCount: 10),
      );
      expect(restored.isEmpty, isFalse);
    });
  });

  group('size limits', () {
    test('each row is capped and the cache cannot grow without bound', () {
      final manySongs = [for (var i = 0; i < 50; i++) song('s$i')];
      final cached = HomeSnapshot(
        fingerprint: 'navidrome|server-1|alice',
        savedAt: DateTime(2026),
        recentlyAdded: manySongs,
        recentlyPlayed: manySongs,
        frequentlyPlayed: manySongs,
        rediscovery: manySongs,
        randomSongs: manySongs,
        albums: [
          for (var i = 0; i < 50; i++)
            HomeAlbumEntry(name: 'A$i', song: song('a$i')),
        ],
        playlists: [
          for (var i = 0; i < 30; i++)
            HomePlaylistEntry(name: 'P$i', songs: manySongs),
        ],
      );

      expect(cached.recentlyAdded.length, HomeSnapshot.maxSongsPerRow);
      expect(cached.randomSongs.length, HomeSnapshot.maxSongsPerRow);
      expect(cached.albums.length, HomeSnapshot.maxAlbums);
      expect(cached.playlists.length, HomeSnapshot.maxPlaylists);
      expect(
        cached.playlists.first.songs.length,
        HomeSnapshot.maxPlaylistSongs,
      );

      final restored = decode(cached.toJson());
      expect(restored.recentlyAdded.length, HomeSnapshot.maxSongsPerRow);
      expect(restored.albums.length, HomeSnapshot.maxAlbums);
      expect(restored.playlists.length, HomeSnapshot.maxPlaylists);
    });

    test('a row stored with too many entries is trimmed on read', () {
      final restored = decode({
        'v': 1,
        'fingerprint': 'navidrome|server-1|alice',
        'savedAt': '2026-12-11T09:00:00.000',
        'albums': [
          for (var i = 0; i < 40; i++)
            {
              'name': 'A$i',
              'song': {'id': 'a$i'},
            },
        ],
      });
      expect(restored.albums.length, HomeSnapshot.maxAlbums);
    });
  });

  group('snapshot store', () {
    late Directory support;

    String fingerprint({String server = 'server-1', String username = ''}) =>
        HomeSnapshot.fingerprintOf(
          sourceType: 'navidrome',
          serverIdentity: server,
          username: username,
        );

    File snapshotFile() => File('${support.path}/home_snapshot_navidrome.json');

    setUpAll(() async {
      support = Directory.systemTemp.createTempSync('lain_home_snapshot_store');
      // The store reads and writes next to the app support directory and logs
      // through the normal logger, so both need a writable temp place.
      appSupportDir = support;
      await logger.init();
    });

    tearDownAll(() {
      try {
        support.deleteSync(recursive: true);
      } catch (_) {}
    });

    setUp(() async {
      sourceType = .navidrome;
      isStreamSource = true;
      config.activeServerId = 'server-1';
      for (final name in ['navidrome', 'local', 'webdav']) {
        final file = File('${support.path}/home_snapshot_$name.json');
        if (file.existsSync()) {
          file.deleteSync();
        }
      }
      // Every test starts with nothing installed.
      await homeSnapshot.restore();
    });

    test(
      'a matching snapshot draws first and steps aside for the live load',
      () async {
        final stored = HomeSnapshot(
          fingerprint: fingerprint(),
          savedAt: DateTime.now(),
          stats: HomeStatsEntry(
            songCount: 12,
            albumCount: 3,
            artistCount: 2,
            folderCount: 1,
            totalSize: 1024,
            totalDuration: 60,
          ),
        );
        await snapshotFile().writeAsString(stored.encode());

        await homeSnapshot.restore();
        expect(homeSnapshot.overlayActive, isTrue);
        expect(homeSnapshot.stats?.songCount, 12);

        homeSnapshot.finishLoading();
        // The write started by finishLoading runs in the background; awaiting
        // it keeps the temp file from leaking into the next test.
        await homeSnapshot.capture();
        expect(homeSnapshot.overlayActive, isFalse);
        // The stats card keeps drawing the stored numbers until the server
        // answers, even after the rows themselves are live again.
        expect(homeSnapshot.stats?.songCount, 12);
      },
    );

    test('a snapshot from another server or account is dropped', () async {
      final stored = HomeSnapshot(
        fingerprint: fingerprint(server: 'server-2'),
        savedAt: DateTime.now(),
        stats: const HomeStatsEntry(songCount: 99),
      );
      await snapshotFile().writeAsString(stored.encode());

      await homeSnapshot.restore();
      expect(homeSnapshot.overlayActive, isFalse);
      expect(homeSnapshot.stats, isNull);
    });

    test('a corrupt file is ignored instead of crashing the launch', () async {
      await snapshotFile().writeAsString('{"v": 1, "fingerprint": ');

      await homeSnapshot.restore();
      expect(homeSnapshot.overlayActive, isFalse);
    });

    test('a local library draws its own snapshot on a cold start', () async {
      final stored = HomeSnapshot(
        fingerprint: HomeSnapshot.fingerprintOf(
          sourceType: 'local',
          serverIdentity: '',
          username: '',
        ),
        savedAt: DateTime.now(),
        stats: const HomeStatsEntry(songCount: 99),
      );
      await File(
        '${support.path}/home_snapshot_local.json',
      ).writeAsString(stored.encode());

      sourceType = .local;
      isStreamSource = false;
      config.activeServerId = null;
      await homeSnapshot.restore();
      expect(homeSnapshot.overlayActive, isTrue);
      expect(homeSnapshot.stats?.songCount, 99);

      homeSnapshot.finishLoading();
      await homeSnapshot.capture();
      expect(homeSnapshot.overlayActive, isFalse);
    });

    test('a stream snapshot never lands on the local library', () async {
      final stored = HomeSnapshot(
        fingerprint: fingerprint(),
        savedAt: DateTime.now(),
        stats: const HomeStatsEntry(songCount: 99),
      );
      await snapshotFile().writeAsString(stored.encode());

      sourceType = .local;
      isStreamSource = false;
      config.activeServerId = null;
      await homeSnapshot.restore();
      expect(homeSnapshot.overlayActive, isFalse);
      expect(homeSnapshot.stats, isNull);
    });
  });
}
