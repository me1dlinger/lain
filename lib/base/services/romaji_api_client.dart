import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lain/base/data/romaji_server.dart';

/// A failure with enough classification for the caller to decide.
///
/// [status] is the HTTP status when the server answered, null when it did not
/// (nothing listening, DNS failure, timeout). [reason] is a stable machine
/// label: `unreachable`, `timeout`, `forbidden`, `throttled`, `badRequest`,
/// `engineUnavailable`, `engineTimeout`, `engineMismatch`, `serverError`,
/// `badResponse`.
class RomajiApiException implements Exception {
  final String message;
  final int? status;
  final String? reason;

  const RomajiApiException(this.message, [this.status, this.reason]);

  /// Nothing answered at any of the server's addresses.
  bool get isUnreachable => reason == 'unreachable' || reason == 'timeout';

  @override
  String toString() => [
    'RomajiApiException',
    if (reason != null) reason,
    if (status != null) 'HTTP $status',
    message,
  ].join(': ');
}

/// Prints a diagnostic for this file. A local function rather than the app
/// logger so this library stays runnable under a bare `dart run`.
void _log(String message) => stderr.writeln('[romaji-api] $message');

/// Talks to one lain-romaji-api server.
///
/// The endpoints used here are `GET /health` (public, bare object) and
/// `POST /api/v1/romaji/convert`, which converts one song: the server looks its
/// cache up by `cacheKey`, tokenises what is missing and answers one entry per
/// line. Every request carries the server's `X-API-Key`.
class RomajiApiClient {
  final RomajiServer server;

  RomajiApiClient(this.server);

  /// The address that answered the last request, so a subsequent one goes
  /// straight to it.
  String? _goodAddress;

  /// Called when an address answers, so the app can write it through to its
  /// settings and the next run asks that address first.
  static void Function(RomajiServer server, String baseUrl)? rememberAddress;

  static const _connectTimeout = Duration(seconds: 3);

  /// A conversion of a cold song tokenises every line, so it is allowed to
  /// take longer than a lookup; the server's own limit is 120 requests/minute.
  static const _requestTimeout = Duration(seconds: 30);

  static const _probeTimeout = Duration(seconds: 3);

  HttpClient _clientFor(String url) {
    final client = HttpClient()..connectionTimeout = _connectTimeout;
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
    add(server.lastGoodUrl);
    add(server.lanUrl);
    add(server.publicUrl);
    return result;
  }

  /// Joins [path] onto [base]'s own path, so a server mounted under a prefix
  /// (`https://host/romaji`) keeps it.
  Uri _uri(String base, String path, [Map<String, String>? query]) {
    final target = Uri.parse(base.trim());
    final prefix = target.path;
    final joined = (prefix.isEmpty || prefix == '/') ? path : '$prefix$path';
    return target.replace(path: joined, queryParameters: query);
  }

  void _setHeaders(HttpClientRequest request) {
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (server.needsApiKey) {
      request.headers.set('X-API-Key', server.apiKey.trim());
    }
  }

  void _remember(String base) {
    server.lastGoodUrl = base;
    RomajiApiClient.rememberAddress?.call(server, base);
    _goodAddress = base;
  }

