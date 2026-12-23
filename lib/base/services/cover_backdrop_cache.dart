import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:lain/base/services/picture_service.dart';

/// Pre-blurred, tiny copies of album covers for the vivid player backdrop.
///
/// The player used to blur the full cover with a full-screen [ImageFilter] on
/// the very frame it opened: that Gaussian blur stalls the opening animation.
/// Hiding it until the route settled fixed the stutter but showed a flat cover
/// colour first, which read as a loading step. This cache does the blur on a
/// 96 px copy while the song is playing; opening the player then only paints a
/// ready bitmap from its first frame, with no filter and no second load.
class CoverBackdropCache {
  CoverBackdropCache._();

  static final CoverBackdropCache instance = CoverBackdropCache._();

  /// The cached bitmap is stretched over the screen; its blur is sized so that
  /// stretched it looks like a 30dp blur on the full cover (about 3.5% of the
  /// cover's side).
  static const int _edge = 96;
  static const double _blurSigma = 3.4;

  /// How many recently played covers stay cached. Enough for the current track
  /// and the neighbours a user may skip through.
  static const int _maxEntries = 8;

  final Map<String, ui.Image> _cache = {};
  final Map<String, Future<ui.Image?>> _pending = {};
  final List<String> _order = [];

  String _keyOf(MyPicture? picture) {
    if (picture == null || picture.path.isEmpty) {
      return '';
    }
    return '${picture.path}#${picture.changeNotifier.value}';
  }

  /// The ready bitmap for [picture], or null if it has not been prepared yet.
  ui.Image? imageFor(MyPicture? picture) {
    final key = _keyOf(picture);
    if (key.isEmpty) {
      return null;
    }
    return _cache[key];
  }

  /// Starts preparing the blurred bitmap for [picture]. Cheap to call often:
  /// a ready or in-flight picture is skipped.
  Future<ui.Image?> prepare(MyPicture? picture) {
    final key = _keyOf(picture);
    if (key.isEmpty || picture == null) {
      return Future.value(null);
    }
    final ready = _cache[key];
    if (ready != null) {
      return Future.value(ready);
    }
    final pending = _pending[key];
    if (pending != null) {
      return pending;
    }
    final future = _blur(picture)
        .then((image) {
          if (image != null) {
            _remember(key, image);
          }
          return image;
        })
        .whenComplete(() {
          _pending.remove(key);
        });
    _pending[key] = future;
    return future;
  }

  void _remember(String key, ui.Image image) {
    final previous = _cache[key];
    _cache[key] = image;
    if (previous != null) {
      return;
    }
    _order.remove(key);
    _order.add(key);
    while (_order.length > _maxEntries) {
      final oldest = _order.removeAt(0);
      _cache.remove(oldest)?.dispose();
    }
  }

  Future<ui.Image?> _blur(MyPicture picture) async {
    ui.Image? source;
    ui.Picture? pictureRecord;
    try {
      final file = File(picture.path);
      if (!await file.exists()) {
        return null;
      }
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: _edge * 2,
      );
      final frame = await codec.getNextFrame();
      source = frame.image;
      final width = source.width.toDouble();
      final height = source.height.toDouble();
      final side = width < height ? width : height;
      final sourceRect = ui.Rect.fromLTWH(
        (width - side) / 2,
        (height - side) / 2,
        side,
        side,
      );
      const double output = _edge * 1.0;
      // Draw past the output edges so the blur has real pixels to sample there
      // and the stretched bitmap stays opaque right up to the screen edges.
      const bleed = 12.0;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      // Draw inside a layer larger than the output and blur that layer, so the
      // stretched bitmap stays opaque right up to the screen edges.
      final layerRect = ui.Rect.fromLTWH(
        -bleed,
        -bleed,
        output + bleed * 2,
        output + bleed * 2,
      );
      canvas.saveLayer(
        layerRect,
        ui.Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: _blurSigma,
            sigmaY: _blurSigma,
          ),
      );
      canvas.drawImageRect(
        source,
        sourceRect,
        layerRect,
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      canvas.restore();
      pictureRecord = recorder.endRecording();
      return await pictureRecord.toImage(_edge, _edge);
    } catch (_) {
      // A cover that cannot be read simply keeps the flat cover colour.
      return null;
    } finally {
      pictureRecord?.dispose();
      source?.dispose();
    }
  }
}