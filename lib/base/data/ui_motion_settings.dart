import 'package:flutter/foundation.dart';

/// Whether the lyrics page's cover breathes while music plays and drifts with
/// the page swipe. Off leaves the cover still.
final lyricsCoverMotionNotifier = ValueNotifier<bool>(true);

/// Whether the player paints a slowly flowing mesh gradient behind the lyrics
/// instead of the flat background colour. Off keeps the plain theme colour.
final lyricsMeshGradientNotifier = ValueNotifier<bool>(true);
