import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';

/// Reads a local audio file's tags, with a fallback parser for the cases the
/// native tag library returns nothing for.
///
/// `audio_tags_lofty` handles most files, but some ID3v2.4 MP3s come back with
/// no title/artist/album even though every other player shows them (the tags are
/// valid UTF-8 frames). This reader keeps the native result when it has the
/// three library tags and otherwise parses the ID3 tag itself.
Future<AudioMetadata?> readLocalAudioMetadata(String path) async {
  AudioMetadata? metadata;
  try {
    metadata = await readMetadataAsync(path, false);
  } catch (_) {
    metadata = null;
  }
  if (!_hasLibraryTags(metadata)) {
    final fallback = await Isolate.run(() => readId3Fallback(path));
    metadata = _merge(metadata, fallback);
  }
  return metadata;
}

bool _hasLibraryTags(AudioMetadata? metadata) {
  if (metadata == null) {
    return false;
  }
  bool filled(String? value) => value != null && value.trim().isNotEmpty;
  return filled(metadata.title) &&
      filled(metadata.artist) &&
      filled(metadata.album);
}

AudioMetadata? _merge(AudioMetadata? native, AudioMetadata? fallback) {
  if (fallback == null) {
    return native;
  }
  if (native == null) {
    return fallback;
  }
  String? pick(String? primary, String? secondary) =>
      (primary == null || primary.trim().isEmpty) ? secondary : primary;
  return AudioMetadata(
    format: pick(native.format, fallback.format),
    title: pick(native.title, fallback.title),
    artist: pick(native.artist, fallback.artist),
    album: pick(native.album, fallback.album),
    albumArtist: pick(native.albumArtist, fallback.albumArtist),
    genre: pick(native.genre, fallback.genre),
    year: native.year ?? fallback.year,
    track: native.track ?? fallback.track,
    trackTotal: native.trackTotal ?? fallback.trackTotal,
    disc: native.disc ?? fallback.disc,
    discTotal: native.discTotal ?? fallback.discTotal,
    bitrate: native.bitrate ?? fallback.bitrate,
    samplerate: native.samplerate ?? fallback.samplerate,
    duration: native.duration ?? fallback.duration,
    lyrics: pick(native.lyrics, fallback.lyrics),
    pictureBytes: native.pictureBytes ?? fallback.pictureBytes,
  );
}

/// Minimal ID3v2.2/2.3/2.4 reader, used only when the native reader misses the
/// tags. Returns null for a file that is not ID3-tagged or cannot be parsed.
AudioMetadata? readId3Fallback(String path) {
  RandomAccessFile? file;
  try {
    file = File(path).openSync();
    final header = file.readSync(10);
    if (header.length < 10 ||
        header[0] != 0x49 ||
        header[1] != 0x44 ||
        header[2] != 0x33) {
      return null;
    }
    final major = header[3];
    if (major < 2 || major > 4) {
      return null;
    }
    final tagSize = _synchsafe(header, 6);
    if (tagSize <= 0) {
      return null;
    }
    file.setPositionSync(0);
    final tag = file.readSync(tagSize + 10);
    if (tag.length < 10) {
      return null;
    }
    var offset = 10;
    final flags = tag[5];
    if ((flags & 0x40) != 0) {
      // Extended header: skip it. v2.3's size includes its own four bytes.
      if (major == 4) {
        offset += _synchsafe(tag, offset);
      } else {
        offset += _be32(tag, offset) + 4;
      }
    }

    String? title;
    String? artist;
    String? album;
    String? albumArtist;
    String? genre;
    String? lyrics;
    int? year;
    int? track;
    int? disc;
    Uint8List? picture;
    final frameHeader = major == 2 ? 6 : 10;
    while (offset + frameHeader <= tag.length) {
      final idLength = major == 2 ? 3 : 4;
      final id = String.fromCharCodes(tag.sublist(offset, offset + idLength));
      if (!RegExp(r'^[A-Z0-9]{3,4}$').hasMatch(id)) {
        break;
      }
      final size = major == 4
          ? _synchsafe(tag, offset + 4)
          : _be32(tag, offset + 4);
      final dataStart = offset + frameHeader;
      final dataEnd = dataStart + size;
      if (size <= 0 || dataEnd > tag.length) {
        break;
      }
      final data = tag.sublist(dataStart, dataEnd);
      switch (id) {
        case 'TIT2':
        case 'TT2':
          title ??= _decodeTextFrame(data);
        case 'TPE1':
        case 'TP1':
          artist ??= _decodeTextFrame(data);
        case 'TALB':
        case 'TAL':
          album ??= _decodeTextFrame(data);
        case 'TPE2':
        case 'TP2':
          albumArtist ??= _decodeTextFrame(data);
        case 'TCON':
        case 'TCO':
          genre ??= _decodeTextFrame(data);
        case 'TRCK':
        case 'TRK':
          final text = _decodeTextFrame(data);
          if (text != null) {
            track = int.tryParse(text.split('/').first.trim());
          }
        case 'TPOS':
        case 'TPA':
          final text = _decodeTextFrame(data);
          if (text != null) {
            disc = int.tryParse(text.split('/').first.trim());
          }
        case 'TDRC':
        case 'TYER':
        case 'TYE':
          final text = _decodeTextFrame(data);
          if (text != null) {
            year = int.tryParse(RegExp(r'\d{4}').firstMatch(text)?.group(0) ?? '');
          }
        case 'USLT':
        case 'ULT':
          lyrics ??= _decodeLyricFrame(data);
        case 'APIC':
        case 'PIC':
          picture ??= _decodePictureFrame(data, major);
      }
      offset = dataEnd;
    }

    if (title == null &&
        artist == null &&
        album == null &&
        picture == null &&
        lyrics == null) {
      return null;
    }
    return AudioMetadata(
      format: 'ID3v2.$major',
      title: title,
      artist: artist,
      album: album,
      albumArtist: albumArtist,
      genre: genre,
      year: year,
      track: track,
      disc: disc,
      lyrics: lyrics,
      pictureBytes: picture,
    );
  } catch (_) {
    return null;
  } finally {
    file?.closeSync();
  }
}

