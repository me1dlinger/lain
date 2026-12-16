import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/metadata_write.dart';
import 'package:lain/base/services/cover_service.dart';
import 'package:lain/base/services/song_refresh.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/lyric_timeline_page.dart';
import 'package:lain/base/widgets/metadata_scrape_dialog.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:permission_handler/permission_handler.dart';

class EditMetadata extends StatefulWidget {
  final MyAudioMetadata song;

  /// Show the tags as read-only. A streamed song has no file to write, so the
  /// sheet reuses this layout for display plus the "refresh tag cache" action
  /// instead of the edit controls.
  final bool readOnly;

  const EditMetadata({super.key, required this.song, this.readOnly = false});

  @override
  State<StatefulWidget> createState() => _EditMetadataState();
}

class _EditMetadataState extends State<EditMetadata> {
  late final MyAudioMetadata song;

  final TextEditingController _titleTextController = TextEditingController();
  final TextEditingController _artistTextController = TextEditingController();
  final TextEditingController _albumTextController = TextEditingController();
  final TextEditingController _albumArtistTextController =
      TextEditingController();
  final TextEditingController _genreTextController = TextEditingController();
  final TextEditingController _yearTextController = TextEditingController();
  final TextEditingController _trackTextController = TextEditingController();
  final TextEditingController _discTextController = TextEditingController();
  final TextEditingController _lyricsTextController = TextEditingController();
  late final ValueNotifier<String?> _picturePathNotifier;
  late final String _originalPicturePath;
  Future<String?>? _coverUrlFuture;

  @override
  void initState() {
    super.initState();
    song = widget.song;
    _titleTextController.text = song.title ?? '';
    _artistTextController.text = song.artist ?? '';
    _albumTextController.text = song.album ?? '';
    _albumArtistTextController.text = song.albumArtist ?? '';
    _genreTextController.text = song.genre ?? '';
    _yearTextController.text = song.year?.toString() ?? '';
    _trackTextController.text = song.track?.toString() ?? '';
    _discTextController.text = song.disc?.toString() ?? '';
    _lyricsTextController.text = song.lyrics ?? '';
    _picturePathNotifier = ValueNotifier(song.picture.path);
    _originalPicturePath = song.picture.path;
    if (sourceType == .local) {
      // Only the local library has no URL of its own; the cover service is what
      // gives its car broadcast the address a head unit can fetch.
      if (coverService.enabled) {
        _coverUrlFuture = _resolveCoverUrl();
      }
    } else {
      _coverUrlFuture = Future<String?>.value(_streamCoverUrl());
    }
  }

  /// The artwork address the streamed source itself hands out.
  ///
  /// The cover service belongs to the local library, so a streamed song must
  /// show - and publish - its own server's address instead.
  String? _streamCoverUrl() {
    final id = song.picture.id;
    if (id.isEmpty) {
      return null;
    }
    final remote = streamClient?.getPictureUrl(id);
    if (remote == null || remote.isEmpty) {
      return null;
    }
    return remote;
  }

  /// The URL the cover service hands a car for this song's artist and album.
  ///
  /// A remembered one answers at once; otherwise the cover the app already has
  /// is uploaded first, exactly as playback does before announcing a track.
  Future<String?> _resolveCoverUrl() async {
    final artist = getArtist(song);
    final album = getAlbum(song);
    if (artist.trim().isEmpty && album.trim().isEmpty) {
      return null;
    }
    final cached = coverService.carUrlFor(artist, album);
    if (cached != null) {
      return cached;
    }
    final coverPath = song.picture.path;
    final onDisk = coverPath.isNotEmpty && File(coverPath).existsSync();
    try {
      await coverService.resolve(
        artist: artist,
        album: album,
        localPath: onDisk ? coverPath : null,
        bytes: song.picture.remoteResolver,
      );
    } catch (_) {
      return null;
    }
    return coverService.carUrlFor(artist, album);
  }

  @override
  void dispose() {
    _titleTextController.dispose();
    _artistTextController.dispose();
    _albumTextController.dispose();
    _albumArtistTextController.dispose();
    _genreTextController.dispose();
    _yearTextController.dispose();
    _trackTextController.dispose();
    _discTextController.dispose();
    _lyricsTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    final width = max(280.0, min(620.0, size.width - 24));
    final height = size.height - 60 < 420
        ? size.height - 60
        : size.height * 0.85;
    return SizedBox(
      height: max(320, height),
      width: width,
      child: _content(context, size.shortestSide < 600),
    );
  }

