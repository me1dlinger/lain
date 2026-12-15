import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lain/base/data/scrape_server.dart';

/// The cover a candidate carries, as lain-scrape-api describes it.
///
/// [url] and [thumbUrl] are usually paths on the server (`/api/v1/images/...`,
/// the thumbnail with `?size=300`), not absolute URLs; [ScrapeApiClient]
/// resolves both against the address that answered.
class ScrapeCoverHit {
  final String imageId;
  final String url;
  final String thumbUrl;
  final int? width;
  final int? height;
  final String? mime;

  const ScrapeCoverHit({
    required this.imageId,
    required this.url,
    required this.thumbUrl,
    this.width,
    this.height,
    this.mime,
  });
}

/// One candidate the service found, from one source.
class ScrapeCandidateHit {
  final String source;
  final String sourceId;

  /// `<source>:<sourceId>`, the id the server accepts in `excludeIds`.
  final String key;

  final String title;
  final String artist;
  final String album;
  final String albumArtist;
  final int? year;
  final int? track;

  /// Match score the server computed; higher is better.
  final double score;

  final ScrapeCoverHit? cover;
  final bool hasLyrics;
  final int? durationMs;

  const ScrapeCandidateHit({
    required this.source,
    required this.sourceId,
    required this.key,
    this.title = '',
    this.artist = '',
    this.album = '',
    this.albumArtist = '',
    this.year,
    this.track,
    this.score = 0,
    this.cover,
    this.hasLyrics = false,
    this.durationMs,
  });
}

/// The answer of one search, per source.
class ScrapeSearchResult {
  /// Source id -> candidates, best first.
  final Map<String, List<ScrapeCandidateHit>> groups;

  /// Source id -> what went wrong for that source. A source that failed does
  /// not make the whole search fail.
  final Map<String, String> errors;

  /// The keyword the server actually searched, after its normalization.
  final String normalizedKeyword;

  const ScrapeSearchResult({
    required this.groups,
    this.errors = const {},
    this.normalizedKeyword = '',
  });

  /// Every candidate of every group, best first within a group, groups in the
  /// order the server returned them.
  List<ScrapeCandidateHit> get allCandidates => [
    for (final list in groups.values) ...list,
  ];

  bool get isEmpty => groups.isEmpty;
}

/// A failure with enough classification for the caller to decide.
///
/// [status] is the HTTP status when the server answered, null when it did not
/// (nothing listening, DNS failure, timeout). [reason] is a stable machine
/// label: `unreachable`, `timeout`, `forbidden`, `throttled`, `badRequest`,
/// `notFound`, `serverError`, `badResponse`.
class ScrapeApiException implements Exception {
  final String message;
  final int? status;
  final String? reason;

  const ScrapeApiException(this.message, [this.status, this.reason]);

  /// The API key is missing or wrong; retrying with the same key is pointless.
  bool get isForbidden =>
      status == HttpStatus.forbidden || status == HttpStatus.unauthorized;

  /// Nothing answered at any of the server's addresses.
  bool get isUnreachable => reason == 'unreachable' || reason == 'timeout';

  @override
  String toString() => [
    'ScrapeApiException',
    if (reason != null) reason,
    if (status != null) 'HTTP $status',
    message,
  ].join(': ');
}

/// Prints a diagnostic for this file.
///
/// A local function rather than the app logger on purpose: the app's logger
/// reaches the Flutter runtime, which this library must not depend on so the
/// client stays checkable with a bare `dart run`.
void _log(String message) => stderr.writeln('[scrape-api] $message');

/// Talks to one lain-scrape-api server.
///
/// The endpoints used here are `GET /health` (public, bare object), the POST
/// `/api/v1/scrape/search` that returns candidates per source, and
/// `GET /api/v1/images/{imageId}` for the cached covers. Every request carries
/// the server's `X-API-Key`; the cover request needs it too.
class ScrapeApiClient {
  final ScrapeServer server;

  ScrapeApiClient(this.server);

  /// The address that answered the last request, so a subsequent one goes
  /// straight to it.
  String? _goodAddress;

