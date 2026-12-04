import 'package:flutter_test/flutter_test.dart';
import 'package:lain/base/services/ttml_editor.dart';

const _sample = '''<tt xmlns="http://www.w3.org/ns/ttml"
  xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
  xmlns:amll="http://www.example.com/ns/amll">
<head><metadata>
  <amll:meta key="ncmMusicId" value="42"/>
  <amll:meta key="musicName" value="song"/>
</metadata></head>
<body><div>
  <p begin="00:01.000" end="00:03.000">
    <span begin="00:01.000" end="00:02.000">ab</span><span begin="00:02.000" end="00:03.000">cd</span>
    <span ttm:role="x-translation">译</span>
  </p>
  <p begin="00:04.000" end="00:05.000"><span begin="00:04.000" end="00:05.000">ef</span></p>
</div></body></tt>''';

void main() {
  test('parses paragraphs, words and translations', () {
    final ttml = EditableTtml.parse(_sample);
    expect(ttml.paragraphs, hasLength(2));
    final first = ttml.paragraphs.first;
    expect(first.text, 'abcd');
    expect(first.words, hasLength(2));
    expect(first.translations, ['译']);
    expect(first.begin, const Duration(seconds: 1));
    expect(first.end, const Duration(seconds: 3));
    expect(first.words.first.begin, const Duration(seconds: 1));
    expect(first.words.last.end, const Duration(seconds: 3));
  });

  test('splits a word and interpolates the boundary time', () {
    final ttml = EditableTtml.parse(_sample);
    final paragraph = ttml.paragraphs.first;
    final second = ttml.splitWordAt(paragraph, 0, 1);
    expect(second, isNotNull);
    final words = paragraph.words;
    expect(words.map((w) => w.text), ['a', 'b', 'cd']);
    expect(words[0].begin, const Duration(seconds: 1));
    expect(words[0].end, const Duration(milliseconds: 1500));
    expect(words[1].begin, const Duration(milliseconds: 1500));
    expect(words[1].end, const Duration(seconds: 2));
  });

  test('merging words keeps the outer boundaries', () {
    final ttml = EditableTtml.parse(_sample);
    final paragraph = ttml.paragraphs.first;
    expect(ttml.mergeWords(paragraph, 0), isTrue);
    final words = paragraph.words;
    expect(words, hasLength(1));
    expect(words.single.text, 'abcd');
    expect(words.single.begin, const Duration(seconds: 1));
    expect(words.single.end, const Duration(seconds: 3));
  });

  test('aligning a paragraph shifts its words by the same delta', () {
    final ttml = EditableTtml.parse(_sample);
    final paragraph = ttml.paragraphs.first;
    ttml.alignParagraph(paragraph, const Duration(seconds: 10));
    expect(paragraph.begin, const Duration(seconds: 10));
    expect(paragraph.words.first.begin, const Duration(seconds: 10));
    expect(paragraph.words.last.end, const Duration(seconds: 12));
  });

  test('serialize keeps metadata, translations and the edited words', () {
    final ttml = EditableTtml.parse(_sample);
    ttml.splitWordAt(ttml.paragraphs.first, 0, 1);
    final text = ttml.serialize();
    expect(text, contains('ncmMusicId'));
    expect(text, contains('x-translation'));
    expect(text, contains('译'));

    final reparsed = EditableTtml.parse(text);
    final paragraphs = reparsed.paragraphs;
    expect(paragraphs, hasLength(2));
    expect(paragraphs.first.words.map((w) => w.text), ['a', 'b', 'cd']);
    expect(paragraphs.first.translations, ['译']);
  });

  test('paragraph lookup follows the playhead', () {
    final ttml = EditableTtml.parse(_sample);
    expect(ttml.paragraphIndexAt(Duration.zero), 0);
    expect(ttml.paragraphIndexAt(const Duration(seconds: 2)), 0);
    expect(ttml.paragraphIndexAt(const Duration(seconds: 4)), 1);
    expect(ttml.paragraphIndexAt(const Duration(seconds: 9)), 1);
  });
}
