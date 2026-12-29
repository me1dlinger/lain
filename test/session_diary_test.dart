import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/utils/path.dart';

JournalEvent event(
  String id, {
  int playedMs = 180000,
  int durationMs = 200000,
  String? title,
  String? artist,
  String? album,
  String? coverId,
  String? sourceType,
  String? sourceKey,
  DateTime? at,
}) {
  final start = at ?? DateTime(2026, 11, 18, 20);
  return JournalEvent(
    songId: id,
    title: title ?? 'Song $id',
    artist: artist ?? 'Artist $id',
    album: album ?? 'Album $id',
    coverId: coverId,
    sourceType: sourceType,
    sourceKey: sourceKey,
    startedAt: start,
    endedAt: start.add(Duration(milliseconds: playedMs)),
    playedMs: playedMs,
    durationMs: durationMs,
    endedBy: 'completed',
  );
}

JournalSession session({
  required String sourceType,
  String sourceKey = 'local:',
  String id = 's',
  List<JournalTrack> queue = const [],
  int queueIndex = 0,
  DateTime? startedAt,
}) {
  return JournalSession(
    id: id,
    startedAt: startedAt ?? DateTime(2026, 11, 18, 20),
    sourceType: sourceType,
    serverId: null,
    sourceKey: sourceKey,
    queue: queue,
    queueIndex: queueIndex,
    playMode: 0,
  );
}