  /// Called when an address answers, so the app can write it through to its
  /// settings and the next run asks that address first.
  ///
  /// A hook rather than a direct call: the settings layer holds the write, but
  /// it also pulls in the Flutter UI toolkit, and this client has to stay
  /// runnable under a bare `dart run`. The settings page assigns
  /// `markScrapeServerAlive` to it at startup.
  static void Function(ScrapeServer server, String baseUrl)? rememberAddress;

  /// Timeout for connecting to one address. A dead address usually hangs
  /// rather than refusing, and every address in front of the working one adds
  /// this to the wait, so it stays short.
  static const _connectTimeout = Duration(seconds: 3);

  /// Timeout for one request against one address. The server relays to an
  /// upstream that can be slow on a cold cache, so this is generous where the
  /// connect timeout is not.
  static const _requestTimeout = Duration(seconds: 20);

  /// A probe only has to prove the address is alive, and an unreachable one
  /// usually fails fast, so it does not wait as long as a real request.
  static const _probeTimeout = Duration(seconds: 3);

  /// Cover sizes the image endpoint accepts. `orig` is the untouched picture,
  /// `300` (its default) and `512` are the cached resizes.
  static const _imageSizes = {'orig', '300', '512'};

  HttpClient _clientFor(String url) {
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    // Only an https address can present a certificate; setting the callback
    // unconditionally would hide that mistake instead of surfacing it.
    if (server.isSecure) {
      final ignoreCert = server.isLan(url)
          ? server.ignoreLanCert
          : server.ignorePublicCert;
      if (ignoreCert) {
        client.badCertificateCallback = (cert, host, port) => true;
      }
    }
    return client;
  }

  List<String> _candidateAddresses() {
    final result = <String>[];
    void add(String? url) {
      final value = url?.trim() ?? '';
      if (value.isNotEmpty && !result.contains(value)) {
        result.add(value);
      }
    }

    add(_goodAddress);
    // The one that answered last time, written through to the settings: it is
    // where the app already worked, so asking it first avoids waiting out a
    // dead address on every scrape.
    add(server.lastGoodUrl);
    add(server.lanUrl);
    add(server.publicUrl);
    return result;
  }

  /// Joins [path] onto [base]'s own path, so a server mounted under a prefix
  /// (`https://host/scrape`) keeps it.
  Uri _uri(String base, String path, [Map<String, String>? query]) {
    final target = Uri.parse(base.trim());
    final prefix = target.path;
    final joined = (prefix.isEmpty || prefix == '/') ? path : '$prefix$path';
    return target.replace(path: joined, queryParameters: query);
  }

  void _setHeaders(HttpClientRequest request, {bool json = true}) {
    request.headers.set(
      HttpHeaders.acceptHeader,
      json ? 'application/json' : 'image/*',
    );
    if (server.needsApiKey) {
      request.headers.set('X-API-Key', server.apiKey.trim());
    }
  }

  /// Records [base] as the address to ask first, in memory and through the
  /// hook the settings layer installed.
  void _remember(String base) {
    server.lastGoodUrl = base;
    ScrapeApiClient.rememberAddress?.call(server, base);
    _goodAddress = base;
  }

  /// Whether any configured address answers the public health check.
  ///
  /// `/health` is a bare object (`{"status":"ok",...}`) and needs no key; a
  /// 200 with `status: ok` proves both that the address is reachable and that
  /// something speaking this protocol is listening, which a TCP connect alone
  /// would not.
  Future<bool> ping() async {
    for (final base in _candidateAddresses()) {
      if (await _pingOne(base)) {
        _remember(base);
        return true;
      }
    }
    return false;
  }

