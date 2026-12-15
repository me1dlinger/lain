import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/data/cover_server.dart';
import 'package:lain/base/data/cover_setting.dart';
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
  });

  tearDown(() async {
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
}
