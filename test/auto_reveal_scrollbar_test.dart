import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/widgets/auto_reveal_scrollbar.dart';

void main() {
  /// Runs [body] as if on [platform]. The override is restored before the body
  /// returns so Flutter's debug-variable invariant check stays happy.
  Future<void> onPlatform(
    TargetPlatform platform,
    Future<void> Function() body,
  ) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  double thumbAlpha(WidgetTester tester) {
    final bar = tester.widget<RawScrollbar>(find.byType(RawScrollbar));
    return bar.thumbColor?.a ?? 0;
  }

  bool isInteractive(WidgetTester tester) =>
      tester.widget<RawScrollbar>(find.byType(RawScrollbar)).interactive ??
      false;

  Future<ScrollController> pumpList(
    WidgetTester tester, {
    bool enabled = true,
  }) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AutoRevealScrollbar(
            controller: controller,
            enabled: enabled,
            child: ListView.builder(
              controller: controller,
              itemCount: 200,
              itemExtent: 48,
              itemBuilder: (context, index) => Text('row $index'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  Future<void> dragUp(WidgetTester tester, {int moves = 5}) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    for (var i = 0; i < moves; i++) {
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    // Let the fade-in animation finish.
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<ScrollController> pumpStrip(
    WidgetTester tester, {
    bool requireDragDetails = true,
  }) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AutoRevealScrollbar(
            controller: controller,
            thickness: 4,
            axis: Axis.horizontal,
            requireDragDetails: requireDragDetails,
            child: SingleChildScrollView(
              controller: controller,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < 60; i++)
                    SizedBox(width: 48, height: 80, child: Text('col $i')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return controller;
  }

  /// Drags the strip left by [moves] * 60px and pauses before lifting so the
  /// scroll position is predictable (no fling).
  Future<void> dragSideways(WidgetTester tester, {int moves = 5}) async {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(SingleChildScrollView)),
    );
    for (var i = 0; i < moves; i++) {
      await gesture.moveBy(const Offset(-60, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    // Let the fade-in animation finish.
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('the thumb stays hidden until the user asks to scroll far', (
    tester,
  ) async {
    await onPlatform(TargetPlatform.android, () async {
      await pumpList(tester);
      expect(thumbAlpha(tester), 0);
      expect(isInteractive(tester), isFalse);

      await dragUp(tester);
      expect(thumbAlpha(tester), greaterThan(0.3));
      expect(isInteractive(tester), isTrue);
    });
  });

  testWidgets('a short drag is not scroll intent', (tester) async {
    await onPlatform(TargetPlatform.android, () async {
      await pumpList(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
      expect(thumbAlpha(tester), 0);
    });
  });

  testWidgets('the thumb fades out about 1.5s after the last scroll', (
    tester,
  ) async {
    await onPlatform(TargetPlatform.android, () async {
      await pumpList(tester);
      await dragUp(tester);
      expect(thumbAlpha(tester), greaterThan(0.3));

      // 1.2s of stillness still keeps the thumb on screen.
      await tester.pump(const Duration(milliseconds: 1200));
      expect(thumbAlpha(tester), greaterThan(0.3));

      // The 1.5s timer fires during this pump and starts the fade-out.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 300));
      expect(thumbAlpha(tester), 0);
      expect(isInteractive(tester), isFalse);
    });
  });

  testWidgets('a thumb held by a finger does not fade away under it', (
    tester,
  ) async {
    await onPlatform(TargetPlatform.android, () async {
      await pumpList(tester);
      await dragUp(tester);
      expect(thumbAlpha(tester), greaterThan(0.3));

      // Rest a finger on the list; hiding now would drop the drag recognizer
      // of the scrollbar thumb while the finger is still on it.
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(thumbAlpha(tester), greaterThan(0.3));

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pump(const Duration(milliseconds: 300));
      expect(thumbAlpha(tester), 0);
    });
  });

  testWidgets('a disabled scrollbar never reveals', (tester) async {
    await onPlatform(TargetPlatform.android, () async {
      await pumpList(tester, enabled: false);
      await dragUp(tester);
      expect(thumbAlpha(tester), 0);
      expect(isInteractive(tester), isFalse);
    });
  });

  testWidgets('desktop platforms keep their own scrollbar', (tester) async {
    await onPlatform(TargetPlatform.macOS, () async {
      await pumpList(tester);
      expect(find.byType(RawScrollbar), findsNothing);
      expect(find.byType(ListView), findsOneWidget);
    });
  });

  testWidgets(
    'a programmatic jump reveals the thumb unless drags are required',
    (tester) async {
      await onPlatform(TargetPlatform.android, () async {
        final controller = await pumpList(tester);
        controller.jumpTo(1500);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(thumbAlpha(tester), greaterThan(0.3));
      });
    },
  );

  testWidgets(
    'a programmatic jump on a horizontal strip keeps the thumb hidden',
    (tester) async {
      await onPlatform(TargetPlatform.android, () async {
        final controller = await pumpStrip(tester);
        expect(thumbAlpha(tester), 0);

        // The report jumps over a viewport's worth of columns to the current
        // month; that used to count as scroll intent.
        controller.jumpTo(1500);
        await tester.pump(const Duration(milliseconds: 200));
        expect(controller.offset, 1500);
        expect(thumbAlpha(tester), 0);
        expect(isInteractive(tester), isFalse);

        await tester.pump(const Duration(seconds: 2));
        expect(thumbAlpha(tester), 0);
      });
    },
  );

  testWidgets('a horizontal drag reveals the thumb and lets it be dragged', (
    tester,
  ) async {
    await onPlatform(TargetPlatform.android, () async {
      final controller = await pumpStrip(tester);
      await dragSideways(tester);
      expect(thumbAlpha(tester), greaterThan(0.3));
      expect(isInteractive(tester), isTrue);

      // The thumb sits along the bottom edge; drag it further right and the
      // strip follows.
      final strip = tester.getRect(find.byType(AutoRevealScrollbar));
      final maxExtent = controller.position.maxScrollExtent;
      final viewport = controller.position.viewportDimension;
      final contentExtent = maxExtent + viewport;
      final thumbLength = (viewport * viewport / contentExtent).clamp(
        36.0,
        viewport,
      );
      final movable = viewport - thumbLength;
      final thumbLeft =
          strip.left +
          (movable == 0 ? 0 : controller.offset / maxExtent * movable);
      final before = controller.offset;
      final gesture = await tester.startGesture(
        Offset(thumbLeft + thumbLength / 2, strip.bottom - 2),
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 200));
      expect(controller.offset, greaterThan(before + 20));
    });
  });

  testWidgets('desktop keeps the auto-reveal thumb for horizontal strips', (
    tester,
  ) async {
    // Desktop ScrollBehaviors only decorate the vertical axis; a horizontal
    // strip has no platform thumb to defer to.
    await onPlatform(TargetPlatform.macOS, () async {
      await pumpStrip(tester);
      expect(find.byType(RawScrollbar), findsOneWidget);
    });
  });
}
