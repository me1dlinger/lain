import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/base/services/color_manager.dart';

/// The colours the player's mesh background blends.
///
/// Derived from the current cover colour so the background always belongs to
/// what is playing, and kept dark enough that the white lyric text stays
/// readable on top: saturation and lightness are clamped instead of using the
/// raw cover colour, which can be pastel or bright.
List<Color> meshGradientPalette(Color base) {
  final hsl = HSLColor.fromColor(base);
  final saturation = hsl.saturation.clamp(0.15, 0.8);
  final lightness = hsl.lightness.clamp(0.12, 0.42);

  Color variant(double hueShift, double saturationScale, double lightnessScale) {
    return hsl
        .withHue((hsl.hue + hueShift) % 360)
        .withSaturation((saturation * saturationScale).clamp(0.12, 0.85))
        .withLightness((lightness * lightnessScale).clamp(0.08, 0.5))
        .toColor();
  }

  return [
    hsl.withSaturation(saturation).withLightness(lightness).toColor(),
    variant(36, 0.95, 0.92),
    variant(196, 0.8, 1.1),
    variant(128, 0.9, 1.2),
  ];
}

/// A slowly drifting mesh gradient drawn from soft colour blobs.
///
/// No shader and no blur filter: four radial gradients with transparent rims
/// blend into each other, which is cheap enough to repaint every frame while
/// the lyrics scroll. The movement is deliberately slow (a full drift takes
/// tens of seconds) so it reads as ambience rather than animation.
class MeshGradientBackground extends StatefulWidget {
  const MeshGradientBackground({
    super.key,
    required this.baseColor,
    this.period = const Duration(seconds: 42),
  });

  final Color baseColor;
  final Duration period;

  @override
  State<MeshGradientBackground> createState() => _MeshGradientBackgroundState();
}

class _MeshGradientBackgroundState extends State<MeshGradientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late List<Color> _palette;
  bool _running = true;

  @override
  void initState() {
    super.initState();
    _palette = meshGradientPalette(widget.baseColor);
    _controller = AnimationController(vsync: this, duration: widget.period)
      ..repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduceMotion && _running) {
      _running = false;
      _controller.stop();
    } else if (!reduceMotion && !_running) {
      _running = true;
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MeshGradientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.baseColor != widget.baseColor) {
      _palette = meshGradientPalette(widget.baseColor);
    }
    if (oldWidget.period != widget.period) {
      _controller.duration = widget.period;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            painter: _MeshPainter(palette: _palette, time: _controller.value),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.palette, required this.time});

  final List<Color> palette;
  final double time;

  static const _twoPi = math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = palette.first);

    final blobs = <_Blob>[
      _Blob(
        0.20 + 0.12 * math.sin(_twoPi * time),
        0.18 + 0.10 * math.cos(_twoPi * time * 0.8),
        0.95,
        palette[1],
        120,
      ),
      _Blob(
        0.82 + 0.10 * math.cos(_twoPi * time * 0.7 + 1.3),
        0.22 + 0.11 * math.sin(_twoPi * time * 0.9 + 0.6),
        1.0,
        palette[2],
        110,
      ),
      _Blob(
        0.28 + 0.14 * math.sin(_twoPi * time * 0.55 + 2.1),
        0.84 + 0.09 * math.cos(_twoPi * time * 0.75 + 0.4),
        1.05,
        palette[3],
        100,
      ),
      _Blob(
        0.74 + 0.12 * math.cos(_twoPi * time * 0.6 + 1.7),
        0.88 + 0.08 * math.sin(_twoPi * time * 0.5 + 2.4),
        0.9,
        palette[0],
        80,
      ),
    ];

    for (final blob in blobs) {
      final center = Offset(size.width * blob.x, size.height * blob.y);
      final radius = size.longestSide * blob.radius;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [blob.color.withAlpha(blob.alpha), blob.color.withAlpha(0)],
          stops: const [0, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    // A soft vertical darkening keeps the lyrics readable on a bright cover.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withAlpha(20), Colors.black.withAlpha(70)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _MeshPainter oldDelegate) =>
      oldDelegate.time != time || !identical(oldDelegate.palette, palette);
}

class _Blob {
  const _Blob(this.x, this.y, this.radius, this.color, this.alpha);

  final double x;
  final double y;
  final double radius;
  final Color color;
  final int alpha;
}

/// The player page background: the flat theme colour, or the flowing mesh when
/// the listener has enabled it.
///
/// One wrapper so every player route gets the same behaviour, and so the mesh
/// can be switched off without rebuilding the pages.
class PlayerBackgroundSurface extends StatelessWidget {
  const PlayerBackgroundSurface({
    super.key,
    required this.color,
    required this.child,
  });

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: lyricsMeshGradientNotifier,
      builder: (context, enabled, _) {
        if (!enabled) {
          return Container(color: color, child: child);
        }
        final meshBase = currentCoverArtColor == Colors.grey
            ? color
            : currentCoverArtColor;
        return Container(
          color: color,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: MeshGradientBackground(baseColor: meshBase),
                ),
              ),
              Positioned.fill(child: child),
            ],
          ),
        );
      },
    );
  }
}
