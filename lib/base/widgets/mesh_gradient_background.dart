import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:lain/base/app.dart';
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
    this.bright = true,
  });

  final CoverPalette palette;

  /// Light, luminous mode for pastel/light surfaces; dark mode keeps white
  /// lyrics readable over a deeper shade.
  final bool bright;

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
              bright: widget.bright,
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({
    required this.palette,
    required this.time,
    required this.bright,
  });

  final CoverPalette palette;
  final double time;
  final bool bright;

  static const _twoPi = math.pi * 2;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final t = _twoPi * time;
    final seed = _paletteSeed();
    final colors = palette.colors;

    if (bright) {
      _paintBrightBase(canvas, rect, colors, t);
      _paintBrightFields(canvas, size, colors, t, seed);
      _paintLightRibbons(canvas, size, colors, t, seed, bright: true);
    } else {
      _paintDarkBase(canvas, rect, colors);
      _paintDarkFields(canvas, size, colors, t, seed);
      _paintLightRibbons(canvas, size, colors, t, seed, bright: false);
      _paintDarkVignette(canvas, rect);
    }
  }

  /// A bright, airy paper wash tinted by the dominant cover hue. The diagonal
  /// gradient already varies the colour before any drifting field is drawn.
  void _paintBrightBase(
    Canvas canvas,
    Rect rect,
    List<Color> colors,
    double t,
  ) {
    final anchor = HSLColor.fromColor(colors.first);
    final paper = HSLColor.fromAHSL(
      1,
      anchor.hue,
      anchor.saturation.clamp(0.16, 0.38),
      0.955,
    ).toColor();
    final top = Color.lerp(paper, colors.first, 0.10)!;
    final bottomHue = (anchor.hue + 24 * math.sin(t * 0.25)) % 360;
    final bottom = HSLColor.fromAHSL(
      1,
      bottomHue,
      anchor.saturation.clamp(0.28, 0.56),
      0.88,
    ).toColor();
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, paper, bottom],
          stops: const [0, 0.46, 1],
        ).createShader(rect),
    );
  }

  void _paintBrightFields(
    Canvas canvas,
    Size size,
    List<Color> colors,
    double t,
    double seed,
  ) {
    for (var i = 0; i < colors.length; i++) {
      // The phase is anchored to the cover's hues, so two artworks flow in
      // different places instead of sharing one motion pattern.
      final phase = seed * _twoPi + i * 2.399;
      final speed = 0.32 + i * 0.07;
      final x = 0.5 + 0.40 * math.sin(t * speed + phase);
      final y = 0.5 + 0.36 * math.cos(t * speed * 0.87 + phase * 1.23);
      final breath = 1 + 0.12 * math.sin(t * (0.36 + i * 0.04) + phase);
      final radius = size.longestSide * (0.46 + 0.10 * (i % 2)) * breath;
      final alpha = (174 + 26 * math.sin(t * (0.29 + i * 0.03) + phase * 1.7))
          .round()
          .clamp(146, 204);
      _paintField(
        canvas,
        size,
        x,
        y,
        radius,
        _brightFieldColor(colors[i], t, phase),
        alpha,
        BlendMode.srcOver,
      );
    }

    // One large luminous veil in the dominant hue stitches the fields
    // together into a single glowing surface.
    _paintField(
      canvas,
      size,
      0.5 + 0.14 * math.sin(t * 0.21),
      0.50 + 0.12 * math.cos(t * 0.18),
      size.longestSide * 1.05,
      _brightFieldColor(colors.first, t, 0.4),
      54,
      BlendMode.screen,
    );
  }

  void _paintDarkFields(
    Canvas canvas,
    Size size,
    List<Color> colors,
    double t,
    double seed,
  ) {
    for (var i = 0; i < colors.length; i++) {
      final phase = seed * _twoPi + i * 2.399;
      final speed = 0.26 + i * 0.06;
      final x = 0.5 + 0.37 * math.sin(t * speed + phase);
      final y = 0.5 + 0.33 * math.cos(t * speed * 0.84 + phase * 1.27);
      final breath = 1 + 0.14 * math.sin(t * (0.33 + i * 0.04) + phase);
      final radius = size.longestSide * (0.52 + 0.10 * (i % 2)) * breath;
      final alpha = (188 + 24 * math.sin(t * (0.27 + i * 0.03) + phase * 1.7))
          .round()
          .clamp(160, 214);
      final blend = i == 1 ? BlendMode.plus : BlendMode.screen;
      _paintField(
        canvas,
        size,
        x,
        y,
        radius,
        _darkFieldColor(colors[i], t, phase),
        alpha,
        blend,
      );
    }

    _paintField(
      canvas,
      size,
      0.5 + 0.12 * math.sin(t * 0.18),
      0.52 + 0.10 * math.cos(t * 0.15),
      size.longestSide * 1.05,
      _darkFieldColor(colors.first, t, 0.4),
      62,
      BlendMode.screen,
    );
  }

  /// Bright, soft beams sliding across the backdrop: the flowing light that
  /// gives the gradient motion without hard edges or dark patches.
  void _paintLightRibbons(
    Canvas canvas,
    Size size,
    List<Color> colors,
    double t,
    double seed, {
    required bool bright,
  }) {
    final longest = size.longestSide;
    for (var i = 0; i < 3; i++) {
      final phase = seed * _twoPi + i * 2.13;
      final travel = (time * (0.52 + i * 0.10) + seed + i * 0.37) % 1.0;
      final x = size.width * (-0.22 + 1.44 * travel);
      final y = size.height * (0.46 + 0.28 * math.sin(t * 0.55 + phase));
      final angle = -0.36 + i * 0.30 + 0.18 * math.sin(t * 0.45 + phase * 1.4);
      final radius =
          longest *
          (bright ? 0.14 : 0.12) *
          (0.88 + 0.16 * math.sin(t * 0.62 + phase));
      final stretch = 3.2 + 0.7 * math.sin(t * 0.40 + phase);
      final color = _beamColor(
        colors[(i + 1) % colors.length],
        t,
        phase,
        bright: bright,
      );
      final alpha = bright
          ? (122 + 34 * math.sin(t * 0.58 + phase * 2.1)).round().clamp(88, 160)
          : (54 + 22 * math.sin(t * 0.58 + phase * 2.1)).round().clamp(34, 82);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      canvas.scale(stretch, 1);
      final paint = Paint()
        ..blendMode = BlendMode.screen
        ..shader = RadialGradient(
          colors: [
            color.withAlpha(alpha),
            color.withAlpha((alpha * 0.55).round()),
            color.withAlpha(0),
          ],
          stops: const [0, 0.48, 1],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius));
      canvas.drawCircle(Offset.zero, radius, paint);
      canvas.restore();
    }
  }

  /// A vertical shade of the cover's dark tint, warmed by the dominant hue.
  void _paintDarkBase(Canvas canvas, Rect rect, List<Color> colors) {
    final base = palette.base;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(base, colors.first, 0.20)!,
            base,
            Color.lerp(base, Colors.black, 0.40)!,
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  void _paintDarkVignette(Canvas canvas, Rect rect) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withAlpha(40),
            Colors.black.withAlpha(16),
            Colors.black.withAlpha(8),
            Colors.black.withAlpha(20),
            Colors.black.withAlpha(52),
          ],
          stops: const [0, 0.22, 0.5, 0.78, 1],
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

  Color _brightFieldColor(Color coverColor, double t, double phase) {
    final hsl = HSLColor.fromColor(coverColor);
    final hue = (hsl.hue + 10 * math.sin(t * 0.42 + phase)) % 360;
    final lightness = (0.70 + 0.06 * math.sin(t * 0.33 + phase * 1.7)).clamp(
      0.62,
      0.80,
    );
    return HSLColor.fromAHSL(
      1,
      hue,
      hsl.saturation.clamp(0.58, 0.96),
      lightness,
    ).toColor();
  }

  Color _beamColor(
    Color coverColor,
    double t,
    double phase, {
    required bool bright,
  }) {
    final hsl = HSLColor.fromColor(coverColor);
    final hue = (hsl.hue + 12 * math.sin(t * 0.50 + phase)) % 360;
    final lightness = bright
        ? (0.85 + 0.04 * math.sin(t * 0.46 + phase * 1.5)).clamp(0.80, 0.90)
        : (0.60 + 0.06 * math.sin(t * 0.46 + phase * 1.5)).clamp(0.54, 0.68);
    return HSLColor.fromAHSL(
      1,
      hue,
      hsl.saturation.clamp(0.72, 0.98),
      lightness,
    ).toColor();
  }

  /// Dark-theme field: keep the cover's hue and saturation, lift the value a
  /// little and cap luma so white lyrics stay readable.
  Color _darkFieldColor(Color coverColor, double t, double phase) {
    final hsl = HSLColor.fromColor(coverColor);
    final hue = (hsl.hue + 7 * math.sin(t * 0.45 + phase)) % 360;
    final lightness =
        (hsl.lightness * 1.05 + 0.07 + 0.035 * math.sin(t * 0.33 + phase * 1.9))
            .clamp(0.32, 0.56);
    final color = HSLColor.fromAHSL(
      1,
      hue,
      hsl.saturation,
      lightness,
    ).toColor();

    const maxLuma = 0.34;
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
      oldDelegate.time != time ||
      oldDelegate.palette != palette ||
      oldDelegate.bright != bright;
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
    return ListenableBuilder(
      listenable: Listenable.merge([
        lyricsMeshGradientNotifier,
        lyricsPageThemeNotifier,
      ]),
      builder: (context, _) {
        // The flowing background belongs to the pastel lyrics page only:
        // light/dark themes always keep their flat surface, even if the stored
        // switch is still on.
        if (lyricsPageThemeNotifier.value != ThemeType.vivid ||
            !lyricsMeshGradientNotifier.value) {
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
