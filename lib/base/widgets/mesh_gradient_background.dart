import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/base/services/cover_palette.dart';

/// Set while the player is being dragged or its route is sliding: the whole
/// player layer is moving, so repainting the mesh on top of that compositing
/// work is pure overhead - freezing it is what keeps the drag at screen rate.
final meshGradientPausedNotifier = ValueNotifier<bool>(false);

/// A slowly drifting fluid backdrop painted from the cover's own colours.
///
/// The previous version derived every hue from one average cover colour plus
/// fixed offsets, so unrelated songs painted almost the same picture, and its
/// fields were too transparent to see through the dark base. Here the fields
/// use the dominant colours actually present in the artwork
/// ([CoverPalette.colors]), drawn large and opaque enough to be visible, while
/// the base remains a dark vertical shade of the cover so lyrics keep contrast.
///
/// No shader and no blur filter: a handful of radial gradients with screen/plus
/// blending is cheap enough to repaint while the lyrics scroll.
class MeshGradientBackground extends StatefulWidget {
  const MeshGradientBackground({
    super.key,
    required this.palette,
    this.period = const Duration(seconds: 20),
  });

  final CoverPalette palette;

  /// One full drift cycle; slow enough to feel like ambience, not an animation.
  final Duration period;

  @override
  State<MeshGradientBackground> createState() => _MeshGradientBackgroundState();
}

