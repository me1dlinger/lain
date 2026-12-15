import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lain/base/data/cover_server.dart';

/// Prints a diagnostic for this file.
///
/// A local function rather than the app logger on purpose: the app's logger
/// reaches the Flutter runtime, and keeping this library free of it makes the
/// client checkable from a bare `dart run` probe.
void _log(String message) => stderr.writeln('[cover] $message');

/// A failure with a reason the UI can turn into a sentence.
class CoverClientException implements Exception {
  /// One of `unreachable`, `forbidden`, `tooLarge`, `badResponse`.
  final String message;

  /// The HTTP status behind it, when there was one.
  final int? status;

  const CoverClientException(this.message, {this.status});

  @override
  String toString() => status == null
      ? 'CoverClientException($message)'
      : 'CoverClientException($message, status: $status)';
}

/// Talks to one cover server.
///
/// The endpoints are the lain-cover-api ones: `GET /api/v1/health` is a public
/// liveness probe, `GET /api/v1/covers/lookup` asks for an album's cover by
/// artist plus album, `POST /api/v1/covers` stores one when the service lacks
/// it, and `GET /covers/<hash>.jpg` reads the image back.
///
/// A URL the server returns carries the host that was asked. That is fine for
/// the phone itself but not for another device; [carUrlFor] rewrites such a
/// URL onto the configured public address.
class CoverClient {
  final CoverServer server;

  CoverClient(this.server);

  /// The address that answered the last request, so a subsequent one goes
  /// straight to it.
  String? _goodAddress;

  /// Called when an address answers, so the app can write it through to its
  /// settings and the next run asks that address first.
  ///
  /// A hook rather than a direct call: the settings layer holds the write,
  /// but it also pulls in the Flutter UI toolkit, and this client has to stay
  /// runnable under a bare `dart run`.
  static void Function(CoverServer server, String baseUrl)? rememberAddress;

  /// Timeout for connecting to one address. A dead address usually hangs
  /// rather than refusing, and every address in front of the working one adds
  /// this to the wait, so it stays short; the request itself gets
  /// [_requestTimeout].
  static const _connectTimeout = Duration(seconds: 3);

  /// Timeout for the whole request against one address. An upload has to send
  /// up to 5 MiB and the server re-encodes thumbnails, so this is generous
  /// where the connect timeout is not.
  static const _requestTimeout = Duration(seconds: 30);

  /// A probe only has to prove the address is alive, and an unreachable one
  /// usually fails fast, so it does not wait as long as a real request.
  static const _probeTimeout = Duration(seconds: 3);

  /// Timeout for pulling an image over `/covers/*`, which is a plain file
  /// read but may be a large original.
  static const _imageTimeout = Duration(seconds: 30);

  /// A client for one address, carrying the certificate rule that address
  /// needs.
  HttpClient _clientFor(String url) {
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    // Only an https address can present a certificate; a plain http one would
    // never call the callback in the first place.
    if (url.trim().startsWith('https://')) {
      final ignoreCert = server.isLan(url)
          ? server.ignoreLanCert
          : server.ignorePublicCert;
      if (ignoreCert) {
        client.badCertificateCallback = (cert, host, port) => true;
      }
    }
    return client;
  }

  /// Addresses to try, in order: the one already answering this client, the
  /// one that answered last time, the LAN one, then the public one.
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

  /// Records that [base] answered, so the next request asks it first.
  void _remember(String base) {
    server.lastGoodUrl = base;
    _goodAddress = base;
    CoverClient.rememberAddress?.call(server, base);
  }

  /// Builds a target URI from a base address and an API path.
  Uri _uri(String base, String path, [Map<String, String>? params]) {
    final target = Uri.parse(base);
    final prefix = target.path;
    return target.replace(
      path: prefix == '/' || prefix.isEmpty ? path : '$prefix$path',
      queryParameters: params,
    );
  }

  void _setApiKey(HttpClientRequest request) {
    if (server.needsApiKey) {
      request.headers.set('X-API-Key', server.apiKey.trim());
    }
  }

  /// Probes the configured addresses and keeps the first that answers.
  ///
  /// `/api/v1/health` is public and answers 200 with `{ok:true}` once the
  /// service is up, so any 200 proves both reachability and that the address
  /// really belongs to a cover service.
  Future<bool> ping() async {
    for (final base in _candidateAddresses()) {
      final client = _clientFor(base);
      try {
        final request = await client
            .getUrl(_uri(base, '/api/v1/health'))
            .timeout(_probeTimeout);
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close().timeout(_probeTimeout);
        final status = response.statusCode;
        await response.drain<void>();
        if (status == HttpStatus.ok) {
          _remember(base);
          return true;
        }
        _log('health answered $status from $base');
      } catch (error) {
        _log('ping failed: $base $error');
      } finally {
        client.close(force: true);
      }
    }
    return false;
  }

