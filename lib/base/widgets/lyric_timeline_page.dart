import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/lrc_document.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/metadata_write.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/data/ttml_setting.dart';
import 'package:lain/base/services/ttml_lyrics.dart';
import 'package:lain/base/widgets/lyric_search_dialog.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/base/widgets/ttml_editor_page.dart';
import 'package:lain/base/widgets/ttml_search_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:path/path.dart' as p;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Edits the line-level timestamps of one song's lyrics against its own audio.
///
/// Opened from the metadata editor it only returns the text; opened from a song
/// menu it writes the tag itself. Either way the value is written into the
/// embedded lyric tag - an existing `.lrc` sidecar is updated so other players
/// see it too, but a new sidecar is never created.
class LyricTimelinePage extends StatefulWidget {
  final MyAudioMetadata song;

  /// When true the page is a text picker for the metadata editor: it decodes no
  /// audio and pops the serialized lyrics instead of writing them.
  final bool returnOnly;

  const LyricTimelinePage({
    super.key,
    required this.song,
    required this.returnOnly,
  });

  @override
  State<LyricTimelinePage> createState() => _LyricTimelinePageState();
}

class _LyricTimelinePageState extends State<LyricTimelinePage> {
  late final MyAudioMetadata song = widget.song;

  final _itemScrollController = ItemScrollController();

  /// The player state to put back when this page closes.
  LyricPreviewBookmark? _bookmark;

  LrcDocument? _document;
  String _originalText = '';
  bool _ttml = false;
  bool _dirty = false;
  bool _saving = false;
  bool _playing = false;

