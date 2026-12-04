import 'package:xml/xml.dart';

import 'lyric.dart' show parseTtmlTime;

/// A timed word (`<span begin=... end=...>text</span>`) inside a TTML
/// paragraph.
class TtmlWord {
  TtmlWord(this.element);

  final XmlElement element;

  Duration? get begin => parseTtmlTime(element.getAttribute('begin') ?? '');

  Duration? get end => parseTtmlTime(element.getAttribute('end') ?? '');

  String get text => element.innerText.trim();

  void setBegin(Duration? value) => _setTime(element, 'begin', value);

  void setEnd(Duration? value) => _setTime(element, 'end', value);

  void setText(String value) {
    element.children
      ..clear()
      ..add(XmlText(value));
  }

  void shift(Duration delta) {
    final start = begin;
    final stop = end;
    if (start != null) {
      setBegin(start + delta);
    }
    if (stop != null) {
      setEnd(stop + delta);
    }
  }

  bool get isTranslation => roleOf(element) == 'x-translation';

  bool get isRoman => roleOf(element) == 'x-roman';
}

/// One `<p>` of a TTML document.
class TtmlParagraph {
  TtmlParagraph(this.element);

  final XmlElement element;

  Duration? get begin {
    final explicit = parseTtmlTime(element.getAttribute('begin') ?? '');
    if (explicit != null) {
      return explicit;
    }
    for (final word in words) {
      final start = word.begin;
      if (start != null) {
        return start;
      }
    }
    return null;
  }

  Duration? get end => parseTtmlTime(element.getAttribute('end') ?? '');

  /// The sung words: timed spans that are not translations or romanisations.
  List<TtmlWord> get words {
    final result = <TtmlWord>[];
    for (final child in element.children.whereType<XmlElement>()) {
      if (child.name.local != 'span') {
        continue;
      }
      final role = roleOf(child);
      if (role == 'x-translation' || role == 'x-roman') {
        continue;
      }
      if (child.getAttribute('begin') == null) {
        continue;
      }
      result.add(TtmlWord(child));
    }
    return result;
  }

  List<String> get translations {
    final result = <String>[];
    for (final child in element.children.whereType<XmlElement>()) {
      if (roleOf(child) != 'x-translation') {
        continue;
      }
      final text = child.innerText.trim();
      if (text.isNotEmpty) {
        result.add(text);
      }
    }
    return result;
  }

  String get text => words.map((word) => word.text).join();

  void setBegin(Duration value) => element.setAttribute('begin', formatTtmlTime(value));

  /// Moves the whole line by [delta], including all of its words.
  void shift(Duration delta) {
    final start = begin;
    if (start == null) {
      return;
    }
    setBegin(start + delta);
    final stop = end;
    if (stop != null) {
      element.setAttribute('end', formatTtmlTime(stop + delta));
    }
    for (final word in words) {
      word.shift(delta);
    }
  }
}

/// TTML clock time (`HH:MM:SS.mmm`), which `parseTtmlTime` reads back.
String formatTtmlTime(Duration value) {
  final total = value.inMilliseconds;
  final hours = total ~/ 3600000;
  final minutes = (total % 3600000) ~/ 60000;
  final seconds = (total % 60000) ~/ 1000;
  final millis = total % 1000;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(hours)}:${two(minutes)}:${two(seconds)}.'
      '${millis.toString().padLeft(3, '0')}';
}

/// The `ttm:role` of [element] (`x-translation`, `x-roman`, ...), or null.
String? roleOf(XmlElement element) {
  const ttm = 'http://www.w3.org/ns/ttml#metadata';
  final namespaced = element.getAttribute('role', namespaceUri: ttm);
  if (namespaced != null) {
    return namespaced;
  }
  return element.getAttribute('ttm:role');
}

void _setTime(XmlElement element, String name, Duration? value) {
  if (value == null) {
    element.attributes.removeWhere((attribute) => attribute.name.local == name);
    return;
  }
  element.setAttribute(name, formatTtmlTime(value));
}

