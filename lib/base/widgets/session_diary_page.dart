import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/widgets/action_menu.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/my_sheet.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// A diary of listening runs: what was played, how much of it, and the queue
/// that was in use. It is deliberately separate from the aggregate statistics
/// page - this one can be reopened and replayed.
///
/// The journal stores raw events, including previews under 10 seconds; this
/// page only lists events that count as a memory. Covers are resolved from the
/// journal's own cover ids and per-source picture caches, so a memory from a
/// source that is no longer active still shows its cover.
class SessionDiaryPage extends StatefulWidget {
  const SessionDiaryPage({super.key});

  @override
  State<SessionDiaryPage> createState() => _SessionDiaryPageState();
}

class _SessionDiaryPageState extends State<SessionDiaryPage> {
  List<JournalSession> _sessions = const [];
  bool _loading = true;
  bool _newestFirst = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await playbackJournal.ensureLoaded();
    if (!mounted) {
      return;
    }
    setState(() {
      _sessions = playbackJournal.history;
      _loading = false;
    });
  }

  /// A run is a memory when at least one track was played long enough; a run
  /// that is live right now stays listed even before its first track ends so
  /// the user can see it is in progress. A queue merely restored on a cold
  /// start while paused is not a run yet and stays hidden.
  bool _isVisible(JournalSession session) =>
      playbackJournal.isVisibleMemory(session);

  List<JournalSession> get _visibleSessions => [
    for (final session in _sessions)
      if (_isVisible(session)) session,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final memories = playbackJournal
        .onThisDay(DateTime.now())
        .where(_isVisible)
        .toList(growable: false);
    final sessions = _visibleSessions;
    return opaqueSettingsPage(
      context: context,
      title: l10n.sessionDiary,
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : ListView(
              padding: EdgeInsets.fromLTRB(
                18,
                6,
                18,
                contentBottomInset(context, base: 10),
              ),
              children: [
                if (memories.isNotEmpty) _memoryCard(context, l10n, memories),
                if (sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 80),
                    child: Center(
                      child: Text(
                        l10n.sessionNoSessions,
                        style: TextStyle(
                          fontSize: 14,
                          color: colorManager.getSpecificTextColor().withAlpha(
                            140,
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  ..._groupedSessions(context, l10n, sessions),
              ],
            ),
    );
  }

  Widget _memoryCard(
    BuildContext context,
    AppLocalizations l10n,
    List<JournalSession> memories,
  ) {
    final textColor = colorManager.getSpecificTextColor();
    final accent = Theme.of(context).colorScheme.primary;
    final byYear = <int, List<JournalSession>>{};
    for (final session in memories) {
      byYear.putIfAbsent(session.startedAt.year, () => []).add(session);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [accent.withAlpha(34), textColor.withAlpha(8)],
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: textColor.withAlpha(18)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 19, color: accent),
                const SizedBox(width: 8),
                Text(
                  l10n.sessionTodayMemories,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: textColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final entry in byYear.entries)
              GestureDetector(
                onTap: () => _showSessions(entry.value, l10n),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Text(
                        _yearsAgoLabel(l10n, DateTime.now().year - entry.key),
                        style: TextStyle(fontSize: 13, color: textColor),
                      ),
                      const Spacer(),
                      Text(
                        '${_runsLabel(l10n, entry.value.length)} · '
                        '${formatDuration(Duration(milliseconds: entry.value.fold<int>(0, (sum, item) => sum + item.memoryListenedMs)))}',
                        style: TextStyle(
                          fontSize: 11,
                          color: textColor.withAlpha(140),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: textColor.withAlpha(120),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _groupedSessions(
    BuildContext context,
    AppLocalizations l10n,
    List<JournalSession> sessions,
  ) {
    final textColor = colorManager.getSpecificTextColor();
    final groups = <String, List<JournalSession>>{};
    for (final session in sessions.take(120)) {
      final day = _dayKey(session.startedAt);
      groups.putIfAbsent(day, () => []).add(session);
    }
    final widgets = <Widget>[];
    for (final entry in groups.entries) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 16, 2, 7),
          child: Text(
            entry.key,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: textColor.withAlpha(155),
            ),
          ),
        ),
      );
      for (final session in entry.value) {
        widgets.add(_sessionCard(context, l10n, session));
      }
    }
    return widgets;
  }

  Widget _sessionCard(
    BuildContext context,
    AppLocalizations l10n,
    JournalSession session,
  ) {
    final textColor = colorManager.getSpecificTextColor();
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () => _showDetail(session, l10n),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: textColor.withAlpha(12),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              _coverWidget(
                _sessionPicture(session),
                size: 46,
                radius: 8,
                placeholderIcon: Icons.history_rounded,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _rangeText(session, l10n),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _sessionCounts(session, l10n),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: textColor.withAlpha(135),
                      ),
                    ),
                  ],
                ),
              ),
              if (session.queue.isNotEmpty)
                IconButton(
                  tooltip: l10n.sessionResumeQueue,
                  icon: Icon(
                    Icons.playlist_play_rounded,
                    size: 21,
                    color: session.sourceKey == playbackJournal.sourceKey
                        ? accent
                        : textColor.withAlpha(80),
                  ),
                  onPressed: session.sourceKey == playbackJournal.sourceKey
                      ? () => _restore(session, l10n)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDetail(JournalSession session, AppLocalizations l10n) {
    final textColor = colorManager.getSpecificTextColor();
    var newestFirst = _newestFirst;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final events = session.orderedMemoryEvents(
              newestFirst: newestFirst,
            );
            return MySheet(
              height: 660,
              Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_dayKey(session.startedAt)} · '
                                '${_rangeText(session, l10n)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: textColor,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _sessionCounts(session, l10n),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: textColor.withAlpha(140),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (session.queue.isNotEmpty)
                          IconButton(
                            tooltip: l10n.sessionResumeQueue,
                            icon: Icon(
                              Icons.playlist_play_rounded,
                              color:
                                  session.sourceKey == playbackJournal.sourceKey
                                  ? Theme.of(sheetContext).colorScheme.primary
                                  : textColor.withAlpha(80),
                            ),
                            onPressed:
                                session.sourceKey == playbackJournal.sourceKey
                                ? () => _restore(session, l10n)
                                : null,
                          ),
                        IconButton(
                          icon: Icon(Icons.close_rounded, color: textColor),
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 2),
                    child: Row(
                      children: [
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            setSheetState(() {
                              newestFirst = !newestFirst;
                              _newestFirst = newestFirst;
                            });
                          },
                          icon: const Icon(Icons.swap_vert_rounded, size: 16),
                          label: Text(
                            newestFirst
                                ? l10n.sessionNewestFirst
                                : l10n.sessionOldestFirst,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: textColor.withAlpha(180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: events.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                              ),
                              child: Text(
                                l10n.sessionMinPlayHint,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: textColor.withAlpha(130),
                                ),
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                            itemCount: events.length,
                            itemBuilder: (context, index) => _eventRow(
                              sheetContext,
                              session,
                              events[index],
                              l10n,
                            ),
                          ),
                  ),
                  if (events.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                      child: Text(
                        l10n.sessionMinPlayHint,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: textColor.withAlpha(105),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _eventRow(
    BuildContext sheetContext,
    JournalSession session,
    JournalEvent event,
    AppLocalizations l10n,
  ) {
    final textColor = colorManager.getSpecificTextColor();
    final accent = Theme.of(context).colorScheme.primary;
    final song = _eventSong(session, event);
    final ratio = event.completionRatio;
    final meta =
        '${_time(event.startedAt)}–${_time(event.endedAt)} · '
        '${formatDuration(Duration(milliseconds: event.playedMs))} / '
        '${formatDuration(Duration(milliseconds: event.durationMs))}';
    return InkWell(
      onTap: () => _playEvent(sheetContext, session, event, song, l10n),
      onLongPress: () => _showEventMenu(session, event, l10n),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            _coverWidget(
              _eventPicture(session, event, song: song),
              size: 42,
              radius: 6,
              placeholderIcon: Icons.music_note_rounded,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _eventSubtitle(event, l10n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: textColor.withAlpha(150),
                    ),
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 2,
                      backgroundColor: textColor.withAlpha(20),
                      valueColor: AlwaysStoppedAnimation(
                        ratio >= 0.9 ? accent : textColor.withAlpha(100),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            color: textColor.withAlpha(120),
                          ),
                        ),
                      ),
                      if (ratio >= 0.9)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 12,
                          color: accent,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: l10n.more,
              icon: Icon(
                Icons.more_vert_rounded,
                size: 19,
                color: textColor.withAlpha(150),
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              onPressed: () => _showEventMenu(session, event, l10n),
            ),
          ],
        ),
      ),
    );
  }

  /// The library song for [event], but only when it belongs to the source and
  /// server that is active now. A journaled id is not unique across sources,
  /// so a song from another source must not be played or used for its cover.
  MyAudioMetadata? _eventSong(JournalSession session, JournalEvent event) {
    final song = library.id2Song[event.songId];
    if (song == null) {
      return null;
    }
    final eventSource = _eventSourceName(session, event);
    if (eventSource.isNotEmpty && eventSource != sourceType.name) {
      return null;
    }
    final ownKey = event.sourceKey?.trim() ?? '';
    final eventKey = ownKey.isNotEmpty ? ownKey : session.sourceKey.trim();
    if (eventKey.isNotEmpty && eventKey != playbackJournal.sourceKey) {
      return null;
    }
    return song;
  }

  String _eventSourceName(JournalSession session, JournalEvent event) {
    final own = event.sourceType?.trim() ?? '';
    return own.isNotEmpty ? own : session.sourceType.trim();
  }

  /// The cover for an event: the active library's picture when the song is
  /// playable, otherwise the journal's cached cover in its own source folder.
  MyPicture? _eventPicture(
    JournalSession session,
    JournalEvent event, {
    MyAudioMetadata? song,
  }) {
    final playable = song ?? _eventSong(session, event);
    if (playable != null) {
      return playable.picture;
    }
    final ref = session.coverRefFor(event);
    if (ref == null) {
      return null;
    }
    final path = journalCoverCachePath(ref);
    if (!File(path).existsSync()) {
      return null;
    }
    return MyPicture(ref.coverId, explicitPath: path);
  }

  /// First cover available for a run: its first kept track, then the queue
  /// snapshot (a live run has no finished events yet).
  MyPicture? _sessionPicture(JournalSession session) {
    for (final event in session.memoryEvents) {
      final picture = _eventPicture(session, event);
      if (picture != null) {
        return picture;
      }
    }
    if (session.queue.isEmpty) {
      return null;
    }
    final index = session.queueIndex.clamp(0, session.queue.length - 1);
    final track = session.queue[index];
    final song = library.id2Song[track.id];
    if (song != null && session.sourceKey == playbackJournal.sourceKey) {
      return song.picture;
    }
    final ref = session.coverRefForTrack(track);
    if (ref == null) {
      return null;
    }
    final path = journalCoverCachePath(ref);
    if (!File(path).existsSync()) {
      return null;
    }
    return MyPicture(ref.coverId, explicitPath: path);
  }

  void _playEvent(
    BuildContext sheetContext,
    JournalSession session,
    JournalEvent event,
    MyAudioMetadata? song,
    AppLocalizations l10n,
  ) {
    if (song == null) {
      // The song belongs to another source; there is nothing to play from
      // here, so offer the read-only details instead of a silent failure.
      _showEventMenu(session, event, l10n);
      return;
    }
    Navigator.of(sheetContext).pop();
    audioHandler.singlePlay(song);
    audioHandler.saveAllStates();
  }

  void _showEventMenu(
    JournalSession session,
    JournalEvent event,
    AppLocalizations l10n,
  ) {
    final song = _eventSong(session, event);
    if (song != null) {
      showSongOptions(context: context, song: song);
      return;
    }
    _showUnavailableEventMenu(session, event, l10n);
  }

  /// The three-dot menu for a song that is not in the active library: the
  /// diary can only offer its details and copying them, because playing it
  /// would require the source this memory came from.
  void _showUnavailableEventMenu(
    JournalSession session,
    JournalEvent event,
    AppLocalizations l10n,
  ) {
    final textColor = colorManager.getSpecificTextColor();
    final picture = _eventPicture(session, event);
    showActionMenuSheet(
      context,
      Builder(
        builder: (sheetContext) => ActionMenuSheet(
          title: event.title,
          onClose: () => Navigator.pop(sheetContext),
          info: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: textColor.withAlpha(14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                _coverWidget(
                  picture,
                  size: 58,
                  radius: 8,
                  placeholderIcon: Icons.music_note_rounded,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _eventSubtitle(event, l10n),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: textColor.withAlpha(160),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${_time(event.startedAt)}–${_time(event.endedAt)} · '
                        '${formatDuration(Duration(milliseconds: event.playedMs))} / '
                        '${formatDuration(Duration(milliseconds: event.durationMs))}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: textColor.withAlpha(140),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            ActionMenuTile(
              icon: Icons.copy_rounded,
              label: l10n.copyText,
              onTap: () {
                Navigator.pop(sheetContext);
                Clipboard.setData(ClipboardData(text: _eventCopyText(event)));
                showCenterMessage(l10n.copied);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _coverWidget(
    MyPicture? picture, {
    required double size,
    required double radius,
    required IconData placeholderIcon,
  }) {
    if (picture != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: CoverArtWidget(
          size: size,
          borderRadius: radius,
          picture: picture,
        ),
      );
    }
    final textColor = colorManager.getSpecificTextColor();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: textColor.withAlpha(18),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        placeholderIcon,
        size: size * 0.46,
        color: textColor.withAlpha(130),
      ),
    );
  }

  String _eventSubtitle(JournalEvent event, AppLocalizations l10n) {
    final artist = event.artist.trim().isEmpty
        ? l10n.unknown
        : event.artist.trim();
    final album = event.album.trim().isEmpty
        ? l10n.unknown
        : event.album.trim();
    return '$artist · $album';
  }

  String _eventCopyText(JournalEvent event) {
    final title = event.title.trim();
    final artist = event.artist.trim();
    final album = event.album.trim();
    final head = artist.isEmpty ? title : '$title - $artist';
    return album.isEmpty ? head : '$head ($album)';
  }

  void _showSessions(List<JournalSession> sessions, AppLocalizations l10n) {
    final textColor = colorManager.getSpecificTextColor();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (context) {
        return MySheet(
          height: 520,
          ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            itemCount: sessions.length,
            itemBuilder: (context, index) {
              final session = sessions[index];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: _coverWidget(
                  _sessionPicture(session),
                  size: 40,
                  radius: 8,
                  placeholderIcon: Icons.history_rounded,
                ),
                title: Text(
                  '${_dayKey(session.startedAt)} · '
                  '${_rangeText(session, l10n)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: textColor, fontSize: 14),
                ),
                subtitle: Text(
                  _sessionCounts(session, l10n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: textColor.withAlpha(135),
                  ),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: textColor.withAlpha(120),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _showDetail(session, l10n);
                },
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _restore(JournalSession session, AppLocalizations l10n) async {
    final songs = <MyAudioMetadata>[];
    for (final track in session.queue) {
      final song = library.id2Song[track.id];
      if (song != null) {
        songs.add(song);
      }
    }
    if (songs.isEmpty) {
      showCenterMessage(l10n.sessionNoSessions);
      return;
    }
    final index = session.queueIndex.clamp(0, songs.length - 1);
    await audioHandler.setPlayQueue(
      songs,
      session.playMode,
      targetIndex: index,
    );
  }

  /// The time range of a run. An open run that is on disk was repaired with
  /// its last activity as the end; only the live one says it is in progress.
  String _rangeText(JournalSession session, AppLocalizations l10n) {
    final started = _time(session.startedAt);
    if (session == playbackJournal.current) {
      return '$started – ${l10n.sessionOngoing}';
    }
    final end = session.endedAt ?? session.lastActivityAt;
    final endText = _dayKey(end) == _dayKey(session.startedAt)
        ? _time(end)
        : '${_dayKey(end)} ${_time(end)}';
    return '$started – $endText';
  }

  String _sessionCounts(JournalSession session, AppLocalizations l10n) =>
      '${l10n.sessionTracks(session.trackCount)} · '
      '${formatDuration(Duration(milliseconds: session.memoryListenedMs))} · '
      '${session.completedCount} ${l10n.sessionCompleted} · '
      '${session.skippedCount} ${l10n.sessionSkipped}';

  String _yearsAgoLabel(AppLocalizations l10n, int years) =>
      years == 1 ? l10n.sessionOneYearAgo : l10n.sessionYearsAgo(years);

  String _runsLabel(AppLocalizations l10n, int runs) =>
      runs == 1 ? l10n.sessionOneRun : l10n.sessionRuns(runs);

  static String _dayKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _time(DateTime date) =>
      '${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';
}
