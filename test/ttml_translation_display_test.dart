import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';
import 'package:material_ui/material_ui.dart';

const _ttml = '''<tt xmlns="http://www.w3.org/ns/ttml"
  xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
  <p begin="00:13.735" end="00:16.535">
    <span begin="00:13.735" end="00:14.054">君</span><span begin="00:14.054" end="00:14.214">が</span>
    <span begin="00:14.214" end="00:16.535">持ってきた漫画</span>
    <span ttm:role="x-translation" xml:lang="zh-CN">看着你所带来的漫画</span>
  </p>
</div></body></tt>''';

void main() {
  test('TTML translations are attached to the sung line', () {
    final result = ParsedLyrics();
    applyTtmlParsing(
      result,
      _ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    expect(result.lines.single.translates, ['看着你所带来的漫画']);
  });

  test('a local TTML sidecar wins over the embedded lyric tag', () {
    final ttml = _ttml;
    expect(
      chooseLocalLyrics(embedded: '[00:01.00]old lyric', ttmlSidecar: ttml),
      ttml,
    );
    expect(
      chooseLocalLyrics(embedded: '[00:01.00]tag', ttmlSidecar: ''),
      '[00:01.00]tag',
    );
    expect(
      chooseLocalLyrics(embedded: '', ttmlSidecar: 'not ttml'),
      isNull,
    );
  });

  testWidgets('the karaoke line renders its translation', (tester) async {
    final result = ParsedLyrics();
    applyTtmlParsing(
      result,
      _ttml,
      noLyricsMessage: 'none',
      parseFailedMessage: 'failed',
    );
    final line = result.lines.first;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricLineWidget(
            index: 0,
            line: line,
            expanded: false,
            isKaraoke: true,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('看着你所带来的漫画'), findsOneWidget);
  });
}