/// A TTML document opened for per-word editing.
///
/// The parsed document is kept as-is and mutated in place: `<head>`,
/// `<metadata>` (`amll:meta` ids, authors), translations and romanisations are
/// never rebuilt from the line view, so saving does not silently drop data that
/// the editor does not show.
class EditableTtml {
  EditableTtml._(this.document);

  final XmlDocument document;

  factory EditableTtml.parse(String text) =>
      EditableTtml._(XmlDocument.parse(text));

  List<TtmlParagraph> get paragraphs =>
      document.findAllElements('p', namespaceUri: '*').map(TtmlParagraph.new).toList();

  String serialize() => document.toXmlString();

  /// The paragraph being sung at [position], or the first one.
  int? paragraphIndexAt(Duration position) {
    final list = paragraphs;
    int? best;
    Duration? bestStart;
    for (var i = 0; i < list.length; i++) {
      final start = list[i].begin;
      if (start == null) {
        continue;
      }
      if (start <= position && (bestStart == null || start >= bestStart)) {
        best = i;
        bestStart = start;
      }
    }
    return best ?? (list.isEmpty ? null : 0);
  }

  /// Splits [paragraph]'s word at [wordIndex] at character [charIndex].
  ///
  /// Times are interpolated by character position when both boundaries are
  /// known, so the two halves stay in order. Returns the new (second) word, or
  /// null when the split would produce an empty side.
  TtmlWord? splitWordAt(
    TtmlParagraph paragraph,
    int wordIndex,
    int charIndex,
  ) {
    final words = paragraph.words;
    if (wordIndex < 0 || wordIndex >= words.length) {
      return null;
    }
    final word = words[wordIndex];
    final text = word.text;
    if (charIndex <= 0 || charIndex >= text.length) {
      return null;
    }
    final firstText = text.substring(0, charIndex);
    final secondText = text.substring(charIndex);
    final start = word.begin;
    final stop = word.end;
    Duration? boundary;
    if (start != null) {
      final span = (stop ?? start) - start;
      final ratio = charIndex / text.length;
      boundary =
          start + Duration(microseconds: (span.inMicroseconds * ratio).round());
    }
    word.setText(firstText);
    if (boundary != null) {
      word.setEnd(boundary);
    }
    // Copy the span so namespace/attributes survive, then keep only the new
    // boundaries and text.
    final second = word.element.copy();
    second.children.clear();
    second.attributes.clear();
    if (boundary != null) {
      second.setAttribute('begin', formatTtmlTime(boundary));
    }
    if (stop != null) {
      second.setAttribute('end', formatTtmlTime(stop));
    }
    second.children.add(XmlText(secondText));
    final parent = word.element.parent;
    if (parent == null) {
      return null;
    }
    final index = parent.children.indexOf(word.element);
    parent.children.insert(index + 1, second);
    return TtmlWord(second);
  }

  /// Merges [paragraph]'s word at [wordIndex] with the one after it.
  bool mergeWords(TtmlParagraph paragraph, int wordIndex) {
    final words = paragraph.words;
    if (wordIndex < 0 || wordIndex + 1 >= words.length) {
      return false;
    }
    final first = words[wordIndex];
    final second = words[wordIndex + 1];
    first.setText('${first.text}${second.text}');
    final stop = second.end;
    if (stop != null) {
      first.setEnd(stop);
    }
    second.element.parent?.children.remove(second.element);
    return true;
  }

  /// Aligns the whole paragraph to [position]: its begin moves to [position]
  /// and the words keep their relative offsets.
  void alignParagraph(TtmlParagraph paragraph, Duration position) {
    final start = paragraph.begin;
    if (start == null) {
      paragraph.setBegin(position);
      final words = paragraph.words;
      if (words.isNotEmpty && words.first.begin == null) {
        words.first.setBegin(position);
      }
      return;
    }
    paragraph.shift(position - start);
  }

  /// Ends the paragraph after its last word, so the next line can start.
  void closeParagraphAfterLastWord(TtmlParagraph paragraph) {
    final words = paragraph.words;
    if (words.isEmpty) {
      return;
    }
    final last = words.last;
    final stop = last.end ?? last.begin;
    if (stop != null) {
      paragraph.element.setAttribute('end', formatTtmlTime(stop));
    }
  }
}
