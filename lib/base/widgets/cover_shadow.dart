import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/cover_shadow_cache.dart';

/// The drop shadow behind the square player cover, drawn from a premade
/// bitmap (see [CoverShadowCache]) so it is already there on the first frame of
/// the player transition and costs one texture blit per frame.
///
/// Place it in a [Stack] whose [Positioned] rect extends
/// [CoverShadowCache.padding] past the cover on every side; paint it behind
/// the cover.
class CoverShadow extends StatefulWidget {
  final double size;
  final double borderRadius;

  const CoverShadow({
    super.key,
    required this.size,
    required this.borderRadius,
  });

  @override
  State<CoverShadow> createState() => _CoverShadowState();
}

class _CoverShadowState extends State<CoverShadow> {
  ui.Image? _image;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(CoverShadow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.size != widget.size ||
        oldWidget.borderRadius != widget.borderRadius) {
      _resolve();
    }
  }

  void _resolve() {
    final ready = CoverShadowCache.instance.imageFor(
      widget.size,
      widget.borderRadius,
    );
    if (ready != null) {
      _image = ready;
      return;
    }
    final generation = ++_generation;
    CoverShadowCache.instance
        .prepare(widget.size, widget.borderRadius)
        .then((image) {
          if (!mounted || generation != _generation) {
            return;
          }
          if (image != null && !identical(image, _image)) {
            setState(() => _image = image);
          }
        });
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return const SizedBox.shrink();
    }
    return RawImage(
      image: image,
      width: widget.size + CoverShadowCache.padding * 2,
      height: widget.size + CoverShadowCache.padding * 2,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );
  }
}