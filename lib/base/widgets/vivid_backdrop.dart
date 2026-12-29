import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';

/// The vivid page backdrop: the page cover blurred behind a pastel wash whose
/// opacity follows the listener's cover-blend setting.
///
/// Root layers paint this in LayersManager. Pushed settings pages and other
/// full-page surfaces use this same widget so they inherit the cover blur and
/// the cover can show through instead of falling back to a flat palette colour.
class VividCoverBackdrop extends StatelessWidget {
  final MyPicture? picture;
  final Color tint;
  final int overlayAlpha;
  final double blurSigma;
  final Color? surfaceColor;
  final Widget child;

  const VividCoverBackdrop({
    super.key,
    required this.picture,
    required this.tint,
    required this.overlayAlpha,
    required this.child,
    this.blurSigma = 30,
    this.surfaceColor,
  });

  @override
  Widget build(BuildContext context) {
    // No cover to blur: CoverArtWidget would render its fallback note across
    // the whole page, and a flat white sheet loses the vivid look. A neutral
    // grey cloud field takes the artwork's place so the blur layer still turns
    // it into a gaussian-blurred grey wash.
    return Stack(
      fit: StackFit.expand,
      children: [
        if (picture == null)
          const VividGreyBackdrop()
        else
          CoverArtWidget(picture: picture, color: tint),
        // ClipRect keeps the blur from sampling outside the page edge.
        ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: ColoredBox(color: tint.withAlpha(overlayAlpha)),
          ),
        ),
        if (surfaceColor != null)
          ColoredBox(color: surfaceColor!, child: child)
        else
          child,
      ],
    );
  }
}

/// The stand-in artwork for a vivid page with no cover: overlapping soft grey
/// blobs. It sits under a [BackdropFilter] blur, which melts it into the same
/// gaussian-blurred grey a blurred photo would give, so pages stay in the
/// vivid look instead of turning a flat white sheet.
class VividGreyBackdrop extends StatelessWidget {
  const VividGreyBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE8E8EC), Color(0xFFC6C6CE), Color(0xFFDEDEE3)],
          stops: [0, 0.55, 1],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(-0.6, -0.55),
            radius: 1.05,
            colors: [Color(0xE6FFFFFF), Color(0x00FFFFFF)],
            stops: [0, 1],
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.75, 0.7),
              radius: 0.95,
              colors: [Color(0xB3A9A9B4), Color(0x00A9A9B4)],
              stops: [0, 1],
            ),
          ),
        ),
      ),
    );
  }
}
