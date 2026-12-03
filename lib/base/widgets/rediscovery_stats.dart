import 'package:material_ui/material_ui.dart';
import 'package:lain/base/asset_images.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/services/color_manager.dart';

/// A song's play count with the same outline triangle the rest of the app
/// uses for "times played".
class PlayCountStat extends StatelessWidget {
  final MyAudioMetadata song;
  final double fontSize;
  final Color? color;

  const PlayCountStat({
    super.key,
    required this.song,
    this.fontSize = 11,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tint =
        color ?? colorManager.getSpecificTextColor().withAlpha(155);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ImageIcon(playOutlinedImage, size: fontSize + 2, color: tint),
        const SizedBox(width: 2),
        Text(
          '${song.playCount}',
          style: TextStyle(
            fontSize: fontSize,
            height: 1.2,
            fontWeight: FontWeight.w500,
            color: tint,
          ),
        ),
      ],
    );
  }
}

/// The date part of a library timestamp, shared by the "last played" and
/// "added" stats. A missing date is shown as a dash rather than hiding the
/// whole line, so a mixed library still lines up.
String libraryDateText(DateTime? date) {
  if (date == null) {
    return '—';
  }
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

/// A single quiet icon + date, used for "added on" and "played on" lines.
class LibraryTimeStat extends StatelessWidget {
  final DateTime? date;
  final IconData icon;
  final double fontSize;
  final Color? color;

  const LibraryTimeStat({
    super.key,
    required this.date,
    required this.icon,
    this.fontSize = 10.5,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tint =
        color ?? colorManager.getSpecificTextColor().withAlpha(155);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: fontSize, color: tint),
        const SizedBox(width: 3),
        Text(
          libraryDateText(date),
          style: TextStyle(
            fontSize: fontSize,
            height: 1.2,
            fontWeight: FontWeight.w500,
            color: tint,
          ),
        ),
      ],
    );
  }
}

/// The two facts that make a "long time no see" song worth meeting again:
/// how often it was played, and when that last happened. Icons and numbers
/// only - no labels, so the row stays quiet next to the song text.
class RediscoveryStats extends StatelessWidget {
  final MyAudioMetadata song;
  final double fontSize;
  final Color? color;

  const RediscoveryStats({
    super.key,
    required this.song,
    this.fontSize = 11,
    this.color,
  });

  static String dateText(DateTime? date) => libraryDateText(date);

  @override
  Widget build(BuildContext context) {
    final tint =
        color ?? colorManager.getSpecificTextColor().withAlpha(155);
    final style = TextStyle(
      fontSize: fontSize,
      height: 1.2,
      fontWeight: FontWeight.w500,
      color: tint,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayCountStat(song: song, fontSize: fontSize, color: tint),
        const SizedBox(width: 9),
        Icon(Icons.schedule_rounded, size: fontSize, color: tint),
        const SizedBox(width: 3),
        Text(dateText(song.lastPlayed), style: style),
      ],
    );
  }
}
