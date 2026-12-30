import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Capabilities of the currently attached USB DAC, as reported by Android.
class UsbDacInfo {
  final bool connected;
  final String name;
  final String manufacturer;
  final String productName;
  final int vendorId;
  final int productId;
  final List<int> sampleRates;
  final List<int> channelCounts;
  final int? currentRate;
  final bool hasPermission;

  const UsbDacInfo({
    this.connected = false,
    this.name = '',
    this.manufacturer = '',
    this.productName = '',
    this.vendorId = 0,
    this.productId = 0,
    this.sampleRates = const [],
    this.channelCounts = const [],
    this.currentRate,
    this.hasPermission = false,
  });

  static UsbDacInfo fromMap(Map map) => UsbDacInfo(
    connected: map['connected'] as bool? ?? false,
    name: '${map['name'] ?? ''}',
    manufacturer: '${map['manufacturer'] ?? ''}',
    productName: '${map['productName'] ?? ''}',
    vendorId: (map['vendorId'] as num?)?.toInt() ?? 0,
    productId: (map['productId'] as num?)?.toInt() ?? 0,
    sampleRates: [
      for (final r in (map['sampleRates'] as List? ?? const []))
        (r as num).toInt(),
    ],
    channelCounts: [
      for (final r in (map['channelCounts'] as List? ?? const []))
        (r as num).toInt(),
    ],
    currentRate: (map['currentRate'] as num?)?.toInt(),
    hasPermission: map['hasPermission'] as bool? ?? false,
  );

  int get maxRate =>
      sampleRates.isEmpty ? 0 : sampleRates.reduce((a, b) => a > b ? a : b);
}

/// Observes USB DAC hot-plug and exposes capabilities. It never changes audio
/// routing; Android keeps owning that, so non-DAC playback is unaffected.
class UsbDacService extends ChangeNotifier {
  static const _channel = MethodChannel('com.meidlinger.lain.usb_dac');
  static const _events = EventChannel('com.meidlinger.lain.usb_dac_events');

  UsbDacInfo info = const UsbDacInfo();
  bool available = true;
  StreamSubscription<dynamic>? _sub;

  UsbDacService() {
    _sub = _events.receiveBroadcastStream().listen(
      (event) {
        if (event is Map) {
          final raw = event['info'];
          if (raw is Map) {
            info = UsbDacInfo.fromMap(raw);
            notifyListeners();
          }
        }
      },
      onError: (_) {
        available = false;
        notifyListeners();
      },
    );
    refresh();
  }

  Future<void> refresh() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getDacInfo',
      );
      if (raw != null) {
        info = UsbDacInfo.fromMap(raw);
        available = true;
      }
    } catch (_) {
      available = false;
    }
    notifyListeners();
  }

  Future<void> requestPermission() async {
    try {
      await _channel.invokeMethod<bool>('requestPermission');
    } catch (_) {}
  }

  /// System music-stream volume (maps to DAC hardware volume on most dongles).
  Future<Map<String, double>> readVolume() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getVolume',
      );
      if (raw != null) {
        return {
          'value': (raw['value'] as num?)?.toDouble() ?? 1,
          'db': (raw['db'] as num?)?.toDouble() ?? 0,
        };
      }
    } catch (_) {}
    return {'value': 1, 'db': 0};
  }

  Future<void> setVolume(double value) async {
    try {
      await _channel.invokeMethod<bool>('setVolume', {'value': value});
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final usbDacService = UsbDacService();
