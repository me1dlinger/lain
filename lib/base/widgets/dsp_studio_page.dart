import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/dsp.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/autoeq_page.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The DSP studio: a 10-band parametric EQ with a live response curve, preamp
/// with auto-clip, presets, and a dynamics section. Layout follows the
/// reference player's studio but is painted entirely from the active theme.
class DspStudioPage extends StatefulWidget {
  const DspStudioPage({super.key});

  @override
  State<DspStudioPage> createState() => _DspStudioPageState();
}

class _DspStudioPageState extends State<DspStudioPage> {
  int _tab = 0;
  int _selectedBand = 5;
  int? _dragBand;
  double _dragStartGain = 0;
  double? _dragStartY;

  DspSettings get _dsp => dspSettings;

  void _changed() {
    setState(() {});
    _dsp.notify();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.dspStudio,
      body: ListenableBuilder(
        listenable: _dsp,
        builder: (context, _) {
          return ListView(
            padding: EdgeInsets.only(
              top: 8,
              bottom: contentBottomInset(context, base: 24),
            ),
            children: [
              _header(l10n),
              _tabs(l10n),
              if (_tab == 0) ..._eqBody(l10n) else ..._dynamicsBody(l10n),
            ],
          );
        },
      ),
    );
  }

  Color get _text => colorManager.getSpecificTextColor();
  Color get _accent => Theme.of(context).colorScheme.primary;

  Widget _card({required Widget child, EdgeInsetsGeometry? padding}) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      padding: padding ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _text.withAlpha(12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _text.withAlpha(20)),
      ),
      child: child,
    );
  }

  Widget _header(AppLocalizations l10n) {
    return _card(
      child: Row(
        children: [
          Icon(Icons.tune_rounded, color: _accent, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.dspStudio,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: _text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _dsp.autoEqName != null
                      ? 'AutoEQ · ${_dsp.autoEqName}'
                      : (_dsp.hasActiveFilter
                            ? l10n.dspActive
                            : l10n.dspBypassed),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: _text.withAlpha(140)),
                ),
              ],
            ),
          ),
          Switch(
            value: _dsp.enabled,
            onChanged: (v) {
              _dsp.enabled = v;
              _changed();
            },
          ),
        ],
      ),
    );
  }

  Widget _tabs(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: _text.withAlpha(16),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            _tabButton(0, l10n.dspEq),
            _tabButton(1, l10n.dspDynamics),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(int index, String label) {
    final selected = _tab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _tab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? _text.withAlpha(28) : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? _text : _text.withAlpha(150),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _eqBody(AppLocalizations l10n) {
    return [
      _actions(l10n),
      _autoEqEntry(l10n),
      _graphCard(l10n),
      _faders(l10n),
      _bandDetail(l10n),
      _presets(l10n),
    ];
  }

  Widget _autoEqEntry(AppLocalizations l10n) {
    return GestureDetector(
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const AutoEqLibraryPage()),
        );
        if (mounted) setState(() {});
      },
      child: _card(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: _accent.withAlpha(34),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.headphones_rounded, color: _accent, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.autoEqLibrary,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: _text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _dsp.autoEqName ?? l10n.autoEqLibraryHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: _text.withAlpha(140)),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: _text.withAlpha(140)),
          ],
        ),
      ),
    );
  }

  Widget _actions(AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _chip(Icons.save_rounded, l10n.dspSavePreset, _savePreset),
          _chip(Icons.restart_alt_rounded, l10n.dspResetFlat, () {
            _dsp.resetFlat();
            _changed();
          }),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: _text.withAlpha(14),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _text.withAlpha(20)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: _text.withAlpha(170)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: _text.withAlpha(190)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _graphCard(AppLocalizations l10n) {
    return _card(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        children: [
          SizedBox(
            height: 170,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, 170);
                return GestureDetector(
                  onTapUp: (d) {
                    // A tap only selects the nearest band; it never jumps the
                    // node's gain to the tap position.
                    final index = _nearestBand(d.localPosition, size);
                    if (index != null) {
                      setState(() => _selectedBand = index);
                    }
                  },
                  onPanStart: (d) {
                    final index = _nearestBand(
                      d.localPosition,
                      size,
                      maxDistance: 32,
                    );
                    if (index == null) {
                      _dragBand = null;
                      return;
                    }
                    tryVibrateLight();
                    setState(() {
                      _selectedBand = index;
                      _dragBand = index;
                      _dragStartGain = _dsp.bands[index].gain;
                      _dragStartY = d.localPosition.dy;
                    });
                  },
                  onPanUpdate: (d) {
                    final band = _dragBand;
                    final startY = _dragStartY;
                    if (band == null || startY == null) return;
                    final deltaY = d.localPosition.dy - startY;
                    final next = (_dragStartGain - deltaY / size.height * 24)
                        .clamp(-12.0, 12.0);
                    _dsp.bands[band].gain = next;
                    _changed();
                  },
                  onPanEnd: (_) {
                    _dragBand = null;
                    _dragStartY = null;
                  },
                  onPanCancel: () {
                    _dragBand = null;
                    _dragStartY = null;
                  },
                  child: ClipRect(
                    child: CustomPaint(
                      size: size,
                      painter: _ResponsePainter(
                        dsp: _dsp,
                        revision: _dsp.revision,
                        selected: _selectedBand,
                        grid: _text.withAlpha(26),
                        curve: _accent,
                        node: _text,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.dspPreamp}: ${_dsp.effectivePreamp.toStringAsFixed(1)} dB',
                  style: TextStyle(
                    fontSize: 12,
                    color: _text.withAlpha(170),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.dspAutoClip,
                    style: TextStyle(fontSize: 12, color: _text.withAlpha(170)),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 24,
                    child: FittedBox(
                      fit: BoxFit.fitHeight,
                      child: Switch(
                        value: _dsp.autoClip,
                        onChanged: (v) {
                          _dsp.autoClip = v;
                          _changed();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (!_dsp.autoClip)
            Slider(
              min: -12,
              max: 12,
              value: _dsp.preampDb.clamp(-12, 12),
              onChanged: (v) {
                _dsp.preampDb = v;
                _changed();
              },
            ),
        ],
      ),
    );
  }

  int? _nearestBand(
    Offset local,
    Size size, {
    double maxDistance = double.infinity,
  }) {
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < _dsp.bands.length; i++) {
      final b = _dsp.bands[i];
      final x =
          ((_log(b.freq) - _log(20)) / (_log(20000) - _log(20))) * size.width;
      final y = ((12 - b.gain.clamp(-12.0, 12.0)) / 24) * size.height;
      final d = (local - Offset(x, y)).distance;
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return bestDist <= maxDistance ? best : null;
  }

  static double _log(double f) => math.log(f) / math.ln10;

  Widget _faders(AppLocalizations l10n) {
    return _card(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Text(
                  l10n.dspFaders,
                  style: TextStyle(fontSize: 12, color: _text.withAlpha(150)),
                ),
                const Spacer(),
                Flexible(
                  child: Text(
                    l10n.dspFaderHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 10, color: _text.withAlpha(120)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 190,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (var i = 0; i < _dsp.bands.length; i++) _fader(i)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fader(int i) {
    final band = _dsp.bands[i];
    final selected = _selectedBand == i;
    return Container(
      width: 56,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: selected ? _text.withAlpha(16) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            band.gain.toStringAsFixed(1),
            style: TextStyle(
              fontSize: 10,
              color: _text.withAlpha(170),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Expanded(
            child: _VerticalFader(
              value: band.gain,
              selected: selected,
              enabled: band.enabled,
              trackColor: _text.withAlpha(30),
              activeColor: _accent,
              onSelect: () => setState(() => _selectedBand = i),
              onReset: () {
                band.gain = 0;
                _selectedBand = i;
                _changed();
              },
              onChanged: (v) {
                band.gain = v;
                _selectedBand = i;
                _changed();
              },
            ),
          ),
          Text(
            _formatFreq(band.freq),
            style: TextStyle(fontSize: 10, color: _text.withAlpha(170)),
          ),
          Icon(_typeIcon(band.type), size: 12, color: _text.withAlpha(120)),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  static IconData _typeIcon(DspFilterType t) {
    switch (t) {
      case DspFilterType.lowShelf:
        return Icons.show_chart_rounded;
      case DspFilterType.highShelf:
        return Icons.trending_up_rounded;
      case DspFilterType.peaking:
        return Icons.graphic_eq_rounded;
      case DspFilterType.lowPass:
        return Icons.arrow_downward_rounded;
      case DspFilterType.highPass:
        return Icons.arrow_upward_rounded;
      case DspFilterType.notch:
        return Icons.remove_circle_outline_rounded;
    }
  }

  static String _formatFreq(double f) {
    if (f >= 1000) {
      final k = f / 1000;
      return k == k.roundToDouble()
          ? '${k.toInt()}k'
          : '${k.toStringAsFixed(1)}k';
    }
    return f.round().toString();
  }

  Widget _bandDetail(AppLocalizations l10n) {
    final band = _dsp.bands[_selectedBand];
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${l10n.dspBand} ${_selectedBand + 1} · ${_formatFreq(band.freq)} Hz',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _text,
                  ),
                ),
              ),
              SizedBox(
                height: 24,
                child: FittedBox(
                  fit: BoxFit.fitHeight,
                  child: Switch(
                    value: band.enabled,
                    onChanged: (v) {
                      band.enabled = v;
                      _changed();
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _typeButton(band, DspFilterType.lowShelf, l10n.dspLowShelf),
              _typeButton(band, DspFilterType.peaking, l10n.dspPeaking),
              _typeButton(band, DspFilterType.highShelf, l10n.dspHighShelf),
              _typeButton(band, DspFilterType.lowPass, l10n.dspLowPass),
              _typeButton(band, DspFilterType.highPass, l10n.dspHighPass),
              _typeButton(band, DspFilterType.notch, l10n.dspNotch),
            ],
          ),
          const SizedBox(height: 8),
          _labeledSlider(l10n.dspFreq, band.freq, 20, 20000, (v) {
            band.freq = v;
            _changed();
          }, log: true),
          _labeledSlider(l10n.dspGain, band.gain, -12, 12, (v) {
            band.gain = v;
            _changed();
          }),
          _labeledSlider(l10n.dspQ, band.q, 0.1, 18, (v) {
            band.q = v;
            _changed();
          }),
        ],
      ),
    );
  }

  Widget _typeButton(DspBand band, DspFilterType type, String label) {
    final selected = band.type == type;
    return GestureDetector(
      onTap: () {
        band.type = type;
        _changed();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? _accent.withAlpha(40) : _text.withAlpha(12),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected ? _accent.withAlpha(90) : _text.withAlpha(20),
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? _text : _text.withAlpha(160),
          ),
        ),
      ),
    );
  }

  Widget _labeledSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    bool log = false,
  }) {
    final shown = log ? _log(value) : value;
    final sMin = log ? _log(min) : min;
    final sMax = log ? _log(max) : max;
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(160)),
          ),
        ),
        Expanded(
          child: Slider(
            min: sMin,
            max: sMax,
            value: shown.clamp(sMin, sMax),
            onChanged: (v) => onChanged(log ? math.pow(10, v).toDouble() : v),
          ),
        ),
        SizedBox(
          width: 56,
          child: Text(
            value.toStringAsFixed(value >= 100 ? 0 : 1),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11,
              color: _text.withAlpha(170),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  List<double> _presetGains(Map<String, Object?> preset) {
    final raw = preset['b'];
    if (raw is! List) return List<double>.filled(_dsp.bands.length, 0);
    return [
      for (var i = 0; i < _dsp.bands.length; i++)
        i < raw.length && raw[i] is Map
            ? ((raw[i] as Map)['g'] as num?)?.toDouble() ?? 0
            : 0.0,
    ];
  }

  bool _presetActive(List<double> gains) {
    for (var i = 0; i < _dsp.bands.length; i++) {
      if ((_dsp.bands[i].gain - gains[i]).abs() > 0.12) return false;
    }
    return true;
  }

  Widget _presets(AppLocalizations l10n) {
    final presets = <String, Map<String, Object?>>{
      ...DspSettings.builtInPresets,
      ..._dsp.customPresets,
    };
    return _card(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.dspPresets,
            style: TextStyle(fontSize: 12, color: _text.withAlpha(150)),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final entry in presets.entries)
                    SizedBox(
                      width: width,
                      child: _presetCard(
                        entry.key,
                        _presetGains(entry.value),
                        _presetActive(_presetGains(entry.value)),
                        _dsp.customPresets.containsKey(entry.key),
                        () {
                          tryVibrateLight();
                          _dsp.applyPreset(entry.value);
                          _changed();
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _presetCard(
    String name,
    List<double> gains,
    bool active,
    bool custom,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: custom ? () => _deletePreset(name) : null,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 9),
        decoration: BoxDecoration(
          color: active ? _accent.withAlpha(34) : _text.withAlpha(12),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: active ? _accent.withAlpha(90) : _text.withAlpha(20),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? _text : _text.withAlpha(190),
                    ),
                  ),
                ),
                if (active) Icon(Icons.check_rounded, size: 15, color: _accent),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 22,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final g in gains)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: Container(
                          height: 4 + ((g.clamp(-12, 12) + 12) / 24) * 18,
                          decoration: BoxDecoration(
                            color: active ? _accent : _text.withAlpha(110),
                            borderRadius: BorderRadius.circular(1.5),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _dynamicsBody(AppLocalizations l10n) {
    final d = _dsp.dynamics;
    return [
      _card(
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.dspDynamics,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: _text,
                    ),
                  ),
                ),
                Switch(
                  value: d.enabled,
                  onChanged: (v) {
                    d.enabled = v;
                    _changed();
                  },
                ),
              ],
            ),
            _labeledSlider(l10n.dspThreshold, d.thresholdDb, -60, 0, (v) {
              d.thresholdDb = v;
              _changed();
            }),
            _labeledSlider(l10n.dspRatio, d.ratio, 1, 20, (v) {
              d.ratio = v;
              _changed();
            }),
            _labeledSlider(l10n.dspAttack, d.attackMs, 0.1, 200, (v) {
              d.attackMs = v;
              _changed();
            }),
            _labeledSlider(l10n.dspRelease, d.releaseMs, 10, 1000, (v) {
              d.releaseMs = v;
              _changed();
            }),
            _labeledSlider(l10n.dspMakeup, d.makeupDb, 0, 24, (v) {
              d.makeupDb = v;
              _changed();
            }),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.dspLimiter,
                    style: TextStyle(fontSize: 13, color: _text.withAlpha(180)),
                  ),
                ),
                Switch(
                  value: d.limiterEnabled,
                  onChanged: (v) {
                    d.limiterEnabled = v;
                    _changed();
                  },
                ),
              ],
            ),
            if (d.limiterEnabled)
              _labeledSlider(l10n.dspLimiterLevel, d.limiterDb, -12, 0, (v) {
                d.limiterDb = v;
                _changed();
              }),
          ],
        ),
      ),
    ];
  }

  Future<void> _savePreset() async {
    final l10n = AppLocalizations.of(context);
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.dspSavePreset),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.dspPresetName),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(l10n.save),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      _dsp.customPresets[name] = _dsp.snapshotPreset();
      _dsp.save();
      _changed();
    }
  }

  Future<void> _deletePreset(String name) async {
    if (!_dsp.customPresets.containsKey(name)) return;
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.dspDeletePreset),
        content: Text(name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (ok == true) {
      _dsp.customPresets.remove(name);
      _dsp.save();
      _changed();
    }
  }
}

