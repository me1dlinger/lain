import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';

/// Filter shapes offered by the DSP studio, mirroring the reference player's
/// parametric EQ (low shelf / peaking / high shelf).
enum DspFilterType { lowShelf, peaking, highShelf, lowPass, highPass, notch }

/// One parametric band. Frequencies follow the reference 10-band layout.
class DspBand {
  double freq;
  double gain;
  double q;
  DspFilterType type;
  bool enabled;

  DspBand({
    required this.freq,
    this.gain = 0,
    this.q = 1.41,
    this.type = DspFilterType.peaking,
    this.enabled = true,
  });

  Map<String, Object?> toJson() => {
    'f': freq,
    'g': gain,
    'q': q,
    't': type.index,
    'e': enabled,
  };

  static DspBand fromJson(Map json) => DspBand(
    freq: (json['f'] as num?)?.toDouble() ?? 1000,
    gain: (json['g'] as num?)?.toDouble() ?? 0,
    q: (json['q'] as num?)?.toDouble() ?? 1.41,
    type: DspFilterType.values[(json['t'] as num?)?.toInt() ?? 1],
    enabled: json['e'] as bool? ?? true,
  );
}

/// RBJ biquad coefficients, ported from the reference engine so the on-screen
/// response curve matches what the audio filter chain actually does.
class Biquad {
  final double b0, b1, b2, a1, a2;
  const Biquad(this.b0, this.b1, this.b2, this.a1, this.a2);

  static const Biquad identity = Biquad(1, 0, 0, 0, 0);

  static Biquad compute(
    DspFilterType type,
    double freq,
    double gainDb,
    double q,
    double sampleRate,
  ) {
    if (sampleRate <= 0 ||
        freq <= 10 ||
        freq >= 0.49 * sampleRate ||
        gainDb.abs() < 0.005) {
      return identity;
    }
    final safeFreq = math.max(10.0, math.min(freq, sampleRate * 0.45));
    final safeQ = math.max(0.1, math.min(q, 18.0));
    final w0 = 2 * math.pi * (safeFreq / sampleRate);
    final cosW0 = math.cos(w0);
    final sinW0 = math.sin(w0);
    final a = math.pow(10.0, gainDb / 40.0).toDouble();
    var alpha = sinW0 / (2 * safeQ);
    if (type == DspFilterType.peaking && safeFreq > 0.16 * sampleRate) {
      alpha *= math.pow(math.cos(w0 * 0.5), 0.18).toDouble();
    }

    double b0 = 1, b1 = 0, b2 = 0, a0 = 1, a1 = 0, a2 = 0;
    switch (type) {
      case DspFilterType.lowShelf:
        final t = 2 * math.sqrt(a) * alpha;
        b0 = a * ((a + 1) - (a - 1) * cosW0 + t);
        b1 = 2 * a * ((a - 1) - (a + 1) * cosW0);
        b2 = a * ((a + 1) - (a - 1) * cosW0 - t);
        a0 = (a + 1) + (a - 1) * cosW0 + t;
        a1 = -2 * ((a - 1) + (a + 1) * cosW0);
        a2 = (a + 1) + (a - 1) * cosW0 - t;
      case DspFilterType.highShelf:
        final t = 2 * math.sqrt(a) * alpha;
        b0 = a * ((a + 1) + (a - 1) * cosW0 + t);
        b1 = -2 * a * ((a - 1) + (a + 1) * cosW0);
        b2 = a * ((a + 1) + (a - 1) * cosW0 - t);
        a0 = (a + 1) - (a - 1) * cosW0 + t;
        a1 = 2 * ((a - 1) - (a + 1) * cosW0);
        a2 = (a + 1) - (a - 1) * cosW0 - t;
      case DspFilterType.lowPass:
        b0 = (1 - cosW0) / 2;
        b1 = 1 - cosW0;
        b2 = (1 - cosW0) / 2;
        a0 = 1 + alpha;
        a1 = -2 * cosW0;
        a2 = 1 - alpha;
      case DspFilterType.highPass:
        b0 = (1 + cosW0) / 2;
        b1 = -(1 + cosW0);
        b2 = (1 + cosW0) / 2;
        a0 = 1 + alpha;
        a1 = -2 * cosW0;
        a2 = 1 - alpha;
      case DspFilterType.notch:
        b0 = 1;
        b1 = -2 * cosW0;
        b2 = 1;
        a0 = 1 + alpha;
        a1 = -2 * cosW0;
        a2 = 1 - alpha;
      case DspFilterType.peaking:
        b0 = 1 + alpha * a;
        b1 = -2 * cosW0;
        b2 = 1 - alpha * a;
        a0 = 1 + alpha / a;
        a1 = -2 * cosW0;
        a2 = 1 - alpha / a;
    }
    if (a0.abs() < 1e-12) return identity;
    final inv = 1 / a0;
    return Biquad(b0 * inv, b1 * inv, b2 * inv, a1 * inv, a2 * inv);
  }

