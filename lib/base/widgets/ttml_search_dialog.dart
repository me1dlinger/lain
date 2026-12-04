import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/ttml_setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/ttml_client.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// What the dialog returns: the chosen candidate and its TTML text.
class TtmlSearchResult {
  const TtmlSearchResult({required this.candidate, required this.ttml});

  final TtmlCandidate candidate;
  final String ttml;
}

/// Searches a TTML lyric server for the current song and previews candidates.
///
/// The dialog only fetches; applying the result (writing the sidecar/cache and
/// reloading the lyrics) is the caller's job, so the same dialog can later be
/// reused by the lyric editor and the song panel.
class TtmlSearchDialog extends StatefulWidget {
  const TtmlSearchDialog({super.key, required this.song});

  final MyAudioMetadata song;

  @override
  State<TtmlSearchDialog> createState() => _TtmlSearchDialogState();
}

class _TtmlSearchDialogState extends State<TtmlSearchDialog> {
  bool loading = true;
  bool fetching = false;
  String? error;
  List<TtmlCandidate> candidates = const [];
  int total = 0;

  @override
  void initState() {
    super.initState();
    _search();
  }

  Future<void> _search() async {
    final server = activeTtmlServer;
    if (server == null) {
      setState(() {
        loading = false;
        error = null;
      });
      return;
    }
    try {
      final outcome = await TtmlClient(server).search(
        title: getTitle(widget.song),
        artist: getArtist(widget.song),
        album: getAlbum(widget.song),
        limit: 20,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        candidates = outcome.items;
        total = outcome.total;
        loading = false;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  Future<void> _pick(TtmlCandidate candidate) async {
    final server = activeTtmlServer;
    if (server == null || fetching) {
      return;
    }
    setState(() => fetching = true);
    try {
      final ttml = await TtmlClient(server).fetchTtml(candidate);
      if (!mounted) {
        return;
      }
      Navigator.of(
        context,
      ).pop(TtmlSearchResult(candidate: candidate, ttml: ttml));
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => fetching = false);
      showCenterMessage('$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    final server = activeTtmlServer;
    return Dialog(
      backgroundColor: colorManager.getSpecificOpaqueBgColor(),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.ttmlSearchTitle,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: textColor),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            if (server == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Text(
                  l10n.ttmlNoServer,
                  style: TextStyle(color: textColor),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${getTitle(widget.song)} · ${getArtist(widget.song)}',
                    style: TextStyle(
                      fontSize: 13,
                      color: textColor.withAlpha(150),
                    ),
                  ),
                ),
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                )
              else if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Text(
                    '${l10n.operationFailed}\n$error',
                    style: TextStyle(color: textColor),
                  ),
                )
              else if (candidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Text(
                    l10n.ttmlNoResults,
                    style: TextStyle(color: textColor),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      l10n.ttmlCandidates(total, candidates.length),
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withAlpha(150),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.only(bottom: 12),
                    itemCount: candidates.length,
                    itemBuilder: (context, index) {
                      final candidate = candidates[index];
                      return ListTile(
                        dense: true,
                        title: Text(
                          candidate.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textColor),
                        ),
                        subtitle: Text(
                          '${candidate.artistText}'
                          '${candidate.album.isEmpty ? '' : ' · ${candidate.album}'}'
                          '\n${candidate.source} · ${candidate.ttmlId} · '
                          '${candidate.match}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: textColor.withAlpha(150)),
                        ),
                        trailing: fetching
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                Icons.download_rounded,
                                color: textColor.withAlpha(170),
                              ),
                        onTap: fetching ? null : () => _pick(candidate),
                      );
                    },
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
