import 'dart:math';

/// One configured cover server.
///
/// The cover API (see the `lain-cover-api` project) keeps album covers keyed by
/// artist plus album, and answers with a content-addressed URL that is stable
/// for a year. Like a music server it has a LAN and a public address - only one
/// of them is usually reachable, depending on where the user is - and may
/// require an API key.
///
/// Several can be stored at once; the active one serves lookups and uploads,
/// and a long press in the list switches between them.
class CoverServer {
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

  CoverServer({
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

  /// The public address in its bare origin form, when one is configured.
  ///
  /// Cover URLs the server returns carry the host that was asked, so a URL
  /// obtained over the LAN is not reachable from another device; this is what
  /// [CoverClient.carUrlFor] rewrites such a URL onto. Only the real public
  /// address qualifies: the LAN one is not handed to the car.
  String? get publicOrigin => hasPublic ? publicUrl : null;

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

  /// Whether [url] is the LAN address, for the list's "LAN" label and for
  /// deciding which certificate rule applies.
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

  static CoverServer? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final id = '${raw['id'] ?? ''}';
    if (id.isEmpty) {
      return null;
    }
    return CoverServer(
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
