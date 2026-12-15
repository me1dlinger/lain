import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/cover_setting.dart';
import 'package:lain/base/services/cover_client.dart';
import 'package:lain/base/services/cover_service.dart';

void main() {
  late Directory temp;
  late CoverService service;

  CoverServer server({String id = 's1', String scheme = 'https'}) =>
      CoverServer(
        id: id,
        name: 'test',
        scheme: scheme,
        lanHost: '192.168.1.2',
        lanPort: '8387',
        publicHost: 'cover.example.com',
      );

  void useServer(CoverServer value) {
    coverServers
      ..clear()
      ..add(value);
    coverActiveServerIdNotifier.value = value.id;
  }

  File cacheFile() => File('${temp.path}/cover_url_cache.json');

  Future<void> seed(Map<String, Object?> servers) async {
    await cacheFile().writeAsString(
      jsonEncode({'version': 1, 'servers': servers}),
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('cover-cache-');
    service = CoverService(
      filePath: cacheFile().path,
      saveDelay: Duration.zero,
    );
    // The app wires this to the persisted settings; a test only needs the
    // address memory.
    CoverClient.rememberAddress = (server, baseUrl) {
      server.lastGoodUrl = baseUrl;
    };
  });

  tearDown(() async {
    CoverClient.rememberAddress = null;
    await service.flush();
    coverActiveServerIdNotifier.value = null;
    coverServers.clear();
    await temp.delete(recursive: true);
  });

  test('keys normalise like the service does', () {
    expect(
      CoverService.keyFor('  Beni ', 'My Love'),
      CoverService.keyFor('beni', 'my love'),
    );
    expect(
      CoverService.keyFor('A\u200BB', 'X   Y'),
      CoverService.keyFor('AB', 'X Y'),
    );
    expect(CoverService.keyFor('Ａ', 'Ｂ'), isNot(CoverService.keyFor('A', 'B')));
  });

  test('a stored URL is returned without asking the server', () async {
    useServer(server());
    await seed({
      's1': {
        CoverService.keyFor('Artist', 'Album'): {
          'u': 'http://192.168.1.2:8387/covers/abc.jpg?size=512',
          't': DateTime.now().millisecondsSinceEpoch,
        },
      },
    });
    await service.ensureLoaded();

    expect(service.cachedUrlFor('Artist', 'Album'), '/covers/abc.jpg?size=512');
    expect(
      service.carUrlFor('Artist', 'Album'),
      'https://cover.example.com/covers/abc.jpg?size=512',
    );
    // A cache hit never reaches the network: a resolve must answer with the
    // stored URL even though no server answers.
    expect(
      await service.resolve(artist: 'Artist', album: 'Album'),
      '/covers/abc.jpg?size=512',
    );
  });

  test('entries belong to the server that resolved them', () async {
    useServer(server());
    await seed({
      's1': {
        CoverService.keyFor('Artist', 'Album'): {
          'u': 'http://192.168.1.2:8387/covers/abc.jpg',
          't': DateTime.now().millisecondsSinceEpoch,
        },
      },
    });
    await service.ensureLoaded();
    expect(service.cachedUrlFor('Artist', 'Album'), isNotNull);

    useServer(server(id: 's2'));
    expect(service.cachedUrlFor('Artist', 'Album'), isNull);
  });

  test('stale entries are ignored', () async {
    useServer(server());
    await seed({
      's1': {
        CoverService.keyFor('Artist', 'Album'): {
          'u': 'http://192.168.1.2:8387/covers/abc.jpg',
          't': DateTime.now()
              .subtract(const Duration(days: 40))
              .millisecondsSinceEpoch,
        },
      },
    });
    await service.ensureLoaded();
    expect(service.cachedUrlFor('Artist', 'Album'), isNull);
  });

  test('a resolved URL survives a restart', () async {
    useServer(server());
    await service.ensureLoaded();
    service.rememberForTesting(
      'Artist',
      'Album',
      'http://192.168.1.2:8387/covers/abc.jpg',
    );
    await service.flush();
    expect(cacheFile().existsSync(), isTrue);

    final reopened = CoverService(
      filePath: cacheFile().path,
      saveDelay: Duration.zero,
    );
    await reopened.ensureLoaded();
    expect(reopened.cachedUrlFor('Artist', 'Album'), '/covers/abc.jpg');
    // The stored value never carries a host: the public address is joined on
    // when a car asks, so what was remembered at home works away.
    expect(
      reopened.carUrlFor('Artist', 'Album'),
      'https://cover.example.com/covers/abc.jpg',
    );
    await reopened.flush();
  });

  test('a remembered URL the server lost is uploaded again', () async {
    final paths = <String>[];
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      paths.add(request.uri.path);
      final response = request.response;
      if (request.uri.path == '/api/v1/covers/lookup') {
        response.statusCode = HttpStatus.notFound;
      } else if (request.uri.path == '/api/v1/covers') {
        await request.drain<void>();
        response.statusCode = HttpStatus.created;
        response.write(
          jsonEncode({
            'ok': true,
            'hash': 'newhash',
            'url': 'http://127.0.0.1:${http.port}/covers/newhash.jpg?size=512',
          }),
        );
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });
    useServer(
      CoverServer(
        id: 's1',
        name: 'local',
        scheme: 'http',
        lanHost: '127.0.0.1',
        lanPort: '${http.port}',
        publicHost: 'cover.example.com',
      ),
    );
    await seed({
      's1': {
        CoverService.keyFor('Artist', 'Album'): {
          'u': '/covers/old.jpg?size=512',
          't': DateTime.now().millisecondsSinceEpoch,
        },
      },
    });
    await service.ensureLoaded();
    expect(service.cachedUrlFor('Artist', 'Album'), '/covers/old.jpg?size=512');

    final path = await service.revalidate(
      artist: 'Artist',
      album: 'Album',
      bytes: () async => <int>[
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        0,
        0x10,
        0,
        0,
        0,
        0,
        0,
        0,
      ],
    );

    expect(path, '/covers/newhash.jpg?size=512');
    expect(service.cachedUrlFor('Artist', 'Album'), path);
    expect(paths, containsAll(['/api/v1/covers/lookup', '/api/v1/covers']));
  });
}
