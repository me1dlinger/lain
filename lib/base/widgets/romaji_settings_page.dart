import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/romaji_server.dart';
import 'package:lain/base/data/romaji_setting.dart';
import 'package:lain/base/data/service_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/romaji_api_client.dart';
import 'package:lain/base/widgets/service_server_form.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The romaji service tab of the settings: a master switch and the one server
/// that answers, with the on-device engine as the fallback.
class RomajiSettingsPage extends StatelessWidget {
  const RomajiSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final server = activeRomajiServer;
    return ServiceSettingsPage(
      title: l10n.romajiService,
      iconData: Icons.translate_rounded,
      switchNotifier: romajiSwitchNotifier,
      switchTitle: l10n.romajiSwitch,
      switchDescription: l10n.romajiSwitchDesc,
      sectionTitle: l10n.romajiServer,
      serverTitle: server?.name.isNotEmpty == true
          ? server!.name
          : l10n.romajiNoServer,
      serverSubtitle: server?.currentUrl.isNotEmpty == true
          ? server!.currentUrl
          : 'lain-romaji-api',
      onEdit: (context) => pushServiceServerForm(
        context,
        title: l10n.romajiService,
        draft: _draftOf(server),
        defaultName: 'lain-romaji-api',
        onSave: (draft) => _save(context, draft),
      ),
    );
  }

  ServiceServerDraft _draftOf(RomajiServer? server) {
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
        (activeRomajiServer ?? RomajiServer(id: RomajiServer.newId(), name: ''))
          ..name = draft.name
          ..scheme = draft.scheme
          ..lanHost = draft.lanHost
          ..lanPort = draft.lanPort
          ..publicHost = draft.publicHost
          ..publicPort = draft.publicPort
          ..apiKey = draft.apiKey
          ..ignoreLanCert = draft.ignoreLanCert
          ..ignorePublicCert = draft.ignorePublicCert;
    if (!await RomajiApiClient(server).ping()) {
      return '${l10n.connectionFailed}\n${server.addresses.join('\n')}';
    }
    romajiServers
      ..clear()
      ..add(server);
    romajiActiveServerIdNotifier.value = server.id;
    setting.save();
    showCenterMessage('${server.name}\n${l10n.connectSuccess}', duration: 3000);
    bumpServiceSettingsRevision();
    return null;
  }
}