  /// Magnitude response in dB at [freq] for [sampleRate].
  double magnitudeDb(double freq, double sampleRate) {
    final w = 2 * math.pi * (freq / sampleRate);
    final cosW = math.cos(w);
    final cos2W = math.cos(2 * w);
    final sinW = math.sin(w);
    final sin2W = math.sin(2 * w);
    final numRe = b0 + b1 * cosW + b2 * cos2W;
    final numIm = -(b1 * sinW + b2 * sin2W);
    final denRe = 1 + a1 * cosW + a2 * cos2W;
    final denIm = -(a1 * sinW + a2 * sin2W);
    final num = numRe * numRe + numIm * numIm;
    final den = denRe * denRe + denIm * denIm;
    if (den <= 1e-12) return 0;
    return 10 * (math.log(num) / math.ln10) - 10 * (math.log(den) / math.ln10);
  }
}

/// Dynamics (compressor + peak limiter) parameters, all in user-facing units.
class DspDynamics {
  bool enabled = false;
  double thresholdDb = -18;
  double ratio = 4;
  double attackMs = 10;
  double releaseMs = 120;
  double makeupDb = 0;
  bool limiterEnabled = true;
  double limiterDb = -1;

  Map<String, Object?> toJson() => {
    'e': enabled,
    't': thresholdDb,
    'r': ratio,
    'a': attackMs,
    'rl': releaseMs,
    'm': makeupDb,
    'le': limiterEnabled,
    'ld': limiterDb,
  };

  void load(Map json) {
    enabled = json['e'] as bool? ?? false;
    thresholdDb = (json['t'] as num?)?.toDouble() ?? -18;
    ratio = (json['r'] as num?)?.toDouble() ?? 4;
    attackMs = (json['a'] as num?)?.toDouble() ?? 10;
    releaseMs = (json['rl'] as num?)?.toDouble() ?? 120;
    makeupDb = (json['m'] as num?)?.toDouble() ?? 0;
    limiterEnabled = json['le'] as bool? ?? true;
    limiterDb = (json['ld'] as num?)?.toDouble() ?? -1;
  }
}

/// The DSP studio state: parametric EQ + preamp + dynamics, with presets and
/// persistence. It is the single source of truth the audio handler reads when
/// building the mpv/FFmpeg filter chain, so the normal (non-DAC) path is only
/// touched when the user actually enables DSP.
class DspSettings extends ChangeNotifier {
  static const List<double> defaultFreqs = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  bool enabled = false;
  double preampDb = 0;
  bool autoClip = true;
  late List<DspBand> bands;
  final DspDynamics dynamics = DspDynamics();
  final Map<String, Map<String, Object?>> customPresets = {};

  /// Name of the applied AutoEQ headphone profile, if any.
  String? autoEqName;

  File? _file;
  bool _loaded = false;

  /// Bumped on every change so painters can detect edits even though this is a
  /// long-lived singleton (identity comparison would never repaint).
  int revision = 0;

  @override
  void notifyListeners() {
    revision++;
    super.notifyListeners();
  }

