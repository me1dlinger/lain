import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/data/ui_motion_settings.dart';
import 'package:lain/base/services/cover_palette.dart';
import 'package:lain/base/widgets/mesh_gradient_background.dart';

void main() {
  test('the fallback palette keeps a dark base and three or four fields', () {
    final palette = paletteFromBaseColor(const Color(0xFFFFE066));
    expect(palette.colors.length, inInclusiveRange(3, 4));
    // The base carries the lyrics, so it has to stay dark.
    expect(HSLColor.fromColor(palette.base).lightness, lessThanOrEqualTo(0.16));
    for (final color in palette.colors) {
      final hsl = HSLColor.fromColor(color);
      expect(hsl.lightness, inInclusiveRange(0.40, 0.61));
      expect(hsl.saturation, greaterThanOrEqualTo(0.5));
    }
    // Distinct tones, not four copies of the same colour.
    expect(palette.colors.toSet(), hasLength(palette.colors.length));
  });

  test('the dominant field stays on the cover hue', () {
    const cover = Color(0xFFFFE066);
    final palette = paletteFromBaseColor(cover);
    final coverHue = HSLColor.fromColor(cover).hue;
    final anchorHue = HSLColor.fromColor(palette.colors.first).hue;
    expect((anchorHue - coverHue).abs(), lessThan(1));
  });

  test(
    'a grey cover falls back to a tinted palette instead of a grey mesh',
    () {
      final palette = paletteFromBaseColor(Colors.grey);
      final anchor = HSLColor.fromColor(palette.colors.first);
      expect(anchor.hue, closeTo(208, 1));
      expect(anchor.saturation, greaterThan(0.5));
      expect(palette.colors.length, greaterThanOrEqualTo(3));
    },
  );

  testWidgets('the background paints the palette the cover notifier carries', (
    tester,
  ) async {
    final first = CoverPalette(
      base: const Color(0xFF101318),
      colors: const [Color(0xFFE0533D), Color(0xFF3D7BE0), Color(0xFFE0C63D)],
    );
    final second = CoverPalette(
      base: const Color(0xFF0D1712),
      colors: const [Color(0xFF2FB57A), Color(0xFF7FE0C3), Color(0xFFB5E02F)],
    );
    addTearDown(() {
      coverPaletteNotifier.value = paletteFromBaseColor(Colors.grey);
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerBackgroundSurface(
            color: Colors.black,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(find.byType(MeshGradientBackground), findsOneWidget);

    coverPaletteNotifier.value = first;
    await tester.pump();
    expect(
      tester
          .widget<MeshGradientBackground>(find.byType(MeshGradientBackground))
          .palette,
      first,
    );

    // A track change swaps the palette: the next song paints its own colours.
    coverPaletteNotifier.value = second;
    await tester.pump();
    expect(
      tester
          .widget<MeshGradientBackground>(find.byType(MeshGradientBackground))
          .palette,
      second,
    );

    // Unmount so the drift ticker does not outlive the test.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the mesh disappears when the listener turns it off', (
    tester,
  ) async {
    addTearDown(() => lyricsMeshGradientNotifier.value = true);
    lyricsMeshGradientNotifier.value = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlayerBackgroundSurface(
            color: Colors.black,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(find.byType(MeshGradientBackground), findsNothing);
  });

  testWidgets(
    'the mesh brightens for pastel/light pages and darkens for dark',
    (tester) async {
      addTearDown(() => lyricsPageThemeNotifier.value = ThemeType.vivid);
      lyricsPageThemeNotifier.value = ThemeType.light;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlayerBackgroundSurface(
              color: Colors.white,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      var mesh = tester.widget<MeshGradientBackground>(
        find.byType(MeshGradientBackground),
      );
      expect(mesh.bright, isTrue);

      lyricsPageThemeNotifier.value = ThemeType.dark;
      await tester.pump();
      mesh = tester.widget<MeshGradientBackground>(
        find.byType(MeshGradientBackground),
      );
      expect(mesh.bright, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
