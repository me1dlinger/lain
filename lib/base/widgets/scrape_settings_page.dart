import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/scrape_server.dart';
import 'package:lain/base/data/scrape_setting.dart';
import 'package:lain/base/data/service_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/scrape_api_client.dart';
import 'package:lain/base/widgets/service_server_form.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The scrape service tab of the settings: a master switch and the one server
/// that answers, with the built-in direct scraper as the fallback.
class ScrapeSettingsPage extends StatelessWidget {
  const ScrapeSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final server = activeScrapeServer;
    return ServiceSettingsPage(
      title: l10n.scrapeService,
      iconData: Icons.travel_explore_rounded,
      switchNotifier: scrapeSwitchNotifier,
      switchTitle: l10n.scrapeSwitch,
      switchDescription: l10n.scrapeSwitchDesc,
      sectionTitle: l10n.scrapeServer,
      serverTitle: server?.name.isNotEmpty == true
          ? server!.name
          : l10n.scrapeNoServer,
      serverSubtitle: server?.currentUrl.isNotEmpty == true
          ? server!.currentUrl
          : l10n.scrapeService,
      onEdit: (context) => pushServiceServerForm(
        context,
        title: l10n.scrapeService,
        draft: _draftOf(server),
        defaultName: l10n.scrapeService,
        onSave: (draft) => _save(context, draft),
      ),
    );
  }

  ServiceServerDraft _draftOf(ScrapeServer? server) {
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
        (activeScrapeServer ?? ScrapeServer(id: ScrapeServer.newId(), name: ''))
          ..name = draft.name
          ..scheme = draft.scheme
          ..lanHost = draft.lanHost
          ..lanPort = draft.lanPort
          ..publicHost = draft.publicHost
          ..publicPort = draft.publicPort
          ..apiKey = draft.apiKey
          ..ignoreLanCert = draft.ignoreLanCert
          ..ignorePublicCert = draft.ignorePublicCert;
    if (!await ScrapeApiClient(server).ping()) {
      return '${l10n.connectionFailed}\n${server.addresses.join('\n')}';
    }
    scrapeServers
      ..clear()
      ..add(server);
    scrapeActiveServerIdNotifier.value = server.id;
    setting.save();
    showCenterMessage('${server.name}\n${l10n.connectSuccess}', duration: 3000);
    bumpServiceSettingsRevision();
    return null;
  }
}
