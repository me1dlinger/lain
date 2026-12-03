import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';

/// The first line of a playlist exported by this build. Older exports are a
/// bare list of file paths; the marker is what tells the two apart.
const playlistFileMagic = '#lain-playlist-v2';

/// One song as the exported text describes it.
///
/// A stream export carries only title/artist/album, because the stream URL is
/// useless in a local library. A local export also carries the path, which is
/// still the most exact match when the file is imported again.
class PlaylistEntry {
  const PlaylistEntry({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.path,
  });

  final String title;
  final String artist;
  final String album;
  final String? path;
}

/// One tab-separated line for [song]. Tabs and line breaks inside a tag are
/// flattened, otherwise they would split the row.
String playlistLineFor(MyAudioMetadata song, {required bool includePath}) {
  final fields = [
    _oneLine(getTitle(song)),
    _oneLine(getArtist(song)),
    _oneLine(getAlbum(song)),
  ];
  final path = includePath ? _oneLine(song.path ?? '') : '';
  if (path.isNotEmpty) {
    fields.add(path);
  }
  return fields.join('\t');
}

String _oneLine(String value) =>
    value.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();

/// Reads either export format. Lines starting with `#` are comments (except
/// the version marker); in the current format each remaining line is
/// `title<TAB>artist<TAB>album[<TAB>path]`, and in the legacy format each line
/// is a file path.
List<PlaylistEntry> parsePlaylistText(String content) {
  final lines = content.split(RegExp(r'\r?\n'));
  final marker = lines.indexWhere((line) => line.trim() == playlistFileMagic);
  if (marker != -1) {
    final entries = <PlaylistEntry>[];
    for (final line in lines.skip(marker + 1)) {
      if (line.trim().isEmpty || line.trimLeft().startsWith('#')) {
        continue;
      }
      final fields = line.split('\t');
      String field(int index) =>
          index < fields.length ? fields[index].trim() : '';
      final title = field(0);
      final artist = field(1);
      final album = field(2);
      final path = field(3);
      if (title.isEmpty && artist.isEmpty && album.isEmpty && path.isEmpty) {
        continue;
      }
      entries.add(
        PlaylistEntry(
          title: title,
          artist: artist,
          album: album,
          path: path.isEmpty ? null : path,
        ),
      );
    }
    return entries;
  }

  return [
    for (final line in lines)
      if (line.trim().isNotEmpty && !line.trimLeft().startsWith('#'))
        PlaylistEntry(path: line.trim()),
  ];
}

/// The songs from [entries] that exist in [candidates], in the entries' order
/// and without duplicates.
///
/// A path is tried first (exact, then file name). Otherwise the song is looked
/// up by title + artist + album, then title + artist, then title + album and
/// finally by a unique title. Artist separators and their order are ignored,
/// so a server tag "A, B" and a local "B / A" still match. The looser lookups
/// are only used when the stricter one found nothing.
List<MyAudioMetadata> matchPlaylistEntries(
  List<PlaylistEntry> entries,
  List<MyAudioMetadata> candidates,
) {
  final byPath = <String, MyAudioMetadata>{};
  final byFileName = <String, MyAudioMetadata>{};
  final triple = <String, List<MyAudioMetadata>>{};
  final titleArtist = <String, List<MyAudioMetadata>>{};
  final titleAlbum = <String, List<MyAudioMetadata>>{};
  final titleOnly = <String, List<MyAudioMetadata>>{};

  void index(Map<String, List<MyAudioMetadata>> map, String key, MyAudioMetadata song) {
    if (key.isEmpty) {
      return;
    }
    final songs = map.putIfAbsent(key, () => []);
    if (!songs.contains(song)) {
      songs.add(song);
    }
  }

  for (final song in candidates) {
    final path = song.path;
    if (path != null && path.isNotEmpty) {
      byPath.putIfAbsent(path, () => song);
      final name = _fileName(path);
      if (name.isNotEmpty) {
        byFileName.putIfAbsent(name.toLowerCase(), () => song);
      }
    }

    final title = _normalize(getTitle(song));
    if (title.isEmpty) {
      continue;
    }
    final album = _normalize(getAlbum(song));
    index(titleOnly, title, song);
    if (album.isNotEmpty) {
      index(titleAlbum, '$title\u0000$album', song);
    }
    for (final artist in _artistKeys(getArtist(song))) {
      index(triple, '$title\u0000$artist\u0000$album', song);
      index(titleArtist, '$title\u0000$artist', song);
    }
  }

  MyAudioMetadata? byPathOrName(String path) {
    final exact = byPath[path];
    if (exact != null) {
      return exact;
    }
    final name = _fileName(path).toLowerCase();
    return name.isEmpty ? null : byFileName[name];
  }

  MyAudioMetadata? firstOf(List<MyAudioMetadata>? songs) =>
      songs == null || songs.isEmpty ? null : songs.first;

  MyAudioMetadata? match(PlaylistEntry entry) {
    final path = entry.path;
    if (path != null && path.isNotEmpty) {
      final found = byPathOrName(path);
      if (found != null) {
        return found;
      }
    }

    final title = _normalize(entry.title);
    if (title.isEmpty) {
      return null;
    }
    final album = _normalize(entry.album);
    final artists = _artistKeys(entry.artist);

    for (final artist in artists) {
      final found = firstOf(triple['$title\u0000$artist\u0000$album']);
      if (found != null) {
        return found;
      }
    }
    for (final artist in artists) {
      final found = firstOf(titleArtist['$title\u0000$artist']);
      if (found != null) {
        return found;
      }
    }
    if (album.isNotEmpty) {
      final found = firstOf(titleAlbum['$title\u0000$album']);
      if (found != null) {
        return found;
      }
    }
    final byTitle = titleOnly[title];
    return byTitle != null && byTitle.length == 1 ? byTitle.first : null;
  }

  final result = <MyAudioMetadata>[];
  final seen = <String>{};
  for (final entry in entries) {
    final song = match(entry);
    if (song != null && seen.add(song.id)) {
      result.add(song);
    }
  }
  return result;
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

String _fileName(String path) {
  final parts = path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? path : parts.last;
}

/// The artist tag in a comparable form: the whole value, the primary artist,
/// and an order-independent list of all credited artists. The last one is what
/// makes "A, B" and "B / A" the same key.
Set<String> _artistKeys(String artist) {
  final keys = <String>{};
  final whole = _normalize(artist);
  if (whole.isNotEmpty) {
    keys.add(whole);
  }
  final credits = [
    for (final part in getArtists(artist))
      if (_normalize(part).isNotEmpty) _normalize(part),
  ];
  if (credits.isEmpty) {
    return keys;
  }
  keys.add(credits.first);
  credits.sort();
  keys.add(credits.join('|'));
  return keys;
}
