import 'package:flutter/cupertino.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/webdav_client.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/base/data/music_server.dart';
import 'package:lain/base/data/offline_setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/source_health.dart';
import 'package:lain/base/utils/source_type.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/base/widgets/custom_text_field.dart';
import 'package:lain/base/widgets/server_status_page.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/layer/layers_manager.dart';

/// Server management: which library the app plays from, with one entry per
/// configured server and a public / LAN address pair on each of them.
class ServerListPage extends StatefulWidget {
  const ServerListPage({super.key});

  @override
  State<ServerListPage> createState() => _ServerListPageState();
}

class _ServerListPageState extends State<ServerListPage> {
  static const _green = Color(0xFF34C759);
  static const _red = Color(0xFFFF3B30);

  bool busy = false;
  bool refreshing = false;

  @override
  void initState() {
    super.initState();
    // The rows show the last persisted probe result. Reading it is cheap;
    // probing every source on open would wake a NAS the user only glanced at.
    sourceHealth.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();

    // The panel colour is translucent by design (it sits over the app's
    // cover-art background); on a pushed page that would show the dark
    // navigator underneath, so composite it into an opaque colour instead.
    return ListenableBuilder(
      listenable: Listenable.merge([
        layersManager.backgroundChangeNotifier,
        panelColor.valueNotifier,
        pageBackgroundColor.valueNotifier,
        offlineModeNotifier,
        // A row carries the last probe of its source, so a new probe has to
        // redraw the list.
        sourceHealth.entries,
      ]),
      builder: (context, child) {
        return settingsPageSurface(
          child: Scaffold(
            backgroundColor: Colors.transparent,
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
                        // Two actions on the right, so the title needs the same
                        // gap on the left to stay centred.
                        const SizedBox(width: 48),
                        Expanded(
                          child: Text(
                            l10n.servers,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: l10n.refresh,
                          icon: Icon(
                            Icons.refresh_rounded,
                            color: refreshing
                                ? textColor.withAlpha(90)
                                : textColor,
                          ),
                          onPressed: refreshing ? null : _refreshHealth,
                        ),
                        IconButton(
                          tooltip: l10n.addServer,
                          icon: Icon(Icons.add_rounded, color: textColor),
                          onPressed: busy
                              ? null
                              : offlineModeNotifier.value
                              ? () => showCenterMessage(l10n.offlineModeBlocked)
                              : () => _edit(null),
                        ),
                      ],
                    ),
                  ),
                  if (busy || refreshing) const LinearProgressIndicator(),
                  Expanded(
                    child: ListView(
                      // The pushed page sits above the root layers, so the
                      // floating play bar can cover the last row.
                      padding: EdgeInsets.fromLTRB(
                        12,
                        4,
                        12,
                        contentBottomInset(context, base: 24),
                      ),
                      children: [
                        for (final server in config.servers)
                          _serverRow(l10n, server, textColor),
                        if (config.servers.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 30),
                            child: Center(
                              child: Text(
                                l10n.noData,
                                style: TextStyle(
                                  color: textColor.withAlpha(150),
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
          ),
        );
      },
    );
  }

  Widget _serverRow(
    AppLocalizations l10n,
    MusicServer server,
    Color textColor,
  ) {
    final active = server.id == config.activeServerId;
    // The address in use is the live client's, not the recorded one: the app
    // moves between the LAN and public addresses on its own, and the recorded
    // value would keep showing the address it left.
    final liveAddress = active
        ? (streamClient?.baseUrl ?? webdavClient?.baseUrl)
        : null;
    final address = liveAddress ?? server.currentUrl;
    final usingLan = server.hasLan && address == server.lanUrl.trim();
    // Health is this app's own last measurement, not an assumption: a source
    // that was never probed has no entry and therefore no state label.
    final matched = sourceHealth.entries.value.where(
      (item) => item.serverId == server.id,
    );
    final health = matched.isEmpty ? null : matched.first;

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Image(
        image: getSourceTypeImage(server.type),
        width: 30,
        height: 30,
      ),
      title: Text(server.name, style: TextStyle(color: textColor)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            [
              getSourceTypeDisplayName(l10n, server.type),
              if (active && address.isNotEmpty)
                '${usingLan ? l10n.lanAddress : l10n.publicAddress}: $address'
              else if (address.isNotEmpty)
                address,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: textColor.withAlpha(150)),
          ),
          if (health != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: _healthLine(l10n, textColor, health),
            ),
        ],
      ),
      trailing: active
          ? Text(
              l10n.inUse,
              style: TextStyle(fontSize: 12, color: textColor.withAlpha(180)),
            )
          : offlineModeNotifier.value
          ? Icon(
              Icons.lock_outline_rounded,
              size: 18,
              color: textColor.withAlpha(120),
            )
          : null,
      onTap: busy
          ? null
          : offlineModeNotifier.value
          ? () => showCenterMessage(l10n.offlineModeBlocked)
          : () => _activate(server),
      onLongPress: busy
          ? null
          : offlineModeNotifier.value
          ? () => showCenterMessage(l10n.offlineModeBlocked)
          : () => _menu(server),
    );
  }

  /// The last probe as one compact line: its state, then the values a probe
  /// actually produced. The state keeps its colour; latency stays secondary so
  /// it does not compete with the server's name.
  Widget _healthLine(
    AppLocalizations l10n,
    Color textColor,
    SourceHealth? health,
  ) {
    final ok = health?.ok ?? false;
    final statusColor = ok ? _green : _red;
    final latencyMs = health?.latencyMs;
    final details = <String>[
      if (latencyMs != null) l10n.latencyValue(latencyMs),
    ];
    final secondary = TextStyle(fontSize: 11, color: textColor.withAlpha(140));

    return Row(
      children: [
        if (health != null) ...[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            ok ? l10n.sourceHealthy : l10n.sourceUnreachable,
            style: TextStyle(fontSize: 11, color: statusColor),
          ),
        ],
        if (details.isNotEmpty) ...[
          if (health != null) Text(' · ', style: secondary),
          Flexible(
            child: Text(
              details.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: secondary,
            ),
          ),
        ],
      ],
    );
  }