  /// The URL of the cover stored for [artist] plus [album], or null when the
  /// service has none.
  ///
  /// A miss is a definitive answer (404 `hit:false`), so it does not fall
  /// through to the next address: every address answers from the same store.
  /// A key the service refuses throws `forbidden`; nothing answering at all
  /// throws `unreachable`.
  Future<String?> lookupUrl({
    required String artist,
    required String album,
    int size = 512,
  }) async {
    final params = <String, String>{
      'artist': artist,
      'album': album,
      'size': '$size',
    };
    final candidates = _candidateAddresses();
    if (candidates.isEmpty) {
      throw const CoverClientException('unreachable');
    }
    final failures = <String>[];
    for (final base in candidates) {
      final outcome = await _lookupFrom(base, params, failures);
      if (outcome.reached) {
        _remember(base);
        // A reached address answered the question: either the URL, or a
        // definitive "no such cover".
        return outcome.hit ? outcome.url : null;
      }
    }
    throw const CoverClientException('unreachable');
  }

  /// The cover URL from one address. A null URL with `reached` set means the
  /// address answered but this is not a normal answer, so the caller tries the
  /// next one; the reason is appended to [failures].
  Future<_LookupOutcome> _lookupFrom(
    String base,
    Map<String, String> params,
    List<String> failures,
  ) async {
    final client = _clientFor(base);
    try {
      final request = await client
          .getUrl(_uri(base, '/api/v1/covers/lookup', params))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      _setApiKey(request);
      final response = await request.close().timeout(_requestTimeout);
      final status = response.statusCode;
      final body = await _readText(response);
      if (status == HttpStatus.ok) {
        final envelope = _decodeObject(body);
        if (envelope == null || envelope['ok'] != true) {
          _log('lookup answered an unexpected body from $base');
          failures.add('$base bad envelope');
          return const _LookupOutcome(reached: true);
        }
        if (envelope['hit'] != true) {
          return const _LookupOutcome(reached: true, hit: false);
        }
        final url = _stringOf(envelope['url']);
        if (url == null) {
          _log('lookup hit without a url from $base');
          failures.add('$base hit without url');
          return const _LookupOutcome(reached: true);
        }
        return _LookupOutcome(url: url, reached: true, hit: true);
      }
      if (status == HttpStatus.forbidden || status == HttpStatus.unauthorized) {
        throw CoverClientException('forbidden', status: status);
      }
      if (status == HttpStatus.notFound) {
        // 404 is this API's miss answer, so it is final rather than a reason
        // to ask the other address the same question.
        return const _LookupOutcome(reached: true, hit: false);
      }
      _log('unexpected status $status from $base');
      failures.add('$base HTTP $status');
      return const _LookupOutcome(reached: true);
    } on CoverClientException {
      rethrow;
    } catch (error) {
      _log('lookup failed: $base $error');
      failures.add('$base $error');
      return const _LookupOutcome(reached: false);
    } finally {
      client.close(force: true);
    }
  }

  /// Uploads [bytes] as the cover for [artist] plus [album], returning the URL
  /// the service answers with.
  ///
  /// The body is the raw image, not multipart; [contentType] must be one of
  /// `image/jpeg`, `image/png` or `image/webp`. The write is idempotent: an
  /// existing cover is not replaced unless [force] is set, and the answer
  /// still carries its URL (201 for a new cover, 200 for the existing one).
  ///
  /// A refusal throws `forbidden`, an oversized body throws `tooLarge`; other
  /// failures are aggregated over the addresses as with [lookupUrl].
  Future<String?> upload({
    required String artist,
    required String album,
    required List<int> bytes,
    required String contentType,
    bool force = false,
    int size = 512,
  }) async {
    final params = <String, String>{
      'artist': artist,
      'album': album,
      'size': '$size',
      if (force) 'force': '1',
    };
    final candidates = _candidateAddresses();
    if (candidates.isEmpty) {
      throw const CoverClientException('unreachable');
    }
    var answered = false;
    final failures = <String>[];
    for (final base in candidates) {
      final outcome = await _uploadTo(
        base,
        params,
        bytes,
        contentType,
        failures,
      );
      if (outcome.url != null) {
        _remember(base);
        return outcome.url;
      }
      answered = answered || outcome.reached;
    }
    if (answered) {
      throw const CoverClientException('badResponse');
    }
    throw const CoverClientException('unreachable');
  }

