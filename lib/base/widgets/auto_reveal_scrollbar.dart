import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:material_ui/material_ui.dart';

/// A scrollbar that stays out of the way until the user wants to move far.
///
/// On a phone an always-visible scrollbar is noise on every list, but the
/// thumb is also the only fast way to get to the bottom of a library with
/// thousands of rows. This widget keeps the thumb invisible until the user
/// shows scroll intent - three scroll updates in a short window, a cumulative
/// distance of more than 1.5 viewports, or a fling - then shows a draggable
/// thumb and fades it out 1.5 seconds after the last scroll.
///
/// The widget is only active on platforms without a scrollbar of their own
/// (Android, iOS and Fuchsia). Desktop platforms already draw a persistent one
/// through their [ScrollBehavior], so there the child is returned unchanged.
/// The exception is a horizontal scrollable: desktop scroll behaviors only
/// decorate the vertical axis, so a horizontal [axis] reveals on demand on
/// every platform instead of leaving the list without any thumb at all.
class AutoRevealScrollbar extends StatefulWidget {
  const AutoRevealScrollbar({
    super.key,
    required this.controller,
    required this.child,
    this.enabled = true,
    this.thickness = 6,
    this.axis = Axis.vertical,
    this.requireDragDetails = false,
  });

  /// The controller of the scrollable inside [child]; dragging the thumb moves
  /// the [ScrollPosition] attached to it.
  final ScrollController controller;

  /// The scrollable to decorate. It should use [controller] as its own.
  final Widget child;

  /// Whether the thumb may appear at all.
  ///
  /// The widget stays mounted when this is false so turning it on and off (the
  /// all-songs list changes sort) does not rebuild the scrollable and lose its
  /// scroll offset.
  final bool enabled;

  /// Thickness of the thumb, in logical pixels.
  final double thickness;

  /// The scroll axis the thumb belongs to. Notifications from a scrollable on
  /// the other axis are ignored, so a vertical list never reveals a thumb for
  /// a horizontal strip inside it.
  final Axis axis;

  /// Whether only scrolls driven by a user drag may reveal the thumb.
  ///
  /// Programmatic jumps and animations carry no [DragUpdateDetails]; enabling
  /// this keeps an initial `jumpTo` (for example restoring the current month
  /// on open) from flashing the thumb before the user has touched anything.
  /// Dragging the thumb itself is a drag as well, so it still reveals and
  /// stays interactive. Defaults to false to keep the existing reveal rule for
  /// every other caller.
  final bool requireDragDetails;

  @override
  State<AutoRevealScrollbar> createState() => _AutoRevealScrollbarState();
}

