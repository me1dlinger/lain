import 'dart:io';
import 'dart:typed_data';
import 'package:lain/base/app.dart';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart';

final logger = Logger();

class Logger {
  late File _file;

  String _logContent = '';

  String get logContent => _logContent;

  /// How much of the previous run is carried into the new session. Every line
  /// is written (and flushed) as it happens, so a native crash still leaves a
  /// usable file; carrying its tail into memory is what makes those last lines
  /// visible in the in-app log viewer after the app restarts.
  static const int _carriedLines = 2000;
  static const int _carriedMaxBytes = 64 * 1024;

  /// Old session files are kept so a crash can be diagnosed later; the oldest
  /// ones are dropped beyond this.
  static const int _keepLogFiles = 30;

  /// The tail of this session, newest last, for callers that only need the
  /// most recent lines.
  static const int _recentLimit = 200;
  final List<String> _recent = <String>[];

  List<String> get recentLines => List.unmodifiable(_recent);

  String _formatForFileName(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');

    return '${t.year}_'
        '${two(t.month)}_'
        '${two(t.day)}_'
        '${two(t.hour)}_'
        '${two(t.minute)}_'
        '${two(t.second)}';
  }

  Future<void> init() async {
    final dir = Directory('${appSupportDir.path}/logs');
    dir.createSync(recursive: true);

    final time = _formatForFileName(DateTime.now());
    _file = _uniqueLogFile(dir, time);

    final carried = _carryPreviousSession(dir);
    if (carried.isNotEmpty) {
      _logContent = carried;
      _file.writeAsStringSync(carried, flush: true);
    }
    output('App init');
    _pruneOldLogs(dir);
  }

  /// The timestamped name can collide when the app is restarted within the same
  /// second, which is exactly what happens after a crash: never overwrite the
  /// file a report may be needed from.
  File _uniqueLogFile(Directory dir, String stamp) {
    var candidate = File('${dir.path}/$stamp.txt');
    var index = 2;
    while (candidate.existsSync()) {
      candidate = File('${dir.path}/${stamp}_$index.txt');
      index++;
    }
    candidate.createSync(recursive: true);
    return candidate;
  }

  /// The tail of the newest file that is not this session's, wrapped in a
  /// divider that names it. Empty when this is the first run or nothing could
  /// be read.
  String _carryPreviousSession(Directory dir) {
    final files = dir
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.txt'))
        .where((file) => file.path != _file.path)
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) {
      return '';
    }
    final previous = files.last;
    final tail = _tailOf(previous);
    if (tail.isEmpty) {
      return '';
    }
    final name = basenameWithoutExtension(previous.path);
    final endedCleanly = tail.contains('[exit]');
    return '──── 上次会话（$name）的末尾 ────\n'
        '${endedCleanly ? '' : '⚠ 上次会话没有[exit]标记，可能闪退或被系统杀掉；下面是它最后的日志。\n'}'
        '$tail'
        '──── 本次会话 ────\n';
  }

  /// Reads at most [_carriedMaxBytes] from the end of [file], dropping the
  /// first partial line, then keeps at most [_carriedLines] lines.
  String _tailOf(File file) {
    try {
      final raf = file.openSync();
      final Uint8List bytes;
      final int start;
      try {
        final length = raf.lengthSync();
        start = length > _carriedMaxBytes ? length - _carriedMaxBytes : 0;
        raf.setPositionSync(start);
        bytes = raf.readSync(length - start);
      } finally {
        raf.closeSync();
      }
      var text = String.fromCharCodes(bytes);
      if (start > 0) {
        final newline = text.indexOf('\n');
        text = newline >= 0 ? text.substring(newline + 1) : '';
      }
      final lines = text.split('\n');
      if (lines.length > _carriedLines) {
        text = lines.sublist(lines.length - _carriedLines).join('\n');
      }
      return text.trimRight();
    } catch (e) {
      debugPrint('[logger] cannot read ${file.path}: $e');
      return '';
    }
  }

  void _pruneOldLogs(Directory dir) {
    try {
      final files = dir
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.txt'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      while (files.length > _keepLogFiles) {
        final oldest = files.removeAt(0);
        if (oldest.path == _file.path) {
          continue;
        }
        oldest.deleteSync();
      }
    } catch (e) {
      debugPrint('[logger] cannot prune logs: $e');
    }
  }

  void output(String msg) {
    final time = DateTime.now().toIso8601String();
    final content = '[$time] $msg\n';
    _logContent += content;
    _recent.add(content.trimRight());
    if (_recent.length > _recentLimit) {
      _recent.removeAt(0);
    }
    _file.writeAsStringSync(content, mode: FileMode.append, flush: true);
  }

  /// Written from the lifecycle observer so the next launch can tell a clean
  /// shutdown from a crash. Best effort: a killed process never gets here.
  void markCleanExit() {
    output('[exit] app detached');
  }

  void export2Directory(String directory) {
    final fileName = basename(_file.path);
    final newPath = join(directory, fileName);
    if (Platform.isIOS) {
      final dir = Directory(directory);
      if (!dir.existsSync()) {
        dir.createSync();
      }
    }
    _file.copySync(newPath);
  }
}
