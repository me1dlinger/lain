import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/picture_service.dart';

/// The colours a cover actually contains, picked for a fluid/mesh backdrop.
///
/// One average colour is what the app's theme uses; a flowing background needs
/// more than that: three or four distinct hues taken from the artwork itself,
/// so two songs never paint the same backdrop. [base] is a dark tint of the
/// cover (text stays readable over it), [colors] are the vivid fields.
class CoverPalette {
  const CoverPalette({required this.base, required this.colors});

  /// A dark, cover-tinted colour used under the fields.
  final Color base;

  /// Three or four saturated colours sampled from the cover, most dominant
  /// first. Always non-empty.
  final List<Color> colors;

  @override
  bool operator ==(Object other) =>
      other is CoverPalette &&
      other.base == base &&
      other.colors.length == colors.length &&
      List.generate(colors.length, (i) => other.colors[i] == colors[i])
          .every((same) => same);

  @override
  int get hashCode => Object.hash(base, Object.hashAll(colors));
}

/// The palette the player paints right now. Kept next to the cover colour
/// notifier so the lyrics page reacts to a track change without decoding the
/// artwork again.
final coverPaletteNotifier = ValueNotifier<CoverPalette>(
  paletteFromBaseColor(Colors.grey),
);

/// A palette for a cover whose own colours could not be read (no file, a grey
/// logo, a decode failure). Still tinted, still three fields, so the backdrop
/// is never a flat grey.
CoverPalette paletteFromBaseColor(Color base) {
  final hsl = HSLColor.fromColor(base);
  final hue = hsl.saturation < 0.06 ? 208.0 : hsl.hue;
  Color field(double shift, double lightness, double saturation) =>
      HSLColor.fromAHSL(1, (hue + shift) % 360, saturation, lightness).toColor();
  return CoverPalette(
    base: HSLColor.fromAHSL(1, hue, 0.55, 0.10).toColor(),
    colors: [
      field(0, 0.46, 0.78),
      field(42, 0.50, 0.72),
      field(-58, 0.44, 0.70),
      field(150, 0.52, 0.62),
    ],
  );
}

final _cache = <String, CoverPalette>{};

/// The palette of [picture], decoded once and cached by file path.
///
/// Returns a derived palette when the cover is missing or carries no usable
/// colour, so every caller can paint without a null check.
Future<CoverPalette> coverPaletteFor(MyPicture? picture) async {
  if (picture == null || picture.id.isEmpty) {
    return paletteFromBaseColor(Colors.grey);
  }
  await loadPictureSafe(picture);
  final path = picture.path;
  if (path.isEmpty) {
    return paletteFromBaseColor(picture.color ?? Colors.grey);
  }
  final cached = _cache[path];
  if (cached != null) {
    return cached;
  }
  final bytes = await _readBytes(path);
  final palette = bytes == null
      ? paletteFromBaseColor(picture.color ?? Colors.grey)
      : await _paletteFromBytes(bytes) ??
            paletteFromBaseColor(picture.color ?? Colors.grey);
  _cache[path] = palette;
  return palette;
}

/// Drops the cached palette of one cover, for when its file is replaced.
void forgetCoverPalette(String path) => _cache.remove(path);

Future<List<int>?> _readBytes(String path) async {
  try {
    return await File(path).readAsBytes();
  } catch (_) {
    return null;
  }
}

/// Reads the artwork small and clusters its hues.
Future<CoverPalette?> _paletteFromBytes(List<int> bytes) async {
  ui.Codec? codec;
  try {
    codec = await ui.instantiateImageCodec(
      Uint8List.fromList(bytes),
      targetWidth: 28,
      targetHeight: 28,
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) {
      return null;
    }
    final pixels = data.buffer.asUint8List();
    return _clusterPixels(pixels);
  } catch (_) {
    return null;
  } finally {
    codec?.dispose();
  }
}