  int? _activeIndex;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  final Map<String, TextEditingController> _stampControllers = {};
  final Map<String, TextEditingController> _primaryControllers = {};
  final Map<String, TextEditingController> _secondaryControllers = {};

  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final text = await _initialLyrics(song);
    if (!mounted) {
      return;
    }
    _originalText = text;
    _ttml = looksLikeTtml(text);
    // The main player is borrowed for the preview, so the editor has exactly
    // the controls and the sound the rest of the app has; entering the page
    // pauses the current track first, and leaving it puts that back.
    await _startPreview();
    if (_ttml) {
      // The page still needs a document object to build against; it is empty
      // on purpose, and the body shows the "not editable" note instead of rows.
      _document = LrcDocument.parse('');
      setState(() {});
      return;
    }
    _document = LrcDocument.parse(text);
    _buildControllers();
    _activeIndex = _document!.groups.isEmpty
        ? null
        : _indexForPosition(
            _document!.groups,
            _position + Duration(milliseconds: song.lyricsTimeOffset),
          );
    setState(() {});
    final active = _activeIndex;
    if (active != null) {
      _reveal(active);
    }
  }

  Future<void> _startPreview() async {
    final path = song.path;
    if (path == null || !File(path).existsSync()) {
      return;
    }
    // The page opens paused on the current playhead: if this song is already
    // the one loaded, that is its position, otherwise the start of the file.
    final current = currentSongNotifier.value;
    final startAt = current?.id == song.id
        ? audioHandler.getPosition()
        : Duration.zero;
    try {
      _bookmark = await audioHandler.startLyricPreview(
        song,
        autoPlay: false,
        start: startAt,
      );
    } catch (e) {
      logger.output('[lyric timeline] preview start failed: $e');
      return;
    }
    _playing = isPlayingNotifier.value;
    isPlayingNotifier.addListener(_onPlayingChanged);
    _positionSub = audioHandler.getPositionStream().listen(_onPosition);
    _position = audioHandler.getPosition();
    _durationSub = audioHandler.getDurationStream().listen((duration) {
      if (mounted) {
        setState(() => _duration = duration);
      }
    });
    final knownDuration = audioHandler.getCurrentDuration();
    if (knownDuration > Duration.zero) {
      _duration = knownDuration;
    }
  }

  void _onPlayingChanged() {
    if (mounted) {
      setState(() => _playing = isPlayingNotifier.value);
    }
  }

  /// Follows playback: the line under the playhead becomes active and is
  /// centred. While paused only a tap/seek changes the active line.
  void _onPosition(Duration position) {
    if (!mounted) {
      return;
    }
    setState(() => _position = position);
    if (!isPlayingNotifier.value) {
      return;
    }
    final groups = _document?.groups;
    if (groups == null || groups.isEmpty) {
      return;
    }
    final index = _indexForPosition(
      groups,
      position + Duration(milliseconds: song.lyricsTimeOffset),
    );
    if (index == null || index == _activeIndex) {
      return;
    }
    setState(() => _activeIndex = index);
    _reveal(index, alignment: 0.5);
  }

  /// The line being sung at [position]: the latest line whose timestamp has
  /// been reached, or the first timed line before it.
  int? _indexForPosition(List<LrcLineGroup> groups, Duration position) {
    int? best;
    Duration? bestStart;
    int? firstTimed;
    for (var i = 0; i < groups.length; i++) {
      final start = groups[i].start;
      if (start == null) {
        continue;
      }
      firstTimed ??= i;
      if (start <= position && (bestStart == null || start >= bestStart)) {
        best = i;
        bestStart = start;
      }
    }
    return best ?? firstTimed;
  }

  /// Hands the player back to what it was playing before this page opened.
  Future<void> _restorePlayback() async {
    final bookmark = _bookmark;
    if (bookmark == null) {
      return;
    }
    _bookmark = null;
    try {
      await audioHandler.stopLyricPreview(bookmark);
    } catch (e) {
      logger.output('[lyric timeline] preview restore failed: $e');
    }
  }

  Future<String> _initialLyrics(MyAudioMetadata song) async {
    final embedded = song.lyrics;
    if (embedded != null && embedded.trim().isNotEmpty) {
      return embedded;
    }
    final path = song.path;
    if (path == null) {
      return '';
    }
    final stem = path.substring(0, path.lastIndexOf('.'));
    for (final ext in const ['.lrc', '.ttml', '.xml']) {
      final file = File('$stem$ext');
      if (file.existsSync()) {
        try {
          final text = await file.readAsString();
          if (text.trim().isNotEmpty) {
            return text;
          }
        } catch (e) {
          logger.output('[lyric timeline] sidecar read failed: $e');
        }
      }
    }
    return '';
  }

  void _buildControllers() {
    for (final group in _document?.groups ?? const <LrcLineGroup>[]) {
      _stampControllers[group.localId] = TextEditingController(
        text: group.start == null ? '' : formatLrcTimestamp(group.start!),
      );
      _primaryControllers[group.localId] = TextEditingController(
        text: group.primary,
      );
      _secondaryControllers[group.localId] = TextEditingController(
        text: group.secondary ?? '',
      );
    }
  }

  void _disposeControllers() {
    for (final controller in [
      ..._stampControllers.values,
      ..._primaryControllers.values,
      ..._secondaryControllers.values,
    ]) {
      controller.dispose();
    }
    _stampControllers.clear();
    _primaryControllers.clear();
    _secondaryControllers.clear();
  }

  @override
  void dispose() {
    isPlayingNotifier.removeListener(_onPlayingChanged);
    _positionSub?.cancel();
    _durationSub?.cancel();
    unawaited(_restorePlayback());
    _disposeControllers();
    super.dispose();
  }

  bool get _hasUnsavedChanges => _dirty;

  void _markDirty() {
    if (!_dirty) {
      _dirty = true;
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) {
      return true;
    }
    final l10n = AppLocalizations.of(context);
    return showConfirmDialog(context, l10n.discardChanges);
  }

  // ---- actions -------------------------------------------------------------

  /// Focuses a line and seeks playback to its timestamp. Works for any line
  /// the user can reach, not only the one the playhead is on.
  void _select(int index, {bool seek = true}) {
    final groups = _document?.groups;
    if (groups == null || index < 0 || index >= groups.length) {
      return;
    }
    setState(() => _activeIndex = index);
    final start = groups[index].start;
    if (seek && start != null) {
      unawaited(audioHandler.seek(start));
    }
    _reveal(index);
  }

  void _moveSelection(int delta) {
    final groups = _document?.groups;
    if (groups == null || groups.isEmpty) {
      return;
    }
    final next = ((_activeIndex ?? 0) + delta).clamp(0, groups.length - 1);
    _select(next);
  }

  void _reveal(int index, {double alignment = 0.35}) {
    final groups = _document?.groups;
    if (groups == null || index < 0 || index >= groups.length) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_itemScrollController.isAttached) {
        return;
      }
      _itemScrollController.scrollTo(
        index: index,
        duration: const Duration(milliseconds: 220),
        alignment: alignment,
      );
    });
  }

  Future<void> _stamp() async {
    final groups = _document?.groups;
    if (groups == null || groups.isEmpty) {
      return;
    }
    final index = _activeIndex ?? 0;
    final group = groups[index];
    group.start = _position;
    _stampControllers[group.localId]?.text = formatLrcTimestamp(_position);
    _markDirty();
    final next = index < groups.length - 1 ? index + 1 : index;
    setState(() => _activeIndex = next);
    _reveal(next);
  }

  void _commitTimestamp(LrcLineGroup group) {
    final controller = _stampControllers[group.localId];
    if (controller == null) {
      return;
    }
    if (controller.text.trim().isEmpty) {
      group.start = null;
      _markDirty();
      return;
    }
    final parsed = parseLrcTimestampInput(controller.text);
    if (parsed == null) {
      controller.text = group.start == null
          ? ''
          : formatLrcTimestamp(group.start!);
      showCenterMessage(AppLocalizations.of(context).invalidTimeFormat);
      return;
    }
    group.start = parsed;
    controller.text = formatLrcTimestamp(parsed);
    _markDirty();
  }

  void _addSecondary() {
    final groups = _document?.groups;
    if (groups == null || groups.isEmpty) {
      return;
    }
    final index = _activeIndex ?? 0;
    final group = groups[index];
    if (group.secondary != null) {
      return;
    }
    group.secondary = '';
    _secondaryControllers[group.localId] = TextEditingController();
    _markDirty();
    setState(() {});
  }

  void _addBelow() {
    final document = _document;
    if (document == null) {
      return;
    }
    final index = _activeIndex ?? document.groups.length - 1;
    final above = document.groups.isEmpty
        ? null
        : document.groups[index.clamp(0, document.groups.length - 1)];
    final start = above?.start == null
        ? null
        : above!.start! + const Duration(milliseconds: 100);
    final group = LrcLineGroup(
      'lrc-${DateTime.now().microsecondsSinceEpoch}',
      start,
      '',
    );
    document.groups.insert(above == null ? 0 : index + 1, group);
    _stampControllers[group.localId] = TextEditingController(
      text: start == null ? '' : formatLrcTimestamp(start),
    );
    _primaryControllers[group.localId] = TextEditingController();
    _secondaryControllers[group.localId] = TextEditingController();
    _markDirty();
    final newIndex = above == null ? 0 : index + 1;
    setState(() => _activeIndex = newIndex);
    _reveal(newIndex);
  }

  void _deleteGroup() {
    final document = _document;
    if (document == null || document.groups.isEmpty) {
      return;
    }
    final index = (_activeIndex ?? 0).clamp(0, document.groups.length - 1);
    final group = document.groups[index];
    final secondary = group.secondary;
    if (secondary == null) {
      document.groups.removeAt(index);
      _removeControllers(group.localId);
      if (document.groups.isEmpty) {
        _activeIndex = null;
      } else {
        _activeIndex = index >= document.groups.length
            ? document.groups.length - 1
            : index;
      }
    } else {
      // Deleting the primary line promotes its secondary to primary, which is
      // what the reference editor does; the words are not thrown away.
      group.primary = secondary;
      group.secondary = null;
      _primaryControllers[group.localId]?.text = secondary;
      _secondaryControllers.remove(group.localId)?.dispose();
    }
    _markDirty();
    setState(() {});
  }

  void _removeControllers(String localId) {
    _stampControllers.remove(localId)?.dispose();
    _primaryControllers.remove(localId)?.dispose();
    _secondaryControllers.remove(localId)?.dispose();
  }

  void _stripWordTimestamps() {
    final document = _document;
    if (document == null || !document.hasWordTimestamps) {
      return;
    }
    document.stripWordTimestamps();
    for (final group in document.groups) {
      _primaryControllers[group.localId]?.text = group.primary;
      _secondaryControllers[group.localId]?.text = group.secondary ?? '';
    }
    _markDirty();
    setState(() {});
  }

  Future<void> _bakeOffset() async {
    final document = _document;
    if (document == null || song.lyricsTimeOffset == 0) {
      return;
    }
    final offset = song.lyricsTimeOffset;
    document.bakeOffset(offset);
    song.lyricsTimeOffset = 0;
    await library.updateLyricsTimeOffset(song);
    for (final group in document.groups) {
      _stampControllers[group.localId]?.text = group.start == null
          ? ''
          : formatLrcTimestamp(group.start!);
    }
    _markDirty();
    setState(() {});
  }

  Future<void> _reset() async {
    if (_dirty && !await _confirmDiscard()) {
      return;
    }
    _disposeControllers();
    setState(() {
      _document = LrcDocument.parse(_originalText);
      _ttml = looksLikeTtml(_originalText);
      _dirty = false;
      _activeIndex = _document!.groups.isEmpty ? null : 0;
    });
    _buildControllers();
    setState(() {});
  }

  /// Replaces the whole document from a plain text box. Everything the line
  /// editor shows is derived from this text, so applying it re-parses and
  /// rebuilds the rows; an empty box is a valid document with no lines.
  Future<void> _editSource() async {
    final document = _document;
    if (document == null || _saving) {
      return;
    }
    final current = document.serialize();
    final text = await showAnimationDialog<String>(
      context: context,
      child: _LyricSourceDialog(initialText: current),
    );
    if (!mounted || text == null || text == current) {
      return;
    }
    if (looksLikeTtml(text)) {
      showCenterMessage(AppLocalizations.of(context).ttmlNotEditable);
      return;
    }
    _disposeControllers();
    _markDirty();
    setState(() {
      _document = LrcDocument.parse(text);
      _activeIndex = null;
    });
    _buildControllers();
    setState(() {});
  }

  Future<void> _searchLyrics() async {
    final text = await showAnimationDialog<String>(
      context: context,
      child: LyricSearchDialog(song: song),
    );
    if (text == null || !mounted) {
      return;
    }
    _disposeControllers();
    final document = LrcDocument.parse(text);
    setState(() {
      _document = document;
      _ttml = looksLikeTtml(text);
      _dirty = true;
      _activeIndex = document.groups.isEmpty ? null : 0;
    });
    _buildControllers();
    setState(() {});
    final active = _activeIndex;
    if (active != null) {
      _reveal(active);
    }
  }

  /// Searches a configured TTML server for this song's lyrics and applies the
  /// chosen one. The TTML editor (per-word) is still the timeline editor's
  /// line-level one, so a TTML picked here is applied and the page closes.
  /// Opens the per-word TTML editor. The edited TTML is written by that page
  /// (or returned when this page is in return-only mode).
  Future<void> _openTtmlEditor() async {
    final result = await Navigator.of(context).push<Object?>(
      settingsPageRoute<Object?>(
        () => TtmlEditorPage(
          song: song,
          text: _originalText,
          returnOnly: widget.returnOnly,
        ),
      ),
    );
    if (!mounted || result == null) {
      return;
    }
    if (result is String) {
      if (widget.returnOnly) {
        Navigator.of(context).pop(result);
        return;
      }
      setState(() {
        _ttml = true;
        _document = LrcDocument.parse('');
        _originalText = result;
        _dirty = false;
        _activeIndex = null;
      });
      return;
    }
    // The editor applied the TTML itself; stay on this page unless the caller
    // expects the text back.
    if (widget.returnOnly) {
      final text = song.lyrics ?? '';
      if (text.isNotEmpty) {
        Navigator.of(context).pop(text);
      }
      return;
    }
    setState(() {
      _ttml = true;
      _document = LrcDocument.parse('');
      _dirty = false;
      _activeIndex = null;
    });
  }

  Future<void> _searchTtml() async {
    final l10n = AppLocalizations.of(context);
    if (!ttmlServiceAvailable) {
      showCenterMessage(l10n.ttmlNoServer, duration: 4000);
      return;
    }
    if (!await _confirmDiscard()) {
      return;
    }
    if (!mounted) {
      return;
    }
    final result = await showAnimationDialog<TtmlSearchResult>(
      context: context,
      child: TtmlSearchDialog(song: song),
    );
    if (result == null || !mounted) {
      return;
    }
    final ok = await applyTtmlLyrics(song, result.ttml);
    if (!mounted) {
      return;
    }
    if (!ok) {
      showCenterMessage(l10n.saveFailed);
      return;
    }
    showCenterMessage(l10n.ttmlApplied);
    if (widget.returnOnly) {
      // Opened from the metadata sheet: hand the text back so the sheet's
      // field shows it. Popping a bool here completed a Route<String> with a
      // bool, which corrupted the navigator and broke the back gesture.
      Navigator.of(context).pop(result.ttml);
      return;
    }
    // Opened from a song menu: stay here on a valid route. The editor shows
    // the word-level state now, and the user can back out normally.
    setState(() {
      _ttml = true;
      _document = LrcDocument.parse('');
      _originalText = result.ttml;
      _dirty = false;
      _activeIndex = null;
    });
  }

  Future<void> _save() async {
    final document = _document;
    if (document == null || _saving) {
      return;
    }
    final text = document.serialize();
    if (widget.returnOnly) {
      Navigator.of(context).pop(text);
      return;
    }
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context);
    final ok = await writeSongTags(
      song: song,
      lyrics: text,
      lyricsChanged: true,
    );
    if (!mounted) {
      return;
    }
    if (ok) {
      await _updateExistingSidecar(text);
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      showCenterMessage(l10n.saveSuccessfully);
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _saving = false);
    showCenterMessage(l10n.saveFailed);
  }

  /// Writes the same text to a sidecar that already exists, so other players
  /// see it; a song without one is left without one.
  Future<void> _updateExistingSidecar(String text) async {
    final path = song.path;
    if (path == null) {
      return;
    }
    final stem = path.substring(0, path.lastIndexOf('.'));
    final sidecar = File('$stem.lrc');
    try {
      if (sidecar.existsSync()) {
        await sidecar.writeAsString(text);
      }
    } catch (e) {
      logger.output('[lyric timeline] sidecar update failed: $e');
      if (mounted) {
        showCenterMessage(AppLocalizations.of(context).sidecarUpdateFailed);
      }
    }
  }

  void _seek(int seconds) {
    final target = _position + Duration(seconds: seconds);
    final clamped = Duration(
      milliseconds: target.inMilliseconds.clamp(0, _duration.inMilliseconds),
    );
    unawaited(audioHandler.seek(clamped));
    _selectNearest(clamped);
  }

  void _selectNearest(Duration position) {
    final groups = _document?.groups;
    if (groups == null || groups.isEmpty) {
      return;
    }
    var best = 0;
    Duration? bestDiff;
    for (var i = 0; i < groups.length; i++) {
      final start = groups[i].start;
      if (start == null) {
        continue;
      }
      final diff = (start - position).abs();
      if (bestDiff == null || diff < bestDiff) {
        bestDiff = diff;
        best = i;
      }
    }
    _select(best, seek: false);
  }

  // ---- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    assert(isLocalLibrary);
    final l10n = AppLocalizations.of(context);

    if (_document == null) {
      return opaqueSettingsPage(
        context: context,
        title: l10n.lyricTimeline,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          return;
        }
        if (await _confirmDiscard() && context.mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, shift: true): _stamp,
          const SingleActivator(LogicalKeyboardKey.space, shift: true): () =>
              _togglePlay(),
          const SingleActivator(
            LogicalKeyboardKey.arrowLeft,
            shift: true,
          ): () =>
              _seek(-5),
          const SingleActivator(
            LogicalKeyboardKey.arrowRight,
            shift: true,
          ): () =>
              _seek(5),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _moveSelection(-1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _moveSelection(1),
        },
        child: opaqueSettingsPage(
          context: context,
          title: l10n.lyricTimeline,
          body: Column(
            children: [
              _songHeader(context),
              _toolbar(context),
              _playerSection(context),
              if (song.lyricsTimeOffset != 0) _offsetSection(context),
              if (_document!.hasWordTimestamps) _wordTimestampSection(context),
              Expanded(child: _list(context)),
            ],
          ),
        ),
      ),
    );
  }

  /// The lyric actions, moved from the page's top bar into the page body.
  ///
  /// The top bar ran out of room once "search TTML" joined search / restore /
  /// save, and on a phone a horizontal row of four labels is fragile. A wrap
  /// keeps them readable and puts the lyrics format next to them.
  Widget _toolbar(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    // The badge describes what is on screen, including a raw-text edit made
    // on this page; the original text is only what "restore" goes back to.
    final format = _ttml
        ? LyricsFormat.ttml
        : detectLyricsFormat(_document?.serialize() ?? _originalText);
    final label = switch (format) {
      LyricsFormat.plain => l10n.lyricsFormatPlain,
      LyricsFormat.lrc => l10n.lyricsFormatLrc,
      LyricsFormat.enhancedLrc => l10n.lyricsFormatEnhancedLrc,
      LyricsFormat.ttml => l10n.lyricsFormatTtml,
    };
    final style = TextButton.styleFrom(
      foregroundColor: textColor,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      visualDensity: VisualDensity.compact,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: colorManager.getSpecificDividerColor().withAlpha(80),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${l10n.lyricsFormat}: $label',
              style: TextStyle(fontSize: 11, color: textColor),
            ),
          ),
          TextButton.icon(
            style: style,
            onPressed: _saving ? null : _searchLyrics,
            icon: const Icon(Icons.search_rounded, size: 18),
            label: Text(l10n.searchLyrics),
          ),
          TextButton.icon(
            style: style,
            onPressed: _saving ? null : _searchTtml,
            icon: const Icon(Icons.timer_outlined, size: 18),
            label: Text(l10n.ttmlSearch),
          ),
          if (!_ttml)
            TextButton.icon(
              style: style,
              onPressed: _saving ? null : _editSource,
              icon: const Icon(Icons.notes_rounded, size: 18),
              label: Text(l10n.editLyricSource),
            ),
          TextButton.icon(
            style: style,
            onPressed: _saving ? null : _reset,
            icon: const Icon(Icons.restore_rounded, size: 18),
            label: Text(l10n.restoreLyrics),
          ),
          if (!_ttml)
            TextButton.icon(
              style: style,
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(l10n.save),
            ),
        ],
      ),
    );
  }

  Widget _songHeader(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Row(
        children: [
          CoverArtWidget(picture: song.picture, size: 104, borderRadius: 10),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title ?? p.basenameWithoutExtension(song.path ?? ''),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${song.artist ?? ''} - ${song.album ?? ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withAlpha(150),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _togglePlay() {
    if (isPlayingNotifier.value) {
      unawaited(audioHandler.pause());
    } else {
      unawaited(audioHandler.play());
    }
  }

  Widget _playerSection(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    return AppleFormSection(
      divided: false,
      children: [
        appleFormRow(
          AppLocalizations.of(context).progress,
          Text(
            '${formatLrcTimestamp(_position)} / '
            '${formatLrcTimestamp(_duration)}',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 14, color: textColor),
          ),
        ),
        Slider(
          value: _duration.inMilliseconds == 0
              ? 0
              : _position.inMilliseconds
                    .clamp(0, _duration.inMilliseconds)
                    .toDouble(),
          max: _duration.inMilliseconds == 0
              ? 1
              : _duration.inMilliseconds.toDouble(),
          onChanged: (value) {
            final target = Duration(milliseconds: value.round());
            setState(() => _position = target);
          },
          onChangeEnd: (value) {
            final target = Duration(milliseconds: value.round());
            unawaited(audioHandler.seek(target));
            _selectNearest(target);
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.replay_5_rounded),
              color: textColor,
              onPressed: () => _seek(-5),
            ),
            IconButton(
              icon: Icon(
                _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
              color: textColor,
              iconSize: 32,
              onPressed: _togglePlay,
            ),
            IconButton(
              icon: const Icon(Icons.forward_5_rounded),
              color: textColor,
              onPressed: () => _seek(5),
            ),
            const SizedBox(width: 12),
            TextButton.icon(
              onPressed: _stamp,
              icon: Icon(Icons.schedule_rounded, color: textColor),
              label: Text(
                AppLocalizations.of(context).stamp,
                style: TextStyle(color: textColor),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _offsetSection(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppleFormSection(
      divided: false,
      children: [
        appleFormRow(
          l10n.playbackOffset,
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                '${song.lyricsTimeOffset > 0 ? '+' : ''}'
                '${(song.lyricsTimeOffset / 1000).toStringAsFixed(2)}s',
                style: TextStyle(
                  fontSize: 14,
                  color: colorManager.getSpecificTextColor(),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: _bakeOffset,
                child: Text(
                  l10n.bakeOffset,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _wordTimestampSection(BuildContext context) {
    return AppleFormSection(
      divided: false,
      children: [
        appleFormRow(
          AppLocalizations.of(context).wordTimestamps,
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _stripWordTimestamps,
              child: Text(
                AppLocalizations.of(context).stripWordTimestamps,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    if (_ttml) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.ttmlNotEditable,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: textColor.withAlpha(150)),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: 200,
                child: appleFilledButton(l10n.ttmlEditWords, _openTtmlEditor),
              ),
            ],
          ),
        ),
      );
    }
    final groups = _document!.groups;
    if (groups.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.noLyricLines,
              style: TextStyle(fontSize: 14, color: textColor.withAlpha(150)),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 180,
              child: appleFilledButton(l10n.addLine, _addBelow),
            ),
          ],
        ),
      );
    }
    return ScrollablePositionedList.builder(
      itemScrollController: _itemScrollController,
      padding: EdgeInsets.only(bottom: contentBottomInset(context), top: 6),
      itemCount: groups.length,
      itemBuilder: (context, index) => _row(context, groups[index], index),
    );
  }

  Widget _row(BuildContext context, LrcLineGroup group, int index) {
    final textColor = colorManager.getSpecificTextColor();
    final selected = _activeIndex == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _select(index),
      child: Container(
        color: selected ? textColor.withAlpha(38) : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 86,
              child: TextField(
                controller: _stampControllers[group.localId],
                onTap: () => _select(index),
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  color: textColor,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
                cursorColor: textColor,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: '00:00.00',
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                ),
                onSubmitted: (_) => _commitTimestamp(group),
                onEditingComplete: () => _commitTimestamp(group),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _primaryControllers[group.localId],
                    onTap: () => _select(index),
                    style: TextStyle(fontSize: 15, color: textColor),
                    cursorColor: textColor,
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 6),
                    ),
                    onChanged: (value) {
                      group.primary = value;
                      _markDirty();
                    },
                  ),
                  if (group.secondary != null)
                    TextField(
                      controller: _secondaryControllers[group.localId],
                      onTap: () => _select(index),
                      style: TextStyle(
                        fontSize: 13,
                        color: textColor.withAlpha(170),
                      ),
                      cursorColor: textColor,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: '翻译',
                        hintStyle: TextStyle(
                          fontSize: 13,
                          color: textColor.withAlpha(90),
                        ),
                        contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      ),
                      onChanged: (value) {
                        group.secondary = value;
                        _markDirty();
                      },
                    ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.schedule_rounded),
              color: textColor,
              onPressed: () {
                _select(index, seek: false);
                _stamp();
              },
            ),
            PopupMenuButton<String>(
              color: colorManager.getSpecificOpaqueBgColor(),
              icon: Icon(Icons.more_vert_rounded, color: textColor),
              onSelected: (value) {
                _select(index, seek: false);
                switch (value) {
                  case 'secondary':
                    _addSecondary();
                  case 'below':
                    _addBelow();
                  case 'delete':
                    _deleteGroup();
                }
              },
              itemBuilder: (context) {
                final l10n = AppLocalizations.of(context);
                return [
                  PopupMenuItem(
                    value: 'secondary',
                    enabled: group.secondary == null,
                    child: Text(l10n.addSecondaryLine),
                  ),
                  PopupMenuItem(value: 'below', child: Text(l10n.addLineBelow)),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      l10n.delete,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The whole lyric file in one text box, for pasting a better version, fixing
/// a broken tag or clearing the lyrics outright.
class _LyricSourceDialog extends StatefulWidget {
  const _LyricSourceDialog({required this.initialText});

  final String initialText;

  @override
  State<_LyricSourceDialog> createState() => _LyricSourceDialogState();
}

class _LyricSourceDialogState extends State<_LyricSourceDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void initState() {
    super.initState();
    // The line/character counter follows the text, so the header tells how
    // much was pasted without scrolling to the end.
    _controller.addListener(_refreshStats);
  }

  void _refreshStats() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_refreshStats);
    _controller.dispose();
    super.dispose();
  }

  int get _lineCount {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      return 0;
    }
    return '\n'.allMatches(text).length + 1;
  }

  int get _characterCount =>
      _controller.text.replaceAll(RegExp(r'\s'), '').length;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    final accent = colorManager.getSpecificIconColor();
    final size = MediaQuery.sizeOf(context);
    final editorHeight = (size.height * 0.48).clamp(200.0, 440.0);
    return SizedBox(
      width: (size.width - 40).clamp(300.0, 560.0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accent.withAlpha(24),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.notes_rounded, size: 18, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.editLyricSource,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        l10n.lyricSourceHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.3,
                          color: textColor.withAlpha(120),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    l10n.lyricSourceStats(_lineCount, _characterCount),
                    style: TextStyle(
                      fontSize: 11,
                      color: textColor.withAlpha(110),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              height: editorHeight,
              decoration: BoxDecoration(
                color: textColor.withAlpha(8),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: textColor.withAlpha(30)),
              ),
              child: TextField(
                controller: _controller,
                expands: true,
                maxLines: null,
                minLines: null,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                cursorColor: accent,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  letterSpacing: 0.1,
                  color: textColor,
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Menlo', 'Consolas', 'Courier New'],
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  hintText: '[00:12.34]',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: textColor.withAlpha(70),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: textColor.withAlpha(160),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 9,
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10n.cancel, style: const TextStyle(fontSize: 14)),
                ),
                const SizedBox(width: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: accent.withAlpha(20),
                    foregroundColor: accent,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => Navigator.pop(context, _controller.text),
                  child: Text(
                    l10n.apply,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
