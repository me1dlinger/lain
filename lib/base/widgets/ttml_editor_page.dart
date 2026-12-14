import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/ttml_setting.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/ttml_editor.dart';
import 'package:lain/base/services/ttml_lyrics.dart';
import 'package:lain/base/widgets/ttml_search_dialog.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// Per-word editor for a TTML lyric.
///
/// The document is kept as parsed XML and only the timing attributes of the
/// paragraphs and words are changed, so metadata (`amll:meta`), translations,
/// romanisations and anything the UI does not show survive a save.
class TtmlEditorPage extends StatefulWidget {
  const TtmlEditorPage({
    super.key,
    required this.song,
    required this.text,
    this.returnOnly = false,
  });

  final MyAudioMetadata song;

  /// The TTML to edit.
  final String text;

  /// When true the edited text is returned to the caller instead of being
  /// written to the song (the metadata sheet saves tags itself).
  final bool returnOnly;

  @override
  State<TtmlEditorPage> createState() => _TtmlEditorPageState();
}

class _TtmlEditorPageState extends State<TtmlEditorPage> {
  EditableTtml? _ttml;
  String? _parseError;
  bool _dirty = false;
  bool _saving = false;

  final List<String> _history = [];

  int? _selectedParagraph;
  int? _selectedWord;

  LyricPreviewBookmark? _bookmark;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _startingPreview = false;

  @override
  void initState() {
    super.initState();
    try {
      _ttml = EditableTtml.parse(widget.text);
    } catch (e) {
      _parseError = '$e';
    }
    unawaited(_startPreview());
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    isPlayingNotifier.removeListener(_onPlayingChanged);
    unawaited(_stopPreview());
    super.dispose();
  }

  Future<void> _startPreview() async {
    if (_startingPreview) {
      return;
    }
    _startingPreview = true;
    try {
      final currentPosition =
          currentSongNotifier.value?.id == widget.song.id
          ? audioHandler.getPosition()
          : Duration.zero;
      _bookmark = await audioHandler.startLyricPreview(
        widget.song,
        autoPlay: false,
        start: currentPosition,
      );
      _positionSub = audioHandler.getPositionStream().listen((position) {
        if (mounted) {
          setState(() => _position = position);
        }
      });
      _durationSub = audioHandler.getDurationStream().listen((duration) {
        if (mounted && duration > Duration.zero) {
          setState(() => _duration = duration);
        }
      });
      isPlayingNotifier.addListener(_onPlayingChanged);
      if (mounted) {
        setState(() {
          _position = audioHandler.getPosition();
          _duration = audioHandler.getCurrentDuration();
          _playing = isPlayingNotifier.value;
        });
      }
    } catch (e) {
      logger.output('[ttml editor] preview failed: $e');
    } finally {
      _startingPreview = false;
    }
  }

  void _onPlayingChanged() {
    if (mounted) {
      setState(() => _playing = isPlayingNotifier.value);
    }
  }

  Future<void> _stopPreview() async {
    final bookmark = _bookmark;
    _bookmark = null;
    if (bookmark == null) {
      return;
    }
    try {
      await audioHandler.stopLyricPreview(bookmark);
    } catch (e) {
      logger.output('[ttml editor] preview stop failed: $e');
    }
  }

