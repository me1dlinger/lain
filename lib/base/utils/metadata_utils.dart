import 'package:lain/base/data/artist_album.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:path/path.dart';

String getTitle(MyAudioMetadata? song) {
  if (song == null) {
    return '';
  }
  if (song.title == null || song.title == '') {
    return basename(song.id);
  }
  return song.title!;
}

String getArtist(MyAudioMetadata? song) {
  if (song == null) {
    return '';
  }
  if (song.artist == null || song.artist == '') {
    return 'Unknown Artist';
  }
  return song.artist!;
}

/// The separators between several artists in a tag: '/' and ',' (what the
/// servers join their artist lists with), the ideographic comma '、' of the
/// Chinese convention, and NFKD's full-width forms '／' and '，' (what a local
/// file often carries, and what its very own player displays).
final RegExp _artistSeparator = RegExp(r'[/,、，／]');

List<String> getArtists(String artist) {
  List<String> artists = [];
  // '&' is part of an artist's own name as often as it separates two of them
  // ("MYTH & ROID", "AI MyGO & Ave Mujica"), and Navidrome keeps those as one
  // artist, so it must not split here.
  for (String artistName in artist.split(_artistSeparator)) {
    final tmp = artistName.trim();
    if (tmp.isEmpty) {
      return [artist];
    }
    artists.add(tmp);
  }
  return artists;
}

/// Whether [song] credits the artist [name], compared exactly against each of
/// its credited artists.
///
/// This is the one place the membership of a song in an artist is decided: the
/// artist list, the artist pages and the "go to artist" menu all ask it, so a
/// song cannot sit under an artist whose page then leaves it out. Substring
/// matching is not enough - a tag holding "D、E" as one name contains "D" too,
/// and a "25" would match "125".
bool songByArtist(MyAudioMetadata song, String name) {
  final credited = getArtists(getArtist(song));
  if (credited.length == 1) {
    return credited.first == name;
  }
  return credited.contains(name);
}

String getAlbum(MyAudioMetadata? song) {
  if (song == null) {
    return '';
  }
  if (song.album == null || song.album == '') {
    return 'Unknown Album';
  }
  return song.album!;
}

String getAlbumArtist(MyAudioMetadata? song) {
  if (song == null) {
    return '';
  }
  if (song.albumArtist == null || song.albumArtist == '') {
    return 'Unknown Album Artist';
  }
  return song.albumArtist!;
}

String getGenre(MyAudioMetadata? song) {
  if (song == null) {
    return '';
  }
  if (song.genre == null || song.genre == '') {
    return 'Unknown Genre';
  }
  return song.genre!;
}

Duration getDuration(MyAudioMetadata? song) {
  if (song == null) {
    return Duration.zero;
  }
  return song.duration ?? Duration.zero;
}

List<MyAudioMetadata> filterSongList(
  List<MyAudioMetadata> songList,
  String value,
) {
  if (value.isEmpty) {
    return List.from(songList);
  }
  return songList.where((song) {
    final songTitle = getTitle(song);
    final songArtist = getArtist(song);
    final songAlbum = getAlbum(song);

    return value.isEmpty ||
        songTitle.toLowerCase().contains(value.toLowerCase()) ||
        songArtist.toLowerCase().contains(value.toLowerCase()) ||
        songAlbum.toLowerCase().contains(value.toLowerCase());
  }).toList();
}

