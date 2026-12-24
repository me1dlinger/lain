import 'package:material_ui/material_ui.dart';
import 'package:lain/base/data/player_cover_style.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/widgets/cover_art_widget.dart';
import 'package:lain/base/widgets/vinyl_disc.dart';

/// The compact cover shown in the floating play bar / bottom control. It
/// follows the player's cover style so a Hero flight between the bar and the
/// player never flashes a square cover when the player is set to vinyl: both
/// ends of the flight (and any shuttle fallback) draw the same shape.
class MiniPlayerCover extends StatelessWidget {
  final MyPicture? picture;
  final double size;
  final double borderRadius;

  const MiniPlayerCover({
    super.key,
    required this.picture,
    required this.size,
    this.borderRadius = 3,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PlayerCoverStyle>(
      valueListenable: playerCoverStyleNotifier,
      builder: (context, style, child) {
        if (style == PlayerCoverStyle.vinyl) {
          return VinylDisc(picture: picture, size: size);
        }
        return CoverArtWidget(
          size: size,
          borderRadius: borderRadius,
          picture: picture,
          useResize: false,
        );
      },
    );
  }
}