  void _mutate(void Function(EditableTtml ttml) change) {
    final ttml = _ttml;
    if (ttml == null) {
      return;
    }
    _history.add(ttml.serialize());
    if (_history.length > 20) {
      _history.removeAt(0);
    }
    change(ttml);
    _dirty = true;
    setState(() {});
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) {
      return true;
    }
    return showConfirmDialog(
      context,
      AppLocalizations.of(context).discardChanges,
    );
  }

  TtmlWord? get _selectedWordValue {
    final ttml = _ttml;
    final paragraphIndex = _selectedParagraph;
    final wordIndex = _selectedWord;
    if (ttml == null || paragraphIndex == null || wordIndex == null) {
      return null;
    }
    final paragraphs = ttml.paragraphs;
    if (paragraphIndex < 0 || paragraphIndex >= paragraphs.length) {
      return null;
    }
    final words = paragraphs[paragraphIndex].words;
    if (wordIndex < 0 || wordIndex >= words.length) {
      return null;
    }
    return words[wordIndex];
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    final ttml = _ttml;
    if (ttml == null) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final text = ttml.serialize();
    if (widget.returnOnly) {
      Navigator.of(context).pop(text);
      return;
    }
    setState(() => _saving = true);
    await _stopPreview();
    final ok = await applyTtmlLyrics(widget.song, text);
    if (!mounted) {
      return;
    }
    setState(() => _saving = false);
    if (!ok) {
      showCenterMessage(l10n.saveFailed);
      return;
    }
    showCenterMessage(l10n.ttmlApplied);
    Navigator.of(context).pop(true);
  }

  Future<void> _searchAgain() async {
    final l10n = AppLocalizations.of(context);
    if (activeTtmlServer == null) {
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
      child: TtmlSearchDialog(song: widget.song),
    );
    if (result == null || !mounted) {
      return;
    }
    try {
      setState(() {
        _ttml = EditableTtml.parse(result.ttml);
        _parseError = null;
        _dirty = true;
        _history.clear();
        _selectedParagraph = null;
        _selectedWord = null;
      });
    } catch (e) {
      showCenterMessage('${l10n.operationFailed}: $e');
    }
  }

  Future<void> _pickSplit(TtmlWord word) async {
    final text = word.text;
    if (text.length < 2) {
      return;
    }
    final choice = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(AppLocalizations.of(context).ttmlSplit),
        children: [
          for (var i = 1; i < text.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(i),
              child: Text('"${text.substring(0, i)}"  |  '
                  '"${text.substring(i)}"'),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) {
      return;
    }
    final paragraphIndex = _selectedParagraph;
    if (paragraphIndex == null) {
      return;
    }
    _mutate(
      (ttml) => ttml.splitWordAt(
        ttml.paragraphs[paragraphIndex],
        _selectedWord ?? 0,
        choice,
      ),
    );
  }

  String _fmt(Duration duration) {
    final total = duration.inMilliseconds;
    final minutes = (total ~/ 60000).toString().padLeft(2, '0');
    final seconds = ((total % 60000) ~/ 1000).toString().padLeft(2, '0');
    final millis = (total % 1000).toString().padLeft(3, '0');
    return '$minutes:$seconds.$millis';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    final ttml = _ttml;
    if (ttml == null) {
      return Scaffold(
        backgroundColor: colorManager.getSpecificOpaqueBgColor(),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '${l10n.ttmlInvalid}\n${_parseError ?? ''}',
                textAlign: TextAlign.center,
                style: TextStyle(color: textColor),
              ),
            ),
          ),
        ),
      );
    }
    final paragraphs = ttml.paragraphs;
    final current = ttml.paragraphIndexAt(_position);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) {
          return;
        }
        if (await _confirmDiscard() && context.mounted) {
          setState(() => _dirty = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: colorManager.getSpecificOpaqueBgColor(),
        body: SafeArea(
          child: Column(
            children: [
              _header(context, textColor),
              _playerBar(context, textColor),
              Expanded(child: _paragraphList(context, paragraphs, current)),
              if (_selectedWordValue != null) _wordActions(context),
              _footer(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, Color textColor) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      child: Row(
        children: [
          IconButton(
            icon: Icon(Icons.arrow_back_ios_new_rounded, color: textColor),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.ttmlWordEditor,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                Text(
                  '${getTitle(widget.song)} · ${getArtist(widget.song)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withAlpha(150),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.ttmlSearch,
            icon: Icon(Icons.download_for_offline_outlined, color: textColor),
            onPressed: _searchAgain,
          ),
          IconButton(
            tooltip: l10n.undo,
            icon: Icon(Icons.undo_rounded, color: textColor),
            onPressed: _history.isEmpty
                ? null
                : () {
                    final previous = _history.removeLast();
                    setState(() {
                      _ttml = EditableTtml.parse(previous);
                      _dirty = true;
                    });
                  },
          ),
        ],
      ),
    );
  }

  Widget _playerBar(BuildContext context, Color textColor) {
    final l10n = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colorManager.getSpecificDividerColor().withAlpha(50),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: textColor,
            ),
            onPressed: () {
              if (_playing) {
                audioHandler.pause();
              } else {
                audioHandler.play();
              }
            },
          ),
          IconButton(
            icon: Icon(Icons.replay_5_rounded, color: textColor),
            onPressed: () => _seekBy(const Duration(seconds: -5)),
          ),
          IconButton(
            icon: Icon(Icons.forward_5_rounded, color: textColor),
            onPressed: () => _seekBy(const Duration(seconds: 5)),
          ),
          Expanded(
            child: Text(
              '${_fmt(_position)} / ${_fmt(_duration)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: textColor.withAlpha(170),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (_playing)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                l10n.ttmlTapWordHint,
                style: TextStyle(
                  fontSize: 11,
                  color: textColor.withAlpha(130),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _seekBy(Duration delta) async {
    final target = _position + delta;
    final clamped = Duration(
      milliseconds: target.inMilliseconds.clamp(
        0,
        _duration.inMilliseconds == 0
            ? 1 << 31
            : _duration.inMilliseconds,
      ),
    );
    await audioHandler.seek(clamped);
  }

  Widget _paragraphList(
    BuildContext context,
    List<TtmlParagraph> paragraphs,
    int? current,
  ) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    if (paragraphs.isEmpty) {
      return Center(
        child: Text(
          l10n.ttmlNoResults,
          style: TextStyle(color: textColor),
        ),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: contentBottomInset(context, base: 12)),
      itemCount: paragraphs.length,
      itemBuilder: (context, index) {
        final paragraph = paragraphs[index];
        final isCurrent = index == current;
        final words = paragraph.words;
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          decoration: BoxDecoration(
            color: isCurrent
                ? colorManager.getSpecificDividerColor().withAlpha(60)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colorManager.getSpecificDividerColor().withAlpha(70),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    _fmt(paragraph.begin ?? Duration.zero),
                    style: TextStyle(
                      fontSize: 11,
                      color: textColor.withAlpha(150),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Spacer(),
                  if (paragraph.begin != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(48, 26),
                      ),
                      onPressed: () {
                        _mutate(
                          (ttml) => ttml.alignParagraph(
                            ttml.paragraphs[index],
                            _position,
                          ),
                        );
                      },
                      child: Text(
                        l10n.ttmlAlignLine,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (var wordIndex = 0; wordIndex < words.length; wordIndex++)
                    _wordChip(
                      context,
                      index,
                      wordIndex,
                      words[wordIndex],
                      textColor,
                    ),
                ],
              ),
              for (final translation in paragraph.translations)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    translation,
                    style: TextStyle(
                      fontSize: 12,
                      color: textColor.withAlpha(140),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _wordChip(
    BuildContext context,
    int paragraphIndex,
    int wordIndex,
    TtmlWord word,
    Color textColor,
  ) {
    final selected =
        _selectedParagraph == paragraphIndex && _selectedWord == wordIndex;
    final begin = word.begin;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedParagraph = paragraphIndex;
          _selectedWord = wordIndex;
        });
        if (begin != null) {
          unawaited(audioHandler.seek(begin));
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        decoration: BoxDecoration(
          color: selected
              ? colorManager.getSpecificHighlightTextColor().withAlpha(90)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              word.text,
              style: TextStyle(fontSize: 18, color: textColor),
            ),
            Text(
              begin == null ? '--' : _fmt(begin),
              style: TextStyle(
                fontSize: 9,
                color: textColor.withAlpha(120),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _wordActions(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    final style = TextButton.styleFrom(
      foregroundColor: textColor,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colorManager.getSpecificDividerColor().withAlpha(50),
      ),
      child: Wrap(
        spacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton.icon(
            style: style,
            icon: const Icon(Icons.first_page_rounded, size: 18),
            label: Text(l10n.ttmlSetStart),
            onPressed: () {
              final word = _selectedWordValue;
              if (word == null) {
                return;
              }
              _mutate((ttml) => word.setBegin(_position));
            },
          ),
          TextButton.icon(
            style: style,
            icon: const Icon(Icons.last_page_rounded, size: 18),
            label: Text(l10n.ttmlSetEnd),
            onPressed: () {
              final word = _selectedWordValue;
              if (word == null) {
                return;
              }
              final begin = word.begin;
              if (begin != null && _position <= begin) {
                showCenterMessage(l10n.ttmlTimeOrder);
                return;
              }
              _mutate((ttml) => word.setEnd(_position));
            },
          ),
          TextButton.icon(
            style: style,
            icon: const Icon(Icons.content_cut_rounded, size: 18),
            label: Text(l10n.ttmlSplit),
            onPressed: () {
              final word = _selectedWordValue;
              if (word != null) {
                unawaited(_pickSplit(word));
              }
            },
          ),
          TextButton.icon(
            style: style,
            icon: const Icon(Icons.merge_rounded, size: 18),
            label: Text(l10n.ttmlMerge),
            onPressed: () {
              final paragraphIndex = _selectedParagraph;
              final wordIndex = _selectedWord;
              if (paragraphIndex == null || wordIndex == null) {
                return;
              }
              _mutate(
                (ttml) => ttml.mergeWords(
                  ttml.paragraphs[paragraphIndex],
                  wordIndex,
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _dirty ? l10n.unsavedChanges : '',
              style: TextStyle(
                fontSize: 12,
                color: colorManager.getSpecificTextColor().withAlpha(140),
              ),
            ),
          ),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_outlined, size: 18),
            label: Text(l10n.save),
          ),
        ],
      ),
    );
  }
}
