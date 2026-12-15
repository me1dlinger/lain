import 'dart:math';

/// One configured romaji server.
///
/// The romaji API (see the `lain-romaji-api` project) converts Japanese lyrics
/// to romaji with a Kuroshiro tokeniser, so the phone does not have to ship the
/// 23MB dictionary or run the conversion itself. Like a music server it has a
/// LAN and a public address - only one of them is usually reachable, depending
/// on where the user is - and needs the `X-API-Key` it was deployed with.
///
/// Several can be stored at once; the active one answers the romaji path, and
/// a long press in the list switches between them.
class RomajiServer {
  final String id;
  String name;

  /// Protocol: `http` or `https`.
  String scheme;

  /// The addresses, each host plus port. The LAN one is tried first (it is
  /// faster when it works), then the public one.
  String lanHost;
  String lanPort;
  String publicHost;
  String publicPort;

  /// `X-API-Key` the server was deployed with; empty means it needs none.
  String apiKey;

  /// Accept the address's certificate without validating it, per address,
  /// since a NAS on the LAN usually serves a self-signed certificate while the
  /// public one does not.
  bool ignoreLanCert;
  bool ignorePublicCert;

  /// Address that last answered a request, so a switch between home and away
  /// does not probe both every time.
  String? lastGoodUrl;

  RomajiServer({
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

  /// Addresses to try, the last good one first (it is where the app already
  /// worked), then the LAN one, then the public one.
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

  /// Address in use right now, for the list's subtitle.
  String get currentUrl {
    final last = lastGoodUrl?.trim() ?? '';
    if (last.isNotEmpty) {
      return last;
    }
    final all = addresses;
    return all.isEmpty ? '' : all.first;
  }

  /// Whether [url] is the LAN address, for the list's "LAN" label.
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

  static RomajiServer? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = '${raw['id'] ?? ''}';
    if (id.isEmpty) {
      return null;
    }
    return RomajiServer(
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