  Widget _content(BuildContext context, bool isPhone) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
      child: Column(
        children: [
          Text(
            l10n.songInfo,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20,
              color: textColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            getTitle(song),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: textColor.withAlpha(160)),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 10),
              children: [
                Center(child: _coverArt(context, song, isPhone)),
                const SizedBox(height: 12),
                if (!widget.readOnly)
                  AppleFormSection(
                    divided: false,
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.search_rounded,
                          size: 22,
                          color: iconColor.value,
                        ),
                        title: Text(l10n.searchTags),
                        subtitle: Text(
                          l10n.searchTagsHint,
                          style: TextStyle(
                            fontSize: 11,
                            color: textColor.withAlpha(150),
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _searchTags(context),
                      ),
                    ],
                  ),
                appleSectionTitle(l10n.tagInformation),
                AppleFormSection(children: _tagFields(l10n)),
                const SizedBox(height: 12),
                AppleFormSection(children: _tagNumberFields(l10n)),
                if (!widget.readOnly) ...[
                  appleSectionTitle(l10n.lyrics),
                  AppleFormSection(
                    divided: false,
                    children: [
                      ListTile(
                        leading: Icon(
                          Icons.timer_outlined,
                          size: 22,
                          color: iconColor.value,
                        ),
                        title: Text(l10n.lyricTimeline),
                        subtitle: Text(
                          l10n.lyricTimelineHint,
                          style: TextStyle(
                            fontSize: 12,
                            color: textColor.withAlpha(150),
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => _openLyricTimeline(context),
                      ),
                    ],
                  ),
                ],
                appleSectionTitle(l10n.audioInformation),
                AppleFormSection(
                  children: [
                    appleFormRow(
                      l10n.format,
                      Text(song.format?.toUpperCase() ?? '—'),
                    ),
                    appleFormRow(
                      l10n.bitrate,
                      Text(song.bitrate == null ? '—' : '${song.bitrate} Kbps'),
                    ),
                    appleFormRow(
                      l10n.samplerate,
                      Text(
                        song.samplerate == null
                            ? '—'
                            : '${song.samplerate! / 1000.0} KHz',
                      ),
                    ),
                    appleFormRow(
                      l10n.duration,
                      Text(song.duration?.toString() ?? '—'),
                    ),
                    appleFormRow(l10n.path, Text(song.path ?? '—')),
                  ],
                ),
                if (_coverUrlFuture != null)
                  _coverServiceSection(context, l10n),
                if (widget.readOnly) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                    child: appleFilledButton(
                      l10n.refreshTagCache,
                      () => _refreshTagCache(context),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: appleTextButton(
                      l10n.close,
                      () => Navigator.pop(context, false),
                    ),
                  ),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                    child: appleFilledButton(
                      l10n.apply,
                      () => _tryWriteMetadata(context, song),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: appleTextButton(
                      l10n.cancel,
                      () => Navigator.pop(context, false),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _coverServiceSection(BuildContext context, AppLocalizations l10n) {
    final textColor = colorManager.getSpecificTextColor();
    final local = sourceType == .local;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        appleSectionTitle(local ? l10n.coverService : l10n.coverUrl),
        AppleFormSection(
          children: [
            FutureBuilder<String?>(
              future: _coverUrlFuture,
              builder: (context, snapshot) {
                final url = snapshot.data;
                final pending =
                    snapshot.connectionState == ConnectionState.waiting;
                final value = SelectableText(
                  url ?? (pending ? '…' : '—'),
                  maxLines: 3,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: textColor.withAlpha(180),
                  ),
                );
                if (!local) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: value,
                  );
                }
                return appleFormRow(l10n.coverUrl, value);
              },
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _tagFields(AppLocalizations l10n) {
    if (widget.readOnly) {
      return [
        appleFormRow(l10n.title, Text(getTitle(song))),
        appleFormRow(l10n.artist, Text(getArtist(song))),
        appleFormRow(l10n.album, Text(getAlbum(song))),
        appleFormRow(l10n.albumArtist, Text(getAlbumArtist(song))),
      ];
    }
    return [
      appleTextFieldRow(l10n.title, _titleTextController),
      appleTextFieldRow(l10n.artist, _artistTextController),
      appleTextFieldRow(l10n.album, _albumTextController),
      appleTextFieldRow(l10n.albumArtist, _albumArtistTextController),
    ];
  }

  List<Widget> _tagNumberFields(AppLocalizations l10n) {
    if (widget.readOnly) {
      return [
        appleFormRow(l10n.genre, Text(getGenre(song))),
        appleFormRow(l10n.year, Text(song.year?.toString() ?? '—')),
        appleFormRow(l10n.track, Text(song.track?.toString() ?? '—')),
        appleFormRow(l10n.disc, Text(song.disc?.toString() ?? '—')),
      ];
    }
    return [
      appleTextFieldRow(l10n.genre, _genreTextController),
      appleTextFieldRow(l10n.year, _yearTextController, number: true),
      appleTextFieldRow(l10n.track, _trackTextController, number: true),
      appleTextFieldRow(l10n.disc, _discTextController, number: true),
    ];
  }

  Future<void> _refreshTagCache(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final ok = await refreshCachedSong(song);
    if (!mounted) {
      return;
    }
    _syncControllersFromSong();
    setState(() {});
    showCenterMessage(
      ok ? l10n.refreshTagCacheDone : l10n.refreshTagCacheFailed,
    );
  }

  Widget _coverArt(BuildContext context, MyAudioMetadata song, bool isPhone) {
    final l10n = AppLocalizations.of(context);

    if (widget.readOnly) {
      return Center(
        child: CoverArtWidget(
          picture: song.picture,
          size: isPhone ? 150 : 180,
          borderRadius: 10,
        ),
      );
    }

    return Center(
      child: ValueListenableBuilder(
        valueListenable: _picturePathNotifier,
        builder: (context, picturePath, child) {
          return Tooltip(
            message: l10n.replacePicture,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () async {
                  final result = await FilePicker.pickFile(
                    type: FileType.image,
                  );

                  if (result == null) {
                    return;
                  }

                  _picturePathNotifier.value = result.path;
                },
                child: CoverArtWidget(
                  picture: song.picture,
                  picturePath: picturePath,
                  size: isPhone ? 150 : 180,
                  borderRadius: 10,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _tryWriteMetadata(
    BuildContext context,
    MyAudioMetadata song,
  ) async {
    final l10n = AppLocalizations.of(context);

    if (await showConfirmDialog(context, l10n.updateMedata)) {
      if (Platform.isAndroid) {
        if (await Permission.manageExternalStorage.request() == .denied) {
          if (context.mounted) {
            showCenterMessage(l10n.updateFailed);
          }
          return;
        }
      }
      String writeTitle = _titleTextController.text;
      String writeArtist = _artistTextController.text;
      String writeAlbum = _albumTextController.text;
      String writeAlbumArtist = _albumArtistTextController.text;
      String writeGenre = _genreTextController.text;
      String writeLyrics = _lyricsTextController.text;
      int? writeYear = int.tryParse(_yearTextController.text);
      int? writeTrack = int.tryParse(_trackTextController.text);
      int? writeDisc = int.tryParse(_discTextController.text);

      Uint8List? writePictureBytes;
      final pictureChanged = _picturePathNotifier.value != _originalPicturePath;
      if (_picturePathNotifier.value != null) {
        File pictureFile = File(_picturePathNotifier.value!);
        if (await pictureFile.exists()) {
          writePictureBytes = await pictureFile.readAsBytes();
        }
      }

      final lyricsChanged = writeLyrics != (song.lyrics ?? '');
      final success = await writeSongTags(
        song: song,
        title: writeTitle,
        artist: writeArtist,
        album: writeAlbum,
        albumArtist: writeAlbumArtist,
        genre: writeGenre,
        lyrics: writeLyrics,
        year: writeYear,
        track: writeTrack,
        disc: writeDisc,
        // Only a cover the user actually picked is written; otherwise the
        // existing artwork stays untouched.
        pictureBytes: pictureChanged ? writePictureBytes : null,
        lyricsChanged: lyricsChanged,
      );

      if (context.mounted) {
        showCenterMessage(
          success ? l10n.updateSuccessfully : l10n.updateFailed,
        );
        if (success) {
          Navigator.pop(context);
        }
      }
    }
  }

  Future<void> _searchTags(BuildContext context) async {
    final applied = await showAnimationDialog<bool>(
      context: context,
      child: MetadataScrapeDialog(song: song, returnAfterApply: true),
    );
    if (applied == true && mounted) {
      _syncControllersFromSong();
    }
  }

  void _syncControllersFromSong() {
    _titleTextController.text = song.title ?? '';
    _artistTextController.text = song.artist ?? '';
    _albumTextController.text = song.album ?? '';
    _albumArtistTextController.text = song.albumArtist ?? '';
    _genreTextController.text = song.genre ?? '';
    _yearTextController.text = song.year?.toString() ?? '';
    _trackTextController.text = song.track?.toString() ?? '';
    _discTextController.text = song.disc?.toString() ?? '';
    _lyricsTextController.text = song.lyrics ?? '';
    setState(() {});
  }

  Future<void> _openLyricTimeline(BuildContext context) async {
    // The page returns the edited lyric text; older code also popped a bool
    // after writing the tags, so accept Object? and only use the text.
    final result = await Navigator.of(context).push<Object?>(
      settingsPageRoute<Object?>(
        () => LyricTimelinePage(song: song, returnOnly: true),
        tint: surfaceTintOf(context),
      ),
    );
    if (!mounted) {
      return;
    }
    if (result is String) {
      _lyricsTextController.text = result;
    } else if (result == true) {
      _lyricsTextController.text = song.lyrics ?? '';
    }
    setState(() {});
  }
}
