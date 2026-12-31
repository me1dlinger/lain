import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Bridge to the embedded libusb USB Audio Class engine (Android only).
///
/// The native session is only opened while a local FLAC/WAV track is being
/// played in exclusive mode. Every failure closes it again so mpv / Android
/// routing keeps working for everything else.
class UsbDacExclusiveService {
  static const _channel = MethodChannel('com.meidlinger.lain.usb_exclusive');
  static const _events = EventChannel(
    'com.meidlinger.lain.usb_exclusive_events',
  );

  final _eventController = StreamController<Map<String, dynamic>>.broadcast();
  bool _listening = false;

  Stream<Map<String, dynamic>> get events => _eventController.stream;
  bool get supported => Platform.isAndroid;

  void _ensureListening() {
    if (_listening || !supported) return;
    _listening = true;
    _events.receiveBroadcastStream().listen(
      (event) {
        if (event is Map) {
          _eventController.add(Map<String, dynamic>.from(event));
        }
      },
      onError: (_) {},
    );
  }

  Future<bool> open({required int fgMs, required int bgMs}) async {
    if (!supported) return false;
    _ensureListening();
    try {
      final ok = await _channel.invokeMethod<bool>('open', {
        'fgMs': fgMs,
        'bgMs': bgMs,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> close() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod('close');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> configure({
    required int fgMs,
    required int bgMs,
  }) async {
    if (!supported) return const {};
    try {
      final raw = await _channel.invokeMethod<Map>('configure', {
        'fgMs': fgMs,
        'bgMs': bgMs,
      });
      return raw == null ? const {} : Map<String, dynamic>.from(raw);
    } catch (_) {
      return const {};
    }
  }

  /// Returns 0 on success, -1 file error, -2 format incompatible,
  /// -3 negotiation failure, -9 bridge failure.
  Future<int> play({
    required String path,
    required double volume,
    required bool hardware,
    required int fgMs,
    required int bgMs,
    Map<String, dynamic>? dsp,
  }) async {
    if (!supported) return -9;
    _ensureListening();
    try {
      final r = await _channel.invokeMethod<int>('play', {
        'path': path,
        'volume': volume,
        'hardware': hardware,
        'fgMs': fgMs,
        'bgMs': bgMs,
        'dsp': dsp,
      });
      return r ?? -9;
    } catch (_) {
      return -9;
    }
  }

  Future<bool> isFinished() async => _boolCall('isFinished');
  Future<bool> isPlaying() async => _boolCall('isPlaying');
  Future<bool> pause() async => _boolCall('pause');
  Future<bool> resume() async => _boolCall('resume');
  Future<bool> stop() async => _boolCall('stop');

  Future<bool> seek(double seconds) async {
    if (!supported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('seek', {'seconds': seconds});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<double> position() async {
    if (!supported) return 0;
    try {
      final r = await _channel.invokeMethod<num>('position');
      return (r ?? 0).toDouble();
    } catch (_) {
      return 0;
    }
  }

  Future<double> duration() async {
    if (!supported) return 0;
    try {
      final r = await _channel.invokeMethod<num>('duration');
      return (r ?? 0).toDouble();
    } catch (_) {
      return 0;
    }
  }

  Future<void> setVolume({required double volume, required bool hardware}) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod('setVolume', {
        'volume': volume,
        'hardware': hardware,
      });
    } catch (_) {}
  }

  Future<void> setDsp(Map<String, dynamic>? dsp) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod('setDsp', {'dsp': dsp});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> snapshot() async {
    if (!supported) return const {};
    try {
      final raw = await _channel.invokeMethod<Map>('snapshot');
      return raw == null ? const {} : Map<String, dynamic>.from(raw);
    } catch (_) {
      return const {};
    }
  }

  Future<bool> _boolCall(String method) async {
    if (!supported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(method);
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }
}

final usbDacExclusive = UsbDacExclusiveService();