  Future<bool> _pingOne(String base) async {
    final client = _clientFor(base);
    try {
      final request = await client
          .getUrl(_uri(base, '/health'))
          .timeout(_probeTimeout);
      _setHeaders(request);
      final response = await request.close().timeout(_probeTimeout);
      final status = response.statusCode;
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_probeTimeout);
      if (status != HttpStatus.ok) {
        return false;
      }
      final body = _decode(text);
      // An empty or non-JSON body on a 200 still means the address answered;
      // only an explicit non-ok status is a refusal.
      return body == null || '${body['status'] ?? 'ok'}'.trim() == 'ok';
    } catch (error) {
      _log('ping failed: $base $error');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Searches for the candidate of one song.
  ///
  /// Returns null when the service answered but has nothing to offer (no
  /// source matched; a source that failed is reported in
  /// [ScrapeSearchResult.errors] on a non-empty answer). Throws
  /// [ScrapeApiException] when no address answered, the key was refused, the
  /// server throttled the request or answered something unusable - the caller
  /// falls back to the built-in sources in that case.
  ///
  /// At least one of [title], [artist] and [album] is required by the server;
  /// [filename] and [directory] let it infer what is missing. [excludeIds]
  /// takes `<source>:<sourceId>` ids, so a "next batch" request does not
  /// return the candidates already shown.
  Future<ScrapeSearchResult?> search({
    String? title,
    String? artist,
    String? album,
    int? track,
    int? year,
    String? filename,
    String? directory,
    Set<String> excludeIds = const {},
    bool all = false,
    int limitPerSource = 5,
    bool includeUpstreamUrl = true,
  }) async {
    final key = <String, Object?>{
      'title': ?_clean(title),
      'artist': ?_clean(artist),
      'album': ?_clean(album),
      'track': ?track,
      'year': ?year,
      'filename': ?_clean(filename),
      'directory': ?_clean(directory),
      if (excludeIds.isNotEmpty)
        'excludeIds': excludeIds.toList(growable: false),
    };
    if (key.isEmpty) {
      throw ArgumentError('search needs at least one of title, artist, album');
    }
    final options = <String, Object?>{
      'mode': all ? 'all' : 'first',
      'limitPerSource': limitPerSource.clamp(1, 10),
      'score': true,
      'includeUpstreamUrl': includeUpstreamUrl,
    };

    final answer = await _postJson('/api/v1/scrape/search', {
      'key': key,
      'options': options,
    });

    // The business fields sit on the top level *and* in `body`; the top level
    // is the one to read, `body` only a fallback for an envelope-only answer.
    final payload = answer['groups'] != null || answer['errors'] != null
        ? answer
        : answer['body'] is Map
        ? answer['body'] as Map
        : answer;

    final groups = <String, List<ScrapeCandidateHit>>{};
    final rawGroups = payload['groups'];
    if (rawGroups is Map) {
      rawGroups.forEach((source, rawList) {
        if (rawList is! List) {
          return;
        }
        final list = <ScrapeCandidateHit>[];
        for (final item in rawList) {
          final candidate = _candidate(item);
          if (candidate != null) {
            list.add(candidate);
          }
        }
        if (list.isNotEmpty) {
          groups['$source'] = list;
        }
      });
    }

    final errors = <String, String>{};
    final rawErrors = payload['errors'];
    if (rawErrors is Map) {
      rawErrors.forEach((source, rawError) {
        errors['$source'] = _errorText(rawError);
      });
    }

    if (groups.isEmpty) {
      // Nothing matched. A per-source failure is not fatal: the caller falls
      // back to the built-in sources either way, so it is logged rather than
      // raised.
      if (errors.isNotEmpty) {
        _log('no candidates; source errors: $errors');
      }
      return null;
    }
    return ScrapeSearchResult(
      groups: groups,
      errors: errors,
      normalizedKeyword: '${payload['normalizedKeyword'] ?? ''}',
    );
  }

  /// The bytes of one cover.
  ///
  /// [urlOrImageId] accepts what the search returns: an `img_` id or a path on
  /// the server (both go through `/api/v1/images/{id}`, with the key), or an
  /// absolute `http(s)` URL (the upstream picture, requested as it is). Returns
  /// null when the image is not cached (HTTP 404) rather than filling the log
  /// with a failure per candidate.
  ///
  /// [size] is `orig`, `300` or `512`; omitted, the server's default (300) is
  /// used. It is ignored for an absolute URL.
  Future<List<int>?> fetchImage(String urlOrImageId, {String? size}) async {
    final value = urlOrImageId.trim();
    if (value.isEmpty) {
      return null;
    }
    if (value.startsWith('http://') || value.startsWith('https://')) {
      try {
        return await _getBytes(Uri.parse(value));
      } on ScrapeApiException {
        rethrow;
      } catch (error) {
        throw ScrapeApiException('unreachable: $error', null, 'unreachable');
      }
    }
    final imagePath = _imagePath(value, size);
    return _imageFromAddresses(imagePath.path, imagePath.query);
  }

  /// `/api/v1/images/{id}` plus the size parameter, from either a bare id or a
  /// path the server returned.
  ({String path, Map<String, String>? query}) _imagePath(
    String value,
    String? size,
  ) {
    final String path;
    Map<String, String>? query;
    if (value.startsWith('/')) {
      final parsed = Uri.parse(value);
      path = parsed.path;
      query = parsed.queryParameters.isEmpty
          ? null
          : Map<String, String>.from(parsed.queryParameters);
    } else {
      // A bare `img_...` id, or whatever else was handed in: the endpoint
      // takes it as the id either way.
      path = '/api/v1/images/$value';
    }
    final wanted = size?.trim() ?? '';
    if (wanted.isNotEmpty && _imageSizes.contains(wanted)) {
      query = {...?query, 'size': wanted};
    }
    return (path: path, query: query);
  }

  /// One image request against whichever address answers, remembering it.
  Future<List<int>?> _imageFromAddresses(
    String path,
    Map<String, String>? query,
  ) async {
    final failures = <String>[];
    var reached = false;
    for (final base in _candidateAddresses()) {
      try {
        final bytes = await _getBytes(_uri(base, path, query));
        if (bytes != null) {
          _remember(base);
          return bytes;
        }
        // A 404 is an answer from a working server: the image is not cached,
        // and another address of the same server will say the same.
        reached = true;
      } on ScrapeApiException catch (error) {
        reached = true;
        if (error.isForbidden) {
          rethrow;
        }
        failures.add('$base ${error.message}');
      } catch (error) {
        failures.add('$base $error');
      }
    }
    if (!reached) {
      throw ScrapeApiException(
        'unreachable: ${failures.join('; ')}',
        null,
        failures.any((e) => e.contains('TimeoutException'))
            ? 'timeout'
            : 'unreachable',
      );
    }
    return null;
  }

  /// The bytes of one GET, null for 304/404.
  Future<List<int>?> _getBytes(Uri uri) async {
    final client = _clientFor(uri.toString());
    try {
      final request = await client.getUrl(uri).timeout(_requestTimeout);
      _setHeaders(request, json: false);
      final response = await request.close().timeout(_requestTimeout);
      final status = response.statusCode;
      if (status == HttpStatus.notModified) {
        await response.drain<void>();
        return null;
      }
      if (status == HttpStatus.notFound) {
        await response.drain<void>();
        return null;
      }
      if (status != HttpStatus.ok) {
        final text = await response
            .transform(utf8.decoder)
            .join()
            .timeout(_requestTimeout);
        final message = _messageOf(text);
        if (status == HttpStatus.forbidden ||
            status == HttpStatus.unauthorized) {
          throw ScrapeApiException(
            message.isEmpty ? 'invalid api key' : message,
            status,
            'forbidden',
          );
        }
        throw ScrapeApiException(
          message.isEmpty ? 'HTTP $status' : message,
          status,
          'badResponse',
        );
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
      }
      return bytes.isEmpty ? null : bytes;
    } finally {
      client.close(force: true);
    }
  }

  /// One POST returning the parsed answer, or throws.
  Future<Map<String, Object?>> _postJson(String path, Object? body) async {
    final failures = <String>[];
    var reached = false;
    var lastStatus = 0;
    var lastMessage = '';
    for (final base in _candidateAddresses()) {
      final client = _clientFor(base);
      try {
        final request = await client
            .postUrl(_uri(base, path))
            .timeout(_requestTimeout);
        _setHeaders(request);
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
        final response = await request.close().timeout(_requestTimeout);
        final status = response.statusCode;
        final text = await response
            .transform(utf8.decoder)
            .join()
            .timeout(_requestTimeout);
        if (status == HttpStatus.ok) {
          final parsed = _decode(text);
          if (parsed == null) {
            reached = true;
            failures.add('$base bad response');
            lastStatus = status;
            lastMessage = 'bad response';
            continue;
          }
          _remember(base);
          return parsed;
        }
        reached = true;
        lastStatus = status;
        lastMessage = _messageOf(text);
        failures.add('$base HTTP $status $lastMessage');
        if (status == HttpStatus.forbidden ||
            status == HttpStatus.unauthorized) {
          // A refusal is final: another address reaches the same server, and
          // the same key will be refused there too.
          throw ScrapeApiException(
            lastMessage.isEmpty ? 'invalid api key' : lastMessage,
            status,
            'forbidden',
          );
        }
      } on ScrapeApiException {
        rethrow;
      } catch (error) {
        failures.add('$base $error');
      } finally {
        client.close(force: true);
      }
    }
    if (reached) {
      throw ScrapeApiException(
        lastMessage.isEmpty ? 'request failed' : lastMessage,
        lastStatus,
        _reasonFor(lastStatus),
      );
    }
    throw ScrapeApiException(
      'unreachable: ${failures.join('; ')}',
      null,
      failures.any((e) => e.contains('TimeoutException'))
          ? 'timeout'
          : 'unreachable',
    );
  }

  /// One GET returning the parsed answer, or throws.
  ///
  /// The same one-address-after-another walk as [_postJson], for the endpoints
  /// that take their arguments in the query string.
  Future<Map<String, Object?>> _getJson(
    String path, [
    Map<String, String>? query,
  ]) async {
    final failures = <String>[];
    var reached = false;
    var lastStatus = 0;
    var lastMessage = '';
    for (final base in _candidateAddresses()) {
      final client = _clientFor(base);
      try {
        final request = await client
            .getUrl(_uri(base, path, query))
            .timeout(_requestTimeout);
        _setHeaders(request);
        final response = await request.close().timeout(_requestTimeout);
        final status = response.statusCode;
        final text = await response
            .transform(utf8.decoder)
            .join()
            .timeout(_requestTimeout);
        if (status == HttpStatus.ok) {
          final parsed = _decode(text);
          if (parsed == null) {
            reached = true;
            failures.add('$base bad response');
            lastStatus = status;
            lastMessage = 'bad response';
            continue;
          }
          _remember(base);
          return parsed;
        }
        reached = true;
        lastStatus = status;
        lastMessage = _messageOf(text);
        failures.add('$base HTTP $status $lastMessage');
        if (status == HttpStatus.forbidden ||
            status == HttpStatus.unauthorized) {
          throw ScrapeApiException(
            lastMessage.isEmpty ? 'invalid api key' : lastMessage,
            status,
            'forbidden',
          );
        }
      } on ScrapeApiException {
        rethrow;
      } catch (error) {
        failures.add('$base $error');
      } finally {
        client.close(force: true);
      }
    }
    if (reached) {
      throw ScrapeApiException(
        lastMessage.isEmpty ? 'request failed' : lastMessage,
        lastStatus,
        _reasonFor(lastStatus),
      );
    }
    throw ScrapeApiException(
      'unreachable: ${failures.join('; ')}',
      null,
      failures.any((e) => e.contains('TimeoutException'))
          ? 'timeout'
          : 'unreachable',
    );
  }

  /// The lyrics of one candidate, or null when the service has none.
  ///
  /// A track without lyrics is not an error: `hasLyrics` is false and the
  /// service answers with a cache hit of nothing. The text is plain LRC when
  /// `format` is `lrc` - the service already decoded whatever base64 the
  /// upstream used, so the app never has to guess twice.
  Future<String?> fetchLyrics({
    required String source,
    required String sourceId,
  }) async {
    final answer = await _getJson('/api/v1/lyrics', {
      'source': source,
      'sourceId': sourceId,
    });
    final payload = answer['lyrics'] is Map || answer['text'] is String
        ? answer
        : answer['body'] is Map
        ? answer['body'] as Map
        : answer;
    final lyrics = payload['lyrics'];
    if (lyrics is Map) {
      final text = lyrics['text'];
      return text is String && text.trim().isNotEmpty ? text : null;
    }
    final text = payload['text'];
    return text is String && text.trim().isNotEmpty ? text : null;
  }

  static String _reasonFor(int status) {
    if (status == HttpStatus.badRequest) {
      return 'badRequest';
    }
    if (status == HttpStatus.forbidden || status == HttpStatus.unauthorized) {
      return 'forbidden';
    }
    if (status == HttpStatus.notFound) {
      return 'notFound';
    }
    if (status == HttpStatus.tooManyRequests) {
      return 'throttled';
    }
    if (status >= 500) {
      return 'serverError';
    }
    return 'badResponse';
  }

  /// The decoded JSON object of [text], or null when it is not one.
  Map<String, Object?>? _decode(String text) {
    final Object? raw;
    try {
      raw = jsonDecode(text);
    } on FormatException catch (error) {
      _log('not json: $error');
      return null;
    }
    return raw is Map ? raw.cast<String, Object?>() : null;
  }

  /// The sentence the server put in a failure answer: `error.message`, else
  /// `msg`. The 403 answer carries no `error`, only `msg`.
  String _messageOf(String text) {
    final body = _decode(text);
    if (body == null) {
      return '';
    }
    final error = body['error'];
    if (error is Map) {
      final message = _clean(error['message']);
      if (message != null) {
        return message;
      }
    }
    return _clean(body['msg']) ?? '';
  }

  /// The text of one entry of `errors`: an error object, or a bare string.
  String _errorText(Object? raw) {
    if (raw is Map) {
      final message = _clean(raw['message']);
      if (message != null) {
        return message;
      }
      return '${raw['code'] ?? 'error'}';
    }
    return _clean(raw) ?? '';
  }

  ScrapeCandidateHit? _candidate(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final source = '${raw['source'] ?? ''}';
    final sourceId = '${raw['sourceId'] ?? ''}';
    if (source.isEmpty || sourceId.isEmpty) {
      return null;
    }
    return ScrapeCandidateHit(
      source: source,
      sourceId: sourceId,
      key: '${raw['key'] ?? '$source:$sourceId'}',
      title: '${raw['title'] ?? ''}',
      artist: '${raw['artist'] ?? ''}',
      album: '${raw['album'] ?? ''}',
      albumArtist: '${raw['albumArtist'] ?? ''}',
      year: (raw['year'] as num?)?.toInt(),
      track: (raw['track'] as num?)?.toInt(),
      score: (raw['score'] as num?)?.toDouble() ?? 0,
      cover: _cover(raw['cover']),
      hasLyrics: raw['hasLyrics'] as bool? ?? false,
      durationMs: (raw['durationMs'] as num?)?.toInt(),
    );
  }

  ScrapeCoverHit? _cover(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final imageId = _clean(raw['imageId']);
    final url = _clean(raw['url']);
    // The server either names the image or gives the address it was fetched
    // from; a cover object without both is not usable.
    if (imageId == null && url == null) {
      return null;
    }
    return ScrapeCoverHit(
      imageId: imageId ?? '',
      url: url ?? (imageId == null ? '' : '/api/v1/images/$imageId'),
      thumbUrl:
          _clean(raw['thumbUrl']) ??
          (imageId == null ? '' : '/api/v1/images/$imageId?size=300'),
      width: (raw['width'] as num?)?.toInt(),
      height: (raw['height'] as num?)?.toInt(),
      mime: _clean(raw['mime']),
    );
  }

  static String? _clean(Object? value) {
    final text = value?.toString().trim();
    return (text == null || text.isEmpty) ? null : text;
  }
}
