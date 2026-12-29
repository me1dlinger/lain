import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/widgets/vivid_backdrop.dart';
import 'package:lain/layer/layers_manager.dart';

void main() {
  tearDown(() {
    mainPageThemeNotifier.value = ThemeType.vivid;
    pageBackgroundColor.valueNotifier.value = const Color.fromARGB(
      100,
      245,
      245,
      245,
    );
  });

  testWidgets('a vivid backdrop without a cover blurs a grey field', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: VividCoverBackdrop(
          picture: null,
          tint: Color(0xFFF2E9FF),
          overlayAlpha: 100,
          child: Center(child: Text('page')),
        ),
      ),
    );
    expect(find.text('page'), findsOneWidget);
    // No fallback note, and the grey stand-in takes the place of the artwork
    // under the blur layer.
    expect(find.byType(ImageIcon), findsNothing);
    expect(find.byType(VividGreyBackdrop), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    final white = tester
        .widgetList<ColoredBox>(find.byType(ColoredBox))
        .where((box) => box.color == Colors.white);
    expect(white, isEmpty);
  });

  testWidgets('a vivid root layer without a cover blurs its grey backdrop', (
    tester,
  ) async {
    mainPageThemeNotifier.value = ThemeType.vivid;
    pageBackgroundColor.valueNotifier.value = const Color.fromARGB(
      100,
      245,
      245,
      245,
    );
    final page = LayersManager().createPage(const Center(child: Text('home')));
    await tester.pumpWidget(MaterialApp(home: page));
    expect(find.text('home'), findsOneWidget);
    expect(find.byType(ImageIcon), findsNothing);
    expect(find.byType(VividGreyBackdrop), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
    final material = tester.widget<Material>(
      find
          .ancestor(of: find.text('home'), matching: find.byType(Material))
          .first,
    );
    // The page surface is the normal translucent vivid wash over the blurred
    // grey field, not an opaque white replacement.
    expect(material.color, pageBackgroundColor.value);
    expect(material.color, isNot(Colors.white));
  });
}
