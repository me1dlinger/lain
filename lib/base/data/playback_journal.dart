import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/utils/path.dart';

class JournalTrack {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String? coverId;
  final int durationMs;

  const JournalTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationMs,
    this.coverId,
  });

  factory JournalTrack.fromSong(MyAudioMetadata song) => JournalTrack(
    id: song.id,
    title: getTitle(song),
    artist: getArtist(song),
    album: getAlbum(song),
    coverId: song.picture.id.isEmpty ? null : song.picture.id,
    durationMs: song.duration?.inMilliseconds ?? 0,
  );

  factory JournalTrack.fromJson(Map json) => JournalTrack(
    id: '${json['id'] ?? ''}',
    title: '${json['t'] ?? ''}',
    artist: '${json['a'] ?? ''}',
    album: '${json['b'] ?? ''}',
    coverId: json['c']?.toString(),
    durationMs: json['d'] is int ? json['d'] as int : 0,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    't': title,
    'a': artist,
    'b': album,
    if (coverId != null) 'c': coverId,
    'd': durationMs,
  };
}

class JournalEvent {
  final String songId;
  final String title;
  final String artist;
  final String album;

  /// Cover cache id at playback time. For a local library this is the audio
  /// path, for a stream the server's cover id. [sourceType] names the picture
  /// directory it lives in, so a memory from another source can still show
  /// its cover after the active library has switched away.
  final String? coverId;
  final String? sourceType;
  final String? sourceKey;
  final DateTime startedAt;
  final DateTime endedAt;
  final int playedMs;
  final int durationMs;
  final String endedBy;

  const JournalEvent({
    required this.songId,
    required this.title,
    required this.artist,
    required this.album,
    this.coverId,
    this.sourceType,
    this.sourceKey,
    required this.startedAt,
    required this.endedAt,
    required this.playedMs,
    required this.durationMs,
    required this.endedBy,
  });

  /// Plays shorter than this are previews or skipped taps, not listening
  /// memories. The raw event stays in the journal for recommendations and
  /// statistics; only the diary skips it.
  static const minMemoryMs = 10000;

  bool get countsAsMemory => playedMs >= minMemoryMs;

  double get completionRatio {
    if (durationMs <= 0) {
      return 0;
    }
    return (playedMs / durationMs).clamp(0.0, 1.0);
  }

  factory JournalEvent.fromJson(Map json) => JournalEvent(
    songId: '${json['id'] ?? ''}',
    title: '${json['t'] ?? ''}',
    artist: '${json['a'] ?? ''}',
    album: '${json['b'] ?? ''}',
    coverId: _optionalString(json['c']),
    sourceType: _optionalString(json['s']),
    sourceKey: _optionalString(json['k']),
    startedAt: DateTime.tryParse('${json['start'] ?? ''}') ?? DateTime.now(),
    endedAt: DateTime.tryParse('${json['end'] ?? ''}') ?? DateTime.now(),
    playedMs: json['p'] is int ? json['p'] as int : 0,
    durationMs: json['d'] is int ? json['d'] as int : 0,
    endedBy: '${json['by'] ?? 'switch'}',
  );

  Map<String, Object?> toJson() => {
    'id': songId,
    't': title,
    'a': artist,
    'b': album,
    if (coverId != null) 'c': coverId,
    if (sourceType != null && sourceType!.isNotEmpty) 's': sourceType,
    if (sourceKey != null && sourceKey!.isNotEmpty) 'k': sourceKey,
    'start': startedAt.toIso8601String(),
    'end': endedAt.toIso8601String(),
    'p': playedMs,
    'd': durationMs,
    'by': endedBy,
  };
}

/// Which picture cache entry a memory's cover lives in: the cover id under its
/// source's picture directory. The statistics page resolves old plays the same
/// way, which is why its mixed-source list keeps every cover.
class JournalCoverRef {
  final String coverId;
  final SourceType source;

  const JournalCoverRef({required this.coverId, required this.source});
}

/// The cached cover file for [ref]: `<source>/pictures/<md5(coverId)>`.
String journalCoverCachePath(JournalCoverRef ref) =>
    '${getPicturesPath(ref.source)}/${md5.convert(utf8.encode(ref.coverId))}';

class JournalSession {
  final String id;

  /// When the run really starts. A cold-start restore opens the session while
  /// the saved queue sits paused, so the start moves to the moment the listener
  /// first presses play (see [PlaybackJournal.notePlaying]).
  DateTime startedAt;
  DateTime lastActivityAt;
  DateTime? endedAt;
  String? endReason;
  final String sourceType;
  final String? serverId;
  final String sourceKey;

