import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/setting.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/widgets/apple_form.dart';
import 'package:lain/base/widgets/my_switch.dart';
import 'package:lain/base/widgets/player_inset.dart';
import 'package:lain/base/widgets/local_music_page.dart';
import 'package:lain/base/widgets/settings_page_route.dart';
import 'package:lain/l10n/generated/app_localizations.dart';
import 'package:lain/layer/layers_manager.dart';

/// The editable values of one service server.
///
/// Comment, TTML, cover and scrape all keep the same shape: a name, a scheme,
/// a LAN address, a public address and an API key. One form edits all four, so
/// the four settings pages look and behave the same instead of each having its
/// own list-and-detail flow.
class ServiceServerDraft {
  ServiceServerDraft({
    this.name = '',
    this.scheme = 'http',
    this.lanHost = '',
    this.lanPort = '',
    this.publicHost = '',
    this.publicPort = '',
    this.apiKey = '',
    this.ignoreLanCert = false,
    this.ignorePublicCert = false,
  });

  String name;
  String scheme;
  String lanHost;
  String lanPort;
  String publicHost;
  String publicPort;
  String apiKey;
  bool ignoreLanCert;
  bool ignorePublicCert;

  bool get isSecure => scheme == 'https';
  bool get hasAddress =>
      lanHost.trim().isNotEmpty || publicHost.trim().isNotEmpty;
}

/// Saves [draft] and returns an error to show under the button, or null when
/// the save succeeded. The callback reports its own success message.
typedef ServiceServerSave = Future<String?> Function(ServiceServerDraft draft);

/// The one service configuration page: a master switch (when the feature has
/// one) and a single server row that opens the shared form.
class ServiceSettingsPage extends StatelessWidget {
  const ServiceSettingsPage({
    super.key,
    required this.title,
    required this.sectionTitle,
    required this.serverTitle,
    required this.serverSubtitle,
    required this.onEdit,
    this.switchNotifier,
    this.switchTitle,
    this.switchDescription,
    this.iconData,
    this.glyph,
    this.footer,
  });

  final String title;

  /// The service's glyph, or two letters when it has a better mark than any
  /// material icon (TTML). The server row colours whichever is given.
  final IconData? iconData;
  final String? glyph;

  /// Extra settings a service needs below its server row (the cover service
  /// adds its library sync here).
  final Widget? footer;

  final String sectionTitle;
  final String serverTitle;
  final String serverSubtitle;
  final void Function(BuildContext context) onEdit;

  final ValueNotifier<bool>? switchNotifier;
  final String? switchTitle;
  final String? switchDescription;

  @override
  Widget build(BuildContext context) {
    final textColor = colorManager.getSpecificTextColor();
    final switchNotifier = this.switchNotifier;

    return ListenableBuilder(
      listenable: Listenable.merge([
        layersManager.backgroundChangeNotifier,
        panelColor.valueNotifier,
        pageBackgroundColor.valueNotifier,
        ?switchNotifier,
        switchColor.valueNotifier,
        buttonColor.valueNotifier,
      ]),
      builder: (context, child) {
        final enabled = switchNotifier?.value ?? true;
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
                            title,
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
                      padding: EdgeInsets.only(
                        top: 4,
                        bottom: contentBottomInset(context, base: 30),
                      ),
                      children: [
                        if (switchNotifier != null && switchTitle != null) ...[
                          ListTile(
                            title: Text(
                              switchTitle!,
                              style: TextStyle(fontSize: 15, color: textColor),
                            ),
                            trailing: SizedBox(
                              width: 50,
                              child: MySwitch(
                                valueNotifier: switchNotifier,
                                onToggleCallBack: () => setting.save(),
                              ),
                            ),
                          ),
                          if (switchDescription != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                              child: Text(
                                switchDescription!,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: textColor.withAlpha(150),
                                ),
                              ),
                            ),
                        ],
                        appleSectionTitle(sectionTitle),
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 20),
                          decoration: BoxDecoration(
                            color: textColor.withAlpha(20),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                            ),
                            leading: glyph != null
                                ? Text(
                                    glyph!,
                                    style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.6,
                                      color: textColor.withAlpha(
                                        enabled ? 220 : 90,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    iconData,
                                    size: 24,
                                    color: textColor.withAlpha(
                                      enabled ? 220 : 90,
                                    ),
                                  ),
                            title: Text(
                              serverTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                color: textColor.withAlpha(enabled ? 220 : 90),
                              ),
                            ),
                            subtitle: Text(
                              serverSubtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: textColor.withAlpha(enabled ? 150 : 70),
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              color: textColor.withAlpha(enabled ? 160 : 70),
                            ),
                            onTap: enabled ? () => onEdit(context) : null,
                          ),
                        ),
                        if (footer != null) footer!,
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
}

