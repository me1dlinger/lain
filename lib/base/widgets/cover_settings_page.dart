import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/cover_setting.dart';
import 'package:lain/base/data/setting.dart';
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
      onEdit: (context) => pushServiceServerForm(
        context,
        title: l10n.coverService,
        draft: _draftOf(server),
        defaultName: 'lain-cover-api',
        onSave: (draft) => _save(context, draft),
      ),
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
    return null;
  }
}