  /// Whether any configured address answers the public health check.
  ///
  /// `/health` needs no key. A 200 alone is not enough: the dictionary loads in
  /// the background and the server answers 503 until it is ready, so only an
  /// explicit `ok: true` counts.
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
      if (body == null) {
        return false;
      }
      return body['ok'] == true || '${body['status'] ?? ''}'.trim() == 'ok';
    } catch (error) {
      _log('ping failed: $base $error');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Converts one song, one entry per line.
  ///
  /// [lines] are the lyric texts; [tokenTexts] is indexed like [lines] and
  /// carries the per-word texts of word-timed lines. [cacheKey] is the key the
  /// app computes with the same formula the server uses, so a song converted
  /// before is answered without tokenising again.
  ///
  /// Entries are the romaji of that line, or null when the line has nothing to
  /// convert. Throws [RomajiApiException] when no address answered, the key was
  /// refused, the server throttled the request, or the engine is unavailable -
  /// the caller then shows no romaji rather than computing it locally.
  Future<List<String?>> convert({
    required List<String> lines,
    String? cacheKey,
    String? songId,
    String songInfo = '',
    bool preferJapanese = false,
    List<List<String>> tokenTexts = const [],
  }) async {
    if (lines.isEmpty) {
      return const [];
    }
    final answer = await _postJson('/api/v1/romaji/convert', {
      if (cacheKey != null && cacheKey.isNotEmpty) 'cacheKey': cacheKey,
      if (songId != null && songId.isNotEmpty) 'songId': songId,
      if (songInfo.isNotEmpty) 'songInfo': songInfo,
      'preferJapanese': preferJapanese,
      'lines': [
        for (var i = 0; i < lines.length; i++)
          {
            'text': lines[i],
            if (i < tokenTexts.length && tokenTexts[i].isNotEmpty)
              'tokens': tokenTexts[i],
          },
      ],
      'options': const {'includeWords': false, 'store': true},
    });
    final payload = answer['body'] is Map ? answer['body'] as Map : answer;
    final rawLines = payload['lines'];
    if (rawLines is! List) {
      throw const RomajiApiException(
        'missing lines in the answer',
        null,
        'badResponse',
      );
    }
    final result = List<String?>.filled(lines.length, null);
    for (var i = 0; i < rawLines.length && i < lines.length; i++) {
      final value = rawLines[i];
      if (value is String) {
        result[i] = value.trim().isEmpty ? null : value;
      } else if (value is Map) {
        final text = value['text'];
        if (text is String && text.trim().isNotEmpty) {
          result[i] = text;
        }
      }
    }
    return result;
  }

  /// One POST returning the parsed answer, or throws. Tries the addresses in
  /// turn; a refused key is final because every address reaches the same key.
  Future<Map<String, Object?>> _postJson(String path, Object? body) async {
    final failures = <String>[];
    var reached = false;
    var lastStatus = 0;
    var lastMessage = '';
    var lastReason = 'badResponse';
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
            lastReason = 'badResponse';
            continue;
          }
          _remember(base);
          return parsed;
        }
        reached = true;
        lastStatus = status;
        lastMessage = _messageOf(text);
        lastReason = _reasonFor(status, text);
        failures.add('$base HTTP $status $lastMessage');
        if (status == HttpStatus.forbidden ||
            status == HttpStatus.unauthorized) {
          throw RomajiApiException(
            lastMessage.isEmpty ? 'invalid api key' : lastMessage,
            status,
            'forbidden',
          );
        }
      } on RomajiApiException {
        rethrow;
      } catch (error) {
        failures.add('$base $error');
      } finally {
        client.close(force: true);
      }
    }
    if (reached) {
      throw RomajiApiException(
        lastMessage.isEmpty ? 'request failed' : lastMessage,
        lastStatus,
        lastReason,
      );
    }
    throw RomajiApiException(
      'unreachable: ${failures.join('; ')}',
      null,
      failures.any((e) => e.contains('TimeoutException'))
          ? 'timeout'
          : 'unreachable',
    );
  }

  /// The engine error code of a failure answer, when the body carries one.
  static String _errorCode(String text) {
    final body = _decode(text);
    if (body == null) {
      return '';
    }
    final error = body['error'];
    if (error is Map) {
      return '${error['code'] ?? ''}';
    }
    return '';
  }

  static String _reasonFor(int status, String text) {
    final code = _errorCode(text);
    if (code == 'queue_full' || code == 'rate_limited') {
      return 'throttled';
    }
    if (code == 'engine_timeout') {
      return 'engineTimeout';
    }
    if (code == 'engine_unavailable') {
      return 'engineUnavailable';
    }
    if (code == 'engine_version_mismatch') {
      return 'engineMismatch';
    }
    if (status == HttpStatus.badRequest) {
      return 'badRequest';
    }
    if (status == HttpStatus.forbidden || status == HttpStatus.unauthorized) {
      return 'forbidden';
    }
    if (status == HttpStatus.conflict) {
      return 'engineMismatch';
    }
    if (status == HttpStatus.tooManyRequests) {
      return 'throttled';
    }
    if (status == HttpStatus.gatewayTimeout) {
      return 'engineTimeout';
    }
    if (status == HttpStatus.serviceUnavailable) {
      return 'engineUnavailable';
    }
    if (status >= 500) {
      return 'serverError';
    }
    return 'badResponse';
  }

  /// The decoded JSON object of [text], or null when it is not one.
  static Map<String, Object?>? _decode(String text) {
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
  /// `msg` (the 403 console envelope carries only `msg`).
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

  static String? _clean(Object? raw) {
    if (raw is! String) {
      return null;
    }
    final value = raw.trim();
    return value.isEmpty ? null : value;
  }
}
