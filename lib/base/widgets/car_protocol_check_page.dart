import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/services/audio_output.dart';
import 'package:lain/base/services/car_protocol_diagnostics.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// What the phone is actually sending a head unit, and what it is sending it
/// over.
///
/// A car that shows "not provided", a lyric line that lags, or a wheel button
/// that does something unexpected cannot be diagnosed from the phone's UI: the
/// consumer of all of this is the car. This page surfaces the route
/// classification, the published media item, the broadcast counters and the
/// `[media]` log tail in one place, so a problem can be described (or copied
/// into a bug report) without a log file or a debugger.
class CarProtocolCheckPage extends StatefulWidget {
  const CarProtocolCheckPage({super.key});

  @override
  State<CarProtocolCheckPage> createState() => _CarProtocolCheckPageState();
}

class _CarProtocolCheckPageState extends State<CarProtocolCheckPage> {
  AudioOutputInfo? _info;
  bool _musicActive = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final info = await audioOutputService.query();
    final active = await audioOutputService.isMusicActive();
    if (!mounted) {
      return;
    }
    setState(() {
      _info = info;
      _musicActive = active;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final snapshot = audioHandler.carSessionSnapshot;
    return opaqueSettingsPage(
      context: context,
      title: l10n.carProtocolCheck,
      body: ListView(
        padding: const EdgeInsets.only(top: 4, bottom: 80),
        children: [
          appleSectionTitle(l10n.carRouteSection),
          ..._routeRows(l10n),
          appleSectionTitle(l10n.carSessionSection),
          ..._sessionRows(snapshot),
          appleSectionTitle(l10n.carPublishSection),
          ..._publishRows(snapshot),
          _actions(l10n, snapshot),
          appleSectionTitle(l10n.carLogSection),
          _logTail(l10n),
        ],
      ),
    );
  }

  List<Widget> _routeRows(AppLocalizations l10n) {
    final info = _info;
    final rows = <Widget>[];
    if (info == null || info.devices.isEmpty) {
      rows.add(appleFormRow('devices', Text(l10n.carNoDevices)));
    } else {
      for (final device in info.devices) {
        rows.add(appleFormRow(_deviceType(device.type), Text(device.name)));
      }
    }
    rows.add(appleFormRow('sampleRate', Text('${info?.sampleRate ?? '-'}')));
    rows.add(
      appleFormRow(l10n.carOtherAudio, Text(_musicActive ? 'true' : 'false')),
    );
    return rows;
  }

  List<Widget> _sessionRows(CarSessionSnapshot snapshot) {
    return [
      appleFormRow(
        'state',
        Text('playing=${snapshot.playing} '
            'processing=${snapshot.processingState}'),
      ),
      appleFormRow(
        'queue',
        Text('${snapshot.queueIndex}/${snapshot.queueLength}'),
      ),
      appleFormRow(
        'route',
        Text('classicRoute=${snapshot.classicRoute} '
            'forced=${snapshot.classicForced} '
            'publisher=${snapshot.classicPublisher ? 'classic' : 'adaptive'}'),
      ),
      appleFormRow('title', Text(_orDash(snapshot.title))),
      appleFormRow('artist', Text(_orDash(snapshot.artist))),
      appleFormRow('album', Text(_orDash(snapshot.album))),
      appleFormRow('lyric', Text(_orDash(snapshot.lyric))),
      appleFormRow(
        'art',
        Text(
          '${snapshot.artworkText} '
          'cache=${_orDash(snapshot.artworkCachePath)} '
          'uri=${_orDash(snapshot.artworkUri)}',
        ),
      ),
    ];
  }

  List<Widget> _publishRows(CarSessionSnapshot snapshot) {
    return [
      appleFormRow(
        'publish',
        Text('count=${snapshot.publishCount} '
            'deduped=${snapshot.dedupedCount}'),
      ),
      appleFormRow(
        'last',
        Text('${snapshot.lastPublishKind ?? '-'} '
            'at=${_clock(snapshot.lastPublishAt)}'),
      ),
      appleFormRow(
        'reannounce',
        Text('count=${snapshot.announceCount} '
            'reason=${snapshot.lastAnnounceReason ?? '-'} '
            'at=${_clock(snapshot.lastAnnounceAt)}'),
      ),
    ];
  }

  Widget _actions(AppLocalizations l10n, CarSessionSnapshot snapshot) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: _diagnosticsText(l10n, snapshot)),
                );
                if (mounted) {
                  showCenterMessage(l10n.carCopied);
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text(l10n.carCopyDiagnostics),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                audioHandler.debugReannounceSession();
                showCenterMessage(l10n.carReannounced);
              },
              icon: const Icon(Icons.sync_rounded, size: 18),
              label: Text(l10n.carReannounce),
            ),
          ),
        ],
      ),
    );
  }

  Widget _logTail(AppLocalizations l10n) {
    final lines = logger.recentLines
        .where(
          (line) =>
              line.contains('[media]') ||
              line.contains('[playback]') ||
              line.contains('wheel '),
        )
        .toList();
    final tail = lines.length <= 10
        ? lines
        : lines.sublist(lines.length - 10);
    if (tail.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
        child: Text(
          l10n.carNoLogs,
          style: TextStyle(
            fontSize: 13,
            color: colorManager.getSpecificTextColor().withAlpha(150),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: SelectableText(
        tail.join('\n'),
        style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
      ),
    );
  }

  String _diagnosticsText(AppLocalizations l10n, CarSessionSnapshot snapshot) {
    final info = _info;
    final devices = info == null
        ? l10n.carNoDevices
        : info.devices
              .map((device) => '${_deviceType(device.type)}:${device.name}')
              .join(', ');
    final lines = logger.recentLines
        .where(
          (line) =>
              line.contains('[media]') ||
              line.contains('[playback]') ||
              line.contains('wheel '),
        )
        .toList();
    final tail = lines.length <= 15
        ? lines
        : lines.sublist(lines.length - 15);
    return [
      'lain $versionNumber (${Platform.operatingSystem})',
      'route: $devices sampleRate=${info?.sampleRate ?? '-'} '
          'musicActive=$_musicActive',
      snapshot.describe(),
      '--- recent [media] log ---',
      ...tail,
    ].join('\n');
  }

  String _orDash(String? value) {
    final text = (value ?? '').trim();
    return text.isEmpty ? '-' : text;
  }

  String _clock(DateTime? value) =>
      value == null ? '-' : value.toIso8601String().substring(11, 19);

  String _deviceType(int type) {
    switch (type) {
      case 2:
        return 'speaker';
      case 3:
      case 4:
        return 'wired';
      case 7:
        return 'BT SCO';
      case 8:
        return 'BT A2DP';
      case 11:
      case 12:
      case 22:
        return 'USB';
      case 26:
      case 27:
      case 30:
        return 'BT LE';
      default:
        return 'type $type';
    }
  }
}