/// Pushes the shared edit form for one service; returns true when it saved.
Future<bool?> pushServiceServerForm(
  BuildContext context, {
  required String title,
  required ServiceServerDraft draft,
  required String defaultName,
  required ServiceServerSave onSave,
}) {
  return pushSettingsPage<bool>(
    context,
    settingsPageRoute<bool>(
      () => ServiceServerFormPage(
        title: title,
        draft: draft,
        defaultName: defaultName,
        onSave: onSave,
      ),
    ),
  );
}

/// The form itself: name, scheme, both addresses, API key, and one save that
/// proves the address answers before writing it.
class ServiceServerFormPage extends StatefulWidget {
  const ServiceServerFormPage({
    super.key,
    required this.title,
    required this.draft,
    required this.defaultName,
    required this.onSave,
  });

  final String title;
  final ServiceServerDraft draft;
  final String defaultName;
  final ServiceServerSave onSave;

  @override
  State<ServiceServerFormPage> createState() => _ServiceServerFormPageState();
}

class _ServiceServerFormPageState extends State<ServiceServerFormPage> {
  late final TextEditingController nameTmp = TextEditingController(
    text: widget.draft.name,
  );
  late final TextEditingController lanHostTmp = TextEditingController(
    text: widget.draft.lanHost,
  );
  late final TextEditingController lanPortTmp = TextEditingController(
    text: widget.draft.lanPort,
  );
  late final TextEditingController publicHostTmp = TextEditingController(
    text: widget.draft.publicHost,
  );
  late final TextEditingController publicPortTmp = TextEditingController(
    text: widget.draft.publicPort,
  );
  late final TextEditingController apiKeyTmp = TextEditingController(
    text: widget.draft.apiKey,
  );

  late String scheme = widget.draft.scheme;
  late final ValueNotifier<bool> lanIgnoreCert = ValueNotifier<bool>(
    widget.draft.ignoreLanCert,
  );
  late final ValueNotifier<bool> publicIgnoreCert = ValueNotifier<bool>(
    widget.draft.ignorePublicCert,
  );

  bool saving = false;
  bool obscure = true;
  String? error;

  @override
  void dispose() {
    nameTmp.dispose();
    lanHostTmp.dispose();
    lanPortTmp.dispose();
    publicHostTmp.dispose();
    publicPortTmp.dispose();
    apiKeyTmp.dispose();
    lanIgnoreCert.dispose();
    publicIgnoreCert.dispose();
    super.dispose();
  }

  bool get isSecure => scheme == 'https';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textColor = colorManager.getSpecificTextColor();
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
                        widget.title,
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
                  padding: EdgeInsets.only(
                    bottom: contentBottomInset(context, base: 30),
                  ),
                  children: [
                    AppleFormSection(
                      title: widget.title,
                      children: [
                        appleTextFieldRow(
                          l10n.commentServerName,
                          nameTmp,
                          placeholder: widget.defaultName,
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
                      title: l10n.apiKeyHint,
                      children: [
                        appleFormRow(
                          l10n.apiKey,
                          Row(
                            children: [
                              Expanded(
                                child: appleTextField(
                                  apiKeyTmp,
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
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                        child: Text(
                          error!,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: Colors.red,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                      child: appleFilledButton(
                        l10n.testAndSave,
                        saving ? null : _save,
                        busy: saving,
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

  ServiceServerDraft _draftFromFields() {
    final draft = ServiceServerDraft()
      ..name = nameTmp.text.trim().isEmpty
          ? widget.defaultName
          : nameTmp.text.trim()
      ..scheme = scheme
      ..lanHost = lanHostTmp.text.trim()
      ..lanPort = lanPortTmp.text.trim()
      ..publicHost = publicHostTmp.text.trim()
      ..publicPort = publicPortTmp.text.trim()
      ..apiKey = apiKeyTmp.text.trim()
      ..ignoreLanCert = lanIgnoreCert.value
      ..ignorePublicCert = publicIgnoreCert.value;
    return draft;
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    final draft = _draftFromFields();
    if (!draft.hasAddress) {
      setState(() => error = l10n.commentAtLeastOneAddress);
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final failure = await widget.onSave(draft);
    if (!mounted) {
      return;
    }
    setState(() {
      saving = false;
      error = failure;
    });
    if (failure == null) {
      Navigator.pop(context, true);
    }
  }
}
