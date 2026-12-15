import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:lain/base/data/ttml_server.dart';

/// One TTML lyric candidate returned by a `lain-ttml-api` server.
class TtmlCandidate {
  const TtmlCandidate({
    required this.source,
    required this.ttmlId,
    required this.title,
    required this.artists,
    required this.album,
    required this.score,
    required this.match,
  });

  /// AMLL source directory (`ncm`, `qq`, `am`, `spotify`).
  final String source;

  /// AMLL TTML file name without the extension.
  final String ttmlId;

  final String title;
  final List<String> artists;
  final String album;
  final double score;

  /// Why the server matched it (`title-exact`, `source-id`, ...).
  final String match;

  String get artistText => artists.join(' / ');

  factory TtmlCandidate.fromJson(Map<String, dynamic> json) {
    final artists = <String>[];
    final rawArtists = json['artists'];
    if (rawArtists is List) {
      for (final value in rawArtists) {
        if (value is String && value.isNotEmpty) {
          artists.add(value);
        }
      }
    }
    return TtmlCandidate(
      source: '${json['source'] ?? ''}',
      ttmlId: '${json['ttmlId'] ?? ''}',
      title: '${json['title'] ?? ''}',
      artists: artists,
      album: '${json['album'] ?? ''}',
      score: (json['score'] as num?)?.toDouble() ?? 0,
      match: '${json['match'] ?? ''}',
    );
  }
}

class TtmlSearchOutcome {
  const TtmlSearchOutcome({required this.items, required this.total});

  final List<TtmlCandidate> items;
  final int total;
}

class TtmlClientException implements Exception {
  const TtmlClientException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Talks to one configured `lain-ttml-api` server.
///
/// The API is small: `/health` to probe, `/api/search` and `/api/resolve` for
/// candidates, and `/api/lyric/{source}/{id}` to fetch the TTML itself. The
/// token scheme matches the comment server, so the settings code is the only
/// shared thing that had to be duplicated.
/// A probe of one address, injectable so the client can be tested without a
/// socket.
typedef TtmlProbeOne = Future<bool> Function(String url);

/// The JSON transport, injectable for the same reason.
typedef TtmlTransport =
    Future<Map<String, dynamic>> Function(
      String baseUrl,
      String path,
      Map<String, String> query,
    );

class TtmlClient {
  TtmlClient(this.server, {TtmlProbeOne? probeOne, TtmlTransport? transport})
    : _probeOneOverride = probeOne,
      _transportOverride = transport;

  final TtmlServer server;
  final TtmlProbeOne? _probeOneOverride;
  final TtmlTransport? _transportOverride;

  /// Called when an address answers, so the app can write it through to its
  /// settings. Assigned by the settings page at startup.
  static void Function(TtmlServer server, String baseUrl)? rememberAddress;

  static const _connectTimeout = Duration(seconds: 3);
  static const _requestTimeout = Duration(seconds: 20);
  static const _probeTimeout = Duration(seconds: 4);

  String? _goodAddress;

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

