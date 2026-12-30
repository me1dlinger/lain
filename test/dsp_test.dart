import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/dsp.dart';
import 'package:lain/base/data/usb_output_settings.dart';

void main() {
  test('DSP off produces an empty (bypass) filter chain', () {
    final dsp = DspSettings();
    expect(dsp.buildFilterGraph(), '');
    dsp.enabled = true;
    expect(dsp.buildFilterGraph(), '');
  });

  test('parametric bands map to the right FFmpeg filters', () {
    final dsp = DspSettings();
    dsp.enabled = true;
    dsp.autoClip = false;
    dsp.bands[0].gain = 4; // low shelf
    dsp.bands[5].gain = 3; // peaking
    dsp.bands[9].gain = -2; // high shelf
    final graph = dsp.buildFilterGraph();
    expect(graph, startsWith('lavfi=['));
    expect(graph, contains('bass=f=31.0:g=4.00'));
    expect(graph, contains('equalizer=f=1000.0'));
    expect(graph, contains('treble=f=16000.0:g=-2.00'));
  });

  test('auto-clip preamp cancels the largest positive gain', () {
    final dsp = DspSettings();
    dsp.enabled = true;
    dsp.bands[3].gain = 6;
    dsp.bands[6].gain = 2;
    expect(dsp.maxGain, 6);
    expect(dsp.effectivePreamp, -6);
    expect(dsp.buildFilterGraph(), contains('volume='));
  });

  test('dynamics append compressor and limiter', () {
    final dsp = DspSettings();
    dsp.enabled = true;
    dsp.dynamics.enabled = true;
    final graph = dsp.buildFilterGraph();
    expect(graph, contains('acompressor='));
    expect(graph, contains('alimiter='));
    dsp.dynamics.limiterEnabled = false;
    expect(dsp.buildFilterGraph(), isNot(contains('alimiter=')));
  });

  test(
    'biquad is identity at zero gain and peaks near the centre frequency',
    () {
      final identity = Biquad.compute(
        DspFilterType.peaking,
        1000,
        0,
        1.41,
        48000,
      );
      expect(identity.magnitudeDb(1000, 48000), closeTo(0, 0.01));
      final peak = Biquad.compute(DspFilterType.peaking, 1000, 6, 1.41, 48000);
      expect(peak.magnitudeDb(1000, 48000), closeTo(6, 0.2));
      expect(peak.magnitudeDb(100, 48000).abs(), lessThan(1));
    },
  );

  test('legacy equalizer gains migrate into the DSP bands', () async {
    final dir = Directory.systemTemp.createTempSync('lain_dsp_test');
    appSupportDir = dir;
    File(
      '${dir.path}/equalizer_state.json',
    ).writeAsStringSync(jsonEncode([3.0, 0, 0, 0, 0, 0, 0, 0, 0, -2.0]));
    final dsp = DspSettings();
    await dsp.ensureLoaded();
    expect(dsp.bands[0].gain, 3);
    expect(dsp.bands[9].gain, -2);
    expect(dsp.enabled, isTrue);
    dir.deleteSync(recursive: true);
  });

  test('pass / notch filters map to FFmpeg and ignore gain', () {
    final dsp = DspSettings();
    dsp.enabled = true;
    dsp.autoClip = false;
    dsp.bands[1].type = DspFilterType.lowPass;
    dsp.bands[2].type = DspFilterType.highPass;
    dsp.bands[3].type = DspFilterType.notch;
    final graph = dsp.buildFilterGraph();
    expect(graph, contains('lowpass=f=62.0'));
    expect(graph, contains('highpass=f=125.0'));
    expect(graph, contains('bandreject=f=250.0'));
  });

  test('AutoEQ import reads preamp and filter tokens', () {
    final dsp = DspSettings();
    const text = '''
Preamp: -5.5 dB
Filter 1: ON PK Fc 105 Hz Gain -2.5 dB Q 0.70
Filter 2: ON LSC Fc 105 Hz Gain 3.0 dB Q 0.70
Filter 3: ON HSC Fc 8000 Hz Gain -1.5 dB Q 0.70
Filter 4: ON HPQ Fc 30 Hz Gain 0 dB Q 0.71
Filter 5: OFF PK Fc 500 Hz Gain 9 dB Q 1.0
''';
    expect(dsp.importAutoEq(text), isTrue);
    expect(dsp.preampDb, -5.5);
    expect(dsp.autoClip, isFalse);
    expect(dsp.bands[0].type, DspFilterType.peaking);
    expect(dsp.bands[0].gain, -2.5);
    expect(dsp.bands[1].type, DspFilterType.lowShelf);
    expect(dsp.bands[2].type, DspFilterType.highShelf);
    expect(dsp.bands[3].type, DspFilterType.highPass);
    expect(dsp.bands[4].enabled, isFalse);
  });

  test('AutoEQ export round-trips through import', () {
    final dsp = DspSettings();
    dsp.enabled = true;
    dsp.autoClip = false;
    dsp.bands[0].gain = 4;
    dsp.bands[5].gain = -3;
    final text = dsp.exportAutoEq();
    final other = DspSettings();
    expect(other.importAutoEq(text), isTrue);
    expect(other.bands[0].gain, 4);
    expect(other.bands[5].gain, -3);
  });

  test('USB output filters only resample when a DAC is connected', () {
    final out = UsbOutputSettings();
    out.rate = 96000;
    out.depth = 16;
    out.dither = true;
    out.headroomDb = 3;
    final withDac = out.outputFilters(usbConnected: true);
    expect(withDac.join(','), contains('aresample=96000'));
    expect(withDac.join(','), contains('dither_method=triangular'));
    expect(withDac.join(','), contains('format=s16'));
    expect(withDac.join(','), contains('volume='));
    final noDac = out.outputFilters(usbConnected: false);
    expect(noDac.join(','), isNot(contains('aresample=96000')));
    expect(noDac.join(','), contains('volume=')); // headroom still applies
  });

  test('shelf magnitude response is correct', () {
    final low = Biquad.compute(DspFilterType.lowShelf, 31, 6, 0.707, 48000);
    expect(low.magnitudeDb(20, 48000), closeTo(5.1, 0.5));
    expect(low.magnitudeDb(10000, 48000).abs(), lessThan(1));
    final high = Biquad.compute(
      DspFilterType.highShelf,
      16000,
      6,
      0.707,
      48000,
    );
    expect(high.magnitudeDb(20000, 48000), closeTo(6, 1));
    expect(high.magnitudeDb(100, 48000).abs(), lessThan(1));
  });
}
