import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/dsp.dart';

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

  test('biquad is identity at zero gain and peaks near the centre frequency', () {
    final identity = Biquad.compute(DspFilterType.peaking, 1000, 0, 1.41, 48000);
    expect(identity.magnitudeDb(1000, 48000), closeTo(0, 0.01));
    final peak = Biquad.compute(DspFilterType.peaking, 1000, 6, 1.41, 48000);
    expect(peak.magnitudeDb(1000, 48000), closeTo(6, 0.2));
    expect(peak.magnitudeDb(100, 48000).abs(), lessThan(1));
  });

  test('legacy equalizer gains migrate into the DSP bands', () async {
    final dir = Directory.systemTemp.createTempSync('lain_dsp_test');
    appSupportDir = dir;
    File('${dir.path}/equalizer_state.json')
        .writeAsStringSync(jsonEncode([3.0, 0, 0, 0, 0, 0, 0, 0, 0, -2.0]));
    final dsp = DspSettings();
    await dsp.ensureLoaded();
    expect(dsp.bands[0].gain, 3);
    expect(dsp.bands[9].gain, -2);
    expect(dsp.enabled, isTrue);
    dir.deleteSync(recursive: true);
  });
}