int _synchsafe(Uint8List bytes, int offset) {
  if (offset + 4 > bytes.length) {
    return 0;
  }
  return (bytes[offset] & 0x7f) << 21 |
      (bytes[offset + 1] & 0x7f) << 14 |
      (bytes[offset + 2] & 0x7f) << 7 |
      (bytes[offset + 3] & 0x7f);
}

int _be32(Uint8List bytes, int offset) {
  if (offset + 4 > bytes.length) {
    return 0;
  }
  return bytes[offset] << 24 |
      bytes[offset + 1] << 16 |
      bytes[offset + 2] << 8 |
      bytes[offset + 3];
}

String? _decodeTextFrame(Uint8List data) {
  if (data.isEmpty) {
    return null;
  }
  final encoding = data[0];
  final text = _decodeString(data.sublist(1), encoding);
  if (text == null) {
    return null;
  }
  // Multiple values are NUL-separated; the library keeps one title/artist.
  final first = text.split('\u0000').first.trim();
  return first.isEmpty ? null : first;
}

String? _decodeLyricFrame(Uint8List data) {
  if (data.length < 5) {
    return null;
  }
  final encoding = data[0];
  // language, then a NUL-terminated description, then the lyric.
  var start = 4;
  final description = _readTerminated(data, start, encoding);
  start = description.$2;
  final text = _decodeString(data.sublist(start), encoding);
  return text?.trim().isEmpty ?? true ? null : text;
}

Uint8List? _decodePictureFrame(Uint8List data, int major) {
  if (data.length < 5) {
    return null;
  }
  final encoding = data[0];
  var index = 1;
  if (major == 2) {
    // v2.2: three-character image format.
    index += 3;
  } else {
    while (index < data.length && data[index] != 0) {
      index++;
    }
    index++;
  }
  if (index >= data.length) {
    return null;
  }
  index++; // picture type
  final description = _readTerminated(data, index, encoding);
  index = description.$2;
  if (index >= data.length) {
    return null;
  }
  return Uint8List.sublistView(data, index);
}

/// Reads a string terminated by one or two NUL bytes and returns the byte offset
/// after the terminator.
(int?, int) _readTerminated(Uint8List data, int start, int encoding) {
  final wide = encoding == 1 || encoding == 2;
  var index = start;
  while (index < data.length) {
    if (data[index] == 0 && (!wide || index + 1 >= data.length || data[index + 1] == 0)) {
      return (index, index + (wide ? 2 : 1));
    }
    index++;
  }
  return (null, data.length);
}

String? _decodeString(Uint8List bytes, int encoding) {
  try {
    switch (encoding) {
      case 1:
        return _decodeUtf16(bytes);
      case 2:
        return _decodeUtf16(bytes, bigEndian: true);
      case 3:
        return utf8.decode(bytes, allowMalformed: true);
      default:
        return latin1.decode(bytes);
    }
  } catch (_) {
    return null;
  }
}

String? _decodeUtf16(Uint8List bytes, {bool bigEndian = false}) {
  if (bytes.isEmpty) {
    return null;
  }
  var offset = 0;
  var big = bigEndian;
  if (bytes.length >= 2) {
    if (bytes[0] == 0xfe && bytes[1] == 0xff) {
      big = true;
      offset = 2;
    } else if (bytes[0] == 0xff && bytes[1] == 0xfe) {
      big = false;
      offset = 2;
    }
  }
  final units = <int>[];
  for (var i = offset; i + 1 < bytes.length; i += 2) {
    units.add(big ? bytes[i] << 8 | bytes[i + 1] : bytes[i + 1] << 8 | bytes[i]);
  }
  return String.fromCharCodes(units);
}


/// Reads a local file's embedded cover, falling back to the ID3 APIC frame when
/// the native picture reader returns nothing (the same ID3v2.4 files the native
/// tag reader misses also lose their cover there).
Future<Uint8List?> readLocalPictureBytes(String path) async {
  Uint8List? bytes;
  try {
    bytes = await readPictureAsync(path);
  } catch (_) {
    bytes = null;
  }
  if (bytes != null && bytes.isNotEmpty) {
    return bytes;
  }
  final fallback = await Isolate.run(() => readId3Fallback(path));
  final picture = fallback?.pictureBytes;
  return (picture == null || picture.isEmpty) ? null : picture;
}