  DspSettings() {
    bands = [
      for (var i = 0; i < defaultFreqs.length; i++)
        DspBand(
          freq: defaultFreqs[i],
          q: (i == 0 || i == defaultFreqs.length - 1) ? 0.707 : 1.41,
          type: i == 0
              ? DspFilterType.lowShelf
              : (i == defaultFreqs.length - 1
                    ? DspFilterType.highShelf
                    : DspFilterType.peaking),
        ),
    ];
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    _file = File('${appSupportDir.path}/dsp_state.json');
    try {
      if (_file!.existsSync()) {
        _loadFrom(jsonDecode(await _file!.readAsString()) as Map);
      } else {
        await _migrateLegacy();
      }
    } catch (_) {
      // A corrupt DSP file must never stop playback; start from flat.
    }
  }

  Future<void> _migrateLegacy() async {
    try {
      final legacy = File('${appSupportDir.path}/equalizer_state.json');
      if (legacy.existsSync()) {
        final list = jsonDecode(await legacy.readAsString());
        if (list is List) {
          for (var i = 0; i < bands.length && i < list.length; i++) {
            bands[i].gain = (list[i] as num).toDouble();
          }
          enabled = bands.any((b) => b.gain.abs() > 0.01);
        }
      }
    } catch (_) {}
    save();
  }

  void _loadFrom(Map json) {
    enabled = json['e'] as bool? ?? false;
    preampDb = (json['p'] as num?)?.toDouble() ?? 0;
    autoClip = json['ac'] as bool? ?? true;
    final rawBands = json['b'];
    if (rawBands is List) {
      for (var i = 0; i < bands.length && i < rawBands.length; i++) {
        final item = rawBands[i];
        if (item is Map) {
          final b = DspBand.fromJson(item);
          bands[i] = b;
        }
      }
    }
    final dyn = json['d'];
    if (dyn is Map) dynamics.load(dyn);
    autoEqName = json['an'] as String?;
    final presets = json['cp'];
    if (presets is Map) {
      presets.forEach((key, value) {
        if (value is Map) {
          customPresets['$key'] = Map<String, Object?>.from(value);
        }
      });
    }
  }

  void save() {
    final file = _file;
    if (file == null) return;
    try {
      file.writeAsStringSync(jsonEncode(toJson()));
    } catch (_) {}
  }

  Map<String, Object?> toJson() => {
    'e': enabled,
    'p': preampDb,
    'ac': autoClip,
    'b': [for (final b in bands) b.toJson()],
    'd': dynamics.toJson(),
    'cp': customPresets,
    'an': autoEqName,
  };

  /// Largest positive band gain; the auto-clip preamp cancels it so the summed
  /// response never pushes the signal above 0 dBFS.
  double get maxGain => bands
      .where((b) => b.enabled)
      .fold<double>(0, (m, b) => math.max(m, b.gain));

  double get effectivePreamp => autoClip ? -maxGain : preampDb;

  static bool isPassType(DspFilterType t) =>
      t == DspFilterType.lowPass ||
      t == DspFilterType.highPass ||
      t == DspFilterType.notch;

  bool get hasActiveFilter =>
      enabled &&
      (effectivePreamp.abs() > 0.01 ||
          bands.any(
            (b) => b.enabled && (isPassType(b.type) || b.gain.abs() >= 0.01),
          ) ||
          dynamics.enabled);

  /// Combined band response in dB at [freq], used to draw the live curve.
  /// The preamp is shown separately, so the curve reflects the EQ shape the
  /// user is editing rather than being shifted down by auto-clip headroom.
  double responseDb(double freq, {double sampleRate = 48000}) {
    var db = 0.0;
    for (final b in bands) {
      if (!b.enabled || (!isPassType(b.type) && b.gain.abs() < 0.005)) continue;
      db += Biquad.compute(
        b.type,
        b.freq,
        b.gain,
        b.q,
        sampleRate,
      ).magnitudeDb(freq, sampleRate);
    }
    return db;
  }

