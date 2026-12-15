import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/comment_server.dart';
import 'package:lain/base/data/comment_setting.dart';
import 'package:lain/base/data/service_settings.dart';
import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/comment_client.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/widgets/service_server_form.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The comment service tab of the settings: a master switch and the one
/// server that answers.
///
/// The server row stays visible but is disabled while the switch is off, so it
/// is clear what has to be set up before the feature can be used.
class CommentSettingsPage extends StatelessWidget {
  const CommentSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final server = activeCommentServer;
    return ServiceSettingsPage(
      title: l10n.commentService,
      iconData: Icons.forum_rounded,
      switchNotifier: commentSwitchNotifier,
      switchTitle: l10n.commentSwitch,
      switchDescription: l10n.commentSwitchDesc,
      sectionTitle: l10n.commentServer,
      serverTitle: server?.name.isNotEmpty == true
          ? server!.name
          : l10n.commentNoServer,
      serverSubtitle: server?.currentUrl.isNotEmpty == true
          ? server!.currentUrl
          : l10n.commentNoServerHint,
      onEdit: (context) => pushServiceServerForm(
        context,
        title: l10n.commentService,
        draft: _draftOf(server),
        defaultName: 'lain-ncm-comment-api',
        onSave: (draft) => _save(context, draft),
      ),
    );
  }

  ServiceServerDraft _draftOf(CommentServer? server) {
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
        (activeCommentServer ??
              CommentServer(id: CommentServer.newId(), name: ''))
          ..name = draft.name
          ..scheme = draft.scheme
          ..lanHost = draft.lanHost
          ..lanPort = draft.lanPort
          ..publicHost = draft.publicHost
          ..publicPort = draft.publicPort
          ..apiKey = draft.apiKey
          ..ignoreLanCert = draft.ignoreLanCert
          ..ignorePublicCert = draft.ignorePublicCert;
    final url = await CommentClient(server).probe();
    if (url == null) {
      return '${l10n.connectionFailed}\n${server.addresses.join('\n')}';
    }
    // One configuration: saving replaces whatever was stored, so the list
    // can never grow past the single server this page shows.
    commentServers
      ..clear()
      ..add(server);
    commentActiveServerIdNotifier.value = server.id;
    setting.save();
    showCenterMessage('${server.name}\n${l10n.connectSuccess}', duration: 3000);
    bumpServiceSettingsRevision();
    return null;
  }
}