class _ResponsePainter extends CustomPainter {
  final DspSettings dsp;
  final int revision;
  final int selected;
  final Color grid;
  final Color curve;
  final Color node;

  _ResponsePainter({
    required this.dsp,
    required this.revision,
    required this.selected,
    required this.grid,
    required this.curve,
    required this.node,
  });

  static double _log(double f) => math.log(f) / math.ln10;
  static double _freqToT(double f) =>
      (_log(f) - _log(20)) / (_log(20000) - _log(20));

  @override
  void paint(Canvas canvas, Size size) {
    // Keep everything inside the graph bounds; a sharp peak must never bleed
    // into the neighbouring cards.
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final g in [12.0, 6.0, 0.0, -6.0, -12.0]) {
      final y = ((12 - g) / 24) * size.height;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (final f in [100.0, 1000.0, 10000.0]) {
      final x = _freqToT(f) * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    final path = Path();
    final fill = Path();
    const steps = 160;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final freq = math
          .pow(10, _log(20) + t * (_log(20000) - _log(20)))
          .toDouble();
      final db = dsp.responseDb(freq).clamp(-12.0, 12.0);
      final x = t * size.width;
      final y = ((12 - db) / 24) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
        fill.moveTo(x, size.height);
        fill.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fill.lineTo(x, y);
      }
    }
    fill.lineTo(size.width, size.height);
    fill.close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [curve.withAlpha(56), curve.withAlpha(8)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = curve
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    for (var i = 0; i < dsp.bands.length; i++) {
      final b = dsp.bands[i];
      final x = _freqToT(b.freq) * size.width;
      final y = ((12 - b.gain.clamp(-12.0, 12.0)) / 24) * size.height;
      final isSel = i == selected;
      canvas.drawCircle(
        Offset(x, y),
        isSel ? 6 : 3.5,
        Paint()..color = isSel ? curve : node.withAlpha(160),
      );
      if (isSel) {
        canvas.drawCircle(
          Offset(x, y),
          9,
          Paint()
            ..color = curve.withAlpha(70)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ResponsePainter old) =>
      old.revision != revision ||
      old.selected != selected ||
      old.curve != curve ||
      old.grid != grid;
}

/// A vertical fader that only starts changing after a long press, so swiping
/// the page (or the fader row) never accidentally edits the EQ. Tap selects the
/// band, double-tap centres it.
class _VerticalFader extends StatefulWidget {
  final double value;
  final bool selected;
  final bool enabled;
  final Color trackColor;
  final Color activeColor;
  final VoidCallback onSelect;
  final VoidCallback onReset;
  final ValueChanged<double> onChanged;

  const _VerticalFader({
    required this.value,
    required this.selected,
    required this.enabled,
    required this.trackColor,
    required this.activeColor,
    required this.onSelect,
    required this.onReset,
    required this.onChanged,
  });

  @override
  State<_VerticalFader> createState() => _VerticalFaderState();
}

class _VerticalFaderState extends State<_VerticalFader> {
  double _height = 0;
  double? _startValue;
  double? _startY;

  void _begin(LongPressStartDetails d) {
    tryVibrateLight();
    widget.onSelect();
    setState(() {
      _startValue = widget.value;
      _startY = d.localPosition.dy;
    });
  }

  void _update(LongPressMoveUpdateDetails d) {
    final startValue = _startValue;
    final startY = _startY;
    if (startValue == null || startY == null || _height <= 12) return;
    final usable = _height - 12;
    final deltaY = d.localPosition.dy - startY;
    final next = (startValue - (deltaY / usable) * 24).clamp(-12.0, 12.0);
    widget.onChanged(next);
  }

  void _end(LongPressEndDetails d) {
    setState(() {
      _startValue = null;
      _startY = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _height = constraints.maxHeight;
        return Semantics(
          button: true,
          label: '${widget.value.toStringAsFixed(1)} dB',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onSelect,
            onDoubleTap: widget.onReset,
            onLongPressStart: _begin,
            onLongPressMoveUpdate: _update,
            onLongPressEnd: _end,
            child: CustomPaint(
              size: Size(constraints.maxWidth, constraints.maxHeight),
              painter: _FaderPainter(
                value: widget.value,
                selected: widget.selected,
                enabled: widget.enabled,
                trackColor: widget.trackColor,
                activeColor: widget.activeColor,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _FaderPainter extends CustomPainter {
  final double value;
  final bool selected;
  final bool enabled;
  final Color trackColor;
  final Color activeColor;

  const _FaderPainter({
    required this.value,
    required this.selected,
    required this.enabled,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final usable = size.height - 12;
    final y = 6 + ((12 - value.clamp(-12.0, 12.0)) / 24) * usable;
    final track = Paint()
      ..color = trackColor
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..color = activeColor.withAlpha(enabled ? 255 : 90)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx, 6), Offset(cx, size.height - 6), track);
    canvas.drawLine(Offset(cx, y), Offset(cx, size.height - 6), fill);
    canvas.drawCircle(
      Offset(cx, y),
      selected ? 8 : 6.5,
      Paint()..color = activeColor.withAlpha(enabled ? 255 : 90),
    );
  }

  @override
  bool shouldRepaint(covariant _FaderPainter old) =>
      old.value != value ||
      old.selected != selected ||
      old.enabled != enabled ||
      old.trackColor != trackColor ||
      old.activeColor != activeColor;
}