  /// The individual FFmpeg filters (no lavfi wrapper) so the DAC output stage
  /// can append resample / format / dither filters to the same chain.
  List<String> filterList() {
    final filters = <String>[];
    final pre = effectivePreamp;
    if (pre.abs() > 0.01) {
      filters.add('volume=${_lin(pre).toStringAsFixed(4)}');
    }
    for (final b in bands) {
      if (!b.enabled) continue;
      if (!isPassType(b.type) && b.gain.abs() < 0.01) continue;
      final f = b.freq.toStringAsFixed(1);
      final g = b.gain.toStringAsFixed(2);
      final q = b.q.toStringAsFixed(3);
      switch (b.type) {
        case DspFilterType.lowShelf:
          filters.add('bass=f=$f:g=$g:width_type=q:w=$q');
        case DspFilterType.highShelf:
          filters.add('treble=f=$f:g=$g:width_type=q:w=$q');
        case DspFilterType.peaking:
          filters.add('equalizer=f=$f:width_type=q:w=$q:g=$g');
        case DspFilterType.lowPass:
          filters.add('lowpass=f=$f:width_type=q:w=$q');
        case DspFilterType.highPass:
          filters.add('highpass=f=$f:width_type=q:w=$q');
        case DspFilterType.notch:
          filters.add('bandreject=f=$f:width_type=q:w=$q');
      }
    }
    if (dynamics.enabled) {
      filters.add(
        'acompressor=threshold=${_lin(dynamics.thresholdDb).toStringAsFixed(4)}'
        ':ratio=${dynamics.ratio.toStringAsFixed(2)}'
        ':attack=${dynamics.attackMs.toStringAsFixed(1)}'
        ':release=${dynamics.releaseMs.toStringAsFixed(1)}'
        ':makeup=${_lin(dynamics.makeupDb).toStringAsFixed(4)}',
      );
      if (dynamics.limiterEnabled) {
        filters.add(
          'alimiter=limit=${_lin(dynamics.limiterDb).toStringAsFixed(4)}',
        );
      }
    }
    return filters;
  }

  /// Build the mpv `af` value. An empty string fully bypasses DSP so the
  /// non-DAC / bit-perfect path is untouched when DSP is off.
  String buildFilterGraph() {
    if (!hasActiveFilter) return '';
    final filters = filterList();
    if (filters.isEmpty) return '';
    return 'lavfi=[${filters.join(',')}]';
  }

  static double _lin(double db) => math.pow(10.0, db / 20.0).toDouble();

  /// Public trigger for UI edits so listeners (the audio handler) re-apply the
  /// filter chain without exposing the protected [notifyListeners].
  void notify() => notifyListeners();

  DspBand _flatBand(int i) => DspBand(
    freq: defaultFreqs[i],
    q: (i == 0 || i == defaultFreqs.length - 1) ? 0.707 : 1.41,
    type: i == 0
        ? DspFilterType.lowShelf
        : (i == defaultFreqs.length - 1
              ? DspFilterType.highShelf
              : DspFilterType.peaking),
  );

  void _resetBands() {
    for (var i = 0; i < bands.length; i++) {
      bands[i] = _flatBand(i);
    }
  }

  void resetFlat() {
    _resetBands();
    preampDb = 0;
    autoEqName = null;
    notifyListeners();
    save();
  }

  void applyPreset(Map<String, Object?> preset) {
    _resetBands();
    final rawBands = preset['b'];
    if (rawBands is List) {
      for (var i = 0; i < bands.length && i < rawBands.length; i++) {
        final item = rawBands[i];
        if (item is Map) bands[i].gain = (item['g'] as num?)?.toDouble() ?? 0;
      }
    }
    preampDb = (preset['p'] as num?)?.toDouble() ?? 0;
    autoEqName = null;
    notifyListeners();
    save();
  }

