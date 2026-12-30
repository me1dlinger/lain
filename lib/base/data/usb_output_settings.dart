import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';

/// User preferences for the USB DAC output stage. These are applied on top of
/// the DSP chain only while a USB DAC is connected, so the normal (non-DAC)
/// playback path is never resampled or re-formatted by them.
class UsbOutputSettings extends ChangeNotifier {
  /// Master switch. When off the DAC is still detected, but no USB output
  /// overrides (rate / depth / resample / format) are applied.
  bool enabled = true;

  /// 0 = follow the source (adaptive); otherwise a fixed output sample rate.
  int rate = 0;

  /// 0 = adaptive; otherwise 16 / 24 / 32 bit.
  int depth = 0;

  /// Extra digital headroom (negative gain) before quantisation, in dB.
  double headroomDb = 0;

  /// TPDF dither when re-quantising to a lower bit depth.
  bool dither = true;

  /// Foreground audio buffer in milliseconds (mpv audio-buffer).
  int bufferMs = 200;

  /// Background read-ahead / cache buffer in milliseconds.
  int backgroundBufferMs = 1500;

  /// Fall back to a safe bit depth / channel count the device supports.
  bool bitDepthFallback = true;
  bool channelFallback = true;

  /// 'system' = Android music stream (DAC hardware volume on most dongles),
  /// 'software' = mpv digital volume.
  String volumeMode = 'system';

  /// 0..1 software volume when [volumeMode] is 'software'.
  double volume = 1;

  int revision = 0;
  File? _file;
  bool _loaded = false;

  @override
  void notifyListeners() {
    revision++;
    super.notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    _file = File('${appSupportDir.path}/usb_output.json');
    try {
      if (_file!.existsSync()) {
        final json = jsonDecode(await _file!.readAsString());
        if (json is Map) _load(json);
      }
    } catch (_) {}
  }

  void _load(Map json) {
    enabled = json['en'] as bool? ?? true;
    rate = (json['r'] as num?)?.toInt() ?? 0;
    depth = (json['d'] as num?)?.toInt() ?? 0;
    headroomDb = (json['h'] as num?)?.toDouble() ?? 0;
    dither = json['dt'] as bool? ?? true;
    bufferMs = (json['b'] as num?)?.toInt() ?? 200;
    backgroundBufferMs = (json['bb'] as num?)?.toInt() ?? 1500;
    bitDepthFallback = json['bf'] as bool? ?? true;
    channelFallback = json['cf'] as bool? ?? true;
    volumeMode = '${json['vm'] ?? 'system'}';
    volume = (json['v'] as num?)?.toDouble() ?? 1;
  }

  void save() {
    final file = _file;
    if (file == null) return;
    try {
      file.writeAsStringSync(
        jsonEncode({
          'en': enabled,
          'r': rate,
          'd': depth,
          'h': headroomDb,
          'dt': dither,
          'b': bufferMs,
          'bb': backgroundBufferMs,
          'bf': bitDepthFallback,
          'cf': channelFallback,
          'vm': volumeMode,
          'v': volume,
        }),
      );
    } catch (_) {}
  }

  void notify() => notifyListeners();

  /// FFmpeg filters appended after the DSP chain for the USB output stage.
  List<String> outputFilters({required bool usbConnected}) {
    final filters = <String>[];
    if (headroomDb > 0.01) {
      filters.add('volume=${_lin(-headroomDb).toStringAsFixed(4)}');
    }
    if (usbConnected) {
      if (rate > 0) {
        final ditherMethod = (dither && depth == 16)
            ? ':dither_method=triangular'
            : '';
        filters.add('aresample=$rate$ditherMethod');
      } else if (dither && depth == 16) {
        filters.add('aresample=osf=s16:dither_method=triangular');
      }
      if (depth > 0) {
        filters.add('format=${_format(depth)}');
      }
    }
    return filters;
  }

  static String _format(int depth) {
    switch (depth) {
      case 16:
        return 's16';
      case 24:
        return 's32';
      default:
        return 'f32';
    }
  }

  static double _lin(double db) => math.pow(10.0, db / 20.0).toDouble();
}

final usbOutputSettings = UsbOutputSettings();
