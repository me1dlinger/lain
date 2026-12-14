import 'package:material_ui/material_ui.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/data/ttml_server.dart';
import 'package:lain/base/data/ttml_setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/ttml_client.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/l10n/generated/app_localizations.dart';

/// The configured TTML lyric servers.
class TtmlServersPage extends StatefulWidget {
  const TtmlServersPage({super.key});

  @override
  State<TtmlServersPage> createState() => _TtmlServersPageState();
}

class _TtmlServersPageState extends State<TtmlServersPage> {
  bool busy = false;

  Future<void> _openEdit([TtmlServer? server]) async {
    await pushSettingsPage<void>(
      context,
      settingsPageRoute<void>(() => TtmlServerEditPage(server: server)),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _select(TtmlServer server) async {
    ttmlActiveServerIdNotifier.value = server.id;
    setState(() {});
  }

  Future<void> _test(TtmlServer server) async {
    setState(() => busy = true);
    final url = await TtmlClient(server).probe();
    if (!mounted) {
      return;
    }
    setState(() => busy = false);
    final l10n = AppLocalizations.of(context);
    if (url == null) {
      showCenterMessage(
        '${server.name}\n${l10n.connectionFailed}\n${server.addresses.join('\n')}',
        duration: 5000,
      );
      return;
    }
    showCenterMessage(
      '${server.name}\n${l10n.connectSuccess} · '
      '${server.isLan(url) ? l10n.lanAddress : l10n.publicAddress}',
      duration: 3000,
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    return ListenableBuilder(
      listenable: ttmlActiveServerIdNotifier,
      builder: (context, _) {
        final servers = List<TtmlServer>.of(ttmlServers);
        final active = activeTtmlServer;
        return opaqueSettingsPage(
          context: context,
          title: l10n.ttmlServers,
          body: ListView(
            padding: EdgeInsets.only(top: 4, bottom: contentBottomInset(context, base: 10)),
            children: [
              appleSectionTitle(l10n.ttmlServers),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  l10n.ttmlServerHint,
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withAlpha(140),
                  ),
                ),
              ),
              if (servers.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                  child: Text(
                    l10n.ttmlNoServer,
                    style: TextStyle(color: textColor.withAlpha(160)),
                  ),
                ),
              for (final server in servers)
                ListTile(
                  leading: Icon(
                    active?.id == server.id
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: textColor,
                  ),
                  title: Text(server.name),
                  subtitle: Text(
                    '${server.currentUrl}'
                    '${server.needsToken ? ' · token' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: textColor.withAlpha(150),
                    ),
                  ),
                  onTap: busy ? null : () => _select(server),
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) {
                      switch (value) {
                        case 'test':
                          _test(server);
                        case 'edit':
                          _openEdit(server);
                        case 'delete':
                          _delete(server);
                      }
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(value: 'test', child: Text(l10n.ttmlTestConnection)),
                      PopupMenuItem(value: 'edit', child: Text(l10n.edit)),
                      PopupMenuItem(value: 'delete', child: Text(l10n.delete)),
                    ],
                  ),
                ),
              ListTile(
                leading: Icon(Icons.add_rounded, color: textColor),
                title: Text(l10n.addTtmlServer),
                onTap: busy ? null : () => _openEdit(),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _delete(TtmlServer server) async {
    final l10n = AppLocalizations.of(context);
    if (!await showConfirmDialog(context, l10n.delete)) {
      return;
    }
    if (!mounted) {
      return;
    }
    await deleteTtmlServer(server.id);
    if (mounted) {
      setState(() {});
    }
  }
}

/// Add or edit one TTML lyric server.
class TtmlServerEditPage extends StatefulWidget {
  const TtmlServerEditPage({super.key, this.server});

  final TtmlServer? server;

  @override
  State<TtmlServerEditPage> createState() => _TtmlServerEditPageState();
}

class _TtmlServerEditPageState extends State<TtmlServerEditPage> {
  late final TextEditingController nameTmp = TextEditingController(
    text: widget.server?.name ?? '',
  );
  late final TextEditingController lanHostTmp = TextEditingController(
    text: widget.server?.lanHost ?? '',
  );
  late final TextEditingController lanPortTmp = TextEditingController(
    text: widget.server?.lanPort ?? '',
  );
  late final TextEditingController publicHostTmp = TextEditingController(
    text: widget.server?.publicHost ?? '',
  );
  late final TextEditingController publicPortTmp = TextEditingController(
    text: widget.server?.publicPort ?? '',
  );
  late final TextEditingController usernameTmp = TextEditingController(
    text: widget.server?.username ?? '',
  );
  late final TextEditingController passwordTmp = TextEditingController(
    text: widget.server?.password ?? '',
  );

  late String scheme = widget.server?.scheme ?? 'http';

  final lanIgnoreCert = ValueNotifier<bool>(false);
  final publicIgnoreCert = ValueNotifier<bool>(false);

  bool saving = false;
  bool obscure = true;

  @override
  void initState() {
    super.initState();
    lanIgnoreCert.value = widget.server?.ignoreLanCert ?? false;
    publicIgnoreCert.value = widget.server?.ignorePublicCert ?? false;
  }

  @override
  void dispose() {
    nameTmp.dispose();
    lanHostTmp.dispose();
    lanPortTmp.dispose();
    publicHostTmp.dispose();
    publicPortTmp.dispose();
    usernameTmp.dispose();
    passwordTmp.dispose();
    lanIgnoreCert.dispose();
    publicIgnoreCert.dispose();
    super.dispose();
  }

  bool get isSecure => scheme == 'https';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    return Scaffold(
      backgroundColor: colorManager.getSpecificOpaqueBgColor(),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: textColor,
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  Expanded(
                    child: Text(
                      widget.server == null
                          ? l10n.addTtmlServer
                          : l10n.edit,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(bottom: contentBottomInset(context, base: 30)),
                children: [
                  AppleFormSection(
                    title: l10n.ttmlServers,
                    children: [
                      appleTextFieldRow(
                        l10n.commentServerName,
                        nameTmp,
                        placeholder: 'lain-ttml-api',
                      ),
                      appleSegmented<String>(
                        const ['http', 'https'],
                        (value) => value,
                        scheme,
                        (value) => setState(() => scheme = value),
                      ),
                    ],
                  ),
                  _addressSection(
                    l10n.lanAddress,
                    lanHostTmp,
                    lanPortTmp,
                    lanIgnoreCert,
                  ),
                  _addressSection(
                    l10n.publicAddress,
                    publicHostTmp,
                    publicPortTmp,
                    publicIgnoreCert,
                  ),
                  AppleFormSection(
                    title: l10n.commentTokenHint,
                    children: [
                      appleTextFieldRow(l10n.username, usernameTmp),
                      appleFormRow(
                        l10n.password,
                        Row(
                          children: [
                            Expanded(
                              child: appleTextField(
                                passwordTmp,
                                obscure: obscure,
                              ),
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              icon: Icon(
                                obscure
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 18,
                                color: textColor,
                              ),
                              onPressed: () =>
                                  setState(() => obscure = !obscure),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                    child: appleFilledButton(
                      l10n.testAndSave,
                      saving ? null : _save,
                      busy: saving,
                    ),
                  ),
                  if (widget.server != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: appleTextButton(
                        l10n.delete,
                        saving ? null : _delete,
                        color: Colors.red,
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

  Widget _addressSection(
    String title,
    TextEditingController hostTmp,
    TextEditingController portTmp,
    ValueNotifier<bool> ignoreCert,
  ) {
    final l10n = AppLocalizations.of(context);
    return AppleFormSection(
      title: title,
      children: [
        appleTextFieldRow(l10n.serverHost, hostTmp, placeholder: '192.168.1.2'),
        appleTextFieldRow(l10n.serverPort, portTmp, number: true),
        if (isSecure) appleSwitchRow(l10n.ignoreCert, ignoreCert),
      ],
    );
  }

  TtmlServer _serverFromFields() {
    final l10n = AppLocalizations.of(context);
    final server =
        widget.server ?? TtmlServer(id: TtmlServer.newId(), name: '');
    server.name = nameTmp.text.trim().isEmpty
        ? l10n.ttmlServers
        : nameTmp.text.trim();
    server.scheme = scheme;
    server.lanHost = lanHostTmp.text.trim();
    server.lanPort = lanPortTmp.text.trim();
    server.publicHost = publicHostTmp.text.trim();
    server.publicPort = publicPortTmp.text.trim();
    server.username = usernameTmp.text.trim();
    server.password = passwordTmp.text;
    server.ignoreLanCert = lanIgnoreCert.value;
    server.ignorePublicCert = publicIgnoreCert.value;
    return server;
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    if (!await showConfirmDialog(context, l10n.delete)) {
      return;
    }
    if (!mounted) {
      return;
    }
    await deleteTtmlServer(widget.server!.id);
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final server = _serverFromFields();
    if (!server.isUsable) {
      showCenterMessage(l10n.commentAtLeastOneAddress);
      return;
    }
    setState(() => saving = true);
    final url = await TtmlClient(server).probe();
    if (!mounted) {
      return;
    }
    setState(() => saving = false);
    if (url == null) {
      showCenterMessage(
        '${server.name}\n${l10n.connectionFailed}\n'
        '${server.addresses.join('\n')}',
        duration: 5000,
      );
      return;
    }
    await upsertTtmlServer(server);
    if (!mounted) {
      return;
    }
    showCenterMessage(
      '${server.name}\n${l10n.connectSuccess} · '
      '${server.isLan(url) ? l10n.lanAddress : l10n.publicAddress}',
      duration: 3000,
    );
    Navigator.pop(context, true);
  }
}
