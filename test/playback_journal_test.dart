import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/my_audio_metadata.dart';

MyAudioMetadata song(String id) {
  // A path is required: with the default local source the constructor builds
  // the picture from it.
  return MyAudioMetadata(
    AudioMetadata(title: id),
    id: id,
    path: 'test-$id',
  );
}

void main() {
  // The journal writes under appSupportDir; the metadata constructor reads it
  // too, so a temp directory is enough for both.
  setUpAll(() {
    appSupportDir = Directory.systemTemp.createTempSync('lain_journal_test');
  });

  test('a session keeps queue, events and completion ratios', () {
    final session = JournalSession(
      id: 's1',
      startedAt: DateTime(2026, 11, 18),
      sourceType: 'navidrome',
      serverId: 'srv',
      sourceKey: 'navidrome:srv',
      queue: const [
        JournalTrack(
          id: 'a',
          title: 'A',
          artist: 'Artist',
          album: 'Album',
          durationMs: 200000,
        ),
      ],
      queueIndex: 0,
      playMode: 0,
      positionMs: 42000,
    );
    session.events.add(
      JournalEvent(
        songId: 'a',
        title: 'A',
        artist: 'Artist',
        album: 'Album',
        startedAt: DateTime(2026, 11, 18, 20),
        endedAt: DateTime(2026, 11, 18, 20, 3),
        playedMs: 180000,
        durationMs: 200000,
        endedBy: 'completed',
      ),
    );
    final restored = JournalSession.fromJson(session.toJson());
    expect(restored.queue.single.title, 'A');
    expect(restored.events.single.completionRatio, closeTo(.9, .0001));
    expect(restored.completedCount, 1);
    expect(restored.positionMs, 42000);
  });

  test(
    'on-this-day only returns earlier years with the same month and day',
    () {
      final now = DateTime(2026, 11, 18);
      final journal = PlaybackJournal();
      for (final year in [2024, 2025, 2026]) {
        journal.sessions.add(
          JournalSession(
            id: '$year',
            startedAt: DateTime(year, 11, 18),
            sourceType: 'local',
            serverId: null,
            sourceKey: 'local:',
            queue: const [],
            queueIndex: 0,
            playMode: 0,
          ),
        );
      }
      expect(journal.onThisDay(now).map((s) => s.id), ['2025', '2024']);
    },
  );

  test(
    'a restored paused queue stays out of the diary until play starts',
    () async {
      final file = File('${appSupportDir.path}/playback_sessions.json');
      final journal = PlaybackJournal();
      final track = song('a');
      await journal.noteSong(track, index: 0);
      await journal.captureQueue([track], index: 0, playMode: 0);

      final run = journal.current!;
      expect(run.playbackStarted, isFalse);
      expect(run.events, isEmpty);
      expect(journal.isVisibleMemory(run), isFalse);

      // Persisting while still paused writes no session at all.
      await journal.flush();
      expect(file.readAsStringSync(), contains('"sessions":[]'));

      // Pressing play is what starts the run and moves its start forward.
      final before = DateTime.now();
      await journal.notePlaying(true);
      expect(run.playbackStarted, isTrue);
      expect(journal.isVisibleMemory(run), isTrue);
      expect(run.startedAt.isBefore(before), isFalse);

      await journal.flush();
      expect(
        file.readAsStringSync(),
        contains(run.startedAt.toIso8601String()),
      );
    },
  );

  test('play before the song opens a session still starts the run', () async {
    final journal = PlaybackJournal();
    final track = song('b');
    // The saved queue resumes first: play() runs before load() has opened a
    // session. The real start must still be the play moment, not the later
    // noteSong call.
    final before = DateTime.now();
    await journal.notePlaying(true);
    await journal.noteSong(track, index: 0);
    final run = journal.current!;
    expect(run.playbackStarted, isTrue);
    expect(run.startedAt.isBefore(before), isFalse);
    expect(journal.isVisibleMemory(run), isTrue);
  });

  test('a run that never played is dropped when it ends', () async {
    final journal = PlaybackJournal();
    await journal.noteSong(song('c'), index: 0);
    final run = journal.current!;
    await journal.end(reason: 'switch');
    expect(journal.sessions, isEmpty);
    expect(journal.isVisibleMemory(run), isFalse);
  });
}
