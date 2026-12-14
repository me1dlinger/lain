import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/widgets/backdrop_tint.dart';
import 'package:lain/layer/lyrics_page_layer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('surfaceTintOf', () {
    testWidgets('a page lends its own cover tint to surfaces opened from it', (
      tester,
    ) async {
      final tint = ValueNotifier<Color?>(const Color(0xFF102030));
      late ValueListenable<Color?>? seen;

      await tester.pumpWidget(
        MaterialApp(
          home: BackdropTintScope(
            tint: tint,
            child: Builder(
              builder: (context) {
                seen = surfaceTintOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(seen, same(tint));
      expect(seen?.value, const Color(0xFF102030));
    });

    testWidgets('without a page scope, an open sheet lends its tint', (
      tester,
    ) async {
      final sheetTint = ValueNotifier<Color?>(const Color(0xFF445566));
      final previous = activeSheetTint.value;
      activeSheetTint.value = sheetTint;
      addTearDown(() => activeSheetTint.value = previous);

      late ValueListenable<Color?>? seen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              seen = surfaceTintOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(seen, same(sheetTint));
    });

    testWidgets('the player cover tints surfaces opened over the player', (
      tester,
    ) async {
      final previous = activeSheetTint.value;
      activeSheetTint.value = null;
      displayLyricsPageNotifier.value = true;
      playerBackdropTint.value = const Color(0xFF778899);
      addTearDown(() {
        activeSheetTint.value = previous;
        displayLyricsPageNotifier.value = false;
        playerBackdropTint.value = null;
      });

      late ValueListenable<Color?>? seen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              seen = surfaceTintOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(seen, same(playerBackdropTint));
      expect(seen?.value, const Color(0xFF778899));
    });

    testWidgets('outside any page nothing is borrowed', (tester) async {
      final previous = activeSheetTint.value;
      activeSheetTint.value = null;
      displayLyricsPageNotifier.value = false;
      addTearDown(() => activeSheetTint.value = previous);

      late ValueListenable<Color?>? seen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              seen = surfaceTintOf(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(seen, isNull);
    });
  });
}