  /// Replaced wholesale on every queue capture; never cleared in place, because
  /// a session restored or created with a const list is immutable.
  List<JournalTrack> queue;
  int queueIndex;
  int playMode;
  int positionMs;
  final List<JournalEvent> events = [];
  int listenedMs = 0;

  /// Whether playback actually started in this run. Preloading the saved queue
  /// on a cold start is not a listening memory until the listener hits play.
  /// Not serialized: a run only reaches the disk once it has really played.
  bool playbackStarted = false;

  JournalSession({
    required this.id,
    required this.startedAt,
    required this.sourceType,
    required this.serverId,
    required this.sourceKey,
    required this.queue,
    required this.queueIndex,
    required this.playMode,
    this.positionMs = 0,
  }) : lastActivityAt = startedAt;

  /// Events that count as listening memories. Plays under
  /// [JournalEvent.minMemoryMs] stay in [events] so recommendations and
  /// statistics keep their existing input, but the diary neither lists them
  /// nor counts their time.
  List<JournalEvent> get memoryEvents => [
    for (final event in events)
      if (event.countsAsMemory) event,
  ];

  bool get hasMemory => events.any((e) => e.countsAsMemory);

  /// Memory events in the order the diary shows them: playback order or newest
  /// first. The stored list always stays in playback order.
  List<JournalEvent> orderedMemoryEvents({required bool newestFirst}) {
    final list = memoryEvents;
    return newestFirst ? list.reversed.toList(growable: false) : list;
  }

  int get trackCount => memoryEvents.length;
  int get completedCount =>
      memoryEvents.where((e) => e.completionRatio >= 0.9).length;
  int get skippedCount =>
      memoryEvents.where((e) => e.completionRatio < 0.5).length;

  /// Time spent on the tracks the diary keeps; [listenedMs] remains the raw
  /// total, including short previews, for other consumers.
  int get memoryListenedMs =>
      memoryEvents.fold(0, (sum, event) => sum + event.playedMs);

  factory JournalSession.fromJson(Map json) {
    final session = JournalSession(
      id: '${json['id'] ?? ''}',
      startedAt: DateTime.tryParse('${json['start'] ?? ''}') ?? DateTime.now(),
      sourceType: '${json['source'] ?? ''}',
      serverId: json['server']?.toString(),
      sourceKey: '${json['key'] ?? ''}',
      queue: [
        if (json['queue'] is List)
          for (final item in json['queue'] as List)
            if (item is Map) JournalTrack.fromJson(item),
      ],
      queueIndex: json['index'] is int ? json['index'] as int : 0,
      playMode: json['mode'] is int ? json['mode'] as int : 0,
      positionMs: json['pos'] is int ? json['pos'] as int : 0,
    );
    session.lastActivityAt =
        DateTime.tryParse('${json['activity'] ?? ''}') ?? session.startedAt;
    session.endedAt = DateTime.tryParse('${json['ended'] ?? ''}');
    session.endReason = json['reason']?.toString();
    session.listenedMs = json['listened'] is int ? json['listened'] as int : 0;
    if (json['events'] is List) {
      for (final item in json['events'] as List) {
        if (item is Map) {
          session.events.add(JournalEvent.fromJson(item));
        }
      }
    }
    return session;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'start': startedAt.toIso8601String(),
    'activity': lastActivityAt.toIso8601String(),
    if (endedAt != null) 'ended': endedAt!.toIso8601String(),
    if (endReason != null) 'reason': endReason,
    'source': sourceType,
    if (serverId != null) 'server': serverId,
    'key': sourceKey,
    'queue': [for (final item in queue) item.toJson()],
    'index': queueIndex,
    'mode': playMode,
    'pos': positionMs,
    'listened': listenedMs,
    'events': [for (final event in events) event.toJson()],
  };

  /// The cover cache entry for [event]. New events carry their own cover id
  /// and source; older ones fall back to the queue snapshot, which knew the
  /// cover before events did. Null when neither knows a cover id.
  JournalCoverRef? coverRefFor(JournalEvent event) {
    final ownCover = event.coverId?.trim() ?? '';
    if (ownCover.isNotEmpty) {
      final own = _coverRef(ownCover, event.sourceType);
      if (own != null) {
        return own;
      }
    }
    final track = _queueTrackFor(event);
    if (track == null) {
      return null;
    }
    return coverRefForTrack(track, sourceType: event.sourceType);
  }

  /// The cover cache entry of a queued track; [sourceType] overrides the
  /// session's own source when the queue was captured after a source change.
  JournalCoverRef? coverRefForTrack(JournalTrack track, {String? sourceType}) {
    final coverId = track.coverId?.trim() ?? '';
    if (coverId.isEmpty) {
      return null;
    }
    return _coverRef(coverId, sourceType);
  }

