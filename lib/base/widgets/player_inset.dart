import 'package:material_ui/material_ui.dart';
import 'package:lain/base/audio_handler.dart';
import 'package:lain/base/utils/media_query.dart';

/// The play bar floats over every page pushed on top of the root, so a page's
/// last row would sit underneath it. This is the bottom padding such a page
/// needs: room for the bar only while a song is loaded, and the page's own
/// padding otherwise.
double playBarBottomInset(BuildContext context, {double base = 30}) {
  // The bar is drawn over the page on a phone-sized window; a wide window
  // shows the settings panel with no bar over it.
  if (isTooNarrow(context) && currentSongNotifier.value != null) {
    return base + 84;
  }
  return base;
}
