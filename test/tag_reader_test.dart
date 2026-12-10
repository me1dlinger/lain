import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/tag_reader.dart';

Uint8List _synchsafe(int value) => Uint8List.fromList([
  (value >> 21) & 0x7f,
  (value >> 14) & 0x7f,
  (value >> 7) & 0x7f,
  value & 0x7f,
]);

Uint8List _textFrame(String id, String text) {
  final payload = Uint8List.fromList([3, ...utf8.encode(text)]);
  final header = <int>[
    ...ascii.encode(id),
    ..._synchsafe(payload.length),
    0,
    0,
  ];
  return Uint8List.fromList([...header, ...payload]);
}

Uint8List _id3v24() {
  final frames = <int>[
    ..._textFrame('TIT2', '冀西南林路行'),
    ..._textFrame('TPE1', '万能青年旅店'),
    ..._textFrame('TALB', '冀西南林路行Live'),
    ..._textFrame('TRCK', '1'),
    ..._textFrame('TDRC', '2015'),
  ];
  return Uint8List.fromList([
    0x49, 0x44, 0x33, 4, 0, 0,
    ..._synchsafe(frames.length),
    ...frames,
  ]);
}

void main() {
  test('the fallback reads ID3v2.4 UTF-8 frames', () {
    final dir = Directory.systemTemp.createTempSync('lain_id3');
    final file = File('${dir.path}/sample.mp3')..writeAsBytesSync(_id3v24());
    final metadata = readId3Fallback(file.path);
    expect(metadata, isNotNull);
    expect(metadata!.title, '冀西南林路行');
    expect(metadata.artist, '万能青年旅店');
    expect(metadata.album, '冀西南林路行Live');
    expect(metadata.track, 1);
    expect(metadata.year, 2015);
  });

  test('a file without ID3 is not invented', () {
    final dir = Directory.systemTemp.createTempSync('lain_id3_empty');
    final file = File('${dir.path}/plain.mp3')..writeAsBytesSync([0, 1, 2, 3]);
    expect(readId3Fallback(file.path), isNull);
  });
}