  JournalCoverRef? _coverRef(String coverId, String? sourceType) {
    final own = sourceType?.trim() ?? '';
    final name = own.isNotEmpty ? own : this.sourceType.trim();
    final source = SourceType.values.asNameMap()[name];
    if (source == null) {
      return null;
    }
    return JournalCoverRef(coverId: coverId, source: source);
  }

  JournalTrack? _queueTrackFor(JournalEvent event) {
    for (final track in queue) {
      if (track.id == event.songId) {
        return track;
      }
    }
    // A queue captured after the event (or before ids were stable) may only
    // agree on title and artist; that is enough to find the same cover.
    final title = event.title.trim();
    if (title.isEmpty) {
      return null;
    }
    final artist = event.artist.trim();
    for (final track in queue) {
      if (track.title.trim() == title &&
          (artist.isEmpty || track.artist.trim() == artist)) {
        return track;
      }
    }
    return null;
  }
}

/// A session is a continuous listening run, not one track. It is separate from
/// `listening_stats.json`: stats count what was played, this keeps when and in
/// what order, plus the queue to return to.
class PlaybackJournal {
  static const idleGap = Duration(minutes: 30);
  static const maxSessions = 2000;

  File? _file;
  bool _loaded = false;
  final List<JournalSession> sessions = [];
  JournalSession? _current;
  DateTime? _currentSongStartedAt;

  /// Set when the listener hits play before [noteSong] has opened a session
  /// (the restored queue is paused, then they press play), so the session can
  /// still start at the real playback moment.
  DateTime? _pendingPlaybackStart;
  Timer? _flushTimer;

  String get _key => '${sourceType.name}:${config.activeServerId ?? ''}';

  String get sourceKey => _key;

