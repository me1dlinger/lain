import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:smooth_corner/smooth_corner.dart';

/// Pre-rasterised drop shadows for the square player cover.
///
/// The player's square cover used to take its Material elevation from 0 to 15
/// when the route landed, so the shadow only appeared once the expansion
/// finished (a visible second load); drawing elevation 15 from the first frame
/// instead rasterises a large blurred shadow inside the opening frames. This
/// cache draws the same shadow (same smooth rounded path, elevation 15) into a
/// small bitmap while the song is playing. The player then only blits a ready
/// texture from its first frame.
class CoverShadowCache {
  CoverShadowCache._();

  static final CoverShadowCache instance = CoverShadowCache._();

  /// Room around the cover for the shadow (its widest edge reaches ~100 px).
  static const double padding = 120;

  /// Must match the square cover's Material elevation in the player.
  static const double elevation = 15;

  /// The shadow is a soft gradient, so half resolution stretched back up looks
  /// identical and makes the preparation (and GPU texture) 4x cheaper.
  static const double resolution = 0.5;

  static const int _maxEntries = 4;

  final Map<String, _ShadowEntry> _cache = {};
  final Map<String, Future<ui.Image?>> _pending = {};
  final List<String> _order = [];

  String _keyOf(double size, double radius) =>
      '${size.toStringAsFixed(1)}x${radius.toStringAsFixed(2)}';

  /// The ready shadow bitmap for a cover of [size] with [radius], if prepared.
  ///
  /// A shadow prepared for a size that differs by a fraction of a pixel is
  /// reused too: the raw image is stretched to the cover either way, and this
  /// makes the prepare from the play bar and the player agree even if their
  /// reported widths differ slightly.
  ui.Image? imageFor(double size, double radius) {
    final exact = _cache[_keyOf(size, radius)];
    if (exact != null) {
      return exact.image;
    }
    _ShadowEntry? nearest;
    var best = double.infinity;
    for (final entry in _cache.values) {
      final ds = (entry.size - size).abs();
      final dr = (entry.radius - radius).abs();
      if (ds <= 4.0 && dr <= 0.75 && ds + dr * 4 < best) {
        best = ds + dr * 4;
        nearest = entry;
      }
    }
    return nearest?.image;
  }

  /// Prepares the shadow bitmap for a cover of [size] with [radius]. Cheap to
  /// call repeatedly: a ready or in-flight key is skipped.
  Future<ui.Image?> prepare(double size, double radius) {
    final ready = imageFor(size, radius);
    if (ready != null) {
      return Future.value(ready);
    }
    final key = _keyOf(size, radius);
    final pending = _pending[key];
    if (pending != null) {
      return pending;
    }
    final future = _build(size, radius)
        .then((image) {
          if (image != null) {
            _remember(key, size, radius, image);
          }
          return image;
        })
        .whenComplete(() {
          _pending.remove(key);
        });
    _pending[key] = future;
    return future;
  }

  /// Prepares the shadow for the current window width, using the same cover
  /// size the player page uses. Called as soon as a song becomes current, so
  /// the bitmap is already rasterised by the time the player opens.
  Future<void> prepareForWindow() {
    try {
      final views = ui.PlatformDispatcher.instance.views;
      if (views.isEmpty) {
        return Future.value();
      }
      final view = views.first;
      final width =
          view.physicalSize.width / (view.devicePixelRatio == 0
              ? 1
              : view.devicePixelRatio);
      return prepare(width * 0.84, width * 0.04);
    } catch (_) {
      return Future.value();
    }
  }

  void _remember(String key, double size, double radius, ui.Image image) {
    final previous = _cache[key];
    _cache[key] = _ShadowEntry(size, radius, image);
    if (previous != null) {
      return;
    }
    _order.remove(key);
    _order.add(key);
    while (_order.length > _maxEntries) {
      final oldest = _order.removeAt(0);
      _cache.remove(oldest)?.image.dispose();
    }
  }

  Future<ui.Image?> _build(double size, double radius) async {
    ui.Picture? picture;
    try {
      final side = ((size + padding * 2) * resolution).ceil();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      // Scale the whole shadow down uniformly: path, offsets and blur all keep
      // their proportions when the bitmap is stretched back up.
      canvas.scale(resolution);
      final shape = SmoothRectangleBorder(
        smoothness: 1,
        borderRadius: BorderRadius.circular(radius),
      );
      final path = shape.getOuterPath(
        Rect.fromLTWH(padding, padding, size, size),
      );
      // Exactly what RenderPhysicalShape paints for the cover's Material:
      // opaque cover, so no shadow under the shape itself.
      canvas.drawShadow(path, Colors.black, elevation, false);
      picture = recorder.endRecording();
      return await picture.toImage(side, side);
    } catch (_) {
      // Without a shadow bitmap the cover still draws cleanly; it only loses
      // its halo for this run.
      return null;
    } finally {
      picture?.dispose();
    }
  }
}

class _ShadowEntry {
  final double size;
  final double radius;
  final ui.Image image;

  const _ShadowEntry(this.size, this.radius, this.image);
}