  /// The cover URL from one upload, or an outcome without one when that
  /// address produced nothing usable (the caller then tries the next one).
  Future<_UploadOutcome> _uploadTo(
    String base,
    Map<String, String> params,
    List<int> bytes,
    String contentType,
    List<String> failures,
  ) async {
    final client = _clientFor(base);
    try {
      final request = await client
          .postUrl(_uri(base, '/api/v1/covers', params))
          .timeout(_requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.contentTypeHeader, contentType);
      request.headers.contentLength = bytes.length;
      _setApiKey(request);
      request.add(bytes);
      final response = await request.close().timeout(_requestTimeout);
      final status = response.statusCode;
      final body = await _readText(response);
      if (status == HttpStatus.ok || status == HttpStatus.created) {
        final envelope = _decodeObject(body);
        final url = envelope == null ? null : _stringOf(envelope['url']);
        if (url == null) {
          _log('upload answered without a url from $base');
          failures.add('$base upload without url');
          return const _UploadOutcome(reached: true);
        }
        return _UploadOutcome(url: url, reached: true);
      }
      if (status == HttpStatus.forbidden || status == HttpStatus.unauthorized) {
        throw CoverClientException('forbidden', status: status);
      }
      if (status == HttpStatus.requestEntityTooLarge) {
        throw CoverClientException('tooLarge', status: status);
      }
      _log('unexpected upload status $status from $base');
      failures.add('$base HTTP $status');
      return const _UploadOutcome(reached: true);
    } on CoverClientException {
      rethrow;
    } catch (error) {
      _log('upload failed: $base $error');
      failures.add('$base $error');
      return const _UploadOutcome(reached: false);
    } finally {
      client.close(force: true);
    }
  }

  /// The bytes behind an absolute cover [url], for turning a stream source's
  /// cover into an upload. Null when the address does not answer with an image.
  ///
  /// `/covers/*` is public on the service, so no key is attached; the address
  /// itself still decides the certificate rule.
  Future<List<int>?> fetchImage(String url) async {
    final target = Uri.tryParse(url.trim());
    if (target == null || !target.hasScheme || target.host.isEmpty) {
      return null;
    }
    final client = _clientFor(target.toString());
    try {
      final request = await client.getUrl(target).timeout(_requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'image/*');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        _log('image answered ${response.statusCode} from $url');
        await response.drain<void>();
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await response.forEach(builder.add).timeout(_imageTimeout);
      return builder.takeBytes();
    } catch (error) {
      _log('image fetch failed: $url $error');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// The same cover [url] rewritten onto the server's public address, so
  /// another device - the car - can fetch it.
  ///
  /// The server builds the URL it answers with from the host that was asked,
  /// so a URL obtained over the LAN points at a LAN address the car cannot
  /// reach. Only the path and the query (which carries the size) are kept; the
  /// scheme, host and port come from the configured public address. Null when
  /// no public address is configured, because the LAN one is not handed out.
  String? carUrlFor(String url) {
    final origin = server.publicOrigin;
    if (origin == null) {
      return null;
    }
    final target = Uri.tryParse(url.trim());
    if (target == null || target.host.isEmpty) {
      return null;
    }
    final base = Uri.parse(origin);
    return base
        .replace(
          path: target.path.isEmpty ? '/' : target.path,
          query: target.hasQuery ? target.query : null,
        )
        .toString();
  }

  /// The whole text of a response, decoded as UTF-8.
  Future<String> _readText(HttpClientResponse response) =>
      response.transform(utf8.decoder).join();

  /// The JSON object of a response body, or null when it is not one.
  Map<String, Object?>? _decodeObject(String body) {
    final Object? raw;
    try {
      raw = jsonDecode(body);
    } on FormatException catch (error) {
      _log('not json: $error');
      return null;
    }
    if (raw is! Map) {
      return null;
    }
    return raw.cast<String, Object?>();
  }

  /// A trimmed, non-empty string, or null.
  String? _stringOf(Object? raw) {
    final value = raw == null ? '' : '$raw'.trim();
    return value.isEmpty ? null : value;
  }
}

/// What one lookup produced: the URL when the service has the cover, whether
/// it has it at all, and whether the address answered in the first place.
class _LookupOutcome {
  final String? url;
  final bool reached;
  final bool hit;

  const _LookupOutcome({this.url, required this.reached, this.hit = false});
}

/// What one upload produced: the URL the service answered with, when it gave
/// one, and whether the address answered at all.
class _UploadOutcome {
  final String? url;
  final bool reached;

  const _UploadOutcome({this.url, required this.reached});
}