  Future<void> ensureLoaded() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    _file = File('${appSupportDir.path}/playback_sessions.json');
    final dir = _file!.parent;
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    if (!_file!.existsSync()) {
      _file!.writeAsStringSync('{"version":1,"sessions":[]}');
    }
    try {
      final raw = jsonDecode(await _file!.readAsString());
      if (raw is Map && raw['sessions'] is List) {
        for (final item in raw['sessions'] as List) {
          if (item is Map) {
            final session = JournalSession.fromJson(item);
            if (session.id.isNotEmpty) {
              if (session.endedAt == null) {
                // The run was still open when the app last stopped. Its last
                // activity is the closest honest end; without this, old runs
                // would keep showing an endless "in progress" in the diary.
                session.endedAt =
                    session.lastActivityAt.isBefore(session.startedAt)
                    ? session.startedAt
                    : session.lastActivityAt;
                session.endReason ??= 'recovered';
              }
              sessions.add(session);
            }
          }
        }
      }
    } catch (_) {
      // A corrupt file must never stop playback; it starts empty.
    }
  }

  List<JournalSession> get history {
    final list = List<JournalSession>.from(sessions)
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return list;
  }

  JournalSession? get current => _current;

  Future<void> noteSong(MyAudioMetadata song, {required int index}) async {
    await ensureLoaded();
    final now = DateTime.now();
    final current = _current;
    if (current != null && now.difference(current.lastActivityAt) > idleGap) {
      await end(reason: 'idle');
    }
    if (_current == null) {
      _current = JournalSession(
        id: '${now.microsecondsSinceEpoch}',
        startedAt: now,
        sourceType: sourceType.name,
        serverId: config.activeServerId,
        sourceKey: _key,
        queue: <JournalTrack>[],
        queueIndex: index,
        playMode: 0,
      );
      sessions.add(_current!);
    }
    _currentSongStartedAt = now;
    _current!.lastActivityAt = now;
    _current!.positionMs = 0;
    final pendingStart = _pendingPlaybackStart;
    _pendingPlaybackStart = null;
    if (pendingStart != null && !_current!.playbackStarted) {
      _current!.playbackStarted = true;
      _current!.startedAt = pendingStart;
      _currentSongStartedAt = pendingStart;
    }
  }

  Future<void> captureQueue(
    List<MyAudioMetadata> queue, {
    required int index,
    required int playMode,
  }) async {
    await ensureLoaded();
    final current = _current;
    if (current == null) {
      return;
    }
    current.queue = [
      for (final song in queue.take(500)) JournalTrack.fromSong(song),
    ];
    current.queueIndex = index;
    current.playMode = playMode;
    current.lastActivityAt = DateTime.now();
    _scheduleFlush();
  }

  Future<void> notePlaying(bool playing) async {
    final current = _current;
    if (!playing) {
      if (current != null) {
        _scheduleFlush();
      }
      return;
    }
    final now = DateTime.now();
    if (current == null) {
      // The saved queue was restored on a cold start and nothing opened a
      // session yet; remember the real start for [noteSong] to pick up.
      _pendingPlaybackStart ??= now;
      return;
    }
    if (!current.playbackStarted) {
      // A real press of play: only now does the run start counting. The run
      // opened on load was just the saved queue waiting to be resumed.
      current.playbackStarted = true;
      current.startedAt = now;
      _currentSongStartedAt = now;
    }
    current.lastActivityAt = now;
    _scheduleFlush();
  }

  /// Keeps the resume point in memory; [flush] persists it. This is called
  /// from the position timer, so it must not touch the disk itself.
  void notePosition(Duration position) {
    final current = _current;
    if (current == null) {
      return;
    }
    current.positionMs = position.inMilliseconds;
    current.lastActivityAt = DateTime.now();
  }

  Future<void> recordTrack(
    MyAudioMetadata song, {
    required Duration played,
    required Duration duration,
    required String endedBy,
  }) async {
    await ensureLoaded();
    final current = _current;
    if (current == null) {
      return;
    }
    current.playbackStarted = true;
    final started = _currentSongStartedAt ?? DateTime.now().subtract(played);
    current.events.add(
      JournalEvent(
        songId: song.id,
        title: getTitle(song),
        artist: getArtist(song),
        album: getAlbum(song),
        coverId: song.picture.id.isEmpty ? null : song.picture.id,
        sourceType: sourceType.name,
        sourceKey: _key,
        startedAt: started,
        endedAt: DateTime.now(),
        playedMs: played.inMilliseconds,
        durationMs: duration.inMilliseconds,
        endedBy: endedBy,
      ),
    );
    current.listenedMs += played.inMilliseconds;
    current.lastActivityAt = DateTime.now();
    _currentSongStartedAt = null;
    _scheduleFlush();
  }

  Future<void> end({required String reason}) async {
    final current = _current;
    if (current == null) {
      return;
    }
    current.endedAt = DateTime.now();
    current.endReason = reason;
    _current = null;
    _currentSongStartedAt = null;
    _pendingPlaybackStart = null;
    await _save();
  }

  Future<void> flush({bool idleOnly = false}) async {
    final current = _current;
    if (current == null) {
      return;
    }
    if (idleOnly &&
        DateTime.now().difference(current.lastActivityAt) < idleGap) {
      return;
    }
    if (idleOnly) {
      await end(reason: 'idle');
    } else {
      await _save();
    }
  }

  void _scheduleFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(minutes: 5), () {
      unawaited(_save());
    });
  }

  Future<void> _save() async {
    final file = _file;
    if (file == null) {
      return;
    }
    // A session without events was only opened and abandoned; it is not a
    // listening memory. The live one stays in memory, but see below for what
    // actually reaches the disk.
    sessions.removeWhere(
      (session) => session.events.isEmpty && session != _current,
    );
    if (sessions.length > maxSessions) {
      sessions.sort((a, b) => a.startedAt.compareTo(b.startedAt));
      sessions.removeRange(0, sessions.length - maxSessions);
    }
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'version': 1,
          'sessions': [
            for (final session in sessions)
              // A restored, still-paused run has nothing to remember yet; it
              // only reaches the disk once playback actually starts.
              if (session != _current ||
                  session.playbackStarted ||
                  session.events.isNotEmpty)
                session.toJson(),
          ],
        }),
        flush: true,
      );
      try {
        await tmp.rename(file.path);
      } catch (_) {
        await file.writeAsString(await tmp.readAsString(), flush: true);
        await tmp.delete();
      }
    } catch (_) {
      // Journal loss must not interrupt playback.
    }
  }

  /// Whether a session belongs in the music-memory diary: it holds at least
  /// one long-enough play, or it is the live run and playback has actually
  /// started. A queue merely restored on a cold start and left paused is not a
  /// run yet, so it stays out of the diary.
  bool isVisibleMemory(JournalSession session) =>
      session.hasMemory ||
      (identical(session, _current) && session.playbackStarted);

  List<JournalSession> onThisDay(DateTime day) {
    final month = day.month;
    final date = day.day;
    return [
      for (final session in sessions)
        if (session.startedAt.month == month &&
            session.startedAt.day == date &&
            session.startedAt.year < day.year)
          session,
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }

  List<JournalSession> forDate(DateTime day) {
    return [
      for (final session in sessions)
        if (session.startedAt.year == day.year &&
            session.startedAt.month == day.month &&
            session.startedAt.day == day.day)
          session,
    ]..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  }
}

final playbackJournal = PlaybackJournal();

String? _optionalString(Object? value) {
  final text = value?.toString() ?? '';
  return text.isEmpty ? null : text;
}
