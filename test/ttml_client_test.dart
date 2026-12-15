import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/ttml_server.dart';
import 'package:lain/base/services/ttml_client.dart';

void main() {
  late TtmlServer ttmlServer;
  late List<(String, String, Map<String, String>)> calls;
  late Map<String, dynamic> Function(String path) respond;

  TtmlClient client({bool reachable = true}) => TtmlClient(
    ttmlServer,
    probeOne: (url) async => reachable,
    transport: (baseUrl, path, query) async {
      calls.add((baseUrl, path, query));
      return respond(path);
    },
  );

  setUp(() {
    ttmlServer = TtmlServer(
      id: 'test',
      name: 'test',
      lanHost: '127.0.0.1',
      lanPort: '8383',
    );
    calls = [];
    respond = (path) {
      if (path == '/api/search') {
        return {
          'code': 200,
          'msg': 'success',
          'body': {
            'total': 1,
            'items': [
              {
                'source': 'ncm',
                'ttmlId': '42',
                'title': 'かくれんぼ',
                'artists': ['RUQOA'],
                'album': 'single',
                'score': 120,
                'match': 'title-exact',
              },
            ],
          },
        };
      }
      if (path == '/api/lyric/ncm/42') {
        return {
          'code': 200,
          'msg': 'success',
          'body': {'ttml': '<tt>lyrics</tt>'},
        };
      }
      throw const TtmlClientException('not found', status: 404);
    };
  });

  test('probe finds the configured address', () async {
    expect(await client().probe(), 'http://127.0.0.1:8383');
    expect(ttmlServer.lastGoodUrl, isNotNull);
    expect(await client(reachable: false).probe(), isNull);
  });

  test('search parses candidates and sends the query', () async {
    final outcome = await client().search(
      title: 'かくれんぼ',
      artist: 'RUQOA',
      album: 'single',
    );
    expect(outcome.total, 1);
    expect(outcome.items.single.ttmlId, '42');
    expect(outcome.items.single.artists, ['RUQOA']);
    final query = calls.single.$3;
    expect(query['title'], 'かくれんぼ');
    expect(query['artist'], 'RUQOA');
    expect(query['limit'], '20');
  });

  test('fetchTtml returns the lyric text', () async {
    final ttml = await client().fetchTtml(
      const TtmlCandidate(
        source: 'ncm',
        ttmlId: '42',
        title: 'かくれんぼ',
        artists: [],
        album: '',
        score: 1,
        match: 'title-exact',
      ),
    );
    expect(ttml, '<tt>lyrics</tt>');
    expect(calls.single.$2, '/api/lyric/ncm/42');
  });

  test('resolve uses an exact source id before the title search', () async {
    final candidate = await client().resolve(
      title: 'かくれんぼ',
      ids: {'ncm': '42'},
    );
    expect(candidate?.ttmlId, '42');
    expect(calls.first.$3['source'], 'ncm');
    expect(calls.first.$3['sourceId'], '42');
  });

  test('an API key never appears in the query string', () async {
    ttmlServer.apiKey = 'key';
    expect(ttmlServer.needsApiKey, isTrue);
    await client().search(title: 'かくれんぼ');
    // The key travels in the X-API-Key header (set by the request builder);
    // the legacy token query parameter is gone with the credentials.
    expect(calls.single.$3, isNot(contains('token')));
    expect(calls.single.$3, isNot(contains('apiKey')));
  });

  test('a server error is a client exception with its status', () async {
    respond = (path) => throw const TtmlClientException('nope', status: 403);
    expect(
      () => client().search(title: 'x'),
      throwsA(
        isA<TtmlClientException>().having((e) => e.status, 'status', 403),
      ),
    );
  });
}