  /// Probes every configured source again. A probe can take seconds per
  /// source, so the button is disabled while the round runs and the progress
  /// bar stays up until all answers are in.
  Future<void> _refreshHealth() async {
    // A tap can land before the disabled state has been painted; a second
    // round must not clear the progress bar of the first.
    if (refreshing) {
      return;
    }
    setState(() => refreshing = true);
    try {
      await sourceHealth.ensureLoaded();
      await sourceHealth.sampleAll();
    } finally {
      if (mounted) {
        setState(() => refreshing = false);
      }
    }
  }

  Future<void> _menu(MusicServer server) async {
    final l10n = AppLocalizations.of(context);
    // Wait for the menu to close before navigating; pushing while its route is
    // still popping left the menu on top of the edit page.
    // The dialog lives on the root navigator while this page sits on the
    // settings navigator. Popping the page's own context here would pop the
    // page instead of the dialog - the dialog stayed open, the list behind it
    // went back a page, and the action never returned. The dialog has to be
    // popped through its own context, which resolves to the navigator it is
    // displayed on.
    final action = await showAnimationDialog<String>(
      context: context,
      child: Builder(
        builder: (dialogContext) => SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The status page reads Navidrome's or Emby's own API; the
              // other sources have no such snapshot.
              if (server.type == SourceType.navidrome ||
                  server.type == SourceType.emby)
                ListTile(
                  title: Text(l10n.serverStatus),
                  onTap: () => Navigator.pop(dialogContext, 'status'),
                ),
              ListTile(
                title: Text(l10n.recheck),
                onTap: () => Navigator.pop(dialogContext, 'recheck'),
              ),
              ListTile(
                title: Text(l10n.edit),
                onTap: () => Navigator.pop(dialogContext, 'edit'),
              ),
              ListTile(
                title: Text(l10n.delete),
                onTap: () => Navigator.pop(dialogContext, 'delete'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) {
      return;
    }
    switch (action) {
      case 'status':
        await pushSettingsPage<void>(
          context,
          settingsPageRoute<void>(() => ServerStatusPage(server: server)),
        );
      case 'recheck':
        await _activate(server);
      case 'edit':
        await _edit(server);
      case 'delete':
        await _delete(server);
      default:
        break;
    }
  }

  Future<void> _edit(MusicServer? server) async {
    final saved = await pushSettingsPage<bool>(
      context,
      settingsPageRoute<bool>(() => ServerEditPage(server: server)),
    );
    if (saved == true && mounted) {
      setState(() {});
    }
  }

  /// Probes the addresses, switches when one answers, and rebuilds the library.
  Future<void> _activate(MusicServer server) async {
    final l10n = AppLocalizations.of(context);
    setState(() => busy = true);
    final ok = await config.activateServer(server);
    setState(() => busy = false);

    if (!ok) {
      // Say which addresses were tried, so a failure is actionable.
      showCenterMessage(
        '${server.name}\n${l10n.connectionFailed}\n${server.addresses.join('\n')}',
        duration: 5000,
      );
      if (mounted) {
        setState(() {});
      }
      return;
    }
    // A server that was visited before already has its library on disk: open
    // that first, so the info comes at once. Only the very first switch has to
    // download the library, and then the message says so.
    final cached = Loader.hasCachedLibrary();
    final address = server.usingLan ? l10n.lanAddress : l10n.publicAddress;
    // Answer the tap at once: the address answered, only the library is still
    // being read (cached) or downloaded (first visit).
    showCenterMessage(
      '${server.name}\n${cached ? l10n.connectSuccess : l10n.syncingLibrary} · $address',
      duration: cached ? 3000 : 120000,
    );
    var loaded = false;
    if (cached) {
      try {
        await Loader.reload();
        loaded = true;
      } catch (e) {
        logger.output('[switch] cached library failed: $e');
      }
    }
    if (!loaded) {
      loaded = await _reloadLibrary();
    }
    if (!loaded) {
      showCenterMessage('${server.name}\n${l10n.syncFailed}', duration: 5000);
    } else if (!cached) {
      showCenterMessage(
        '${server.name}\n${l10n.connectSuccess} · $address',
        duration: 3000,
      );
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _delete(MusicServer server) async {
    final l10n = AppLocalizations.of(context);
    if (!await showConfirmDialog(context, l10n.delete)) {
      return;
    }
    setState(() => busy = true);
    final wasActive = server.id == config.activeServerId;
    await config.deleteServer(server);
    if (wasActive) {
      await _reloadLibrary();
    }
    if (mounted) {
      setState(() => busy = false);
    }
  }

  Future<bool> _reloadLibrary() async {
    layersManager.clearDataLayers();
    await audioHandler.detachForSourceSwitch();
    // A library (and its database handle) belongs to one source, so it has to be
    // recreated before syncing: otherwise the new source is written into - and
    // read from - the previous source's database, which is how a switch to a
    // local folder could end up showing the server's songs, without paths.
    library = Library();
    if (isNotStreamSource) {
      await library.initFolders();
    }
    return Loader.sync(restorePlayback: true);
  }
}

/// Add or edit one server: kind, name, the public and LAN addresses, and the
/// credentials. Saving probes both addresses and only keeps the reachable one.
/// Add or edit a server.
///
/// The layout is a grouped form - a heading, then a card of label / value rows -
/// styled with the app's own colours and translucent fills so it belongs to the
/// app rather than looking like a stock iOS form. The field set follows the
/// kind: Feiniu is addressed by its device id (or a plain address) in a single
/// field, while the others take scheme + host + port, plus a path for WebDAV.
class ServerEditPage extends StatefulWidget {
  final MusicServer? server;

  const ServerEditPage({super.key, this.server});

  @override
  State<ServerEditPage> createState() => _ServerEditPageState();
}

class _ServerEditPageState extends State<ServerEditPage> {
  late SourceType type = widget.server?.type ?? .navidrome;
  late final TextEditingController nameTmp = TextEditingController(
    text: widget.server?.name ?? '',
  );
  late final TextEditingController usernameTmp = TextEditingController(
    text: widget.server?.username ?? '',
  );
  late final TextEditingController passwordTmp = TextEditingController(
    text: widget.server?.password ?? '',
  );
  late final _AddressEditor publicEditor = _AddressEditor(
    initial: widget.server?.publicUrl ?? '',
    type: type,
    isPublic: true,
    ignoreCert: widget.server?.ignorePublicCert ?? false,
  );
  late final _AddressEditor lanEditor = _AddressEditor(
    initial: widget.server?.lanUrl ?? '',
    type: type,
    ignoreCert: widget.server?.ignoreLanCert ?? false,
  );

  bool saving = false;
  bool obscure = true;

  @override
  void dispose() {
    nameTmp.dispose();
    usernameTmp.dispose();
    passwordTmp.dispose();
    publicEditor.dispose();
    lanEditor.dispose();
    super.dispose();
  }

  bool get isFeiniu => type == .feiniu;

  List<SourceType> get serverTypes => [
    for (final value in SourceType.values)
      if (value != .local) value,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
    final kinds = serverTypes;

    return settingsPageSurface(
      child: Scaffold(
        backgroundColor: Colors.transparent,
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
                        widget.server == null ? l10n.addServer : l10n.edit,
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
                  // Leave room for the mini player: this page is pushed above the
                  // root layers, but the play bar still sits at the bottom of the
                  // screen and used to cover the test-and-save button.
                  padding: EdgeInsets.only(
                    bottom: contentBottomInset(context, base: 30),
                  ),
                  children: [
                    // A server's kind is part of its identity (and its database),
                    // so it is chosen when the server is created and not changed
                    // afterwards.
                    if (widget.server == null)
                      AppleFormSection(
                        title: l10n.serverType,
                        children: [
                          appleSegmented<SourceType>(
                            kinds,
                            (value) => getSourceTypeDisplayName(l10n, value),
                            type,
                            (value) => setState(() {
                              type = value;
                              publicEditor.type = value;
                              lanEditor.type = value;
                            }),
                          ),
                        ],
                      ),
                    AppleFormSection(
                      title: l10n.servers,
                      children: [
                        appleTextFieldRow(
                          l10n.serverName,
                          nameTmp,
                          placeholder: getSourceTypeDisplayName(l10n, type),
                        ),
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
                    _addressSection(l10n.publicAddress, publicEditor),
                    _addressSection(l10n.lanAddress, lanEditor),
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
      ),
    );
  }

  Widget _addressSection(String title, _AddressEditor editor) {
    final l10n = AppLocalizations.of(context);
    // A Feiniu server's public address is either its device id (the default) or
    // an ordinary public host; the two are alternatives chosen here.
    final feiniuPublic = type == .feiniu && editor.isPublic;

    return AppleFormSection(
      title: title,
      children: [
        if (feiniuPublic)
          appleSegmented<bool>(
            const [true, false],
            (value) => value ? 'FN ID' : l10n.publicAddress,
            editor.fnIdMode,
            (value) => setState(() => editor.fnIdMode = value),
          ),
        if (editor.usesFnId)
          // The device-id form carries its own certificate, so there is
          // nothing to skip here.
          appleFormRow(
            'FN ID',
            appleTextField(editor.hostTmp, placeholder: 'xxxxxxxx'),
          )
        else ...[
          appleSegmented<String>(
            const ['http', 'https'],
            (value) => value,
            editor.scheme,
            (value) => setState(() => editor.scheme = value),
          ),
          appleTextFieldRow(l10n.serverHost, editor.hostTmp),
          appleTextFieldRow(l10n.serverPort, editor.portTmp, number: true),
          if (type == .webdav)
            appleTextFieldRow(l10n.serverPath, editor.pathTmp),
          // A plain http address has no certificate to skip.
          if (editor.isSecure)
            appleSwitchRow(l10n.ignoreCert, editor.ignoreCertNotifier),
        ],
      ],
    );
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    if (!await showConfirmDialog(context, l10n.delete)) {
      return;
    }
    setState(() => saving = true);
    await config.deleteServer(widget.server!);
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final server =
        widget.server ??
        MusicServer(id: MusicServer.newId(), type: type, name: '');
    server.type = type;
    server.name = nameTmp.text.trim().isEmpty
        ? getSourceTypeDisplayName(l10n, type)
        : nameTmp.text.trim();
    server.publicUrl = publicEditor.url;
    server.lanUrl = lanEditor.url;
    server.username = usernameTmp.text.trim();
    server.password = passwordTmp.text;
    server.ignorePublicCert = publicEditor.ignoreCertNotifier.value;
    server.ignoreLanCert = lanEditor.ignoreCertNotifier.value;

    if (!server.isUsable) {
      showCenterMessage(l10n.unreachable);
      return;
    }

    setState(() => saving = true);
    final reachable = await config.activateServer(server);
    setState(() => saving = false);

    if (!reachable) {
      showCenterMessage(
        '${server.name}\n${l10n.connectionFailed}\n'
        '${server.addresses.join('\n')}',
        duration: 5000,
      );
      return;
    }
    showCenterMessage(
      '${server.name}\n${l10n.connectSuccess} · '
      '${server.usingLan ? l10n.lanAddress : l10n.publicAddress}',
      duration: 3000,
    );
    if (mounted) {
      Navigator.pop(context, true);
    }
  }
}

/// One address, edited as scheme + host + port (plus a path for WebDAV) or, for
/// Feiniu, as whatever the user typed - its client normalises a bare id.
class _AddressEditor {
  String scheme = 'http';
  final TextEditingController hostTmp = TextEditingController();
  final TextEditingController portTmp = TextEditingController();
  final TextEditingController pathTmp = TextEditingController();
  SourceType type;

  /// Whether this is the server's public address.
  final bool isPublic;

  /// Feiniu public only: true for the device-id form, false for a real host.
  bool fnIdMode = true;

  _AddressEditor({
    required String initial,
    required this.type,
    this.isPublic = false,
    bool ignoreCert = false,
  }) {
    ignoreCertNotifier.value = ignoreCert;
    // A remembered public address that is a host rather than an id reopens in
    // the host form.
    if (type == .feiniu && isPublic) {
      fnIdMode =
          initial.trim().isEmpty ||
          (!initial.contains('://') && !initial.contains('.'));
    }
    if (initial.isNotEmpty) {
      load(initial);
    }
  }

  /// Feiniu is the odd one out: its public address can be the device id (the
  /// client expands a bare id to https://<id>.fnos.net/music/api/v1), while its
  /// LAN address is a normal host, and the client appends the API path either
  /// way.
  bool get usesFnId => type == .feiniu && isPublic && fnIdMode;

  /// Only an address reached over https can have a certificate to skip, and the
  /// device-id form carries its own.
  bool get isSecure => scheme == 'https';

  final ignoreCertNotifier = ValueNotifier<bool>(false);

  void dispose() {
    hostTmp.dispose();
    portTmp.dispose();
    pathTmp.dispose();
    ignoreCertNotifier.dispose();
  }

  void load(String url) {
    if (usesFnId) {
      hostTmp.text = url.trim();
      return;
    }

    var text = url.trim();
    if (!text.contains('://')) {
      text = 'https://$text';
    }
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      hostTmp.text = url.trim();
      return;
    }
    if (uri.scheme == 'http' || uri.scheme == 'https') {
      scheme = uri.scheme;
    }
    hostTmp.text = uri.host;
    if (uri.hasPort) {
      portTmp.text = '${uri.port}';
    }
    final path = uri.path.replaceFirst(RegExp(r'^/+'), '');
    if (path.isNotEmpty) {
      pathTmp.text = path;
    }
  }

  String get url {
    final host = hostTmp.text.trim();
    if (host.isEmpty) {
      return '';
    }
    if (usesFnId) {
      return host;
    }
    final buffer = StringBuffer('$scheme://$host');
    final port = portTmp.text.trim();
    if (port.isNotEmpty) {
      buffer.write(':$port');
    }
    if (type == .webdav) {
      final path = pathTmp.text.trim().replaceFirst(RegExp(r'^/+'), '');
      if (path.isNotEmpty) {
        buffer.write('/$path');
      }
    }
    return buffer.toString();
  }
}
