import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/dsp.dart';
import 'package:lain/base/data/usb_output_settings.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/usb_dac_service.dart';
import 'package:lain/base/widgets/dsp_studio_page.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// USB DAC detail + control. Detection is automatic and read-only; Android
/// keeps owning routing, so non-DAC playback is untouched. Output format /
/// volume / headroom / dither / buffer preferences apply only while a USB DAC
/// is connected (or are harmless global DSP prefs), never forcing the speaker
/// path to resample.
class UsbDacPage extends StatefulWidget {
  const UsbDacPage({super.key});

  @override
  State<UsbDacPage> createState() => _UsbDacPageState();
}

class _UsbDacPageState extends State<UsbDacPage> {
  Map<String, dynamic> _outParams = {};
  Map<String, double> _volume = {'value': 1, 'db': 0};
  double? _level;
  Timer? _timer;

  UsbOutputSettings get _out => usbOutputSettings;

  @override
  void initState() {
    super.initState();
    _out.ensureLoaded();
    _refresh();
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _refresh(),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final params = await audioHandler.readAudioOutParams();
    final vol = await usbDacService.readVolume();
    final level = await audioHandler.readBufferLevel();
    if (mounted) {
      setState(() {
        _outParams = params;
        _volume = vol;
        _level = level;
      });
    }
  }

  Color get _text => colorManager.getSpecificTextColor();
  Color get _accent => Theme.of(context).colorScheme.primary;

