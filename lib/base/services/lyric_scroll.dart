import 'package:flutter/animation.dart';

/// How the lyric list should move for the line that just became current.
///
/// The list used to jump to the new line and then sit still for the whole line,
/// which reads as a step per line. Instead the glide now runs over the line's
/// own remaining duration (clamped), so the text keeps drifting slowly and the
/// next line arrives in place exactly when it becomes current. That is the
/// continuous feel of the karaoke fill, extended to the whole list.
class LyricScrollPlan {
  const LyricScrollPlan({required this.duration, required this.curve});

  final Duration duration;
  final Curve curve;
}

/// Plans the glide from the current line to the next one.
///
/// [nextLineStart] is null for the last line of the song, which falls back to a
/// plain ease-out move that re-aligns the current line. Very short lines get the
/// minimum duration so the movement stays readable, and very long ones are
/// capped so the list never appears frozen.
LyricScrollPlan planLyricScroll({
  required Duration position,
  required Duration lineStart,
  required Duration? nextLineStart,
  Duration min = const Duration(milliseconds: 320),
  Duration max = const Duration(milliseconds: 1600),
  Duration fallback = const Duration(milliseconds: 480),
}) {
  final next = nextLineStart;
  if (next == null) {
    return LyricScrollPlan(duration: fallback, curve: Curves.easeOutCubic);
  }
  var remaining = next - position;
  if (remaining < min) {
    remaining = min;
  } else if (remaining > max) {
    remaining = max;
  }
  // A linear glide is what makes the movement continuous: easing each line
  // separately would pulse once per line.
  return LyricScrollPlan(duration: remaining, curve: Curves.linear);
}
