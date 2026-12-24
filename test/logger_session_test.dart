import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/logger.dart';

void main() {
  late Directory support;

  setUpAll(() {
    // `appSupportDir` is a late final: one isolate can only point it at one
    // directory, so each test starts from an empty logs folder instead.
    support = Directory.systemTemp.createTempSync('lain_logger');
    appSupportDir = support;
  });

  tearDownAll(() {
    try {
      support.deleteSync(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    final logs = Directory('${support.path}/logs');
    if (logs.existsSync()) {
      logs.deleteSync(recursive: true);
    }
  });

  test('a restart carries the previous session tail into the viewer', () async {
    await logger.init();
    logger.output('[media] publish id=1 kind=track');
    logger.output('[error] Something broke before the crash');

    await logger.init();

    expect(
      logger.logContent,
      contains('[error] Something broke before the crash'),
    );
    expect(logger.logContent, contains('上次会话'));
    expect(logger.logContent, contains('本次会话'));
    expect(logger.logContent, contains('可能闪退'));
  });

  test('a second launch in the same second does not overwrite the first log',
      () async {
    await logger.init();
    logger.output('first run line');

    await logger.init();
    logger.output('second run line');

    final files = Directory('${support.path}/logs')
        .listSync()
        .whereType<File>()
        .toList();
    expect(files.length, 2);
    final contents = files.map((file) => file.readAsStringSync()).join('\n');
    expect(contents, contains('first run line'));
    expect(contents, contains('second run line'));
  });

  test('a clean exit is not flagged as a crash', () async {
    await logger.init();
    logger.output('playing');
    logger.markCleanExit();

    await logger.init();
    expect(logger.logContent, isNot(contains('可能闪退')));
    expect(logger.logContent, contains('playing'));
  });
}
