import 'package:material_ui/material_ui.dart';

/// Bumped whenever a service server is added, removed or renamed.
///
/// The tiles in "音乐源和服务" listen to the switch and the active server id,
/// not to the server objects themselves, so renaming the active server left the
/// old name on the list until the page was rebuilt. Saving from any service page
/// bumps this, and every service tile watches it.
final serviceSettingsRevision = ValueNotifier<int>(0);

void bumpServiceSettingsRevision() {
  serviceSettingsRevision.value++;
}