  void _changed() {
    setState(() {});
    _out.notify();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.usbDac,
      body: ListenableBuilder(
        listenable: Listenable.merge([usbDacService, _out, dspSettings]),
        builder: (context, _) {
          final dac = usbDacService.info;
          return ListView(
            padding: EdgeInsets.only(
              top: 8,
              bottom: contentBottomInset(context, base: 24),
            ),
            children: [
              _statusCard(l10n, dac),
              _transferCard(l10n, dac),
              _outputFormatCard(l10n, dac),
              _volumeCard(l10n, dac),
              _digitalCard(l10n),
              _bufferCard(l10n),
              _compatCard(l10n),
              _signalPath(l10n, dac),
              _dspTile(l10n),
            ],
          );
        },
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _text.withAlpha(12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _text.withAlpha(20)),
      ),
      child: child,
    );
  }

  Widget _statusCard(AppLocalizations l10n, UsbDacInfo dac) {
    final connected = dac.connected;
    final id = dac.vendorId > 0
        ? '${dac.vendorId.toRadixString(16).toUpperCase().padLeft(4, '0')}:'
              '${dac.productId.toRadixString(16).toUpperCase().padLeft(4, '0')}'
        : '—';
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: (connected ? _accent : _text).withAlpha(30),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  connected ? Icons.usb_rounded : Icons.usb_off_rounded,
                  color: connected ? _accent : _text.withAlpha(150),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      connected ? l10n.usbDacConnected : l10n.usbDacNone,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      connected
                          ? (dac.name.isNotEmpty ? dac.name : dac.productName)
                          : l10n.usbDacHint,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: _text.withAlpha(140),
                      ),
                    ),
                  ],
                ),
              ),
              if (connected && !dac.hasPermission)
                TextButton(
                  onPressed: () => usbDacService.requestPermission(),
                  child: Text(l10n.usbDacGrant),
                ),
            ],
          ),
          if (connected) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.usbDacExclusive,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _text.withAlpha(200),
                    ),
                  ),
                ),
                Switch(
                  value: _out.enabled,
                  onChanged: (v) {
                    _out.enabled = v;
                    _changed();
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _kv(
                  l10n.usbDacVendor,
                  dac.manufacturer.isEmpty ? '—' : dac.manufacturer,
                ),
                _kv(l10n.usbDacUsbId, id),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: _text.withAlpha(130)),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(190)),
          ),
        ],
      ),
    );
  }

  Widget _transferCard(AppLocalizations l10n, UsbDacInfo dac) {
    final enabled = dac.connected && _out.enabled;
    final level = _level;
    final stable = enabled && level != null;
    final ratio = level == null || _out.backgroundBufferMs <= 0
        ? 0.0
        : (level / _out.backgroundBufferMs).clamp(0.0, 1.0);
    final statusText = enabled
        ? (level == null ? '—' : l10n.usbDacStable)
        : (dac.connected ? l10n.usbDacOff : l10n.usbDacNone);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.usbDacTransfer,
                  style: TextStyle(fontSize: 13, color: _text.withAlpha(170)),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: (stable ? Colors.green : _text).withAlpha(30),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 11,
                    color: stable ? Colors.green : _text.withAlpha(150),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (context) {
              final liveExclusive =
                  audioHandler.isUsbExclusiveActive && level != null;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    liveExclusive
                        ? '${level.round()} ms'
                        : '${_out.bufferMs} ms',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: _text,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    liveExclusive ? l10n.usbDacLiveWaterline : l10n.usbDacFgBuffer,
                    style: TextStyle(
                      fontSize: 11,
                      color: _text.withAlpha(140),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: _text.withAlpha(20)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.usbDacBufferLevel} · ${l10n.usbDacBackgroundBuffer}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: _text.withAlpha(145)),
                ),
              ),
              Text(
                level == null ? '—' : '${level.round()} ms',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: _text.withAlpha(190),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              backgroundColor: _text.withAlpha(20),
              valueColor: AlwaysStoppedAnimation<Color>(
                stable ? Colors.green : _text.withAlpha(60),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${l10n.usbDacBufferTarget} ${_out.backgroundBufferMs} ms',
            style: TextStyle(fontSize: 10, color: _text.withAlpha(125)),
          ),
        ],
      ),
    );
  }

  Widget _outputFormatCard(AppLocalizations l10n, UsbDacInfo dac) {
    final connected = dac.connected && _out.enabled;
    final rates = <int>[0, ...dac.sampleRates];
    return _card(
      child: Column(
        children: [
          _dropdownRow(
            label: l10n.usbDacRate,
            value: _out.rate == 0 ? l10n.usbDacAuto : _rate(_out.rate),
            enabled: connected,
            onTap: () => _pick<int>(
              title: l10n.usbDacRate,
              options: rates,
              label: (r) => r == 0 ? l10n.usbDacAuto : _rate(r),
              selected: _out.rate,
              onPick: (r) {
                _out.rate = r;
                _changed();
              },
            ),
          ),
          const Divider(height: 20),
          _dropdownRow(
            label: l10n.usbDacDepth,
            value: _out.depth == 0 ? l10n.usbDacAuto : '${_out.depth}-bit',
            enabled: connected,
            onTap: () => _pick<int>(
              title: l10n.usbDacDepth,
              options: const [0, 16, 24, 32],
              label: (d) => d == 0 ? l10n.usbDacAuto : '$d-bit',
              selected: _out.depth,
              onPick: (d) {
                _out.depth = d;
                _changed();
              },
            ),
          ),
          if (!connected)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                dac.connected ? l10n.usbDacOff : l10n.usbDacOnlyWhenConnected,
                style: TextStyle(fontSize: 11, color: _text.withAlpha(120)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dropdownRow({
    required String label,
    required String value,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: _text.withAlpha(200)),
            ),
          ),
          Text(
            value,
            style: TextStyle(fontSize: 13, color: _text.withAlpha(160)),
          ),
          Icon(
            Icons.arrow_drop_down_rounded,
            color: _text.withAlpha(enabled ? 160 : 60),
          ),
        ],
      ),
    );
  }

  Future<void> _pick<T>({
    required String title,
    required List<T> options,
    required String Function(T) label,
    required T selected,
    required ValueChanged<T> onPick,
  }) async {
    final result = await showDialog<T>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final o in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, o),
              child: Row(
                children: [
                  Expanded(child: Text(label(o))),
                  if (o == selected)
                    Icon(Icons.check_rounded, size: 18, color: _accent),
                ],
              ),
            ),
        ],
      ),
    );
    if (result != null) onPick(result);
  }

  Widget _volumeCard(AppLocalizations l10n, UsbDacInfo dac) {
    final software = _out.volumeMode == 'software';
    final value = software ? _out.volume : (_volume['value'] ?? 1);
    final db = software
        ? (value > 0 ? 20 * (math.log(value) / math.ln10) : -96.0)
        : (_volume['db'] ?? 0.0);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _dropdownRow(
            label: l10n.usbDacVolumeMode,
            value: software ? l10n.usbDacVolSoftware : l10n.usbDacVolSystem,
            enabled: true,
            onTap: () => _pick<String>(
              title: l10n.usbDacVolumeMode,
              options: const ['system', 'software'],
              label: (m) => m == 'software'
                  ? l10n.usbDacVolSoftware
                  : l10n.usbDacVolSystem,
              selected: _out.volumeMode,
              onPick: (m) {
                _out.volumeMode = m;
                _changed();
              },
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.usbDacVolume,
                  style: TextStyle(fontSize: 13, color: _text.withAlpha(170)),
                ),
              ),
              Text(
                '${(value * 100).round()}%  ${db.toStringAsFixed(1)} dB',
                style: TextStyle(
                  fontSize: 12,
                  color: _text.withAlpha(170),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(0, 1),
            onChanged: (v) {
              if (software) {
                _out.volume = v;
                _changed();
              } else {
                usbDacService.setVolume(v);
                setState(() => _volume = {'value': v, 'db': db});
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _digitalCard(AppLocalizations l10n) {
    return _card(
      child: Column(
        children: [
          _dropdownRow(
            label: l10n.usbDacHeadroom,
            value: '${_out.headroomDb.round()} dB',
            enabled: true,
            onTap: () => _pick<double>(
              title: l10n.usbDacHeadroom,
              options: const [0, 1, 3, 6, 12],
              label: (h) => '${h.round()} dB',
              selected: _out.headroomDb,
              onPick: (h) {
                _out.headroomDb = h;
                _changed();
              },
            ),
          ),
          const Divider(height: 20),
          _switchRow(l10n.usbDacDither, _out.dither, (v) {
            _out.dither = v;
            _changed();
          }),
        ],
      ),
    );
  }

  Widget _bufferCard(AppLocalizations l10n) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.usbDacFgBuffer,
                  style: TextStyle(fontSize: 13, color: _text.withAlpha(170)),
                ),
              ),
              Text(
                '${_out.bufferMs} ms',
                style: TextStyle(
                  fontSize: 12,
                  color: _text.withAlpha(170),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Slider(
            min: 50,
            max: 1500,
            divisions: 29,
            value: _out.bufferMs.toDouble().clamp(50, 1500),
            onChanged: (v) {
              _out.bufferMs = v.round();
              _changed();
            },
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.usbDacBackgroundBuffer,
                  style: TextStyle(fontSize: 13, color: _text.withAlpha(170)),
                ),
              ),
              Text(
                '${_out.backgroundBufferMs} ms',
                style: TextStyle(
                  fontSize: 12,
                  color: _text.withAlpha(170),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          Slider(
            min: 500,
            max: 5000,
            divisions: 45,
            value: _out.backgroundBufferMs.toDouble().clamp(500, 5000),
            onChanged: (v) {
              _out.backgroundBufferMs = (v / 100).round() * 100;
              _changed();
            },
          ),
        ],
      ),
    );
  }

  Widget _compatCard(AppLocalizations l10n) {
    return _card(
      child: Column(
        children: [
          _switchRow(l10n.usbDacBitFallback, _out.bitDepthFallback, (v) {
            _out.bitDepthFallback = v;
            _changed();
          }),
          const Divider(height: 20),
          _switchRow(l10n.usbDacChanFallback, _out.channelFallback, (v) {
            _out.channelFallback = v;
            _changed();
          }),
        ],
      ),
    );
  }

  Widget _switchRow(String label, bool value, ValueChanged<bool> onChanged) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 14, color: _text.withAlpha(200)),
          ),
        ),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _signalPath(AppLocalizations l10n, UsbDacInfo dac) {
    final song = currentSongNotifier.value;
    final source = song == null
        ? '—'
        : [
            (song.format ?? '').toUpperCase(),
            if (song.samplerate != null) _rate(song.samplerate!),
            if (song.bitrate != null && song.bitrate! > 0)
              '${song.bitrate} kbps',
          ].where((s) => s.isNotEmpty).join(' · ');
    final stream = _outParams.isEmpty
        ? '—'
        : [
            '${_outParams['format'] ?? 'PCM'}',
            if (_outParams['samplerate'] != null)
              _rate((_outParams['samplerate'] as num).toInt()),
            if (_outParams['channels'] != null) '${_outParams['channels']} ch',
          ].join(' · ');
    final endpoint = dac.connected && _out.enabled
        ? [
            'PCM',
            if (dac.maxRate > 0) _rate(dac.maxRate),
            if (dac.channelCounts.isNotEmpty)
              '${dac.channelCounts.reduce((a, b) => a > b ? a : b)} ch',
          ].join(' · ')
        : l10n.usbPathSystem;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.usbDacSignalPath,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(150)),
          ),
          const SizedBox(height: 10),
          _pathRow(l10n.usbDacSource, source),
          const SizedBox(height: 8),
          _pathRow(l10n.usbDacPlaybackStream, stream),
          const SizedBox(height: 8),
          _pathRow(l10n.usbDacEndpoint, endpoint),
        ],
      ),
    );
  }

  Widget _pathRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: _text.withAlpha(140)),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(190)),
          ),
        ),
      ],
    );
  }

  static String _rate(int rate) {
    if (rate % 1000 == 0) return '${rate ~/ 1000} kHz';
    return '${(rate / 1000).toStringAsFixed(1)} kHz';
  }

  Widget _dspTile(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: GestureDetector(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const DspStudioPage()),
          );
        },
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _accent.withAlpha(26),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _accent.withAlpha(60)),
          ),
          child: Row(
            children: [
              Icon(Icons.tune_rounded, color: _accent, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.dspStudio,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: _text,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: _text.withAlpha(140)),
            ],
          ),
        ),
      ),
    );
  }
}
