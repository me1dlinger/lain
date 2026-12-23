import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lain/base/services/cover_backdrop_cache.dart';
import 'package:lain/base/services/picture_service.dart';

/// The blurred cover backdrop of the vivid player.
///
/// Draws a premade blurred bitmap (see [CoverBackdropCache]) stretched over the
/// whole page, so the backdrop is there on the first frame without running a
/// full-screen Gaussian blur. When the bitmap is not ready yet the page's base
/// colour under it stays visible, and the bitmap joins as soon as it lands.
class CoverBackdrop extends StatefulWidget {
  final MyPicture? picture;

  const CoverBackdrop({super.key, required this.picture});

  @override
  State<CoverBackdrop> createState() => _CoverBackdropState();
}

class _CoverBackdropState extends State<CoverBackdrop> {
  ui.Image? _image;
  MyPicture? _listenedPicture;

  @override
  void initState() {
    super.initState();
    _resolve();
    _listenPicture();
  }

  @override
  void didUpdateWidget(CoverBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.picture, widget.picture)) {
      _unlistenPicture();
      // Never keep the previous track's blur on screen after a track change.
      _image = CoverBackdropCache.instance.imageFor(widget.picture);
      _resolve();
      _listenPicture();
    }
  }

  @override
  void dispose() {
    _unlistenPicture();
    super.dispose();
  }

  void _listenPicture() {
    final picture = widget.picture;
    if (picture == null) {
      return;
    }
    _listenedPicture = picture;
    picture.changeNotifier.addListener(_onPictureChanged);
  }

  void _unlistenPicture() {
    _listenedPicture?.changeNotifier.removeListener(_onPictureChanged);
    _listenedPicture = null;
  }

  void _onPictureChanged() {
    _resolve();
  }

  void _resolve() {
    final picture = widget.picture;
    if (picture == null) {
      if (_image != null) {
        setState(() => _image = null);
      }
      return;
    }
    final ready = CoverBackdropCache.instance.imageFor(picture);
    if (ready != null) {
      if (!identical(ready, _image)) {
        setState(() => _image = ready);
      }
      return;
    }
    final generation = ++_generation;
    CoverBackdropCache.instance.prepare(picture).then((image) {
      if (!mounted ||
          generation != _generation ||
          !identical(picture, widget.picture)) {
        return;
      }
      if (image != null && !identical(image, _image)) {
        setState(() => _image = image);
      }
    });
  }

  int _generation = 0;

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return const SizedBox.shrink();
    }
    return RawImage(
      image: image,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
    );
  }
}