void main() {
  setUpAll(() {
    appSupportDir = Directory.systemTemp.createTempSync('lain_diary_test');
  });

  test('plays under 10 seconds stay out of memory events and counts', () {
    final s = session(sourceType: 'local');
    s.events.addAll([
      event('preview', playedMs: 9500),
      event('tap', playedMs: 9999),
      event('skipped', playedMs: 12000),
      event('done', playedMs: 180000),
    ]);
    s.listenedMs = 213499;

    // The raw events remain intact for statistics and recommendations.
    expect(s.events, hasLength(4));
    expect(s.listenedMs, 213499);

    expect(s.memoryEvents.map((e) => e.songId), ['skipped', 'done']);
    expect(s.trackCount, 2);
    expect(s.memoryListenedMs, 192000);
    expect(s.completedCount, 1);
    expect(s.skippedCount, 1);
    expect(s.hasMemory, isTrue);

    expect(s.orderedMemoryEvents(newestFirst: true).map((e) => e.songId), [
      'done',
      'skipped',
    ]);
    expect(s.orderedMemoryEvents(newestFirst: false).map((e) => e.songId), [
      'skipped',
      'done',
    ]);
    // The stored list never changes order.
    expect(s.events.map((e) => e.songId), [
      'preview',
      'tap',
      'skipped',
      'done',
    ]);
  });

  test('a run with only short plays is not a memory', () {
    final s = session(sourceType: 'local');
    s.events.addAll([event('a', playedMs: 300), event('b', playedMs: 9999)]);
    s.listenedMs = 10299;

    expect(s.hasMemory, isFalse);
    expect(s.memoryEvents, isEmpty);
    expect(s.trackCount, 0);
    expect(s.memoryListenedMs, 0);
    expect(s.completedCount, 0);
    expect(s.skippedCount, 0);
    expect(s.orderedMemoryEvents(newestFirst: true), isEmpty);
  });

  test('an event carries its own cover id and source over the session', () {
    final s = session(sourceType: 'navidrome', sourceKey: 'navidrome:srv1');
    final own = event(
      'a',
      coverId: 'cover-abc',
      sourceType: 'emby',
      sourceKey: 'emby:srv2',
    );
    s.events.add(own);

    final ref = s.coverRefFor(own);
    expect(ref, isNotNull);
    expect(ref!.coverId, 'cover-abc');
    expect(ref.source, SourceType.emby);

    // JSON keeps the per-event cover fields so old runs stay resolvable.
    final restored = JournalEvent.fromJson(own.toJson());
    expect(restored.coverId, 'cover-abc');
    expect(restored.sourceType, 'emby');
    expect(restored.sourceKey, 'emby:srv2');
  });

  test(
    'a legacy event falls back to the queue cover in the session source',
    () {
      final s = session(
        sourceType: 'local',
        sourceKey: 'local:',
        queue: const [
          JournalTrack(
            id: 'a',
            title: 'Song a',
            artist: 'Artist a',
            album: 'Album a',
            coverId: '/music/a.flac',
            durationMs: 200000,
          ),
        ],
      );
      final legacy = event('a', coverId: null, sourceType: null);
      s.events.add(legacy);

      final ref = s.coverRefFor(legacy);
      expect(ref, isNotNull);
      expect(ref!.coverId, '/music/a.flac');
      expect(ref.source, SourceType.local);
    },
  );

  test('a queue entry matched by title and artist supplies the cover', () {
    final s = session(
      sourceType: 'feiniu',
      sourceKey: 'feiniu:srv3',
      queue: const [
        JournalTrack(
          id: 'new-id',
          title: 'Same Song',
          artist: 'Same Artist',
          album: 'Same Album',
          coverId: 'feiniu-cover-1',
          durationMs: 200000,
        ),
      ],
    );
    final legacy = event(
      'old-id',
      title: 'Same Song',
      artist: 'Same Artist',
      album: 'Same Album',
    );
    s.events.add(legacy);

    final ref = s.coverRefFor(legacy);
    expect(ref, isNotNull);
    expect(ref!.coverId, 'feiniu-cover-1');
    expect(ref.source, SourceType.feiniu);
  });

  test('a mid-session source change keeps the event source', () {
    final s = session(sourceType: 'local', queue: const []);
    final event = JournalEvent(
      songId: 'x',
      title: 'X',
      artist: 'A',
      album: 'B',
      startedAt: DateTime(2026, 11, 18, 20),
      endedAt: DateTime(2026, 11, 18, 20, 1),
      playedMs: 30000,
      durationMs: 60000,
      endedBy: 'completed',
    );
    s.events.add(event);
    final track = const JournalTrack(
      id: 'x',
      title: 'X',
      artist: 'A',
      album: 'B',
      coverId: 'server-x',
      durationMs: 60000,
    );
    // A queue captured after a source switch overrides the session source.
    s.queue = [track];
    final ref = s.coverRefForTrack(track, sourceType: 'emby');
    expect(ref, isNotNull);
    expect(ref!.source, SourceType.emby);
    expect(ref.coverId, 'server-x');
  });

  test('an unknown source or a coverless track yields no cover ref', () {
    final s = session(sourceType: 'mystery');
    final legacy = event('a');
    expect(s.coverRefFor(legacy), isNull);

    final local = session(sourceType: 'local');
    local.queue = const [
      JournalTrack(
        id: 'plain',
        title: 'Plain',
        artist: 'Artist',
        album: 'Album',
        durationMs: 1000,
      ),
    ];
    expect(local.coverRefForTrack(local.queue.single), isNull);

    final withId = event('plain', coverId: 'cid');
    // No source anywhere (session is unknown, event has none): unresolved.
    expect(s.coverRefFor(withId), isNull);
    // A known session source resolves an event that only has a cover id.
    expect(local.coverRefFor(withId)!.source, SourceType.local);
  });

  test('the cache key is source folder plus md5 of the cover id', () {
    const ref = JournalCoverRef(
      coverId: 'server-cover-9',
      source: SourceType.feiniu,
    );
    final digest = md5.convert(utf8.encode('server-cover-9')).toString();
    final expected = '${getPicturesPath(SourceType.feiniu)}/$digest';
    expect(journalCoverCachePath(ref), expected);
    expect(journalCoverCachePath(ref), contains('/feiniu/pictures/'));

    const sameIdOtherSource = JournalCoverRef(
      coverId: 'server-cover-9',
      source: SourceType.local,
    );
    expect(
      journalCoverCachePath(sameIdOtherSource),
      isNot(journalCoverCachePath(ref)),
    );
  });

  test('missing cover fields on disk parse as null', () {
    final legacy = JournalEvent.fromJson({
      'id': 'x',
      't': 'X',
      'a': 'A',
      'b': 'B',
      'start': '2026-11-18T20:00:00.000',
      'end': '2026-11-18T20:01:00.000',
      'p': 30000,
      'd': 60000,
      'by': 'switch',
    });
    expect(legacy.coverId, isNull);
    expect(legacy.sourceType, isNull);
    expect(legacy.sourceKey, isNull);
    expect(legacy.toJson().containsKey('c'), isFalse);
    expect(legacy.toJson().containsKey('s'), isFalse);
    expect(legacy.toJson().containsKey('k'), isFalse);
  });

  test(
    'sessions left open on disk get their last activity as the end',
    () async {
      final file = File('${appSupportDir.path}/playback_sessions.json');
      file.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'sessions': [
            {
              'id': 'orphan',
              'start': '2026-11-18T20:00:00.000',
              'activity': '2026-11-18T20:30:00.000',
              'source': 'local',
              'key': 'local:',
              'queue': [],
              'index': 0,
              'mode': 0,
              'pos': 0,
              'listened': 0,
              'events': [],
            },
          ],
        }),
      );

      final journal = PlaybackJournal();
      await journal.ensureLoaded();

      final restored = journal.sessions.single;
      expect(restored.endedAt, DateTime(2026, 11, 18, 20, 30));
      expect(restored.endReason, 'recovered');
    },
  );
}
