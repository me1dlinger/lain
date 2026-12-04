import 'package:flutter/animation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric_scroll.dart';

void main() {
  test('glide covers the remaining line and stays linear', () {
    final plan = planLyricScroll(
      position: const Duration(seconds: 10),
      lineStart: const Duration(seconds: 10),
      nextLineStart: const Duration(seconds: 10, milliseconds: 600),
    );
    expect(plan.duration, const Duration(milliseconds: 600));
    expect(plan.curve, Curves.linear);
  });

  test('very short lines get the minimum duration', () {
    final plan = planLyricScroll(
      position: const Duration(seconds: 10),
      lineStart: const Duration(seconds: 10),
      nextLineStart: const Duration(seconds: 10, milliseconds: 50),
    );
    expect(plan.duration, const Duration(milliseconds: 320));
  });

  test('very long lines are capped so the list never looks frozen', () {
    final plan = planLyricScroll(
      position: const Duration(seconds: 10),
      lineStart: const Duration(seconds: 10),
      nextLineStart: const Duration(seconds: 16),
    );
    expect(plan.duration, const Duration(milliseconds: 1600));
  });

  test('a position already past the next line still moves at the minimum', () {
    final plan = planLyricScroll(
      position: const Duration(seconds: 12),
      lineStart: const Duration(seconds: 10),
      nextLineStart: const Duration(seconds: 11),
    );
    expect(plan.duration, const Duration(milliseconds: 320));
  });

  test('the last line falls back to an eased re-align', () {
    final plan = planLyricScroll(
      position: const Duration(seconds: 10),
      lineStart: const Duration(seconds: 10),
      nextLineStart: null,
    );
    expect(plan.duration, const Duration(milliseconds: 480));
    expect(plan.curve, Curves.easeOutCubic);
  });
}