/// Hue buckets weighted by how much of the cover they cover and how vivid they
/// are, so a small bright accent can still earn a field.
CoverPalette? _clusterPixels(Uint8List rgba) {
  const buckets = 24; // 15 degrees per bucket
  final weight = List<double>.filled(buckets, 0);
  final red = List<double>.filled(buckets, 0);
  final green = List<double>.filled(buckets, 0);
  final blue = List<double>.filled(buckets, 0);
  var total = 0.0;
  var sumR = 0.0, sumG = 0.0, sumB = 0.0;

  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final a = rgba[i + 3];
    if (a < 24) {
      continue;
    }
    final r = rgba[i] / 255.0;
    final g = rgba[i + 1] / 255.0;
    final b = rgba[i + 2] / 255.0;
    final max = math.max(r, math.max(g, b));
    final min = math.min(r, math.min(g, b));
    final value = max;
    final saturation = max <= 0 ? 0.0 : (max - min) / max;
    sumR += r;
    sumG += g;
    sumB += b;
    total += 1;
    // Near-black and near-white pixels say nothing about the cover's hue.
    if (value < 0.12 || saturation < 0.10) {
      continue;
    }
    final hue = _hue(r, g, b, max, min);
    final bucket = ((hue / 360.0) * buckets).floor() % buckets;
    final pixelWeight = saturation * saturation * value;
    weight[bucket] += pixelWeight;
    red[bucket] += r * pixelWeight;
    green[bucket] += g * pixelWeight;
    blue[bucket] += b * pixelWeight;
  }

  if (total == 0) {
    return null;
  }

  final baseSource = Color.from(
    alpha: 1,
    red: sumR / total,
    green: sumG / total,
    blue: sumB / total,
  );
  final baseHsl = HSLColor.fromColor(baseSource);
  final base = HSLColor.fromAHSL(
    1,
    baseHsl.hue,
    baseHsl.saturation.clamp(0.35, 0.85),
    baseHsl.lightness.clamp(0.09, 0.14),
  ).toColor();

  final ranked = <int>[
    for (var i = 0; i < buckets; i++)
      if (weight[i] > 0.4) i,
  ]..sort((a, b) => weight[b].compareTo(weight[a]));

  final picked = <Color>[];
  for (final bucket in ranked) {
    final hue = (bucket + 0.5) * (360 / buckets);
    final tooClose = picked.any((color) {
      final otherHue = HSLColor.fromColor(color).hue;
      final distance = (hue - otherHue).abs();
      return math.min(distance, 360 - distance) < 22;
    });
    if (tooClose) {
      continue;
    }
    final w = weight[bucket];
    var color = Color.from(
      alpha: 1,
      red: red[bucket] / w,
      green: green[bucket] / w,
      blue: blue[bucket] / w,
    );
    final hsl = HSLColor.fromColor(color);
    // A field has to read as light on a dark base: a muddy cover colour is
    // lifted, never published as-is.
    color = HSLColor.fromAHSL(
      1,
      hsl.hue,
      hsl.saturation.clamp(0.55, 0.95),
      hsl.lightness.clamp(0.42, 0.60),
    ).toColor();
    picked.add(color);
    if (picked.length >= 4) {
      break;
    }
  }

  if (picked.isEmpty) {
    return paletteFromBaseColor(baseSource);
  }
  // A single-hue cover gets companion fields from that hue, so it still flows
  // instead of painting one flat blob colour.
  var index = 0;
  while (picked.length < 3) {
    final anchor = HSLColor.fromColor(picked[index % picked.length]);
    picked.add(
      HSLColor.fromAHSL(
        1,
        (anchor.hue + 34 + index * 18) % 360,
        (anchor.saturation + 0.08).clamp(0.0, 0.95),
        (anchor.lightness + (index.isEven ? 0.04 : -0.05)).clamp(0.0, 1.0),
      ).toColor(),
    );
    index++;
  }

  return CoverPalette(base: base, colors: List.unmodifiable(picked));
}

double _hue(double r, double g, double b, double max, double min) {
  final delta = max - min;
  if (delta == 0) {
    return 0;
  }
  double hue;
  if (max == r) {
    hue = ((g - b) / delta) % 6;
  } else if (max == g) {
    hue = (b - r) / delta + 2;
  } else {
    hue = (r - g) / delta + 4;
  }
  hue *= 60;
  return hue < 0 ? hue + 360 : hue;
}
