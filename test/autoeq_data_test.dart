import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/dsp.dart';

void main() {
  test('bundled AutoEQ asset has 8850 profiles and applies correctly', () {
    final json =
        jsonDecode(File('assets/autoeq/autoeq.json').readAsStringSync())
            as Map<String, dynamic>;
    final items = json['items'] as List;
    expect(items.length, 8850);
    expect(json['count'], 8850);
    final sources = (json['sources'] as List).cast<String>();
    expect(sources, contains('crinacle'));
    expect(sources, contains('oratory1990'));
    expect(sources, contains('Innerfidelity'));

    final first = items.first as Map;
    final dsp = DspSettings();
    dsp.applyAutoEqProfile(
      '${first['n']}',
      (first['p'] as num).toDouble(),
      first['f'] as List,
    );
    expect(dsp.enabled, isTrue);
    expect(dsp.autoClip, isFalse);
    expect(dsp.autoEqName, '${first['n']}');
    expect(dsp.bands.first.freq, closeTo(105, 0.01));
    expect(dsp.bands.first.type, DspFilterType.lowShelf);
    for (var i = 1; i < dsp.bands.length; i++) {
      expect(dsp.bands[i].freq, greaterThanOrEqualTo(dsp.bands[i - 1].freq));
    }
    expect(dsp.buildFilterGraph(), contains('bass='));
    expect(dsp.buildFilterGraph(), contains('equalizer='));
  });

  test('applying a built-in preset resets AutoEQ band shapes', () {
    final json =
        jsonDecode(File('assets/autoeq/autoeq.json').readAsStringSync())
            as Map<String, dynamic>;
    final first = (json['items'] as List).first as Map;
    final dsp = DspSettings();
    dsp.applyAutoEqProfile(
      '${first['n']}',
      (first['p'] as num).toDouble(),
      first['f'] as List,
    );
    dsp.applyPreset(DspSettings.builtInPresets['Bass Boost']!);
    expect(dsp.autoEqName, isNull);
    expect(dsp.bands[0].freq, 31);
    expect(dsp.bands[0].gain, 6);
    expect(dsp.bands[9].type, DspFilterType.highShelf);
  });
}
