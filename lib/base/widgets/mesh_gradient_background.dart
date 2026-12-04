import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/base/services/color_manager.dart';

/// The colours the player's mesh background blends.
///
/// A mesh needs contrast to read as movement: the base stays dark so the lyrics
/// remain legible, while the drifting fields are saturated hues derived from
/// the cover (a grey cover falls back to a blue anchor rather than turning the
/// whole page grey). The first entry is the dark base; the rest are the colour
/// fields.
List<Color> meshGradientPalette(Color base) {
  final hsl = HSLColor.fromColor(base);
  // A grey cover carries no hue at all; picking a default keeps the background
  // colourful instead of a washed-out grey mesh.
  final hue = hsl.saturation < 0.06 ? 205.0 : hsl.hue;

  Color tone(double hueShift, double saturation, double lightness) =>
      HSLColor.fromAHSL(
        1,
        (hue + hueShift) % 360,
        saturation,
        lightness,
      ).toColor();

  return [
    tone(0, hsl.saturation.clamp(0.25, 0.85), hsl.lightness.clamp(0.10, 0.26)),
    tone(26, 0.78, 0.46),
    tone(188, 0.82, 0.50),
    tone(148, 0.58, 0.42),
    tone(312, 0.62, 0.52),
  ];
}

/// A slowly drifting mesh gradient drawn from soft colour blobs.
///
/// No shader and no blur filter: five radial gradients with transparent rims
/// blend into each other, which is cheap enough to repaint every frame while
/// the lyrics scroll. Screen blending keeps the fields glowing where they
/// overlap instead of turning into mud.
class MeshGradientBackground extends StatefulWidget {
  const MeshGradientBackground({
    super.key,
    required this.baseColor,
    this.period = const Duration(seconds: 16),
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

    // A diagonal base gradient means even the calmest area is not flat.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            palette[0],
            Color.lerp(palette[0], Colors.black, 0.5)!,
          ],
        ).createShader(rect),
    );

    // Each field drifts on its own slow orbit with a different phase and rate,
    // so the picture never repeats in an obvious loop.
    final fields = <_Field>[
      _Field(
        0.18 + 0.20 * math.sin(_twoPi * time),
        0.16 + 0.16 * math.cos(_twoPi * time * 0.8),
        0.95 + 0.10 * math.sin(_twoPi * time * 0.5),
        palette[1],
        160,
        BlendMode.screen,
      ),
      _Field(
        0.82 + 0.16 * math.cos(_twoPi * time * 0.7 + 1.2),
        0.24 + 0.18 * math.sin(_twoPi * time * 0.9 + 0.5),
        1.05 + 0.12 * math.cos(_twoPi * time * 0.6),
        palette[2],
        155,
        BlendMode.screen,
      ),
      _Field(
        0.24 + 0.22 * math.cos(_twoPi * time * 0.55 + 2.2),
        0.80 + 0.16 * math.sin(_twoPi * time * 0.65 + 1.1),
        1.0 + 0.10 * math.sin(_twoPi * time * 0.45 + 0.8),
        palette[3],
        150,
        BlendMode.srcOver,
      ),
      _Field(
        0.76 + 0.18 * math.sin(_twoPi * time * 0.4 + 1.9),
        0.88 + 0.14 * math.cos(_twoPi * time * 0.75 + 2.6),
        0.92 + 0.12 * math.cos(_twoPi * time * 0.5 + 1.4),
        palette[4],
        145,
        BlendMode.screen,
      ),
      _Field(
        0.50 + 0.26 * math.sin(_twoPi * time * 0.3 + 0.7),
        0.50 + 0.22 * math.cos(_twoPi * time * 0.35 + 1.6),
        1.25,
        palette[1],
        100,
        BlendMode.screen,
      ),
    ];

    for (final field in fields) {
      final center = Offset(size.width * field.x, size.height * field.y);
      final radius = size.longestSide * field.radius;
      final paint = Paint()
        ..blendMode = field.blendMode
        ..shader = RadialGradient(
          colors: [
            field.color.withAlpha(field.alpha),
            field.color.withAlpha(0),
          ],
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
          colors: [Colors.black.withAlpha(36), Colors.black.withAlpha(120)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _MeshPainter oldDelegate) =>
      oldDelegate.time != time || !identical(oldDelegate.palette, palette);
}

class _Field {
  const _Field(
    this.x,
    this.y,
    this.radius,
    this.color,
    this.alpha,
    this.blendMode,
  );

  final double x;
  final double y;
  final double radius;
  final Color color;
  final int alpha;
  final BlendMode blendMode;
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
