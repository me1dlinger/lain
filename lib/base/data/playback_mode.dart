import 'package:material_ui/material_ui.dart';

/// How a stream shares the output device with other apps.
///
/// Android arbitrates this through audio focus (exclusive / duck / mix); the
/// desktop backends have no such notion, so the setting exists everywhere and
/// is applied where the platform supports it.
enum AudioPlaybackMode {
  /// Takes the audio output for itself: other apps go silent.
  exclusive,

  /// Other apps keep playing, and this app lowers its own volume while they do.
  duck,

  /// Everything mixes, like a desktop player.
  mix,
}

/// The playback mode in effect.
///
/// Playback mode is fixed to [AudioPlaybackMode.mix]: the picker is hidden and
/// the saved choice from an older install is ignored. This notifier enforces
/// that at the source, so neither a stale `setting.json`, a settings backup nor
/// any remaining UI can put the app back into exclusive/duck.
class _MixOnlyPlaybackModeNotifier extends ValueNotifier<AudioPlaybackMode> {
  _MixOnlyPlaybackModeNotifier() : super(AudioPlaybackMode.mix);

  @override
  AudioPlaybackMode get value => AudioPlaybackMode.mix;

  @override
  set value(AudioPlaybackMode mode) {
    // Deliberately ignore [mode]; mix is the only supported value.
  }
}

final playbackModeNotifier = _MixOnlyPlaybackModeNotifier();

AudioPlaybackMode defaultPlaybackMode() => AudioPlaybackMode.mix;