  /// Apply a bundled AutoEQ headphone profile: arbitrary per-band frequency,
  /// gain, Q and filter type; unused slots are disabled.
  void applyAutoEqProfile(String name, double preamp, List<dynamic> rawBands) {
    for (var i = 0; i < bands.length; i++) {
      bands[i] = _flatBand(i)..enabled = false;
    }
    final parsed =
        <({DspFilterType type, double freq, double gain, double q})>[];
    for (final item in rawBands) {
      if (item is! List || item.length < 4) continue;
      parsed.add((
        type:
            DspFilterType.values[(item[0] as num).toInt().clamp(
              0,
              DspFilterType.values.length - 1,
            )],
        freq: (item[1] as num).toDouble(),
        gain: (item[2] as num).toDouble(),
        q: (item[3] as num).toDouble(),
      ));
    }
    // AutoEQ lists filters in optimization order, not by frequency. Sort them
    // so the horizontal faders read low -> high like every other preset.
    parsed.sort((a, b) => a.freq.compareTo(b.freq));
    for (var i = 0; i < parsed.length && i < bands.length; i++) {
      final b = bands[i];
      b.type = parsed[i].type;
      b.freq = parsed[i].freq;
      b.gain = parsed[i].gain;
      b.q = parsed[i].q;
      b.enabled = true;
    }
    // Keep every slot in ascending frequency order, including trailing unused
    // slots, so the fader row always reads low -> high.
    bands.sort((a, b) => a.freq.compareTo(b.freq));
    preampDb = preamp;
    autoClip = false;
    enabled = true;
    autoEqName = name;
    notifyListeners();
    save();
  }

  Map<String, Object?> snapshotPreset() => {
    'p': preampDb,
    'b': [
      for (final b in bands) {'g': b.gain},
    ],
  };

