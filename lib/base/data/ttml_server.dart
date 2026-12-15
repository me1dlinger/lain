import 'dart:math';

/// One configured `lain-ttml-api` server.
///
/// Same shape as a comment server: two addresses (LAN / public), an optional
/// `X-API-Key`, and a remembered address so a move between home and away does
/// not probe both every time.
class TtmlServer {
  final String id;
  String name;

  /// Protocol: `http` or `https`.
  String scheme;

  String lanHost;
  String lanPort;
  String publicHost;
  String publicPort;

  /// `X-API-Key` the server was deployed with; empty means it needs none.
  String apiKey;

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
    this.apiKey = '',
    this.ignoreLanCert = false,
    this.ignorePublicCert = false,
    this.lastGoodUrl,
  });

  bool get isSecure => scheme == 'https';

  /// The API key is optional: a server deployed without one needs none.
  bool get needsApiKey => apiKey.trim().isNotEmpty;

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
    'apiKey': apiKey,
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
      apiKey: '${raw['apiKey'] ?? ''}',
      ignoreLanCert: raw['ignoreLanCert'] as bool? ?? false,
      ignorePublicCert: raw['ignorePublicCert'] as bool? ?? false,
      lastGoodUrl: raw['lastGoodUrl'] == null ? null : '${raw['lastGoodUrl']}',
    );
  }

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 20)}';
}