class _MeshGradientBackgroundState extends State<MeshGradientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.period)
      ..repeat();
    meshGradientPausedNotifier.addListener(_applyRunning);
  }

  bool get _paused => meshGradientPausedNotifier.value;

  void _applyRunning() {
    if (_paused || MediaQuery.maybeOf(context)?.disableAnimations == true) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyRunning();
  }

  @override
  void didUpdateWidget(covariant MeshGradientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period) {
      _controller.duration = widget.period;
    }
    // A new palette arrives through the parent's ValueListenableBuilder; the
    // painter repaints on shouldRepaint, no controller restart needed.
  }

  @override
  void dispose() {
    meshGradientPausedNotifier.removeListener(_applyRunning);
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
            painter: _MeshPainter(
              palette: widget.palette,
              time: _controller.value,
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.palette, required this.time});

  final CoverPalette palette;
  final double time;

  static const _twoPi = math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    _paintBase(canvas, rect);

    final t = _twoPi * time;
    final seed = _paletteSeed();
    final colors = palette.colors;

    for (var i = 0; i < colors.length; i++) {
      // The phase is anchored to the cover's hues, so two different artworks
      // also flow in different places instead of sharing one motion pattern.
      final phase = seed * _twoPi + i * 2.399;
      final speed = 0.20 + i * 0.06;
      final x = 0.5 + 0.36 * math.sin(t * speed + phase);
      final y = 0.5 + 0.32 * math.cos(t * speed * 0.83 + phase * 1.27);
      final breath = 1 + 0.14 * math.sin(t * (0.32 + i * 0.04) + phase);
      final radius = size.longestSide * (0.54 + 0.10 * (i % 2)) * breath;
      final alpha = (180 + 28 * math.sin(t * (0.26 + i * 0.03) + phase * 1.7))
          .round()
          .clamp(150, 210);
      // One additive field in the middle of the flow gives the overlap a glow;
      // the rest screen-blend so overlapping fields brighten instead of
      // clipping to white.
      final blend = i == 1 ? BlendMode.plus : BlendMode.screen;
      _paintField(
        canvas,
        size,
        x,
        y,
        radius,
        _fieldColor(colors[i], t, phase),
        alpha,
        blend,
      );
    }

    // A very large, very soft field of the dominant colour stitches the blobs
    // together so the backdrop reads as one fluid surface, not four circles.
    _paintField(
      canvas,
      size,
      0.5 + 0.12 * math.sin(t * 0.18),
      0.52 + 0.10 * math.cos(t * 0.15),
      size.longestSide * 1.05,
      _fieldColor(colors.first, t, 0.4),
      48,
      BlendMode.screen,
    );

    // Only a light darkening at the edges: the fields are the point, but the
    // status bar area and the controls under the lyrics still need contrast.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withAlpha(64),
            Colors.black.withAlpha(28),
            Colors.black.withAlpha(10),
            Colors.black.withAlpha(30),
            Colors.black.withAlpha(80),
          ],
          stops: const [0, 0.22, 0.5, 0.78, 1],
        ).createShader(rect),
    );
  }

  /// A vertical shade of the cover's dark tint: nearly black at the bottom,
  /// warmed by the dominant colour at the top so the page is never flat.
  void _paintBase(Canvas canvas, Rect rect) {
    final base = palette.base;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(base, palette.colors.first, 0.12)!,
            base,
            Color.lerp(base, Colors.black, 0.50)!,
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  void _paintField(
    Canvas canvas,
    Size size,
    double x,
    double y,
    double radius,
    Color color,
    int alpha,
    BlendMode blend,
  ) {
    final center = Offset(size.width * x, size.height * y);
    final paint = Paint()
      ..blendMode = blend
      ..shader = RadialGradient(
        colors: [
          color.withAlpha(alpha),
          color.withAlpha((alpha * 0.55).round()),
          color.withAlpha(0),
        ],
        stops: const [0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);
  }

  /// A field keeps the cover's hue and saturation, with only a small
  /// hue/lightness oscillation so it slowly warms or cools. The amplitude is
  /// deliberately small: the field must still read as the cover's colour, not
  /// as a drifting unrelated hue.
  Color _fieldColor(Color coverColor, double t, double phase) {
    final hsl = HSLColor.fromColor(coverColor);
    final hue = (hsl.hue + 7 * math.sin(t * 0.45 + phase)) % 360;
    final lightness =
        (hsl.lightness * 0.85 + 0.03 * math.sin(t * 0.33 + phase * 1.9)).clamp(
          0.22,
          0.46,
        );
    final color = HSLColor.fromAHSL(
      1,
      hue,
      hsl.saturation,
      lightness,
    ).toColor();

    // Cap the field brightness per artwork: at the same HSL lightness a warm
    // cover (yellow/orange) paints a far brighter field than a cool one, and
    // the lyrics need comparable contrast on every song. The cap changes only
    // the value, never the hue or the saturation taken from the cover.
    const maxLuma = 0.24;
    final luma = _luma(color);
    if (luma <= maxLuma) {
      return color;
    }
    final scale = maxLuma / luma;
    return Color.from(
      alpha: 1,
      red: color.r * scale,
      green: color.g * scale,
      blue: color.b * scale,
    );
  }

  /// Perceptual luma of an sRGB colour, the same weighting the theme uses to
  /// pick black or white text.
  static double _luma(Color color) =>
      0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;

  /// A phase offset derived from the cover's hues so the artwork drives not
  /// only the colours but where the fields drift.
  double _paletteSeed() {
    var hueSum = 0.0;
    for (final color in palette.colors) {
      hueSum += HSLColor.fromColor(color).hue;
    }
    return (hueSum % 360) / 360;
  }

  @override
  bool shouldRepaint(covariant _MeshPainter oldDelegate) =>
      oldDelegate.time != time || oldDelegate.palette != palette;
}

/// The player page background: the flat theme colour, or the flowing mesh when
/// the listener has enabled it.
///
/// One wrapper so every player route gets the same behaviour, and so the mesh
/// can be switched off without rebuilding the pages. The palette is read from
/// [coverPaletteNotifier], which the audio handler refreshes on every
/// track change, so each song paints its own colours.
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
        return Container(
          color: color,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<CoverPalette>(
                    valueListenable: coverPaletteNotifier,
                    builder: (context, palette, _) {
                      return MeshGradientBackground(palette: palette);
                    },
                  ),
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
