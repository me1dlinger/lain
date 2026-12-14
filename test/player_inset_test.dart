import 'dart:io';

import 'package:audio_tags_lofty/audio_tags_lofty.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:material_ui/material_ui.dart';

MyAudioMetadata _song() {
  return MyAudioMetadata(
    AudioMetadata(
      title: 'title',
      artist: 'artist',
      album: 'album',
      duration: const Duration(minutes: 3),
    ),
    id: 'id',
    path: 'path',
  );
}

/// Pumps a tiny probe under [PlayerInsetScope] and returns what
/// [contentBottomInset] reports for the given window.
Future<double> _probe(
  WidgetTester tester, {
  double width = 400,
  EdgeInsets windowPadding = EdgeInsets.zero,
  bool insideSafeArea = false,
}) async {
  late double value;
  Widget probe = Builder(
    builder: (context) {
      value = contentBottomInset(context, base: 10);
      return const SizedBox.shrink();
    },
  );
  if (insideSafeArea) {
    probe = SafeArea(child: probe);
  }

  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: Size(width, 800),
        padding: windowPadding,
        viewPadding: windowPadding,
      ),
      child: PlayerInsetScope(child: probe),
    ),
  );
  return value;
}

void main() {
  setUpAll(() {
    // MyAudioMetadata's constructor reads the cache directory.
    appSupportDir = Directory.systemTemp.createTempSync('lain_player_inset');
  });

  setUp(() {
    viewModeNotifier.value = ViewMode.normal;
    currentSongNotifier.value = null;
  });

  tearDown(() {
    currentSongNotifier.value = null;
    viewModeNotifier.value = ViewMode.normal;
  });

  testWidgets('keeps only the page base while nothing is playing', (
    tester,
  ) async {
    expect(await _probe(tester), 10);
  });

  testWidgets('adds the play bar footprint while a song is playing', (
    tester,
  ) async {
    currentSongNotifier.value = _song();
    expect(await _probe(tester), 10 + playBarOverlayHeight);
  });

  testWidgets('drops the footprint again when playback stops', (tester) async {
    currentSongNotifier.value = _song();
    expect(await _probe(tester), 10 + playBarOverlayHeight);

    currentSongNotifier.value = null;
    await tester.pump();
    expect(await _probe(tester), 10);
  });

  testWidgets('leaves wide windows alone', (tester) async {
    currentSongNotifier.value = _song();
    expect(await _probe(tester, width: 1000), 10);
  });

  testWidgets('does not pad big-picture pages that have no floating bar', (
    tester,
  ) async {
    currentSongNotifier.value = _song();
    viewModeNotifier.value = ViewMode.bigPicture;
    expect(await _probe(tester), 10);
  });

  testWidgets('a page in a SafeArea only needs the part above the inset', (
    tester,
  ) async {
    currentSongNotifier.value = _song();
    const inset = EdgeInsets.only(bottom: 34);
    expect(
      await _probe(tester, windowPadding: inset, insideSafeArea: true),
      10 + playBarOverlayHeight - 34,
    );
    expect(
      await _probe(tester, windowPadding: inset),
      10 + playBarOverlayHeight,
    );
  });
}