  String exportJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  bool importJson(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map) return false;
      _loadFrom(json);
      notifyListeners();
      save();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Import an AutoEQ / Equalizer APO parametric profile (Preamp + Filter
  /// lines). Mirrors the reference importer's tolerant token handling.
  bool importAutoEq(String text) {
    final plain = text
        .replaceAll('−', '-')
        .replaceAll(' ', ' ')
        .replaceAll('⁄', '/')
        .replaceAll(' ', ' ');
    final preampRe = RegExp(
      r'preamp:\s*(-?\d+(?:\.\d+)?)\s*dB',
      caseSensitive: false,
    );
    final filterRe = RegExp(
      r'filter\s*(\d+):\s*(ON|OFF)\s+([A-Za-z]+)\s+Fc\s*(\d+(?:\.\d+)?)\s*Hz'
      r'(?:\s+Gain\s*(-?\d+(?:\.\d+)?)\s*dB)?(?:\s+Q\s*(\d+(?:\.\d+)?))?',
      caseSensitive: false,
    );
    final preampMatch = preampRe.firstMatch(plain);
    for (var i = 0; i < bands.length; i++) {
      bands[i] = _flatBand(i)..enabled = false;
    }
    var count = 0;
    for (final m in filterRe.allMatches(plain)) {
      final slot = (int.tryParse(m.group(1)!) ?? (count + 1)) - 1;
      if (slot < 0 || slot >= bands.length) continue;
      final type = _autoEqType(m.group(3)!);
      if (type == null) continue;
      final b = bands[slot];
      b.type = type;
      b.freq = double.tryParse(m.group(4)!) ?? b.freq;
      b.gain = isPassType(type) ? 0 : (double.tryParse(m.group(5) ?? '') ?? 0);
      b.q = double.tryParse(m.group(6) ?? '') ?? 0.707;
      b.enabled = m.group(2)!.toUpperCase() == 'ON';
      count++;
    }
    if (count == 0) return false;
    if (preampMatch != null) {
      preampDb = double.tryParse(preampMatch.group(1)!) ?? 0;
      autoClip = false;
    }
    enabled = true;
    autoEqName = null;
    notifyListeners();
    save();
    return true;
  }

  static DspFilterType? _autoEqType(String code) {
    switch (code.toUpperCase()) {
      case 'PK':
      case 'PEQ':
        return DspFilterType.peaking;
      case 'LS':
      case 'LSC':
      case 'LSQ':
        return DspFilterType.lowShelf;
      case 'HS':
      case 'HSC':
      case 'HSQ':
        return DspFilterType.highShelf;
      case 'LP':
      case 'LPQ':
        return DspFilterType.lowPass;
      case 'HP':
      case 'HPQ':
        return DspFilterType.highPass;
      case 'NO':
      case 'NOTCH':
        return DspFilterType.notch;
      default:
        return null;
    }
  }

  static String _autoEqCode(DspFilterType t) {
    switch (t) {
      case DspFilterType.peaking:
        return 'PK';
      case DspFilterType.lowShelf:
        return 'LSC';
      case DspFilterType.highShelf:
        return 'HSC';
      case DspFilterType.lowPass:
        return 'LPQ';
      case DspFilterType.highPass:
        return 'HPQ';
      case DspFilterType.notch:
        return 'NO';
    }
  }

  /// Export as AutoEQ / Equalizer APO parametric text.
  String exportAutoEq() {
    final sb = StringBuffer(
      'Preamp: ${effectivePreamp.toStringAsFixed(1)} dB\n',
    );
    for (var idx = 0; idx < bands.length; idx++) {
      final b = bands[idx];
      if (!b.enabled) continue;
      if (!isPassType(b.type) && b.gain.abs() < 0.01) continue;
      sb.write(
        'Filter ${idx + 1}: ON ${_autoEqCode(b.type)} Fc ${b.freq.toStringAsFixed(0)} Hz '
        'Gain ${b.gain.toStringAsFixed(1)} dB Q ${b.q.toStringAsFixed(2)}\n',
      );
    }
    return sb.toString();
  }

  static Map<String, Object?> _preset(double preamp, List<double> gains) => {
    'p': preamp,
    'b': [
      for (final g in gains) {'g': g},
    ],
  };

  /// Ready-to-tap EQ library. Applying one writes every band and preamp in a
  /// single tap, without any text import.
  static Map<String, Map<String, Object?>> get builtInPresets => {
    'Flat': _preset(0, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    'Bass Boost': _preset(-4, [6, 5, 3.5, 1.5, 0, 0, 0, 0, 0, 0]),
    'Softer Vocals': _preset(-3, [-2, -1, 0, 1.5, 3, 3, 2, 1, 0, -1]),
    'Treble Boost': _preset(-5, [0, 0, 0, 0, 0, 1, 2.5, 4.5, 5.5, 5.5]),
    'Rock': _preset(-4, [4, 3, 1.5, 0, -1, -1, 0.5, 2, 3, 3.5]),
    'Pop': _preset(-2, [2, 2, 1, 0.5, 1, 1.5, 1.5, 1.5, 2, 2]),
    'Jazz': _preset(-3, [2.5, 2, 1, 0, -1, -1, 0, 1.5, 2.5, 3]),
    'Classical': _preset(-2, [2, 1.5, 0.5, 0, 0, 0, 0.5, 1, 1.5, 2]),
    'Hip-Hop': _preset(-5, [5.5, 4.5, 3, 1, 0, 0, 0.5, 1, 1.5, 2]),
    'Electronic': _preset(-4, [4, 3, 1, 0, -1, 0.5, 1.5, 2.5, 3, 3.5]),
    'Acoustic': _preset(-2, [2, 1.5, 1, 1, 0.5, 0.5, 1, 1.5, 2, 2]),
    'Loudness': _preset(-5, [5, 4, 2, 0, -1, 0, 1.5, 3, 4, 4]),
    'Warm': _preset(-3, [3, 2.5, 2, 1, 0.5, 0, -0.5, -1, -1.5, -2]),
    'V-Shape': _preset(-5, [5, 4, 2, 0, -1, 0, 1.5, 3, 4.5, 5]),
    'Studio': _preset(-1.5, [1.5, 1, 0.5, 0, 0, 0, 0, 0.5, 1, 1.5]),
  };
}

final dspSettings = DspSettings();