  Future<bool> _probeOne(String url) async {
    final override = _probeOneOverride;
    if (override != null) {
      final ok = await override(url);
      if (ok) {
        _remember(url);
      }
      return ok;
    }
    final client = _clientFor(url);
    try {
      final request = await client.getUrl(Uri.parse('$url/health')).timeout(
        _probeTimeout,
      );
      final response = await request.close().timeout(_probeTimeout);
      await response.drain<void>();
      if (response.statusCode == 200) {
        _remember(url);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// The address that answers, or null when none does.
  Future<String?> probe() async {
    for (final url in _candidateAddresses()) {
      if (await _probeOne(url)) {
        return url;
      }
    }
    return null;
  }

  /// Searches by title / artist / album.
  Future<TtmlSearchOutcome> search({
    String? title,
    String? artist,
    String? album,
    String? source,
    String? sourceId,
    int limit = 20,
  }) async {
    final params = <String, String>{};
    void put(String key, String? value) {
      final text = value?.trim() ?? '';
      if (text.isNotEmpty) {
        params[key] = text;
      }
    }

    put('title', title);
    put('artist', artist);
    put('album', album);
    put('source', source);
    put('sourceId', sourceId);
    params['limit'] = '$limit';
    if (params.length == 1) {
      throw const TtmlClientException('没有可搜索的歌曲信息');
    }
    final body = await _getJson('/api/search', params);
    final data = body['body'];
    if (data is! Map) {
      throw const TtmlClientException('TTML 服务返回了无法识别的数据');
    }
    final items = <TtmlCandidate>[];
    final rawItems = data['items'];
    if (rawItems is List) {
      for (final raw in rawItems) {
        if (raw is Map) {
          items.add(TtmlCandidate.fromJson(Map<String, dynamic>.from(raw)));
        }
      }
    }
    return TtmlSearchOutcome(
      items: items,
      total: (data['total'] as num?)?.toInt() ?? items.length,
    );
  }

  /// The best match for a song, or null when the server knows nothing.
  ///
  /// Source ids are tried first when provided, because an exact id is much
  /// stronger than a title match; the title/artist search is the fallback for
  /// a song scraped without ids.
  Future<TtmlCandidate?> resolve({
    String? title,
    String? artist,
    String? album,
    Map<String, String> ids = const {},
  }) async {
    for (final entry in ids.entries) {
      final id = entry.value.trim();
      if (id.isEmpty) {
        continue;
      }
      final outcome = await search(source: entry.key, sourceId: id, limit: 1);
      if (outcome.items.isNotEmpty) {
        return outcome.items.first;
      }
    }
    final outcome = await search(
      title: title,
      artist: artist,
      album: album,
      limit: 1,
    );
    return outcome.items.isEmpty ? null : outcome.items.first;
  }

  /// Fetches the raw TTML of [candidate].
  Future<String> fetchTtml(TtmlCandidate candidate) async {
    final body = await _getJson(
      '/api/lyric/${candidate.source}/${candidate.ttmlId}',
      const {},
    );
    final data = body['body'];
    if (data is! Map) {
      throw const TtmlClientException('TTML 服务返回了无法识别的数据');
    }
    final ttml = data['ttml'];
    if (ttml is! String || ttml.trim().isEmpty) {
      throw const TtmlClientException('TTML 内容为空');
    }
    return ttml;
  }

  Future<Map<String, dynamic>> _getJson(
    String path,
    Map<String, String> params,
  ) async {
    Object? lastError;
    for (final baseUrl in _candidateAddresses()) {
      try {
        final result = await _request(baseUrl, path, params);
        _remember(baseUrl);
        return result;
      } on TtmlClientException catch (error) {
        // A refusal or a missing lyric is an answer from a live server; asking
        // another address would only hide it.
        if (error.status == 403 || error.status == 404) {
          throw error;
        }
        lastError = error;
      } catch (error) {
        lastError = error;
      }
    }
    throw TtmlClientException('无法连接 TTML 歌词服务${lastError == null ? '' : '：$lastError'}');
  }

  Future<Map<String, dynamic>> _request(
    String baseUrl,
    String path,
    Map<String, String> params,
  ) async {
    final query = <String, String>{...params};
    final override = _transportOverride;
    if (override != null) {
      return override(baseUrl, path, query);
    }
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final client = _clientFor(baseUrl);
    try {
      final request = await client.getUrl(uri).timeout(_requestTimeout);
      if (server.needsApiKey) {
        request.headers.set('X-API-Key', server.apiKey.trim());
      }
      final response = await request.close().timeout(_requestTimeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_requestTimeout);
      if (response.statusCode != 200) {
        String message = text;
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map && decoded['msg'] is String) {
            message = decoded['msg'] as String;
          }
        } catch (_) {
          // Keep the raw body.
        }
        throw TtmlClientException(message, status: response.statusCode);
      }
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) {
        throw const TtmlClientException('TTML 服务返回了无法识别的数据');
      }
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  void _remember(String url) {
    _goodAddress = url;
    server.lastGoodUrl = url;
    rememberAddress?.call(server, url);
  }
}