/// Sorts [songList] by [sortType].
///
/// [addedOrder] is the list's own order of addition, oldest first, for lists
/// that store one (a local playlist keeps its newest song first): inside such a
/// list "added time" means when the song joined *it*, not when its file was
/// created. Servers report a per-entry `created` and pass nothing here.
void sortSongList(
  int sortType,
  List<MyAudioMetadata> songList, {
  List<MyAudioMetadata>? addedOrder,
}) {
  switch (sortType) {
    case 1: // Title Ascending
      songList.sort((a, b) {
        return a.compareTitle.compareTo(b.compareTitle);
      });
      break;
    case 2: // Title Descending
      songList.sort((a, b) {
        return b.compareTitle.compareTo(a.compareTitle);
      });
      break;
    case 3: // Artist Ascending
      songList.sort((a, b) {
        final tmp = a.compareArtist.compareTo(b.compareArtist);
        if (tmp != 0) {
          return tmp;
        }
        final albumA = artistAlbumManager.albumOf(a);
        final albumB = artistAlbumManager.albumOf(b);
        if (albumA == null || albumB == null) {
          final albumTmp = a.compareAlbum.compareTo(b.compareAlbum);
          if (albumTmp != 0) {
            return albumTmp;
          }
        } else if (albumA != albumB) {
          int aYear = albumA.year ?? 9999;
          int bYear = albumB.year ?? 9999;

          final yearTmp = aYear.compareTo(bYear);
          if (yearTmp != 0) {
            return yearTmp;
          }
          return albumA.compareName.compareTo(albumB.compareName);
        }

        final discA = a.disc ?? 9999;
        final discB = b.disc ?? 9999;

        final discCompare = discA.compareTo(discB);
        if (discCompare != 0) return discCompare;

        final trackA = a.track ?? 9999;
        final trackB = b.track ?? 9999;

        return trackA.compareTo(trackB);
      });
      break;
    case 4: // Artist Descending
      songList.sort((a, b) {
        final tmp = b.compareArtist.compareTo(a.compareArtist);
        if (tmp != 0) {
          return tmp;
        }
        final albumA = artistAlbumManager.albumOf(a);
        final albumB = artistAlbumManager.albumOf(b);
        if (albumA == null || albumB == null) {
          final albumTmp = a.compareAlbum.compareTo(b.compareAlbum);
          if (albumTmp != 0) {
            return albumTmp;
          }
        } else if (albumA != albumB) {
          int aYear = albumA.year ?? 9999;
          int bYear = albumB.year ?? 9999;

          final yearTmp = aYear.compareTo(bYear);
          if (yearTmp != 0) {
            return yearTmp;
          }
          return albumA.compareName.compareTo(albumB.compareName);
        }
        final discA = a.disc ?? 9999;
        final discB = b.disc ?? 9999;

        final discCompare = discA.compareTo(discB);
        if (discCompare != 0) return discCompare;

        final trackA = a.track ?? 9999;
        final trackB = b.track ?? 9999;

        return trackA.compareTo(trackB);
      });
      break;
    case 5: // Album Ascending
      songList.sort((a, b) {
        final tmp = a.compareAlbum.compareTo(b.compareAlbum);
        if (tmp != 0) {
          return tmp;
        }
        final discA = a.disc ?? 9999;
        final discB = b.disc ?? 9999;

        final discCompare = discA.compareTo(discB);
        if (discCompare != 0) return discCompare;

        final trackA = a.track ?? 9999;
        final trackB = b.track ?? 9999;

        return trackA.compareTo(trackB);
      });
      break;
    case 6: // Album Descending
      songList.sort((a, b) {
        final tmp = b.compareAlbum.compareTo(a.compareAlbum);
        if (tmp != 0) {
          return tmp;
        }
        final discA = a.disc ?? 9999;
        final discB = b.disc ?? 9999;

        final discCompare = discA.compareTo(discB);
        if (discCompare != 0) return discCompare;

        final trackA = a.track ?? 9999;
        final trackB = b.track ?? 9999;

        return trackA.compareTo(trackB);
      });
      break;
    case 7: // Duration Ascending
      songList.sort((a, b) {
        if (a.duration == null || b.duration == null) {
          return 0;
        }
        return a.duration!.compareTo(b.duration!);
      });
      break;
    case 8: // Duration Descending
      songList.sort((a, b) {
        if (a.duration == null || b.duration == null) {
          return 0;
        }
        return b.duration!.compareTo(a.duration!);
      });
      break;
    case 9: // modified time Ascending
      songList.sort((a, b) {
        return (a.modified ?? DateTime(1970)).compareTo(
          b.modified ?? DateTime(1970),
        );
      });
      break;
    case 10: // modified time Descending
      songList.sort((a, b) {
        return (b.modified ?? DateTime(1970)).compareTo(
          a.modified ?? DateTime(1970),
        );
      });
      break;
    case 11:
      songList.shuffle();
      break;
    case 13: // added time Ascending
      if (addedOrder != null) {
        final position = {
          for (var index = 0; index < addedOrder.length; index++)
            addedOrder[index]: index,
        };
        songList.sort(
          (a, b) => (position[a] ?? 0).compareTo(position[b] ?? 0),
        );
        break;
      }
      songList.sort((a, b) {
        // `created` is the file's creation time for local files, the server's
        // `created` field for Navidrome; fall back to the modified time so the
        // order still changes when a creation time is unavailable.
        return (a.created ?? a.modified ?? DateTime(1970)).compareTo(
          b.created ?? b.modified ?? DateTime(1970),
        );
      });
      break;
    case 15: // track number Ascending
      songList.sort((a, b) {
        return (a.track ?? 9999).compareTo(b.track ?? 9999);
      });
      break;
    case 16: // track number Descending
      songList.sort((a, b) {
        return (b.track ?? 9999).compareTo(a.track ?? 9999);
      });
      break;
    case 17: // play count Descending
      // The counter the server keeps (Navidrome's and Emby's own, what their
      // native "sort by playCount" endpoints order by) - not the app's own
      // history.
      songList.sort((a, b) {
        return b.playCount.compareTo(a.playCount);
      });
      break;
    case 18: // play count Ascending
      songList.sort((a, b) {
        return a.playCount.compareTo(b.playCount);
      });
      break;
    case 14: // added time Descending
      if (addedOrder != null) {
        final position = {
          for (var index = 0; index < addedOrder.length; index++)
            addedOrder[index]: index,
        };
        songList.sort(
          (a, b) => (position[b] ?? 0).compareTo(position[a] ?? 0),
        );
        break;
      }
      songList.sort((a, b) {
        return (b.created ?? b.modified ?? DateTime(1970)).compareTo(
          a.created ?? a.modified ?? DateTime(1970),
        );
      });
      break;
    default:
      break;
  }
}

MyAudioMetadata? getFirstSong(List<MyAudioMetadata> songList) {
  if (songList.isEmpty) {
    return null;
  }
  return songList.first;
}


/// Whether [song] lacks any of the three tags the library uses to file it.
bool songHasMissingTags(MyAudioMetadata song) {
  bool empty(String? value) => value == null || value.trim().isEmpty;
  return empty(song.title) || empty(song.artist) || empty(song.album);
}

bool songHasMissingCover(MyAudioMetadata song) => !song.picture.isExist;

bool songHasMissingLyrics(MyAudioMetadata song) =>
    song.lyrics == null || song.lyrics!.trim().isEmpty;

int countSongsMissingTags(Iterable<MyAudioMetadata> songs) {
  var count = 0;
  for (final song in songs) {
    if (song.path != null && songHasMissingTags(song)) {
      count++;
    }
  }
  return count;
}
