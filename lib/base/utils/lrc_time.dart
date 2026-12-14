/// Timestamp tags as they appear in LRC / Enhanced LRC text.
///
/// The canonical tag is `[mm:ss.xx]`, but files in the wild also use `[mm:ss]`,
/// `[mm:ss:xx]`, angle brackets `<mm:ss.xx>`, minutes longer than 99, and a
/// karaoke range suffix between the time and the closing bracket
/// (`[00:12.30-1]`, `[00:12.30-00:15.00]`). The suffix marks where a line or
/// a word ends; it is not a second start time, so it is matched and ignored
/// rather than joining the parse.
///
/// Both the playback parser and the timeline editor use this one pattern so a
/// lyric is never readable in one place and rejected in the other.
const String lrcTimestampPattern =
    r'[\[<](\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?'
    r'(?:\s*[-+]\s*(?:\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?|\d+))?[\]>]';

/// A single timestamp tag anywhere in a line.
final RegExp lrcTimestampTag = RegExp(lrcTimestampPattern);

/// A line that starts with a timestamp tag.
final RegExp lrcLineTimestamp = RegExp('^\\s*$lrcTimestampPattern');

/// Whether any line of a multi-line document starts with a timestamp tag.
final RegExp lrcAnyLineTimestamp = RegExp(
  '^\\s*$lrcTimestampPattern',
  multiLine: true,
);

/// The time of a tag matched by [lrcTimestampTag] / [lrcLineTimestamp].
///
/// A missing fraction (`[00:01]`) reads as zero milliseconds; a one- or
/// two-digit fraction is tenths / hundredths (`[00:01.5]` = 1500ms).
Duration parseLrcTimestamp(RegExpMatch match) {
  final minutes = int.parse(match.group(1)!);
  final seconds = int.parse(match.group(2)!);
  final fraction = match.group(3);
  final milliseconds = fraction == null
      ? 0
      : int.parse(fraction.padRight(3, '0'));
  return Duration(
    minutes: minutes,
    seconds: seconds,
    milliseconds: milliseconds,
  );
}
