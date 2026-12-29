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
    // the whole page. A vivid background without a cover is simply white.
    if (picture == null) {
      return ColoredBox(color: Colors.white, child: child);
    }
    return Stack(
      fit: StackFit.expand,
      children: [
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
