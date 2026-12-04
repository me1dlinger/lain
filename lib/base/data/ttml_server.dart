import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// One configured `lain-ttml-api` server.
///
/// Same shape as a comment server: two addresses (LAN / public), optional
/// credentials that turn into a token, and a remembered address so a move
/// between home and away does not probe both every time.
class TtmlServer {
  final String id;
  String name;

  /// Protocol: `http` or `https`.
  String scheme;

  String lanHost;
  String lanPort;
  String publicHost;
  String publicPort;

  String username;
  String password;

  bool ignoreLanCert;
  bool ignorePublicCert;

  String? lastGoodUrl;

  TtmlServer({
    required this.id,
    required this.name,
    this.scheme = 'http',
    this.lanHost = '',
    this.lanPort = '',
    this.publicHost = '',
    this.publicPort = '',
    this.username = '',
    this.password = '',
    this.ignoreLanCert = false,
    this.ignorePublicCert = false,
    this.lastGoodUrl,
  });

  bool get isSecure => scheme == 'https';

  bool get needsToken => username.trim().isNotEmpty || password.isNotEmpty;

  /// The token the server expects: sha256 of username + password + the base URL
  /// used for the request, exactly as `lain-ttml-api` (and `ncm-comment-api`)
  /// computes it.
  String tokenFor(String baseUrl) =>
      sha256.convert(utf8.encode('$username$password$baseUrl')).toString();

  bool get hasLan => lanHost.trim().isNotEmpty;

  bool get hasPublic => publicHost.trim().isNotEmpty;

  bool get isUsable => hasLan || hasPublic;

  String _url(String host, String port) {
    final value = host.trim();
    if (value.isEmpty) {
      return '';
    }
    final portText = port.trim();
    final buffer = StringBuffer('$scheme://$value');
    if (portText.isNotEmpty) {
      buffer.write(':$portText');
    }
    return buffer.toString();
  }

  String get lanUrl => _url(lanHost, lanPort);

  String get publicUrl => _url(publicHost, publicPort);

  /// Addresses to try, the last good one first, then LAN, then public.
  List<String> get addresses {
    final result = <String>[];
    void add(String? url) {
      final value = url?.trim() ?? '';
      if (value.isNotEmpty && !result.contains(value)) {
        result.add(value);
      }
    }

    add(lastGoodUrl);
    add(lanUrl);
    add(publicUrl);
    return result;
  }

  String get currentUrl {
    final last = lastGoodUrl?.trim() ?? '';
    if (last.isNotEmpty) {
      return last;
    }
    final all = addresses;
    return all.isEmpty ? '' : all.first;
  }

  bool isLan(String url) => hasLan && url == lanUrl;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'scheme': scheme,
    'lanHost': lanHost,
    'lanPort': lanPort,
    'publicHost': publicHost,
    'publicPort': publicPort,
    'username': username,
    'password': password,
    'ignoreLanCert': ignoreLanCert,
    'ignorePublicCert': ignorePublicCert,
    'lastGoodUrl': lastGoodUrl,
  };

  static TtmlServer? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = '${raw['id'] ?? ''}';
    if (id.isEmpty) {
      return null;
    }
    return TtmlServer(
      id: id,
      name: '${raw['name'] ?? ''}',
      scheme: '${raw['scheme'] ?? 'http'}',
      lanHost: '${raw['lanHost'] ?? ''}',
      lanPort: '${raw['lanPort'] ?? ''}',
      publicHost: '${raw['publicHost'] ?? ''}',
      publicPort: '${raw['publicPort'] ?? ''}',
      username: '${raw['username'] ?? ''}',
      password: '${raw['password'] ?? ''}',
      ignoreLanCert: raw['ignoreLanCert'] as bool? ?? false,
      ignorePublicCert: raw['ignorePublicCert'] as bool? ?? false,
      lastGoodUrl: raw['lastGoodUrl'] == null ? null : '${raw['lastGoodUrl']}',
    );
  }

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
}