class _AutoRevealScrollbarState extends State<AutoRevealScrollbar>
    with SingleTickerProviderStateMixin {
  static const Duration _fadeInDuration = Duration(milliseconds: 160);
  static const Duration _fadeOutDuration = Duration(milliseconds: 260);
  static const Duration _revealWindow = Duration(milliseconds: 1200);
  static const Duration _hideDelay = Duration(milliseconds: 1500);
  static const int _revealUpdates = 3;
  static const double _revealViewports = 1.5;
  static const double _revealVelocity = 1500;
  static const double _thumbAlpha = 0.42;

  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: _fadeInDuration,
  );

  /// Monotonic clock for the reveal window; an [int] of microseconds so no
  /// [Duration] is allocated per scroll update.
  final Stopwatch _clock = Stopwatch()..start();

  Timer? _hideTimer;
  bool _revealed = false;

  /// Number of updates and cumulative distance in the current reveal window.
  int _windowStart = 0;
  int _windowUpdates = 0;
  double _windowDistance = 0;

  /// Pixels and time of the previous update, for the instantaneous velocity.
  double? _previousPixels;
  int? _previousPixelsAt;

  /// Pointers currently touching the list. The thumb must not hide under a
  /// resting finger: that would drop [RawScrollbar]'s drag recognizer in the
  /// middle of a press and leave the [ScrollPosition] held.
  int _pointersDown = 0;

  /// Desktop and web scrollbars are persistent already; only mobile needs one
  /// revealed on demand. [defaultTargetPlatform] rather than `Platform` so
  /// widget tests can exercise the reveal logic.
  static bool get _platformHasOwnScrollbar {
    switch (defaultTargetPlatform) {
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return true;
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.iOS:
        return false;
    }
  }

  @override
  void didUpdateWidget(AutoRevealScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _previousPixels = null;
      _previousPixelsAt = null;
      _windowStart = 0;
      _windowUpdates = 0;
      _windowDistance = 0;
    }
    if (oldWidget.enabled && !widget.enabled) {
      _hideTimer?.cancel();
      _hideTimer = null;
      _revealed = false;
      _fade.value = 0;
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _fade.dispose();
    super.dispose();
  }

  bool _handleNotification(ScrollNotification notification) {
    if (!widget.enabled) {
      return false;
    }
    // Only the list itself scrolls the thumb; a strip inside it on the other
    // axis says nothing about wanting the far end.
    if (notification.depth != 0 || notification.metrics.axis != widget.axis) {
      return false;
    }
    // A programmatic jump has no drag details. Callers that position their
    // scrollable in code on open opt out of revealing for it.
    if (widget.requireDragDetails &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails == null) {
      return false;
    }

    final now = _clock.elapsedMicroseconds;
    // Any scroll while the thumb is up pushes the deadline back; this mirrors
    // RawScrollbar's own fade timer, which also restarts per notification.
    if (_revealed) {
      _restartHideTimer();
    }

    if (notification is ScrollEndNotification) {
      final dragVelocity = notification.dragDetails?.velocity.pixelsPerSecond;
      final velocity = dragVelocity == null
          ? 0.0
          : (widget.axis == Axis.vertical ? dragVelocity.dy : dragVelocity.dx)
                .abs();
      if (velocity > _revealVelocity) {
        _reveal();
      }
      return false;
    }
    if (notification is! ScrollUpdateNotification) {
      return false;
    }

    if (now - _windowStart > _revealWindow.inMicroseconds) {
      _windowStart = now;
      _windowUpdates = 0;
      _windowDistance = 0;
    }
    _windowUpdates++;
    _windowDistance += notification.scrollDelta?.abs() ?? 0;

    final pixels = notification.metrics.pixels;
    final previousPixels = _previousPixels;
    final previousAt = _previousPixelsAt;
    var movingFast = false;
    if (previousPixels != null && previousAt != null) {
      final elapsed = now - previousAt;
      if (elapsed > 0 && elapsed < 200000) {
        movingFast =
            (pixels - previousPixels).abs() / (elapsed / 1e6) > _revealVelocity;
      }
    }
    _previousPixels = pixels;
    _previousPixelsAt = now;

    if (_windowUpdates >= _revealUpdates ||
        _windowDistance >
            _revealViewports * notification.metrics.viewportDimension ||
        movingFast) {
      _reveal();
    }
    return false;
  }

  void _reveal() {
    if (_revealed) {
      return;
    }
    _revealed = true;
    _restartHideTimer();
    _fade.duration = _fadeInDuration;
    _fade.forward();
  }

  void _restartHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = Timer(_hideDelay, _hideNow);
  }

  void _hideNow() {
    _hideTimer = null;
    if (!_revealed) {
      return;
    }
    if (_pointersDown > 0) {
      _restartHideTimer();
      return;
    }
    _revealed = false;
    _fade.duration = _fadeOutDuration;
    _fade.reverse();
  }

  void _handlePointerDown(PointerDownEvent event) {
    _pointersDown++;
  }

  void _handlePointerLift(PointerEvent event) {
    if (_pointersDown > 0) {
      _pointersDown--;
    }
    // The idle delay restarts from the finger lifting, not the last scroll.
    if (_pointersDown == 0 && _revealed) {
      _restartHideTimer();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Desktop ScrollBehaviors only add a persistent scrollbar to the vertical
    // axis. A horizontal call site has no platform thumb to defer to, so the
    // on-demand one is drawn everywhere.
    if (widget.axis == Axis.vertical && _platformHasOwnScrollbar) {
      return widget.child;
    }
    final textColor = colorManager.getSpecificTextColor();
    return Listener(
      onPointerDown: _handlePointerDown,
      onPointerUp: _handlePointerLift,
      onPointerCancel: _handlePointerLift,
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleNotification,
        child: AnimatedBuilder(
          animation: _fade,
          builder: (context, child) {
            final opacity = widget.enabled ? _fade.value : 0.0;
            return RawScrollbar(
              controller: widget.controller,
              // Always in the tree so the child is never rebuilt when the
              // thumb appears or fades; the color's alpha is the whole
              // visibility.
              thumbVisibility: true,
              interactive: widget.enabled && opacity > 0.01,
              thickness: widget.thickness,
              radius: const Radius.circular(3),
              minThumbLength: 36,
              thumbColor: textColor.withValues(alpha: _thumbAlpha * opacity),
              child: child!,
            );
          },
          child: widget.child,
        ),
      ),
    );
  }
}
