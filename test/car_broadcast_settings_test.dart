import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/car_broadcast_settings.dart';
import 'package:lain/base/data/car_display.dart';
import 'package:lain/base/data/local_cover_mode.dart';

void main() {
  test('per-source values are independent and switch with the source', () {
    loadCarBroadcastFromJson({
      'local': {
        'display': defaultCarDisplayConfig().toJson(),
        'cover': false,
        'lyrics': true,
      },
      'emby': {
        'display': defaultCarDisplayConfig().toJson(),
        'cover': true,
        'lyrics': false,
      },
    });

    applyCarBroadcastForSource(SourceType.local);
    expect(broadcastCoverNotifier.value, isFalse);
    expect(controlCenterLyricsNotifier.value, isTrue);

    applyCarBroadcastForSource(SourceType.emby);
    expect(broadcastCoverNotifier.value, isTrue);
    expect(controlCenterLyricsNotifier.value, isFalse);
  });

  test('capturing local edits does not touch another source', () {
    loadCarBroadcastFromJson({
      'local': {'cover': false, 'lyrics': false},
      'navidrome': {'cover': true, 'lyrics': false},
    });
    applyCarBroadcastForSource(SourceType.local);
    broadcastCoverNotifier.value = true;
    captureCarBroadcastForSource(.local);
    expect(carBroadcastBySource[SourceType.local]!.cover, isTrue);

    applyCarBroadcastForSource(SourceType.navidrome);
    expect(broadcastCoverNotifier.value, isTrue);
    broadcastCoverNotifier.value = false;
    captureCarBroadcastForSource(.navidrome);
    expect(carBroadcastBySource[SourceType.navidrome]!.cover, isFalse);

    applyCarBroadcastForSource(SourceType.local);
    expect(broadcastCoverNotifier.value, isTrue);
  });

  test('the local cover mode is stored per source too', () {
    loadCarBroadcastFromJson({
      'local': {'cover': true, 'localCover': 'bitmapRelay'},
      'navidrome': {'cover': true, 'localCover': 'bitmap'},
    });
    applyCarBroadcastForSource(SourceType.local);
    expect(localCoverModeNotifier.value, LocalCoverMode.bitmapRelay);
    localCoverModeNotifier.value = LocalCoverMode.bitmapSmall;
    captureCarBroadcastForSource(SourceType.local);

    applyCarBroadcastForSource(SourceType.navidrome);
    expect(localCoverModeNotifier.value, LocalCoverMode.bitmap);
    expect(carBroadcastBySource[SourceType.local]!.localCover, LocalCoverMode.bitmapSmall);
  });

  test('a settings file without the per-source map keeps the legacy values',
      () {
    broadcastCoverNotifier.value = false;
    controlCenterLyricsNotifier.value = true;
    loadCarBroadcastFromJson(null);
    for (final type in SourceType.values) {
      expect(carBroadcastSettingsFor(type).cover, isFalse);
      expect(carBroadcastSettingsFor(type).lyrics, isTrue);
    }
  });
}
