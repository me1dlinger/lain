import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/dsp.dart';
import 'package:lain/base/services/audio_output.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/usb_dac_service.dart';
import 'package:lain/base/widgets/dsp_studio_page.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// USB DAC status + signal path. Detection is automatic (hot-plug events); the
/// page only reports what Android sees and never forces routing, so speakers /
/// Bluetooth / wired playback behave exactly as before.
class UsbDacPage extends StatefulWidget {
  const UsbDacPage({super.key});

  @override
  State<UsbDacPage> createState() => _UsbDacPageState();
}

class _UsbDacPageState extends State<UsbDacPage> {
  AudioOutputInfo? _output;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final info = await audioOutputService.query();
    if (mounted) setState(() => _output = info);
  }

  Color get _text => colorManager.getSpecificTextColor();
  Color get _accent => Theme.of(context).colorScheme.primary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.usbDac,
      body: ListenableBuilder(
        listenable: Listenable.merge([usbDacService, dspSettings]),
        builder: (context, _) {
          final dac = usbDacService.info;
          return ListView(
            padding: EdgeInsets.only(
              top: 8,
              bottom: contentBottomInset(context, base: 24),
            ),
            children: [
              _statusCard(l10n, dac),
              if (dac.connected) _capabilityCard(l10n, dac),
              _signalPath(l10n, dac),
              _dspTile(l10n),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: Text(
                  l10n.usbDacNote,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: _text.withAlpha(125),
                  ),
                ),
              ),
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
    return _card(
      child: Row(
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
                  style: TextStyle(fontSize: 12, color: _text.withAlpha(140)),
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
    );
  }

  Widget _capabilityCard(AppLocalizations l10n, UsbDacInfo dac) {
    final rates = dac.sampleRates..sort();
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row(
            l10n.usbDacRates,
            rates.isEmpty ? '—' : rates.map(_rate).join(' / '),
          ),
          const SizedBox(height: 8),
          _row(
            l10n.usbDacCurrentRate,
            _output?.sampleRate != null ? _rate(_output!.sampleRate!) : '—',
          ),
          if (dac.manufacturer.isNotEmpty) ...[
            const SizedBox(height: 8),
            _row(l10n.usbDacVendor, dac.manufacturer),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(140)),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12,
              color: _text.withAlpha(190),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  static String _rate(int rate) {
    if (rate % 1000 == 0) return '${rate ~/ 1000} kHz';
    return '${(rate / 1000).toStringAsFixed(1)} kHz';
  }

  Widget _signalPath(AppLocalizations l10n, UsbDacInfo dac) {
    final stages = <String>[
      l10n.usbPathSource,
      dspSettings.hasActiveFilter ? l10n.usbPathDsp : l10n.usbPathBypass,
      dac.connected ? l10n.usbPathUsb : l10n.usbPathSystem,
    ];
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.usbDacSignalPath,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(150)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < stages.length; i++) ...[
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: _text.withAlpha(14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _text.withAlpha(20)),
                    ),
                    child: Text(
                      stages[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: _text.withAlpha(190),
                      ),
                    ),
                  ),
                ),
                if (i < stages.length - 1)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: _text.withAlpha(120),
                    ),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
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
