import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/cover_setting.dart';
import 'package:lain/base/data/service_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/cover_backfill.dart';
import 'package:lain/base/services/cover_client.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/service_server_form.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The cover service tab of the settings: a master switch and the one server
/// that answers.
class CoverSettingsPage extends StatelessWidget {
  const CoverSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final server = activeCoverServer;
    return ServiceSettingsPage(
      title: l10n.coverService,
      iconData: Icons.image_outlined,
      switchNotifier: coverSwitchNotifier,
      switchTitle: l10n.coverSwitch,
      switchDescription: l10n.coverSwitchDesc,
      sectionTitle: l10n.coverServer,
      serverTitle: server?.name.isNotEmpty == true
          ? server!.name
          : l10n.coverNoServer,
      serverSubtitle: server?.currentUrl.isNotEmpty == true
          ? server!.currentUrl
          : 'lain-cover-api',
      footer: _syncTile(context, l10n),
      onEdit: (context) => pushServiceServerForm(
        context,
        title: l10n.coverService,
        draft: _draftOf(server),
        defaultName: 'lain-cover-api',
        onSave: (draft) => _save(context, draft),
      ),
    );
  }

  /// One explicit pass over the local library: a first play of an album then
  /// has its cover already on the server instead of uploading it mid-announce.
  Widget _syncTile(BuildContext context, AppLocalizations l10n) {
    final textColor = colorManager.getSpecificTextColor();
    return ValueListenableBuilder<CoverBackfillProgress?>(
      valueListenable: coverBackfill.progress,
      builder: (context, progress, child) {
        final running = progress != null;
        final subtitle = running
            ? '${l10n.coverSyncRunning} ${progress.done}/${progress.total}'
                  '${progress.failed > 0 ? ' · ${l10n.coverSyncFailed} ${progress.failed}' : ''}'
            : l10n.coverSyncLibraryDesc;
        return Container(
          margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          decoration: BoxDecoration(
            color: textColor.withAlpha(20),
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: Icon(
              running
                  ? Icons.stop_circle_outlined
                  : Icons.cloud_upload_outlined,
              color: textColor.withAlpha(running ? 150 : 200),
            ),
            title: Text(
              running ? l10n.coverSyncStop : l10n.coverSyncLibrary,
              style: TextStyle(fontSize: 15, color: textColor),
            ),
            subtitle: Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: textColor.withAlpha(150)),
            ),
            onTap: running
                ? coverBackfill.stop
                : () async {
                    final report = await coverBackfill.syncLocalLibrary();
                    if (report == null || !context.mounted) {
                      return;
                    }
                    final lines = <String>[
                      '${l10n.coverSyncDone} ${report.uploaded}',
                    ];
                    if (report.failed > 0) {
                      lines.add('${l10n.coverSyncFailed} ${report.failed}');
                    }
                    if (report.stopped) {
                      lines.add(l10n.coverSyncStopped);
                    }
                    showCenterMessage(lines.join('\n'), duration: 3000);
                  },
          ),
        );
      },
    );
  }

  ServiceServerDraft _draftOf(CoverServer? server) {
    if (server == null) {
      return ServiceServerDraft();
    }
    return ServiceServerDraft(
      name: server.name,
      scheme: server.scheme,
      lanHost: server.lanHost,
      lanPort: server.lanPort,
      publicHost: server.publicHost,
      publicPort: server.publicPort,
      apiKey: server.apiKey,
      ignoreLanCert: server.ignoreLanCert,
      ignorePublicCert: server.ignorePublicCert,
    );
  }

  Future<String?> _save(BuildContext context, ServiceServerDraft draft) async {
    final l10n = AppLocalizations.of(context);
    final server =
        (activeCoverServer ?? CoverServer(id: CoverServer.newId(), name: ''))
          ..name = draft.name
          ..scheme = draft.scheme
          ..lanHost = draft.lanHost
          ..lanPort = draft.lanPort
          ..publicHost = draft.publicHost
          ..publicPort = draft.publicPort
          ..apiKey = draft.apiKey
          ..ignoreLanCert = draft.ignoreLanCert
          ..ignorePublicCert = draft.ignorePublicCert;
    if (!await CoverClient(server).ping()) {
      return '${l10n.connectionFailed}\n${server.addresses.join('\n')}';
    }
    coverServers
      ..clear()
      ..add(server);
    coverActiveServerIdNotifier.value = server.id;
    setting.save();
    showCenterMessage('${server.name}\n${l10n.connectSuccess}', duration: 3000);
    bumpServiceSettingsRevision();
    return null;
  }
}
