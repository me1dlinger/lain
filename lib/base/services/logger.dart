import 'dart:io';
import 'package:lain/base/app.dart';
import 'package:path/path.dart';

final logger = Logger();

class Logger {
  late File _file;

  String _logContent = '';

  String get logContent => _logContent;

  /// The tail of the log, newest last. The car protocol check page reads this
  /// so the media-session lines are visible on the phone without pulling a log
  /// file off the device.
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
    final time = _formatForFileName(DateTime.now());
    _file = File('${appSupportDir.path}/logs/$time.txt');
    _file.createSync(recursive: true);
    output('App init');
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
