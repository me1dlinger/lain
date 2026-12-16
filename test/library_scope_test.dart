import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/utils/source_type.dart';

void main() {
  group('getLibraryScope', () {
    final originalType = sourceType;
    String? originalServer;

    setUp(() {
      originalServer = config.activeServerId;
    });

    tearDown(() {
      sourceType = originalType;
      config.activeServerId = originalServer;
    });

    test('a local library keeps its own folder', () {
      sourceType = SourceType.local;
      config.activeServerId = 'server-1';
      expect(getLibraryScope(SourceType.local), 'local');
    });

    test('a streamed library is kept per server', () {
      sourceType = SourceType.navidrome;
      config.activeServerId = 'server-1';
      expect(getLibraryScope(SourceType.navidrome), 'navidrome/server-1');
      config.activeServerId = 'a/b 1';
      expect(getLibraryScope(SourceType.navidrome), 'navidrome/a_b_1');
    });

    test('without an active server the folder is not scoped', () {
      sourceType = SourceType.navidrome;
      config.activeServerId = null;
      expect(getLibraryScope(SourceType.navidrome), 'navidrome');
    });
  });
}
