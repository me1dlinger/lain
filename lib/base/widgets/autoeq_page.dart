import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/dsp.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

class _AutoEqItem {
  final String name;
  final String source;
  final int type; // 0 over-ear, 1 in-ear, 2 earbud
  final String brand;
  final double preamp;
  final List<dynamic> bands;

  const _AutoEqItem({
    required this.name,
    required this.source,
    required this.type,
    required this.brand,
    required this.preamp,
    required this.bands,
  });
}

/// Searchable AutoEQ library (jaakkopasanen/AutoEq, 8850 parametric profiles).
/// Tapping a profile writes its preamp + bands into the equalizer and returns.
class AutoEqLibraryPage extends StatefulWidget {
  const AutoEqLibraryPage({super.key});

  @override
  State<AutoEqLibraryPage> createState() => _AutoEqLibraryPageState();
}

class _AutoEqLibraryPageState extends State<AutoEqLibraryPage> {
  bool _loading = true;
  String? _error;
  List<_AutoEqItem> _all = [];
  List<_AutoEqItem> _filtered = [];
  List<String> _sources = [];
  List<String> _brands = [];

  String _query = '';
  int? _type;
  String? _source;
  String? _brand;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final text = await rootBundle.loadString('assets/autoeq/autoeq.json');
      final json = jsonDecode(text) as Map<String, dynamic>;
      final items = <_AutoEqItem>[];
      for (final raw in (json['items'] as List)) {
        final m = raw as Map;
        items.add(
          _AutoEqItem(
            name: '${m['n']}',
            source: '${m['s']}',
            type: (m['t'] as num?)?.toInt() ?? 0,
            brand: '${m['b'] ?? ''}',
            preamp: (m['p'] as num?)?.toDouble() ?? 0,
            bands: (m['f'] as List?) ?? const [],
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _all = items;
        _sources = [for (final s in (json['sources'] as List)) '$s'];
        _brands = {
          for (final i in items)
            if (i.brand.isNotEmpty) i.brand,
        }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        _loading = false;
        _applyFilters();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'load failed';
        });
      }
    }
  }

  void _applyFilters() {
    final q = _query.trim().toLowerCase();
    _filtered = [
      for (final i in _all)
        if ((_type == null || i.type == _type) &&
            (_source == null || i.source == _source) &&
            (_brand == null || i.brand == _brand) &&
            (q.isEmpty ||
                i.name.toLowerCase().contains(q) ||
                i.brand.toLowerCase().contains(q) ||
                i.source.toLowerCase().contains(q)))
          i,
    ];
  }

  Color get _text => colorManager.getSpecificTextColor();
  Color get _accent => Theme.of(context).colorScheme.primary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return opaqueSettingsPage(
      context: context,
      title: l10n.autoEqTitle,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: TextField(
              onChanged: (v) {
                setState(() {
                  _query = v;
                  _applyFilters();
                });
              },
              decoration: InputDecoration(
                hintText: l10n.autoEqSearchHint,
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                filled: true,
                fillColor: _text.withAlpha(14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _filterChip(
                  l10n.autoEqAll,
                  _type == null && _source == null && _brand == null,
                  () {
                    setState(() {
                      _type = null;
                      _source = null;
                      _brand = null;
                      _applyFilters();
                    });
                  },
                ),
                _filterChip(l10n.autoEqOverEar, _type == 0, () {
                  setState(() {
                    _type = _type == 0 ? null : 0;
                    _applyFilters();
                  });
                }),
                _filterChip(l10n.autoEqInEar, _type == 1, () {
                  setState(() {
                    _type = _type == 1 ? null : 1;
                    _applyFilters();
                  });
                }),
                _filterChip(l10n.autoEqEarbud, _type == 2, () {
                  setState(() {
                    _type = _type == 2 ? null : 2;
                    _applyFilters();
                  });
                }),
                _filterChip(
                  _source ?? l10n.autoEqSource,
                  _source != null,
                  () => _pickFilter(
                    title: l10n.autoEqSource,
                    options: _sources,
                    selected: _source,
                    onPick: (v) {
                      setState(() {
                        _source = v;
                        _applyFilters();
                      });
                    },
                  ),
                ),
                _filterChip(
                  _brand ?? l10n.autoEqBrand,
                  _brand != null,
                  () => _pickFilter(
                    title: l10n.autoEqBrand,
                    options: _brands,
                    selected: _brand,
                    onPick: (v) {
                      setState(() {
                        _brand = v;
                        _applyFilters();
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _loading
                    ? '…'
                    : l10n.autoEqCount(_all.isEmpty ? 0 : _filtered.length),
                style: TextStyle(fontSize: 12, color: _text.withAlpha(140)),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(l10n.noData))
                : ListView.builder(
                    padding: EdgeInsets.only(
                      bottom: contentBottomInset(context, base: 20),
                    ),
                    itemCount: _filtered.length + 1,
                    itemBuilder: (context, index) {
                      if (index == _filtered.length) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                          child: Text(
                            l10n.autoEqAttribution,
                            style: TextStyle(
                              fontSize: 11,
                              color: _text.withAlpha(110),
                            ),
                          ),
                        );
                      }
                      return _itemRow(l10n, _filtered[index]);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, bool active, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? _accent.withAlpha(40) : _text.withAlpha(12),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: active ? _accent.withAlpha(110) : _text.withAlpha(24),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? _text : _text.withAlpha(190),
            ),
          ),
        ),
      ),
    );
  }

  IconData _typeIcon(int type) {
    switch (type) {
      case 0:
        return Icons.headphones_rounded;
      case 1:
        return Icons.earbuds_rounded;
      default:
        return Icons.hearing_rounded;
    }
  }

  String _typeLabel(AppLocalizations l10n, int type) {
    switch (type) {
      case 0:
        return l10n.autoEqOverEar;
      case 1:
        return l10n.autoEqInEar;
      default:
        return l10n.autoEqEarbud;
    }
  }

  Widget _itemRow(AppLocalizations l10n, _AutoEqItem item) {
    final active = dspSettings.autoEqName == item.name;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: GestureDetector(
        onTap: () {
          tryVibrateLight();
          dspSettings.applyAutoEqProfile(item.name, item.preamp, item.bands);
          Navigator.of(context).pop();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: active ? _accent.withAlpha(30) : _text.withAlpha(10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? _accent.withAlpha(80) : _text.withAlpha(16),
            ),
          ),
          child: Row(
            children: [
              Icon(_typeIcon(item.type), size: 24, color: _text.withAlpha(170)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${item.source} · ${_typeLabel(l10n, item.type)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _text.withAlpha(140),
                      ),
                    ),
                  ],
                ),
              ),
              if (active) Icon(Icons.check_rounded, size: 18, color: _accent),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickFilter({
    required String title,
    required List<String> options,
    required String? selected,
    required ValueChanged<String?> onPick,
  }) async {
    final l10n = AppLocalizations.of(context);
    var query = '';
    final result = await showDialog<Object>(
      context: context,
      builder: (context) => Dialog(
        child: SizedBox(
          height: 460,
          width: 340,
          child: StatefulBuilder(
            builder: (context, setDialogState) {
              final list = [
                for (final o in options)
                  if (query.isEmpty ||
                      o.toLowerCase().contains(query.toLowerCase()))
                    o,
              ];
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      autofocus: options.length > 40,
                      onChanged: (v) => setDialogState(() => query = v),
                      decoration: InputDecoration(
                        hintText: title,
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        ListTile(
                          title: Text(l10n.autoEqAll),
                          trailing: selected == null
                              ? Icon(Icons.check_rounded, color: _accent)
                              : null,
                          onTap: () => Navigator.pop(context, '__all__'),
                        ),
                        for (final o in list)
                          ListTile(
                            title: Text(o),
                            trailing: selected == o
                                ? Icon(Icons.check_rounded, color: _accent)
                                : null,
                            onTap: () => Navigator.pop(context, o),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (result == '__all__') {
      onPick(null);
    } else if (result is String) {
      onPick(result);
    }
  }
}
