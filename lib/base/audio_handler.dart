import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:lain/base/data/config.dart';
import 'package:lain/base/data/car_display.dart';
import 'package:lain/base/data/classic_bluetooth_broadcast.dart';
import 'package:lain/base/data/cover_broadcast_mode.dart';
import 'package:lain/base/data/cache_download_settings.dart';
import 'package:lain/base/data/lan_direct_setting.dart';
import 'package:lain/base/data/loader.dart';
import 'package:lain/base/data/playback_journal.dart';
import 'package:lain/base/data/playlist.dart';
import 'package:lain/base/data/transition_settings.dart';
import 'package:lain/base/services/background_task_service.dart';
import 'package:lain/base/services/ab_loop.dart';
import 'package:lain/base/services/broadcast_inspector.dart';
import 'package:lain/base/services/car_protocol_diagnostics.dart';
import 'package:lain/base/services/home_widget_service.dart';
import 'package:lain/base/services/interaction.dart';
import 'package:lain/base/services/mobile_data_notice.dart';
import 'package:lain/base/services/my_window_listener.dart';
import 'package:lain/base/services/personal_scrobble.dart';
import 'package:lain/base/services/cover_palette.dart';
import 'package:lain/base/services/picture_service.dart';
import 'package:lain/base/services/play_queue_logic.dart';
import 'package:lain/base/services/stream_relay.dart';
import 'package:lain/base/services/equivalent_track.dart';
import 'package:lain/base/services/transition_planner.dart';
import 'package:lain/base/services/stream_client.dart';
import 'package:lain/base/services/taskbar_service.dart';
import 'package:lain/base/services/webdav_client.dart';
import 'package:lain/base/services/color_manager.dart';
import 'package:lain/base/services/cover_service.dart';
import 'package:lain/base/services/cover_backdrop_cache.dart';
import 'package:lain/base/services/cover_shadow_cache.dart';
import 'package:lain/base/app.dart';
import 'package:lain/base/services/logger.dart';
import 'package:lain/base/services/lyric.dart';
import 'package:lain/base/services/media_session_item.dart';
import 'package:lain/base/services/media_art.dart';
import 'package:lain/base/services/media_broadcast.dart';
import 'package:lain/base/services/audio_focus.dart';
import 'package:lain/base/services/audio_focus_service.dart';
import 'package:lain/base/services/audio_output.dart';
import 'package:lain/base/data/playback_mode.dart';
import 'package:lain/base/data/playback_effect_settings.dart';
import 'package:lain/base/utils/dynamic_lyrics_page_route.dart';
import 'package:lain/base/utils/common_utils.dart';
import 'package:lain/base/utils/path.dart';
import 'package:lain/base/data/dsp.dart';
import 'package:lain/base/data/usb_output_settings.dart';
import 'package:lain/base/services/usb_dac_service.dart';
import 'package:lain/base/services/usb_dac_exclusive.dart';
import 'package:lain/base/widgets/lyric_list_view.dart';
import 'package:lain/base/data/history.dart';
import 'package:lain/base/data/stats.dart';
import 'package:lain/layer/layers_manager.dart';
import 'package:lain/base/utils/contrast_color_generator.dart';
import 'package:lain/base/data/library.dart';
import 'package:lain/base/my_audio_metadata.dart';
import 'package:lain/base/utils/metadata_utils.dart';
import 'package:lain/layer/lyrics_page_layer.dart';
import 'dart:async';

import 'package:lain/portrait_view/sleep_timer.dart';

late AudioSession _session;

late MyAudioHandler audioHandler;

List<MyAudioMetadata> playQueue = [];
String? playQueueForStreamId;

final ValueNotifier<MyAudioMetadata?> currentSongNotifier = ValueNotifier(null);
final isPlayingNotifier = ValueNotifier(false);

/// True while a volume fade is in progress; the transport button shows a
/// progress ring instead of pretending the new state was instant.
final isAudioFadingNotifier = ValueNotifier(false);
final playModeNotifier = ValueNotifier(0);
final volumeNotifier = ValueNotifier(0.3);

final autoPlayOnStartupNotifier = ValueNotifier(false);

final currentLyricsIndexNotifier = ValueNotifier(-1);

/// Whether lyric lines are broadcast to a car head unit (the settings tile
/// "broadcast lyrics"). Named for Core's control centre when this was a
/// notification feature; the stored key is kept so an existing setting carries
/// over.
///
/// On: the primary line is the current lyric line and the secondary one is
/// `artist - title`. Off: plain track metadata, and no metadata update
/// per lyric line at all - each one is a full AVRCP/`MediaSession` read on the
/// head unit.
final controlCenterLyricsNotifier = ValueNotifier(false);

/// Whether the media session carries artwork at all. Independent of how the
/// cover is delivered: turning it off lets a car that struggles with artwork
/// (or a driver who only wants the text) skip it entirely.
final broadcastCoverNotifier = ValueNotifier(true);

bool loadingSong = false;

Future<void> initAudioService() async {
  MediaKit.ensureInitialized();
  audioHandler = await AudioService.init(
    builder: () => MyAudioHandler(),

    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.meidlinger.lain',
      androidNotificationChannelName: 'Lain',
      // A dedicated monochrome glyph for the status-bar notification instead
      // of the launcher tile, whose opaque background would render as a solid
      // square in the system's silhouette mask. The name is resolved at
      // runtime, so `res/raw/keep.xml` keeps the drawable in release builds;
      // without it the shrinker strips the resource and starting playback
      // crashes with "invalid notification (no valid small icon)".
      androidNotificationIcon: 'drawable/ic_notification',
      // A local track whose broadcast copy is not ready yet is published with
      // the original cover file so the first item still carries artwork; this
      // makes the Android session decode that file at a bounded size instead of
      // allocating a multi-megapixel bitmap (which took long enough to be the
      // delay on the very first play of an album).
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
      // Keep the foreground service alive across a pause.
      //
      // With the default (true) the service leaves the foreground on pause,
      // and the next play has to restart it from the background. On Android 12+
      // that restart throws ForegroundServiceStartNotAllowedException before
      // audio_service can call MediaSession.setActive(true) (see its
      // enterPlayingState()), so a play command that arrives from a car head
      // unit leaves the app audible but with an inactive session - the unit
      // then keeps showing its previous (empty) item, "not provided".
      //
      // Continuing in the foreground avoids that restart entirely. The
      // notification is no longer pinned (the two settings are mutually
      // exclusive in AudioServiceConfig), which is harmless: the playback
      // controls still keep the service and the session alive.
      androidStopForegroundOnPause: false,
    ),
  );
  _session = await AudioSession.instance;
  await audioHandler.startClassicBluetoothMonitoring();
  // Configure for the playback mode in effect (the handler re-reads the
  // setting from disk when it starts, so this is the persisted choice).
  adopt(_session, playbackModeNotifier.value);

  await activateAudioSession(true);

  // Start the LAN cover relay now, so the first track can be published with a
  // car-fetchable artwork URI straight away instead of a beat later.
  unawaited(streamRelay.warmUp());
  unawaited(broadcastInspector.start());

  _session.becomingNoisyEventStream.listen((_) {
    audioHandler.pause();
  });

  // Interruptions are handled per playback mode: exclusive pauses and resumes,
  // duck lowers the volume instead of pausing, mix ignores them. The events are
  // only listened to once the handler exists, since keeping them queued would
  // act on an interruption that is already over.
  unawaited(
    audioHandler.whenReady.then(
      (_) => audioHandler.startPlaybackModeHandling(),
    ),
  );

  if (isMobile) {
    const channel = MethodChannel('com.meidlinger.lain.audio_control');

    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'toggleFavorite':
          if (currentSongNotifier.value != null) {
            // iOS only: hold background runtime so the command is not cut off
            // when the widget tap woke the app in the background.
            await audioHandler.beginWidgetCommandGrace();
            toggleFavoriteState(currentSongNotifier.value!);
          }
        case 'skipToPrevious':
          audioHandler.skipToPrevious();
        case 'togglePlay':
          await audioHandler.beginWidgetCommandGrace();
          audioHandler.togglePlay();
        case 'skipToNext':
          audioHandler.skipToNext();
        default:
      }
    });
  }
}

/// What the player was doing before the lyric timeline borrowed it.
class LyricPreviewBookmark {
  final List<MyAudioMetadata> queue;
  final List<MyAudioMetadata> queueTmp;
  final int index;
  final Duration position;
  final bool wasPlaying;
  final int playMode;

  const LyricPreviewBookmark({
    required this.queue,
    required this.queueTmp,
    required this.index,
    required this.position,
    required this.wasPlaying,
    required this.playMode,
  });
}

class MyAudioHandler extends BaseAudioHandler {
  final _player = Player();
  bool _started = false;
  int currentIndex = -1;
  List<MyAudioMetadata> _playQueueTmp = [];
  int _tmpPlayMode = 0;

  /// What the last clear removed, so it can be put back from the undo bar.
  List<MyAudioMetadata>? _clearedQueue;
  List<MyAudioMetadata>? _clearedQueueTmp;
  int _clearedIndex = -1;
  Duration _clearedPosition = Duration.zero;
  DateTime? _playLastSyncTime;
  Duration _playedDuration = Duration.zero;
  DateTime? _trackStartedAt;
  String? _personalScrobbledSongId;

  /// The next track whose audio is being fetched for the queue's upcoming
  /// switch, and the token that lets a later queue change stop it.
  String? _nextCacheSongId;
  CancelToken? _nextCacheToken;

  /// Bumped whenever a track load starts the cache chain. A chain that finds a
  /// newer generation has been superseded and must not prefetch anything.
  int _cacheFlowGeneration = 0;

  File? _playQueueState;
  late File _playState;
  late File _equalizerState;
  late File _positionState;

  /// Library scope the three state files belong to. It is only changed when
  /// the incoming library is prepared, so saving during a source switch still
  /// writes to the source being left.
  String _stateScope = '';

  /// Playback bits read from play_state.json, used when returning to a source.
  bool _savedWasPlaying = false;
  String? _savedCurrentSongId;

  /// While switching sources stop() must not zero the saved resume position.
  bool _preservePositionOnStop = false;

  Timer? _positionTimer;

  // ---- Exclusive USB DAC playback (native libusb engine) ----
  bool _exclusiveActive = false;
  bool _exclusiveOpening = false;
  bool _exclusiveEndScheduled = false;
  // ignore: unused_field
  String? _exclusivePath;
  String? _exclusiveBlockedSongId;
  Duration _exclusivePosition = Duration.zero;
  Duration _exclusiveDuration = Duration.zero;
  Timer? _exclusiveTimer;
  int _exclusivePlayGeneration = 0;
  double _exclusiveVolumePercent = 100;
  final _positionStreamCtrl = StreamController<Duration>.broadcast();
  final _durationStreamCtrl = StreamController<Duration>.broadcast();

  /// Whether the current track is being played straight to the USB DAC by the
  /// native exclusive engine (libusb) instead of mpv.
  bool get isUsbExclusiveActive => _exclusiveActive;

  /// Whether the current output is a classic Bluetooth route (A2DP/SCO). On
  /// these units metadata can be missed entirely at startup and lyric updates
  /// can sit at the old line until the unit sees a playback-state change, so
  /// this route gets an explicit re-publish after the session is active.
  bool _classicBluetooth = false;

  /// Token invalidating staged session announcements and refresh work that
  /// belongs to an earlier track or an earlier output route.
  int _sessionAnnounceToken = 0;
  DateTime? _lastSessionAnnounceAt;
  String? _lastSessionAnnounceSongId;

  /// Diagnostics for the car protocol check page: the last item and state this
  /// handler published, plus how many head-unit rebind announcements ran.
  MediaItem? _lastPublishedItem;
  PlaybackState? _lastPlaybackState;
  int _sessionAnnounceCount = 0;
  String? _lastSessionAnnounceReason;

  /// Whether the classic Bluetooth publishing shape is in use.
  ///
  /// Adaptive by default: the route decides. The manual switch forces it on
  /// every output for a head unit whose route the platform does not report.
  bool get _useClassicPublisher =>
      classicBluetoothBroadcastNotifier.value || _classicBluetooth;

  /// A volume ramp in progress, and the command that owns it. A newer
  /// play/pause/duck cancels the ramp so two of them never fight over the
  /// player's level.
  Timer? _fadeTimer;
  int _fadeToken = 0;
  int _transportGeneration = 0;

  /// The player volume a ramp returns to. On a phone the player runs at its
  /// own full level and the system mixer does the rest, so it must not be tied
  /// to the in-app 0..1 slider default.
  double _volumeTarget = 100;

  // Last lyric line pushed to the system media session, so the notification is
  // only refreshed when the displayed line actually changes.
  String? _publishedLyric;

  // Artwork announced for the song currently in the media session. Kept per
  // song so a lyric-line update never drops the artwork again (that is what made
  // a cover appear and then vanish), and so a track that is switched back to
  // needs no work.
  String? _pubSongId;
  String? _pubFileArtUri;
  String? _pubCoverPath;
  String? _pubSmallArtPath;

  /// A URI a head unit can fetch itself, when the selected mode asks for one.
  String? _pubFetchArtUri;

  /// The cover-service URL for the current song, as a head unit can reach it.
  ///
  /// The service keys covers by artist and album and answers from its public
  /// address; that is the same shape a streamed source announces (bitmap for
  /// the notification, URL for a unit that fetches artwork itself), so local
  /// and streamed tracks now reach a head unit through one path.
  String? _pubCoverServiceUrl;
  String? _pubCoverServiceSongId;

  /// Albums whose remembered cover URL was already re-checked this run.
  final _coverRevalidations = <String>{};

  static const _mediaChannel = MethodChannel('com.meidlinger.lain.media');
  final Map<String, String> _contentUriCache = {};
  final Set<String> _contentUriInFlight = {};

  // The broadcast gate for the system media session: one generation per
  // announced track (an async cover result from an older one is dropped
  // instead of overwriting the current track) and one coalesced publish, so a
  // burst of switches reaches the head unit as a single item instead of a
  // queue of every track it skipped through.
  final _broadcast = MediaBroadcaster();

  /// Whether a track switch is in flight: from the moment [load] starts until
  /// the player has it open. Only read by the completion handler, to tell an
  /// end-of-track report from the tail of the file that was just replaced.
  bool _hasSwitchInFlight() {
    final started = _lastSwitchAt;
    return started != null &&
        DateTime.now().difference(started) < const Duration(seconds: 3);
  }

  /// Whether the load [generation] is the one that should still reach the
  /// session.
  bool _isCurrentLoad(int generation) => generation == _loadGeneration;

  /// The artwork announced for the current song, and the version the snapshot's
  /// item id carries. [MediaBroadcaster.publish] only re-sends an item whose
  /// key changed, and a consumer (audio_service's bitmap cache, a head unit)
  /// keys artwork by item id - so a cover that arrived after the first publish
  /// must change the id, or it is never read.

  /// The load generation the track switch that is opening was started for.
  /// Everything a load does after its first await checks it, so a switch that
  /// was superseded by a later one cannot publish its track or reset the
  /// session's playback position over the newer one.
  int _loadGeneration = 0;

  // Set when a load aborted before it opened anything (nothing to show yet).
  // The next play() retries the load instead of resuming a player that was
  // never opened, which would otherwise leave the button dead.
  bool _needsReload = false;

  // Guards the single automatic retry of a failed stream open after switching
  // between the home and away addresses.
  bool _retriedAfterAddressSwitch = false;

  // How many times the current track has been *restarted from the beginning*
  // because a stream reported the end of a buffered segment as the end of the
  // song. mpv can report more than one for the same stall.
  int _fakeCompleteResumes = 0;

  // How many tracks this session has advanced from automatically, and how many
  // of those were "the song ended" rather than a user pressing next. Used by
  // the end-of-track diagnostics; see [_hasAdvancedRecently].
  int _autoAdvanceCount = 0;
  int _completedAdvanceCount = 0;

  // Identity of the last "the song ended" that was acted on, so the same
  // end-of-track cannot advance the queue twice.
  String? _lastCompletionKey;

  // Timestamp floor for "did the queue advance just now": a completion that
  // arrives right after a track switch is the previous track's tail.
  DateTime? _lastSwitchAt;

  // A load in progress, and the index it is opening.
  bool _loading = false;
  int _loadingIndex = -1;

  // Work already started for a song, so a burst of publishes does not queue the
  // same download or URI resolution twice.
  final Set<String> _coverLoadInFlight = {};
  final Map<String, Future<void>> _smallArtWork = {};
  final Set<String> _localCoverLoading = {};
  final Set<String> _localCoverAttempted = {};

  DateTime? _songSwitchedAt;

  // iOS background-execution grace for the current load (see _beginLoadGrace).
  StreamSubscription<bool>? _loadGraceSub;
  int? _loadGraceToken;
  bool _loadGraceSawBuffering = false;

  // iOS background-execution grace for widget-button commands.
  int? _widgetCommandToken;
  Timer? _widgetCommandTimer;
  StreamSubscription<Duration>? _widgetCommandSub;

  // iOS background-execution grace held while mpv is buffering, including
  // mid-song stalls on weak network.
  int? _stallGraceToken;
  bool _stallGraceArming = false;

  MyAudioHandler() {
    // avoid reading .lrc files
    (_player.platform as NativePlayer).setProperty('sub-auto', 'no');
    // A speed change must not transpose the music: mpv's scaletempo filter
    // keeps the pitch while it changes the tempo. Set explicitly because the
    // bundled libmpv builds do not all ship the same default.
    (_player.platform as NativePlayer).setProperty(
      'audio-pitch-correction',
      'yes',
    );
    (_player.platform as NativePlayer).setProperty('gapless-audio', 'yes');
    if (!isMobile && _player.state.volume > 0) {
      _volumeTarget = _player.state.volume;
    }
    _applyReplayGain();
    _applyPlaybackSpeed();
    replayGainModeNotifier.addListener(_applyReplayGain);
    playbackSpeedNotifier.addListener(_applyPlaybackSpeed);
    gaplessPlaybackNotifier.addListener(_onTransitionSettingsChanged);
    trackTransitionModeNotifier.addListener(_onTransitionSettingsChanged);
    trackTransitionSecondsNotifier.addListener(_onTransitionSettingsChanged);
    abLoop.enabled.addListener(_onAbLoopChanged);
    dspSettings.addListener(_onDspChanged);
    usbOutputSettings.addListener(_onDspChanged);
    usbDacService.addListener(_onDspChanged);
    usbDacExclusive.events.listen(_onExclusiveEngineEvent);

    if (Platform.isIOS) {
      (_player.platform as NativePlayer).setProperty('audio-exclusive', 'yes');
    }

    _player.stream.error.listen((onData) {
      logger.output("player error:$onData");
    });

    // Reported positions the ear can notice: the opening of a track and the
    // close of one. A position this close to either means the completion is
    // about the song, not about a buffered segment.
    const edgeWindow = Duration(seconds: 5);

    _player.stream.completed.listen((completed) async {
      if (!completed) {
        return;
      }
      final promotedAt = _gaplessPromotedAt;
      if (promotedAt != null &&
          DateTime.now().difference(promotedAt) <
              const Duration(milliseconds: 1800)) {
        _completionLog('completion right after a gapless hand-off, ignored');
        return;
      }
      final song = currentSongNotifier.value;
      final position = _player.state.position;
      final duration = _player.state.duration;

      _completionLog(
        'completed id=${song?.id ?? '-'} pos=${_fmtDuration(position)} '
        'dur=${_fmtDuration(duration)} '
        'idle=${_player.state.buffering} loading=$loadingSong '
        'paused=${!isPlayingNotifier.value} mode=${playModeNotifier.value} '
        'resumes=$_fakeCompleteResumes${_sinceSwitch()}',
      );

      // A completion that arrives while this track is still opening belongs to
      // whatever mpv was playing before - the track the user just skipped past,
      // or the one before it. Advancing on it skipped a track unasked, and on a
      // car it looked like the session jumping through the queue on its own.
      // Opening a track resets the completed flag, so the new track still
      // reports its own end.
      final loadGenerationAtEntry = _loadGeneration;
      if (_hasSwitchInFlight()) {
        _completionLog(
          'completion while a track is still opening, ignored '
          '(belongs to the previous file)',
        );
        return;
      }

      if (Loader.busy) {
        _completionLog('load in progress, pausing instead of advancing');
        await pause();
        return;
      }

      // The same end-of-track can be delivered more than once (a renderer
      // flush around a seek, or a player reset). Acting on it twice is what
      // played a song twice and then jumped: the second delivery resumed the
      // song that had just been opened, from its beginning.
      final key =
          '${song?.id ?? '-'}@${duration.inMilliseconds}/'
          '${(position.inMilliseconds / 1000).round()}';
      if (_lastCompletionKey == key) {
        _completionLog('duplicate of a completion already acted on, ignored');
        return;
      }

      // A streamed song can report completion at the end of a buffered
      // segment while it is not over. Only stream sources can: a local file
      // has nowhere to stall, and a player reset can report a position near
      // zero right after opening - which is why "resumed already" was not
      // enough (the first bogus report consumed the allowance, the second one
      // moved on). A completion that arrives right after a switch is the
      // previous track's tail.
      //
      // The old test let one dangerous case through: a report arriving far
      // from both ends (a seek flush, a demuxer hiccup, a key frame
      // adjustment) was read as "the song ended" and the player moved on.
      // With a head unit attached that is exactly the runaway skipping the
      // user reports, since every such report advanced the queue. A report
      // that is neither near the start nor near the end is therefore treated
      // as bogus as well.
      final nearStart = position <= edgeWindow;
      final nearEnd = duration > Duration.zero
          ? (duration - position) <= edgeWindow
          : true;
      final atEnd = duration > Duration.zero && position >= duration;
      final justSwitched =
          _lastSwitchAt != null &&
          DateTime.now().difference(_lastSwitchAt!) <
              const Duration(milliseconds: 1500);
      final midTrack = !nearStart && !nearEnd && !atEnd;
      final couldBeSegmentEnd =
          isStreamSource && !atEnd && (nearStart || midTrack) && !justSwitched;

      if (couldBeSegmentEnd) {
        _fakeCompleteResumes++;
        _completionLog(
          'end of a buffered segment, resuming id=${song?.id ?? '-'} '
          'from ${_fmtDuration(position)} (attempt $_fakeCompleteResumes)',
        );
        if (_fakeCompleteResumes <= 3) {
          // Resume from where the track stopped - never from the beginning.
          // A real end of file can sit well short of the duration mpv
          // estimated (a VBR header that disagrees with the frames that
          // follow), and restarting from zero on it is what played a handful
          // of tracks twice, every single time, regardless of network, cache
          // or how they were started.
          final before = _player.state.position;
          await _player.play();
          updatePlaybackState();

          // Give the resumed stream a moment to move. A stalled segment
          // continues and its position advances; the end of a file does not,
          // and neither does it buffer. Telling the two apart is what keeps a
          // short-of-duration track from being replayed while still resuming
          // a genuine mid-track stall.
          var waited = 0;
          while (waited < 5000) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            waited += 250;
            if (loadGenerationAtEntry != _loadGeneration) {
              return;
            }
            if (_player.state.position > before) {
              _completionLog(
                'resumed from ${_fmtDuration(before)}, position advancing',
              );
              return;
            }
            if (!_player.state.buffering) {
              break;
            }
          }
          _completionLog(
            'resume did not advance, reading it as the end of the track '
            '(reported duration ${_fmtDuration(duration)} '
            'ended at ${_fmtDuration(position)})',
          );
          // Fall through: this was the track's real end, not a segment.
        } else {
          // Giving up on that theory: let it move on rather than loop forever.
          _completionLog('too many segment-end reports, advancing anyway');
        }
      }

      _lastCompletionKey = key;

      // The awaits above can have let a later switch start; the end of the
      // track that was playing then is not the current track's to act on.
      if (loadGenerationAtEntry != _loadGeneration) {
        _completionLog(
          'completion superseded by a newer track switch, ignored',
        );
        return;
      }

      if (_gaplessNext != null) {
        await _promoteGaplessNext();
        return;
      }

      if (_fadeOutRunning) {
        _completionLog(
          'track ended while its fade was running, '
          'the fade owns the hand-off',
        );
        return;
      }

      if (playModeNotifier.value == 2) {
        // Repeat one: the same track from the beginning, the queue untouched.
        // A load flag left behind by an earlier superseded load must not
        // swallow the replay (the generation check above already ruled out a
        // newer switch being in flight).
        _completionLog('repeat one, restarting id=${song?.id ?? '-'}');
        _loading = false;
        await load();
      } else {
        _completedAdvanceCount++;
        _completionLog(
          'song ended, advancing to the next track '
          '(automatic=$_autoAdvanceCount fromEnd=$_completedAdvanceCount)',
        );
        _autoAdvanceCount++;
        await skipToNext(automatic: true); // automatically go to next song
      }
    });

    currentSongNotifier.addListener(() {
      if (viewModeNotifier.value == .bigPicture) {
        if (useCurrentSongForBg) {
          colorManager.updateBigPictureRelatedColors(
            currentSongNotifier.value?.picture,
          );
        }
        return;
      }
      layersManager.updateBackground();
    });

    _player.stream.position.listen((position) {
      if (_exclusiveActive) return;
      _positionStreamCtrl.add(position);
      _updateCurrentLyricIndex(position);
      _enforceAbLoop(position);
      _maybeStartTrackFade(position, _player.state.duration);
    });
    _player.stream.duration.listen((duration) {
      if (!_exclusiveActive) _durationStreamCtrl.add(duration);
    });

    _player.stream.playlist.listen((playlist) {
      final expected = _gaplessPlaylistIndex;
      if (_gaplessNext != null &&
          expected != null &&
          playlist.index >= expected) {
        unawaited(_promoteGaplessNext());
      }
    });

    // iOS: hold a background task for the whole buffering phase (including
    // mid-song stalls on weak network) so the process is not suspended before
    // buffering completes. core-idle also reports true on stop/pause, so only
    // arm while a song is actually playing or loading.
    _player.stream.buffering.listen((buffering) {
      if (buffering) {
        _beginStallGrace();
      } else {
        _endStallGrace();
      }
    });
  }

  void _recordJournalTrack(String reason) {
    if (_journalSuppressed) {
      return;
    }
    final song = currentSongNotifier.value;
    if (song == null || _playedDuration <= Duration.zero) {
      return;
    }
    final duration = song.duration ?? _player.state.duration;
    if (duration <= Duration.zero) {
      return;
    }
    unawaited(
      playbackJournal.recordTrack(
        song,
        played: _playedDuration,
        duration: duration,
        endedBy: reason,
      ),
    );
  }

  void _enforceAbLoop(Duration position) {
    if (!_abLoopActive || _abLoopSeeking) {
      return;
    }
    final b = abLoop.b;
    final a = abLoop.a;
    if (b == null || a == null || position < b) {
      return;
    }
    _abLoopSeeking = true;
    _mediaLog(
      'A-B loop: ${position.inMilliseconds}ms >= B '
      '${b.inMilliseconds}ms, back to ${a.inMilliseconds}ms',
    );
    unawaited(seek(a));
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      _abLoopSeeking = false;
    });
  }

  void _updateCurrentLyricIndex(Duration position) {
    final currentSong = currentSongNotifier.value;
    if (currentSong == null ||
        loadingSong ||
        position < Duration.zero ||
        currentSongNotifier.value!.parsedLyrics == null) {
      return;
    }
    int tmp = currentLyricsIndexNotifier.value;
    final lines = currentSong.parsedLyrics!.lines;

    position += Duration(milliseconds: currentSong.lyricsTimeOffset);

    if (tmp >= 0 &&
        tmp + 1 < lines.length &&
        position >= lines[tmp].start &&
        position < lines[tmp + 1].start) {
      return;
    }

    int current = -1;
    if (position >= lines.last.start) {
      current = lines.length - 1;
    } else {
      for (int i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (position < line.start) {
          break;
        }
        if (current == -1 || line.start > lines[current].start) {
          current = i;
        }
      }
    }

    if (current != currentLyricsIndexNotifier.value) {
      currentLyricsIndexNotifier.value = current;

      // Publish the current lyric line to the system media session. A custom
      // layout that contains a lyric field is the opt-in: it must not need the
      // legacy switch as well, or the head unit would show the layout with its
      // lyric line blank. The untouched default layout keeps the old switch,
      // so an existing smart-link setup that has lyrics off stays that way.
      final lineText = (current >= 0 && current < lines.length)
          ? lines[current].text
          : null;
      final wantsLyrics = carLyricsEnabled(
        config: carDisplayConfigNotifier.value,
        legacySwitch: controlCenterLyricsNotifier.value,
        classicRoute: _useClassicPublisher,
      );
      _mediaLog(
        'lyric index $current/${lines.length} broadcast=$wantsLyrics '
        'line=${lineText == null ? '-' : '"$lineText"'}',
      );
      if (_useLocalBroadcast) {
        // A new line is published at once, exactly like the streamed path: the
        // lyric stays real-time. The cover does not flicker because the bitmap
        // is prepared before the first item and is the same file on every line,
        // so the AVRCP target keeps the same image handle. The classic route
        // gets a playback-state nudge so the unit re-reads.
        refreshServiceMediaItem(force: true, kind: MediaUpdateKind.lyric);
        if (_useClassicPublisher) {
          _nudgeClassicBluetoothPlaybackState(currentSong.id);
        }
      } else if (wantsLyrics && lineText != _publishedLyric) {
        refreshServiceMediaItem(force: true, kind: MediaUpdateKind.lyric);
        if (_useClassicPublisher) {
          _nudgeClassicBluetoothPlaybackState(currentSong.id);
        }
      }

      if (isMobile) {
        HomeWidgetService.updateLyricsIndex();
      }
    }
  }

  Future<void> updateIsPlaying(bool isPlaying) async {
    if (isPlaying) {
      _playLastSyncTime = DateTime.now();
    } else if (_playLastSyncTime != null) {
      _playedDuration += DateTime.now().difference(_playLastSyncTime!);
      _playLastSyncTime = null;
    }
    needPause = false;
    isPlayingNotifier.value = isPlaying;
    unawaited(playbackJournal.notePlaying(isPlaying));
    if (Platform.isWindows) {
      if (!windowIsClosed) {
        setupTaskbar();
      }
    } else if (isMobile) {
      await HomeWidgetService.updateIsPlaying();
    }
  }

  void updatePlaybackState({Duration? postion, bool stop = false}) {
    _publishPlaybackState(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          isPlayingNotifier.value ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: {MediaAction.seek},
        playing: isPlayingNotifier.value,
        processingState: stop ? .idle : .ready,
        speed: _player.state.rate,
        updatePosition: postion ?? getPosition(),
        queueIndex: _serviceQueueIndex,
      ),
    );
  }

  /// Publishes [state] and remembers it for the protocol check page.
  void _publishPlaybackState(PlaybackState state) {
    _lastPlaybackState = state;
    playbackState.add(state);
  }

  /// Where the published queue window starts in [playQueue], and the index
  /// inside that window. Android MediaSession queue ids are positions in the
  /// published list, so both a car's queue and its "skip to item" call are
  /// mapped through these.
  int _queueWindowStart = 0;
  int? _serviceQueueIndex;
  String? _queueWindowSignature;

  /// The artwork the current item was published with. The active item inside
  /// the MediaSession queue carries a copy too: some head units read the
  /// queue item rather than the session item, and without this they showed the
  /// right song with no cover.
  String? _queueArtSongId;
  String? _queueArtBitmap;
  String? _queueArtFileUri;
  String? _queueArtFetchUri;

  /// Gapless: the track appended to mpv's playlist, and the position it will
  /// occupy when mpv advances to it by itself.
  MyAudioMetadata? _gaplessNext;
  int? _gaplessNextIndex;
  int? _gaplessPlaylistIndex;
  int _gaplessToken = 0;
  bool _gaplessPromoting = false;
  DateTime? _gaplessPromotedAt;

  bool get _abLoopActive => abLoop.active;
  bool _abLoopSeeking = false;
  bool _journalSuppressed = false;
  String _trackEndReason = 'switch';

  /// Long track-change fade. A plan is prepared for the pair that is about to
  /// meet; the outgoing half runs against the last seconds of the current
  /// track, the incoming half against the start of the next one.
  TrackTransitionPlan? _transitionPlan;
  bool _fadeOutRunning = false;
  int _fadeOutGeneration = 0;
  double _pendingFadeInSeconds = 0;

  bool get _fadeEnabled =>
      trackTransitionModeNotifier.value != TrackTransitionMode.off;

  Duration get _fadeHalf => Duration(
    milliseconds: (trackTransitionSecondsNotifier.value * 500).round(),
  );

  /// Publishes a window of the queue around the current song.
  ///
  /// A MediaSession queue is what a head unit browses and what gives it the
  /// "7 of 1286" position; a whole 1000+ song queue as one Binder payload is
  /// more than the link can carry, so only 200 items either side of the
  /// current one are sent. The track number/count extras still describe the
  /// full queue, so the unit reports the real position rather than the window.
  void _publishQueueWindow() {
    // A pure Bluetooth head unit reads the now-playing item over AVRCP; it has
    // no browse tree to fill. Some units do read the queue entry instead, and
    // the queue entry has no current lyric line - that is how the unit ended
    // up showing the song and artist while the lyric stayed blank. On this
    // route the queue is therefore not published (an existing one is cleared);
    // smart-link cars keep it.
    if (_useClassicPublisher) {
      if (_queueWindowSignature != null) {
        _queueWindowSignature = null;
        _serviceQueueIndex = null;
        queue.add(const <MediaItem>[]);
      }
      return;
    }
    if (playQueue.isEmpty) {
      if (_queueWindowSignature != null) {
        _queueWindowSignature = null;
        _serviceQueueIndex = null;
        queue.add(const <MediaItem>[]);
      }
      return;
    }
    if (currentIndex < 0 || currentIndex >= playQueue.length) {
      return;
    }
    const window = 60;
    var start = currentIndex - window ~/ 2;
    var end = start + window;
    if (start < 0) {
      start = 0;
      end = math.min(window, playQueue.length);
    }
    if (end > playQueue.length) {
      end = playQueue.length;
      start = math.max(0, playQueue.length - window);
    }
    final current = playQueue[currentIndex];
    final lyricsOn = carLyricsEnabled(
      config: carDisplayConfigNotifier.value,
      legacySwitch: controlCenterLyricsNotifier.value,
      classicRoute: _useClassicPublisher,
    );
    final signature =
        '${playQueue.length}|$start|$end|$currentIndex|${current.id}|'
        '${playQueue.first.id}|${playQueue.last.id}|'
        '${playQueue[start].id}|${playQueue[end - 1].id}|'
        '${currentLyricsIndexNotifier.value}|$lyricsOn|'
        // A cover that arrived after the row was first published must rebuild
        // the row, or the current item keeps the placeholder it had.
        '${_queueArtSongId ?? ''}|${_queueArtBitmap ?? ''}|'
        '${_queueArtFileUri ?? ''}|${_queueArtFetchUri ?? ''}';
    _serviceQueueIndex = currentIndex - start;
    if (signature == _queueWindowSignature) {
      return;
    }
    _queueWindowSignature = signature;
    _queueWindowStart = start;

    final items = <MediaItem>[];
    for (var i = start; i < end; i++) {
      final song = playQueue[i];
      final isCurrent = i == currentIndex;
      final hasQueueArt = isCurrent && _queueArtSongId == song.id;
      // Some smart-link units (CarLink/HiCar-style projection included) read
      // the now-playing item out of this queue instead of the session's own
      // item. Publishing the current row with the same car lines as the session
      // item is what lets those units show the lyric line at all; the other
      // rows keep their plain title/artist/album.
      final carLyric = isCurrent ? _currentCarLyricPair() : null;
      final carLines = isCurrent && carLyric != null
          ? composeCarLinesForRoute(
              config: carDisplayConfigNotifier.value,
              classic: _useClassicPublisher,
              title: getTitle(song),
              artist: getArtist(song),
              album: getAlbum(song),
              lyric: carLyric.original,
              translation: carLyric.translation,
              lyricsEnabled: lyricsOn,
              lyricOnPrimaryLine: controlCenterLyricsNotifier.value,
            )
          : null;
      items.add(
        buildServiceMediaItem(
          id: song.id,
          songTitle: getTitle(song),
          artist: getArtist(song),
          album: getAlbum(song),
          duration: song.duration,
          lyric: isCurrent && lyricsOn ? carLyric?.original : null,
          lyricInTitle: isCurrent && lyricsOn,
          carLines: carLines,
          trackNumber: i + 1,
          trackCount: playQueue.length,
          artCacheFile: hasQueueArt ? _queueArtBitmap : null,
          fileArtUri: hasQueueArt ? _queueArtFileUri : null,
          fetchableArtUri: hasQueueArt ? _queueArtFetchUri : null,
        ),
      );
    }
    queue.add(items);
    _mediaLog(
      'queue window $start..$end current=$currentIndex '
      'art=${_queueArtBitmap != null} relay=${streamRelay.lanBaseUrl ?? '-'}',
    );
    updatePlaybackState();
  }

  void _prepare() {
    final scope = getLibraryScope(sourceType);
    final dir = '${appSupportDir.path}/$scope';
    final legacyDir = '${appSupportDir.path}/${sourceType.name}';
    _stateScope = scope;
    if (dir != legacyDir) {
      // State used to be shared by every server of a kind. Give the one that
      // loads first its own copy once, then keep state per server scope.
      for (final name in [
        'play_queue_state.json',
        'play_state.json',
        'position_state.json',
      ]) {
        final target = File('$dir/$name');
        final legacy = File('$legacyDir/$name');
        if (!target.existsSync() && legacy.existsSync()) {
          try {
            target.parent.createSync(recursive: true);
            legacy.renameSync(target.path);
          } catch (e) {
            logger.output('[audio] state migration $name: $e');
          }
        }
      }
    }

    _playQueueState = File('$dir/play_queue_state.json');
    if (!(_playQueueState!.existsSync())) {
      _playQueueState!.createSync(recursive: true);
      _savePlayQueueState();
    }

    _playState = File('$dir/play_state.json');
    if (!(_playState.existsSync())) {
      _playState.createSync(recursive: true);
      savePlayState();
    }
    _equalizerState = File("${appSupportDir.path}/equalizer_state.json");
    if (!(_equalizerState.existsSync())) {
      saveEqualizerState();
    }

    _positionState = File('$dir/position_state.json');
    if (!(_positionState.existsSync())) {
      _positionState.createSync(recursive: true);
      _positionState.writeAsString(Duration.zero.inMilliseconds.toString());
    }
  }

  List<MyAudioMetadata> _restoreQueue(List<dynamic>? rawList) {
    final result = <MyAudioMetadata>[];

    for (final id in rawList ?? []) {
      final song = library.id2Song[id];
      // Offline cached mode cannot play a song whose file is not on disk.
      if (song != null && (!library.cachedOnly || song.cacheExist)) {
        result.add(song);
      }
    }

    return result;
  }

  Future<void> loadStates({bool restorePlayback = false}) async {
    _prepare();
    if (!_resolvedReady.isCompleted) {
      _resolvedReady.complete();
    }
    await _loadPlayState();
    await _loadPlayQueueState();
    await _loadEqualizerState();
    if (restorePlayback) {
      await _restoreCachedPlayback();
    } else {
      await _tryPlay();
    }
  }

  Future<void> _loadPlayQueueState() async {
    final content = await _playQueueState!.readAsString();

    final json = jsonDecode(content) as Map<String, dynamic>;

    playQueue.clear();
    _playQueueTmp.clear();
    _playQueueTmp.addAll(_restoreQueue(json['playQueueTmp']));
    playQueue.addAll(_restoreQueue(json['playQueue']));
    if (_savedCurrentSongId != null) {
      final index = _indexOfId(playQueue, _savedCurrentSongId);
      if (index >= 0) {
        currentIndex = index;
      }
    }
  }

  /// Restores the queue, current song, position and playing state a source
  /// had when the listener switched away from it.
  Future<void> _restoreCachedPlayback() async {
    _started = true;
    if (playQueue.isEmpty) {
      currentSongNotifier.value = null;
      return;
    }
    if (currentIndex == -1 || currentIndex >= playQueue.length) {
      currentIndex = 0;
    }
    final positionMs = await _positionState.readAsString();
    await load(start: Duration(milliseconds: int.tryParse(positionMs) ?? 0));
    if (_savedWasPlaying) {
      await play();
    }
  }

  Future<void> _savePlayQueueState() async {
    _playQueueState!.writeAsStringSync(
      jsonEncode({
        'playQueueTmp': _playQueueTmp.map((e) => e.id).toList(),
        'playQueue': playQueue.map((e) => e.id).toList(),
      }),
    );
  }

  Future<void> _tryPlay() async {
    if (!_started && autoPlayOnStartupNotifier.value) {
      if (playQueue.isEmpty) {
        currentIndex = 0;
        playQueue = List.from(library.songList);
      }
      if (playQueue.isNotEmpty) {
        isPlayingNotifier.value = true;
      } else {
        currentIndex = -1;
      }
    }

    if (playQueue.isNotEmpty) {
      // reload may make some songs not in the library to be removed
      if (currentIndex == -1 || currentIndex >= playQueue.length) {
        currentIndex = 0;
      }

      final positionMs = await _positionState.readAsString();

      await load(start: Duration(milliseconds: int.tryParse(positionMs) ?? 0));

      if (isPlayingNotifier.value) {
        _startPositionTimer();
      }
    }

    if (!_started) {
      _started = true;
      if (autoPlayOnStartupNotifier.value) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (currentSongNotifier.value != null) {
            globalNavigatorKey.currentState?.push(
              DynamicLyricsPageRoute(
                pageBuilder: (_, _, _) => LyricsPageLayer(),
              ),
            );
          }
        });
      }
    }
  }

  Future<void> _loadPlayState() async {
    final content = await _playState.readAsString();
    final Map<String, dynamic> json =
        jsonDecode(content) as Map<String, dynamic>;

    currentIndex = json['currentIndex'] as int? ?? -1;
    playModeNotifier.value = json['playMode'] as int? ?? 0;
    _tmpPlayMode = json['tmpPlayMode'] as int? ?? 0;
    _savedWasPlaying = json['wasPlaying'] as bool? ?? false;
    _savedCurrentSongId = json['currentSongId'] as String?;

    volumeNotifier.value = json['volume'] as double? ?? 0.3;

    if (!isMobile) {
      setVolume(volumeNotifier.value);
    }
  }

  void savePlayState() {
    final currentId = currentIndex >= 0 && currentIndex < playQueue.length
        ? playQueue[currentIndex].id
        : currentSongNotifier.value?.id;
    _playState.writeAsStringSync(
      jsonEncode({
        'currentIndex': currentIndex,
        'playMode': playModeNotifier.value,
        'tmpPlayMode': _tmpPlayMode,
        'volume': volumeNotifier.value,
        'wasPlaying': isPlayingNotifier.value,
        'currentSongId': currentId,
      }),
    );
  }

  Future<void> _loadEqualizerState() async {
    if (!isPremiumNotifier.value) {
      return;
    }
    await dspSettings.ensureLoaded();
    await applyEqualizer();
  }

  void saveEqualizerState() {
    dspSettings.save();
  }

  void saveAllStates() async {
    await audioHandler._savePlayQueueState();
    audioHandler.savePlayState();
  }

  /// Rebuilds everything derived from the queue after it is edited in place.
  /// The old gapless item and transition plan point at the previous neighbour;
  /// leaving them alive makes the player start that song for a moment before
  /// the newly inserted next track.
  void _refreshQueueDerivedState() {
    if (_fadeOutRunning) {
      _cancelFade();
      _restorePlayerVolume();
    }
    _cancelTrackFade();
    _clearGaplessNext();
    _planNextTransition();
    _publishQueueWindow();
    _prefetchNeighbours();
    if (!loadingSong) {
      unawaited(_prepareGaplessNext());
    }
  }

  bool insert2Next(MyAudioMetadata song) {
    final result = PlayQueueLogic.insert2Next(playQueue, currentIndex, song);
    if (result == null) {
      return false;
    }
    currentIndex = result.currentIndex;
    if (result.wasNewlyInserted &&
        (playModeNotifier.value == 1 ||
            (playModeNotifier.value == 2 && audioHandler._tmpPlayMode == 1))) {
      _playQueueTmp.add(song);
    }
    // The queue changed, so what is next/previous changed too.
    _refreshQueueDerivedState();
    return true;
  }

  bool add2Last(MyAudioMetadata song) {
    final result = PlayQueueLogic.add2Last(playQueue, currentIndex, song);
    if (result == null) {
      return false;
    }
    currentIndex = result.currentIndex;
    if (result.wasNewlyInserted &&
        (playModeNotifier.value == 1 ||
            (playModeNotifier.value == 2 && audioHandler._tmpPlayMode == 1))) {
      _playQueueTmp.add(song);
    }
    // Appending can change what modulo wraps to when this is the last index.
    final current = currentSongNotifier.value;
    if (current != null && current.cacheExist) {
      _cacheNextSong();
    }
    _refreshQueueDerivedState();
    return true;
  }

  void singlePlay(MyAudioMetadata song) async {
    if (insert2Next(song)) {
      await skipToNext();
    }
    play();
  }

  Future<void> setPlayQueue(
    List<MyAudioMetadata> source,
    int playMode, {
    int? targetIndex,
    Duration? startPosition,
    bool preserveOrder = false,
  }) async {
    if (source.isEmpty) {
      return;
    }
    final tapped =
        targetIndex != null && targetIndex >= 0 && targetIndex < source.length
        ? source[targetIndex]
        : null;
    // A tap on a row keeps the mode the user is in; the page's play-all and
    // shuffle buttons choose one.
    final mode = tapped != null ? playModeNotifier.value : playMode;
    // A new queue replaces anything an undo could put back.
    _clearedQueue = null;
    _clearedQueueTmp = null;

    // The order this queue was created in. Every later mode change rebuilds
    // from it, so it must always describe the queue being installed now. The
    // old code left a snapshot from an earlier queue behind, and asking for
    // "list loop" later swapped that stale list in - or found no current song
    // at all when the page had rebuilt its objects (the favourites case).
    _playQueueTmp = List.from(source);

    if (mode == 1 && !preserveOrder) {
      // Shuffle: the tapped song (if any) plays first, the rest random.
      final others = List.of(source)
        ..removeWhere((song) => song.id == tapped?.id)
        ..shuffle();
      playQueue = [?tapped, ...others];
      currentIndex = 0;
    } else {
      playQueue = List.from(source);
      currentIndex = tapped == null ? 0 : _indexOfId(playQueue, tapped.id);
      if (currentIndex < 0) {
        currentIndex = 0;
      }
    }

    if (mode != 2) {
      _tmpPlayMode = mode;
    }
    playModeNotifier.value = mode;

    _trackEndReason = 'queueChange';
    await audioHandler.load(start: startPosition);
    audioHandler.play();

    saveAllStates();
  }

  void reversePlayQueue() {
    if (playQueue.isEmpty) {
      return;
    }
    playQueue = playQueue.reversed.toList();
    if (_playQueueTmp.isNotEmpty) {
      _playQueueTmp = _playQueueTmp.reversed.toList();
    }
    currentIndex = _indexOfId(playQueue, currentSongNotifier.value?.id);
    if (currentIndex < 0) {
      currentIndex = 0;
    }
    _refreshQueueDerivedState();
    saveAllStates();
  }

  /// Puts the current song first and shuffles the rest of the *original* order.
  void shuffle() {
    if (playQueue.isEmpty) {
      return;
    }
    final current =
        currentSongNotifier.value ??
        playQueue[currentIndex.clamp(0, playQueue.length - 1)];
    if (_playQueueTmp.isEmpty) {
      _playQueueTmp = List.from(playQueue);
    }
    final others = List.of(_playQueueTmp)
      ..removeWhere((song) => song.id == current.id)
      ..shuffle();
    playQueue = [current, ...others];
    currentIndex = 0;
    _refreshQueueDerivedState();
  }

  void changePlayMode(int newPlayMode) async {
    if (newPlayMode == playModeNotifier.value) {
      return;
    }
    final previousMode = playModeNotifier.value;
    final current =
        currentSongNotifier.value ??
        (playQueue.isEmpty
            ? null
            : playQueue[currentIndex.clamp(0, playQueue.length - 1)]);

    switch (newPlayMode) {
      case 0:
        // List loop: the order the queue was created in, with the song that is
        // playing now still playing.
        playQueue = List.from(
          _playQueueTmp.isNotEmpty ? _playQueueTmp : playQueue,
        );
        currentIndex = _indexOfId(playQueue, current?.id);
        if (currentIndex < 0) {
          currentIndex = 0;
        }
        break;
      case 1:
        // Shuffle always rebuilds from the original order. The old code did
        // nothing when a snapshot existed, which is why the button looked dead
        // after a previous shuffle.
        final base = _playQueueTmp.isNotEmpty
            ? List.of(_playQueueTmp)
            : List.of(playQueue);
        final others = base.where((song) => song.id != current?.id).toList()
          ..shuffle();
        playQueue = [?current, ...others];
        currentIndex = 0;
        break;
      default:
        // Repeat one keeps the queue exactly as it is, and remembers the mode
        // to return to when the user leaves it.
        if (previousMode != 2) {
          _tmpPlayMode = previousMode;
        }
        break;
    }

    playModeNotifier.value = newPlayMode;
    _showPlayModeMessage(newPlayMode);
    if (newPlayMode != 2) {
      await _savePlayQueueState();
    }
    _refreshQueueDerivedState();
    savePlayState();
  }

  /// Short press on the play-mode button: list loop <-> shuffle only. From
  /// repeat one it returns to the mode repeat one was entered from.
  void toggleListAndShuffle() {
    if (playQueue.isEmpty) {
      return;
    }
    final current = playModeNotifier.value;
    if (current == 2) {
      changePlayMode(_tmpPlayMode == 2 ? 0 : _tmpPlayMode);
      return;
    }
    changePlayMode(current == 0 ? 1 : 0);
  }

  /// Long press: repeat one, on the queue that is playing now - no detour
  /// through shuffle and no new queue. Pressing it again leaves repeat one.
  void setRepeatOne() {
    if (playQueue.isEmpty) {
      return;
    }
    if (playModeNotifier.value == 2) {
      changePlayMode(_tmpPlayMode == 2 ? 0 : _tmpPlayMode);
    } else {
      changePlayMode(2);
    }
  }

  void _showPlayModeMessage(int mode) {
    final l10n = getAppLocalizations();
    showCenterMessage(
      mode == 0
          ? l10n.loop
          : mode == 1
          ? l10n.shuffle
          : l10n.repeat,
    );
  }

  int _indexOfId(List<MyAudioMetadata> list, String? id) {
    if (id == null) {
      return -1;
    }
    for (var i = 0; i < list.length; i++) {
      if (list[i].id == id) {
        return i;
      }
    }
    return -1;
  }

  void delete(int index) {
    MyAudioMetadata tmp = playQueue[index];
    if (_playQueueTmp.isNotEmpty) {
      _playQueueTmp.removeWhere((song) => song.id == tmp.id);
    }
    playQueue.removeAt(index);
    _refreshQueueDerivedState();
  }

  Future<void> clear({bool notifyUndo = true}) async {
    final hadQueue = playQueue.isNotEmpty;
    if (hadQueue) {
      _clearedQueue = List.of(playQueue);
      _clearedQueueTmp = List.of(_playQueueTmp);
      _clearedIndex = currentIndex.clamp(0, playQueue.length - 1);
      _clearedPosition = getPosition();
    } else {
      _clearedQueue = null;
      _clearedQueueTmp = null;
      _clearedIndex = -1;
      _clearedPosition = Duration.zero;
    }
    await stop();
    playQueue = [];
    _playQueueTmp = [];
    currentIndex = -1;
    currentSongNotifier.value = null;
    setCurrentCoverArtColor(Colors.grey);
    playerBackdropTint.value = null;
    _queueWindowSignature = null;
    _serviceQueueIndex = null;
    queue.add(const <MediaItem>[]);
    saveAllStates();

    if (isMobile) {
      HomeWidgetService.updateNowPlayingWidget();
      HomeWidgetService.reloadPlaylistsWidget();
    }

    if (hadQueue && notifyUndo) {
      showUndoMessage(getAppLocalizations().queueCleared, () {
        unawaited(undoClearQueue());
      });
    }
  }

  /// Puts back the queue that [clear] removed and resumes where it was.
  Future<bool> undoClearQueue() async {
    final queue = _clearedQueue;
    if (queue == null || queue.isEmpty) {
      return false;
    }
    final tmp = _clearedQueueTmp;
    final start = _clearedPosition;
    final index = _clearedIndex;
    _clearedQueue = null;
    _clearedQueueTmp = null;
    _clearedIndex = -1;
    _clearedPosition = Duration.zero;

    playQueue = List.of(queue);
    _playQueueTmp = List.of(tmp ?? const []);
    currentIndex = index.clamp(0, playQueue.length - 1);
    await load(start: start > Duration.zero ? start : null);
    await play();
    saveAllStates();
    return true;
  }

  /// Saves the outgoing source's queue and playback state, stops the player
  /// and clears memory without writing an empty state over what was saved.
  /// The incoming source loads its own cached state in [loadStates].
  Future<void> detachForSourceSwitch() async {
    if (_stateScope.isNotEmpty) {
      try {
        _positionState.writeAsString(getPosition().inMilliseconds.toString());
        await _savePlayQueueState();
        savePlayState();
      } catch (e) {
        _completionLog('source switch save failed: $e');
      }
    }
    _preservePositionOnStop = true;
    try {
      await stop();
    } finally {
      _preservePositionOnStop = false;
    }
    _clearedQueue = null;
    _clearedQueueTmp = null;
    _clearedIndex = -1;
    _clearedPosition = Duration.zero;
    playQueue = [];
    _playQueueTmp = [];
    currentIndex = -1;
    currentSongNotifier.value = null;
    setCurrentCoverArtColor(Colors.grey);
    playerBackdropTint.value = null;
    _queueWindowSignature = null;
    _serviceQueueIndex = null;
    queue.add(const <MediaItem>[]);
    updatePlaybackState(stop: true);

    if (isMobile) {
      HomeWidgetService.updateNowPlayingWidget();
      HomeWidgetService.reloadPlaylistsWidget();
    }
  }

  void justClear() {
    _clearedQueue = null;
    _clearedQueueTmp = null;
    _clearedIndex = -1;
    _clearedPosition = Duration.zero;
    _endLoadGrace();
    _endStallGrace();
    unawaited(_stopExclusiveSession());
    _player.stop();
    updateIsPlaying(false);
    updatePlaybackState(stop: true);
    _positionTimer?.cancel();
    _positionTimer = null;

    playQueue = [];
    _playQueueTmp = [];
    currentIndex = -1;
    currentSongNotifier.value = null;
    setCurrentCoverArtColor(Colors.grey);
    playerBackdropTint.value = null;
    if (!_journalSuppressed) {
      _recordJournalTrack('stopped');
      unawaited(playbackJournal.end(reason: 'stopped'));
    }

    if (isMobile) {
      HomeWidgetService.updateNowPlayingWidget();
      HomeWidgetService.reloadPlaylistsWidget();
    }
  }

  List<MyAudioMetadata> getNewQueue(List<MyAudioMetadata> oldQueue) {
    final List<MyAudioMetadata> newPlayQueue = [];
    for (final song in oldQueue) {
      final newSong = library.id2Song[song.id];
      if (newSong != null) {
        newPlayQueue.add(newSong);
      }
    }
    return newPlayQueue;
  }

  Future<void> sync() async {
    playQueue = getNewQueue(playQueue);
    _playQueueTmp = getNewQueue(_playQueueTmp);
    final currentSong = currentSongNotifier.value;
    if (currentSong != null) {
      final tmpCurrentSong = library.id2Song[currentSong.id];
      if (tmpCurrentSong != null) {
        await _setLyricsAndUpdateColors(tmpCurrentSong);
        currentSongNotifier.value = tmpCurrentSong;
        currentIndex = playQueue.indexOf(tmpCurrentSong);
        updateServiceMediaItem(tmpCurrentSong);
      } else {
        currentSongNotifier.value = null;
        currentIndex = -1;
        if (playQueue.isNotEmpty) {
          await skipToNext();
        } else {
          await stop();
        }
      }
    }
    saveAllStates();
  }

  Future<void> _setLyricsAndUpdateColors(MyAudioMetadata song) async {
    await setParsedLyrics(song);
    await _updateColorsFor(song);
  }

  /// The cover's colour, which drives the app's theme. Kept apart from the
  /// lyrics so the stream never waits for the artwork to be downloaded first:
  /// the colour is cosmetic and can land whenever it is ready.
  Future<void> _updateColorsFor(MyAudioMetadata song) async {
    // Prepare the vivid player's blurred cover and the square cover's shadow
    // while the colour is computed, so opening the player paints them on the
    // first frame without a blur pass or a late shadow.
    unawaited(CoverBackdropCache.instance.prepare(song.picture));
    unawaited(CoverShadowCache.instance.prepareForWindow());
    final color = await computeColor(song.picture);
    if (currentSongNotifier.value?.id != song.id) {
      // The song moved on while the colour was being computed.
      return;
    }
    setCurrentCoverArtColor(color);
    final tint = lyricsVividCoverTint(color);
    playerBackdropTint.value = tint;
    // The player's fluid backdrop is painted from the cover's own hues, not
    // from this one average colour: three or four fields taken from the
    // artwork, so a different song never reuses another's backdrop. The
    // average colour gives an instant tinted stand-in, so a switch never shows
    // the previous song's colours while the artwork is decoded.
    coverPaletteNotifier.value = paletteFromBaseColor(color);
    unawaited(
      coverPaletteFor(song.picture).then((palette) {
        if (currentSongNotifier.value?.id == song.id) {
          coverPaletteNotifier.value = palette;
          // Refine the surface tint from the dominant sampled hue so a dark
          // cover with a colourful accent still tints the page by that accent.
          playerBackdropTint.value = lyricsVividCoverTint(palette.colors.first);
        }
      }),
    );
    updateHoverFocusColor();
    contrastColorTheme = ContrastColorGenerator.generate(tint);
    if (lyricsPageThemeNotifier.value == .vivid) {
      colorManager.updateLyricsPageColors();
    }

    if (viewModeNotifier.value == .mini) {
      colorManager.updateMiniViewColors();
    }
    if (isMobile) {
      unawaited(HomeWidgetService.updateNowPlayingWidget());
    }
  }

  /// Warms the artwork (and, for the next/previous track, the lyrics) of the
  /// tracks around the current one, so a switch shows both at once instead of
  /// after a download.
  ///
  /// Two tracks each way: the second one is only reached by skipping twice, but
  /// a listener who skips through a queue does that often enough that its cover
  /// being ready is worth the one-time fetch. Only the immediate neighbours
  /// warm their lyrics as well - lyrics are a server call on most sources,
  /// while the cover is what a switch needs in the same instant.
  ///
  /// Only worth doing on a phone, where something other than this app displays
  /// them (a head unit); on a desktop it would just do work for nothing.
  void _prefetchNeighbours() {
    if (isMobile) {
      for (final delta in const [1, -1]) {
        final neighbour = currentIndex + delta;
        if (neighbour < 0 || neighbour >= playQueue.length) {
          continue;
        }
        unawaited(_prefetch(playQueue[neighbour]));
      }
      for (final delta in const [2, -2]) {
        final neighbour = currentIndex + delta;
        if (neighbour < 0 || neighbour >= playQueue.length) {
          continue;
        }
        unawaited(_prefetch(playQueue[neighbour], lyrics: false));
      }
    }
    // Queue changes can alter which track is next. The next track's audio only
    // starts once the current track is on disk; the cache chain does that.
    final current = currentSongNotifier.value;
    if (current != null && current.cacheExist) {
      _cacheNextSong();
    }
    _publishQueueWindow();
    if (!loadingSong) {
      unawaited(_prepareGaplessNext());
    }
  }

  /// Resolves right after [_prepare] has run, so code that needs the handler's
  /// files (or that must act on a loaded state) can wait for it.
  final Completer<void> _resolvedReady = Completer<void>();
  late final Future<void> whenReady = _resolvedReady.future;

  /// Applies the selected playback mode to the audio session and keeps it in
  /// step with [playbackModeNotifier] while the handler lives.
  InterruptionController? _interruptions;
  AudioPlaybackMode _appliedPlaybackMode = playbackModeNotifier.value;
  bool _playbackVolumeDucked = false;
  double _volumeBeforeDuck = 0;
  bool _pausingFromInterruption = false;
  bool _resumeAfterOtherAudio = false;
  Timer? _otherAudioResumeTimer;

  /// Whether the player was already playing last time it was reported, so
  /// ducking never starts a paused player and unducking never resumes one the
  /// user paused meanwhile.
  bool _wasPlayingOnLastDuck = false;

  /// Starts the interruption handling and applies the current playback mode.
  /// Called by `initAudioService` once the handler exists.
  void startPlaybackModeHandling() {
    final session = _session;
    if (isMobile) {
      // On a phone the system mixer owns the output level, so the player runs
      // at its own full level. Clearing any reduced/ducked level here means a
      // session that was interrupted under the old mode cannot carry a quieter
      // player into this one.
      _volumeTarget = 100;
      _playbackVolumeDucked = false;
      _wasPlayingOnLastDuck = false;
      _restorePlayerVolume();
    }
    unawaited(_applyCurrentPlaybackMode());
    playbackModeNotifier.addListener(_applyCurrentPlaybackMode);

    _interruptions = InterruptionController(
      modeOf: () => playbackModeNotifier.value,
      isPlaying: () => isPlayingNotifier.value,
      pause: _pauseForInterruption,
      resume: () => unawaited(play()),
      duck: _duckVolume,
      unduck: _unduckVolume,
    );
    session.interruptionEventStream.listen((event) {
      _interruptions?.handle(
        event.begin,
        canDuck: event.type == AudioInterruptionType.duck,
      );
    });
    if (Platform.isAndroid) {
      audioFocusService.noisyEvents.listen((_) {
        unawaited(pause());
      });
      audioFocusService.events.listen((code) {
        switch (code) {
          case 1: // AUDIOFOCUS_GAIN
            _interruptions?.handle(false);
          case -1: // AUDIOFOCUS_LOSS
          case -2: // AUDIOFOCUS_LOSS_TRANSIENT
            _interruptions?.handle(true, canDuck: false);
          case -3: // AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK
            _interruptions?.handle(true, canDuck: true);
        }
      });
    }

    // Let a live change of mode reach the audio output even when the page that
    // changed it did not write the settings file itself.
    playbackModeNotifier.addListener(() {
      if (playbackModeNotifier.value != _appliedPlaybackMode) {
        unawaited(_applyCurrentPlaybackMode());
        debugPrint('playbackMode -> ${playbackModeNotifier.value.name}');
      }
    });
  }

  /// Reconfigures the audio session for [playbackModeNotifier]'s value, and
  /// takes back the volume if the mode no longer ducks.
  Future<void> _applyCurrentPlaybackMode() async {
    if (!isMobile) {
      return;
    }
    final mode = playbackModeNotifier.value;
    if (mode == _appliedPlaybackMode && !_playbackVolumeDucked) {
      return;
    }
    _appliedPlaybackMode = mode;
    if (mode != AudioPlaybackMode.duck && _playbackVolumeDucked) {
      _unduckVolume();
    }
    if (mode != AudioPlaybackMode.exclusive) {
      _cancelOtherAudioResumeWatch();
    }
    unawaited(applyPlaybackMode(mode));
  }

  /// Exclusive mode pauses when another app takes focus. Android may never
  /// send a matching focus-gain event after a permanent loss, so watch the
  /// music stream and resume once the interrupting app has really stopped.
  void _pauseForInterruption() {
    if (!isPlayingNotifier.value) {
      return;
    }
    _pausingFromInterruption = true;
    unawaited(
      pause().whenComplete(() {
        _pausingFromInterruption = false;
        _startOtherAudioResumeWatch();
      }),
    );
  }

  void _startOtherAudioResumeWatch() {
    if (!Platform.isAndroid) {
      return;
    }
    _resumeAfterOtherAudio = true;
    _otherAudioResumeTimer?.cancel();
    _otherAudioResumeTimer = Timer.periodic(const Duration(seconds: 2), (
      _,
    ) async {
      if (!_resumeAfterOtherAudio || isPlayingNotifier.value) {
        _cancelOtherAudioResumeWatch();
        return;
      }
      final active = await audioOutputService.isMusicActive();
      if (!_resumeAfterOtherAudio || isPlayingNotifier.value) {
        return;
      }
      if (!active) {
        if (!await activateAudioSession(true) &&
            playbackModeNotifier.value != AudioPlaybackMode.mix) {
          return;
        }
        _resumeAfterOtherAudio = false;
        _otherAudioResumeTimer?.cancel();
        _otherAudioResumeTimer = null;
        await play();
      }
    });
  }

  void _cancelOtherAudioResumeWatch() {
    _resumeAfterOtherAudio = false;
    _otherAudioResumeTimer?.cancel();
    _otherAudioResumeTimer = null;
  }

  /// Lowers the volume for a duck without pausing. A paused player stays
  /// paused: its next play() sets the volume from the saved level again.
  void _duckVolume() {
    if (!isPlayingNotifier.value) {
      _wasPlayingOnLastDuck = false;
      return;
    }
    if (_playbackVolumeDucked) {
      return;
    }
    _wasPlayingOnLastDuck = true;
    _playbackVolumeDucked = true;
    _volumeBeforeDuck = _volumeTarget;
    _cancelFade();
    _setPlayerVolume(duckedVolumeScaled * 100);
  }

  /// Gives the volume back to the level the player was using before the duck.
  void _unduckVolume() {
    if (!_playbackVolumeDucked) {
      return;
    }
    _playbackVolumeDucked = false;
    if (!_wasPlayingOnLastDuck) {
      return;
    }
    _wasPlayingOnLastDuck = false;
    _cancelFade();
    _setPlayerVolume(
      _volumeBeforeDuck > 0 ? _volumeBeforeDuck : _volumeTarget,
    );
  }

  /// Starts downloading the queue's next track.
  ///
  /// The transition is the same one [skipToNext] and the automatic advance use,
  /// `(currentIndex + 1) % playQueue.length`, so the file is on disk by the time
  /// the switch happens. Only the latest prefetch is kept: quick skipping
  /// cancels the one that no longer matters instead of piling up downloads.
  void _cacheNextSong() {
    if (!prefetchNextSongNotifier.value) {
      _cancelNextCacheIfNotCurrent();
      return;
    }
    // LAN direct plays from the server and leaves the cache alone, so no
    // prefetch is started (and none already running is kept).
    if (isStreamSource && lanDirectActive) {
      _cancelNextCacheIfNotCurrent();
      return;
    }
    // Local files are already on disk; WebDAV caches like a stream source.
    if (sourceType == .local || playQueue.isEmpty || currentIndex < 0) {
      _cancelNextCacheIfNotCurrent();
      return;
    }
    // Repeat-one plays this track again: there is no next track to warm.
    if (playModeNotifier.value == 2) {
      _cancelNextCacheIfNotCurrent();
      return;
    }
    final next = playQueue[(currentIndex + 1) % playQueue.length];
    if (next.id == currentSongNotifier.value?.id || next.cacheExist) {
      _cancelNextCacheIfNotCurrent();
      return;
    }
    if (_nextCacheSongId == next.id) {
      return;
    }
    _cancelNextCacheIfNotCurrent();
    final token = CancelToken();
    _nextCacheSongId = next.id;
    _nextCacheToken = token;
    unawaited(() async {
      try {
        final cached = await library.tryAddCache(next, cancelToken: token);
        if (cached) {
          library.changeNotifier.value++;
        }
      } catch (_) {
        // Cancellation and network failures both end here; neither is a
        // reason to interrupt playback.
      } finally {
        if (identical(_nextCacheToken, token)) {
          _nextCacheToken = null;
          _nextCacheSongId = null;
        }
      }
    }());
  }

  /// Drops the pending prefetch unless the song being fetched just became the
  /// one playing: that download is wanted now, so it is left to finish.
  void _cancelNextCacheIfNotCurrent() {
    final token = _nextCacheToken;
    if (token == null) {
      return;
    }
    final id = _nextCacheSongId;
    _nextCacheToken = null;
    _nextCacheSongId = null;
    if (id != null && id == currentSongNotifier.value?.id) {
      return;
    }
    token.cancel('next-track prefetch superseded');
  }

  /// Whether the queue should be handed to mpv as a real playlist. A long
  /// fade needs the outgoing song to remain audible while the next one starts,
  /// so the two can never be active together.
  bool get _gaplessWanted =>
      gaplessPlaybackNotifier.value &&
      trackTransitionModeNotifier.value == TrackTransitionMode.off &&
      playModeNotifier.value != 2 &&
      !_abLoopActive &&
      playQueue.length > 1;

  void _clearGaplessNext() {
    final index = _gaplessPlaylistIndex;
    _gaplessToken++;
    _gaplessNext = null;
    _gaplessNextIndex = null;
    _gaplessPlaylistIndex = null;
    if (index != null &&
        index > 0 &&
        _player.state.playlist.medias.length > index) {
      unawaited(_player.remove(index));
    }
  }

  Future<Media?> _mediaForGapless(MyAudioMetadata song) async {
    if (song.cacheExist && !(isStreamSource && lanDirectActive)) {
      return Media(song.cachePath!);
    }
    try {
      final source = await _resolvePlaybackUri(song);
      return Media(source.playbackUrl, httpHeaders: source.playbackHeaders);
    } catch (e) {
      _mediaLog('gapless media for ${song.id} failed: $e');
      return null;
    }
  }

  /// Appends the queue's next track to mpv, so its decoder can hand over
  /// without closing the audio device. The app still owns the queue and the
  /// media session; only the sample hand-off happens inside mpv.
  Future<void> _prepareGaplessNext({bool force = false}) async {
    if (_exclusiveActive || _exclusiveOpening) {
      _clearGaplessNext();
      return;
    }
    if (!_gaplessWanted || loadingSong || _loading || currentIndex < 0) {
      _clearGaplessNext();
      return;
    }
    final nextIndex = (currentIndex + 1) % playQueue.length;
    final next = playQueue[nextIndex];
    if (next.id == currentSongNotifier.value?.id) {
      _clearGaplessNext();
      return;
    }
    if (!force && _gaplessNext?.id == next.id) {
      return;
    }
    final token = ++_gaplessToken;
    _clearGaplessNext();
    try {
      // The playlist item needs its lyrics and cover ready before mpv can
      // promote it, because promotion does not reopen the track.
      await _prefetch(next);
      if (token != _gaplessToken || !_gaplessWanted) {
        return;
      }
      final media = await _mediaForGapless(next);
      if (media == null || token != _gaplessToken || !_gaplessWanted) {
        return;
      }
      await _player.add(media);
      _gaplessNext = next;
      _gaplessNextIndex = nextIndex;
      _gaplessPlaylistIndex = _player.state.playlist.medias.length - 1;
      _mediaLog(
        'gapless queued ${next.id} at playlist index $_gaplessPlaylistIndex',
      );
    } catch (e) {
      _mediaLog('gapless queue failed for ${next.id}: $e');
    }
  }

  /// mpv has moved to the appended item. Adopt it as the current song without
  /// reopening the player, then append the following one.
  Future<void> _promoteGaplessNext() async {
    if (_gaplessPromoting) {
      return;
    }
    final next = _gaplessNext;
    final nextIndex = _gaplessNextIndex;
    if (next == null ||
        nextIndex == null ||
        next.id == currentSongNotifier.value?.id) {
      return;
    }
    _gaplessPromoting = true;
    _gaplessNext = null;
    _gaplessNextIndex = null;
    _gaplessPlaylistIndex = null;
    _gaplessPromotedAt = DateTime.now();

    final outgoing = currentSongNotifier.value;
    if (outgoing != null) {
      if (_playLastSyncTime != null) {
        _playedDuration += DateTime.now().difference(_playLastSyncTime!);
      }
      final total =
          outgoing.duration?.inSeconds ?? _player.state.duration.inSeconds;
      if (total > 0) {
        final times = _playedDuration.inSeconds / total;
        if (times > 0.5 &&
            autoCacheSongsNotifier.value &&
            !(isStreamSource && lanDirectActive)) {
          library.tryAddCache(outgoing);
        }
        if (times > 0.67) {
          history.addSongTimes(outgoing, times.round());
          unawaited(stats.recordPlay(outgoing, _playedDuration));
        }
      }
    }
    _recordJournalTrack('completed');
    _playLastSyncTime = DateTime.now();
    _playedDuration = Duration.zero;
    _lastCompletionKey = null;
    _trackStartedAt = DateTime.now();
    _personalScrobbledSongId = null;

    currentIndex = nextIndex;
    currentSongNotifier.value = next;
    unawaited(personalScrobble.updateNowPlaying(next, duration: next.duration));
    if (!_journalSuppressed) {
      unawaited(
        playbackJournal.noteSong(next, index: currentIndex).then((_) {
          return playbackJournal.captureQueue(
            playQueue,
            index: currentIndex,
            playMode: playModeNotifier.value,
          );
        }),
      );
    }
    currentLyricsIndexNotifier.value = -1;
    _lastSwitchAt = DateTime.now();
    _positionState.writeAsString('0');
    unawaited(_updateColorsFor(next));
    if (next.parsedLyrics == null) {
      unawaited(setParsedLyrics(next));
    }
    _mediaLog('gapless promoted ${next.id} at index $currentIndex');

    updateServiceMediaItem(next, kind: MediaUpdateKind.track, force: true);
    updatePlaybackState(postion: Duration.zero);
    _scheduleSessionAnnounce('gapless');
    saveAllStates();
    if (isMobile) {
      unawaited(HomeWidgetService.updateNowPlayingWidget());
      unawaited(HomeWidgetService.reloadPlaylistsWidget());
    }
    _updateCurrentLyricIndex(getPosition());
    _prefetchNeighbours();
    unawaited(_cacheCurrentThenNext(next));
    _gaplessPromoting = false;
    unawaited(_prepareGaplessNext());
  }

  void _planNextTransition() {
    _fadeOutGeneration++;
    _fadeOutRunning = false;
    _transitionPlan = null;
    final mode = trackTransitionModeNotifier.value;
    if (mode == TrackTransitionMode.off ||
        playQueue.isEmpty ||
        playModeNotifier.value == 2 ||
        _abLoopActive ||
        currentIndex < 0) {
      return;
    }
    final current = currentSongNotifier.value;
    if (current == null) {
      return;
    }
    final nextIndex = (currentIndex + 1) % playQueue.length;
    final next = playQueue[nextIndex];
    if (next.id == current.id) {
      return;
    }
    final seconds = trackTransitionSecondsNotifier.value;
    if (mode == TrackTransitionMode.fixed) {
      final half = (seconds / 2).clamp(1.0, 6.0);
      _transitionPlan = TrackTransitionPlan(
        outSeconds: half,
        inSeconds: half,
        reason: 'fixed ${seconds}s split evenly',
      );
    } else {
      _transitionPlan = planTrackTransition(
        from: current,
        to: next,
        fixedTotalSeconds: seconds,
      );
    }
    _mediaLog(
      'transition plan out=${_transitionPlan!.outSeconds.toStringAsFixed(1)}s '
      'in=${_transitionPlan!.inSeconds.toStringAsFixed(1)}s '
      'mode=${mode.name} (${_transitionPlan!.reason})',
    );
  }

  void _cancelTrackFade() {
    _fadeOutGeneration++;
    _fadeOutRunning = false;
  }

  /// Runs the outgoing half of a planned fade when playback reaches its last
  /// seconds. The incoming half is applied by [load] when the next track
  /// opens.
  void _maybeStartTrackFade(Duration position, Duration duration) {
    final plan = _transitionPlan;
    if (plan == null ||
        !isPlayingNotifier.value ||
        loadingSong ||
        _loading ||
        _abLoopActive) {
      return;
    }
    if (duration <= Duration.zero) {
      return;
    }
    final remainingMs = (duration - position).inMilliseconds;
    final outMs = (plan.outSeconds * 1000).round();
    if (_fadeOutRunning) {
      if (remainingMs > outMs + 350) {
        // The listener seeked back out of the fade window: stop the ramp and
        // put the level back, instead of leaving the song half silent.
        _cancelTrackFade();
        _cancelFade();
        _restorePlayerVolume();
      }
      return;
    }
    if (remainingMs > outMs + 350) {
      return;
    }
    if (remainingMs <= 0) {
      return;
    }
    _fadeOutRunning = true;
    final generation = ++_fadeOutGeneration;
    final songId = currentSongNotifier.value?.id;
    final fadeDuration = Duration(milliseconds: remainingMs);
    unawaited(() async {
      await _fadeTo(0, duration: fadeDuration, from: _currentPlayerVolumePercent);
      if (generation != _fadeOutGeneration ||
          currentSongNotifier.value?.id != songId ||
          !isPlayingNotifier.value) {
        return;
      }
      _fadeOutRunning = false;
      _pendingFadeInSeconds = plan.inSeconds;
      _mediaLog(
        'track fade out done for ${songId ?? '-'}, opening next with '
        '${plan.inSeconds.toStringAsFixed(1)}s fade-in',
      );
      await skipToNext();
    }());
  }

  void _onTransitionSettingsChanged() {
    _clearGaplessNext();
    if (_fadeOutRunning) {
      _cancelFade();
      _restorePlayerVolume();
    }
    _cancelTrackFade();
    _planNextTransition();
    unawaited(_prepareGaplessNext());
  }

  void _onAbLoopChanged() {
    _clearGaplessNext();
    _cancelTrackFade();
    _planNextTransition();
    unawaited(_prepareGaplessNext());
  }

  Future<void> _prefetch(MyAudioMetadata song, {bool lyrics = true}) async {
    try {
      // A cover already on disk is used as it is: asking the scheduler for it
      // would only re-check the same file. `smallFor` below does the same for
      // the broadcast-sized copy, so a prefetched track costs no request when
      // its cover was cached by an earlier play (or by the cache page).
      final picture = song.picture;
      final path = picture.path;
      final onDisk = path.isNotEmpty && File(path).existsSync();
      if (!onDisk && !picture.isLoaded) {
        await loadPictureSafe(picture);
      }
      // The broadcast-sized copy is what a switch announces, so make it now:
      // next/previous then reach the head unit with the cover in the first
      // item instead of publishing a second, cover-carrying one a moment later.
      final readyPath = picture.path;
      if ((onDisk || picture.isExist) && isMobile) {
        unawaited(mediaArt.smallFor(readyPath));
        // Local tracks only: the streamed path resolves the current track on
        // its own, and a neighbour there must not add a lookup per prefetch.
        if (readyPath.isNotEmpty && _useLocalBroadcast) {
          unawaited(_resolveCoverServiceUrl(song));
        }
      }
      if (lyrics) {
        await setParsedLyrics(song);
      }
    } catch (e) {
      _mediaLog('prefetch failed for ${song.id}: $e');
    }
  }

  /// How long the artwork and lyrics are waited for before giving up on a song.
  ///
  /// Only the local-file path is gated on this (streamed sources open
  /// immediately), and a head unit shows the previous track while it waits -
  /// so this is a cap on the worst case, not a target. Extracting a cover from
  /// a large file or reading a sidecar lyric file normally takes a few hundred
  /// milliseconds; anything much slower is resumed after playback has started
  /// by the cover/lyric republishes instead of holding the first item back.
  static const _prepareTimeout = Duration(seconds: 3);

  /// Fetches what the media session needs - the artwork and the lyrics - so a
  /// track does not start before there is anything to show on the head unit.
  ///
  /// The neighbouring tracks were preheated, so this normally returns at once.
  /// A song that has neither artwork nor lyrics still counts as ready (the
  /// attempt finished); only a fetch that hangs past [_prepareTimeout] fails.
  Future<bool> _prepareForPlayback(MyAudioMetadata song) async {
    final started = DateTime.now();
    // The broadcast-sized copy is made in the background (the cover event
    // republishes when it lands), so it is no longer part of "ready": making
    // it here put a decode plus a file write in front of every track, which is
    // exactly what let a burst of next-presses queue up.
    try {
      await Future.wait([
        if (!song.picture.isLoaded)
          loadPictureSafe(song.picture, priority: true),
        setParsedLyrics(song),
      ]).timeout(_prepareTimeout);
    } on TimeoutException {
      _mediaLog(
        'artwork/lyrics not ready after ${_prepareTimeout.inSeconds}s '
        'for ${song.id}',
      );
      return false;
    } catch (e) {
      // A failure is not a reason to refuse to play.
      _mediaLog('artwork/lyrics failed for ${song.id}: $e');
      return true;
    }

    _mediaLog(
      'ready for ${song.id} in '
      '${DateTime.now().difference(started).inMilliseconds}ms',
    );
    return true;
  }

  // iOS: keeps the app running while a song loads in the background. The
  // grace ends when buffering settles after MPV_EVENT_START_FILE; the player
  // reset before that event also emits buffering=false, so only a false
  // following a true counts as loaded.
  Future<void> _beginLoadGrace() async {
    await _endLoadGrace();
    _loadGraceToken = await BackgroundTaskService.begin();
    if (_loadGraceToken == null) {
      return;
    }
    _loadGraceSawBuffering = false;
    _loadGraceSub = _player.stream.buffering.listen((buffering) async {
      if (buffering) {
        _loadGraceSawBuffering = true;
      } else if (_loadGraceSawBuffering) {
        if (needPause) {
          // ensure widget is updated
          await Future.delayed(Duration(milliseconds: 500));
          await pause();
        }
        _endLoadGrace();
      }
    });
  }

  Future<void> _endLoadGrace() async {
    _loadGraceSub?.cancel();
    _loadGraceSub = null;
    final token = _loadGraceToken;
    _loadGraceToken = null;
    await BackgroundTaskService.end(token);
  }

  // iOS: a widget tap wakes the app in the background with only a few seconds
  // of runtime, which can suspend it before playback becomes audible (Dart
  // ran, but no sound). Holds a background task until the first position tick
  // (audio flowing) or the timeout, whichever comes first.
  Future<void> beginWidgetCommandGrace() async {
    await endWidgetCommandGrace();
    _widgetCommandToken = await BackgroundTaskService.begin();
    if (_widgetCommandToken == null) {
      return;
    }

    _widgetCommandTimer = Timer(Duration(seconds: 15), endWidgetCommandGrace);
  }

  Future<void> endWidgetCommandGrace() async {
    _widgetCommandSub?.cancel();
    _widgetCommandSub = null;
    _widgetCommandTimer?.cancel();
    _widgetCommandTimer = null;
    final token = _widgetCommandToken;
    _widgetCommandToken = null;
    await BackgroundTaskService.end(token);
  }

  Future<void> _beginStallGrace() async {
    if (!Platform.isIOS || _stallGraceArming || _stallGraceToken != null) {
      return;
    }
    if (!loadingSong && !isPlayingNotifier.value) {
      return;
    }
    _stallGraceArming = true;
    _stallGraceToken = await BackgroundTaskService.begin();
    _stallGraceArming = false;
  }

  Future<void> _endStallGrace() async {
    final token = _stallGraceToken;
    _stallGraceToken = null;
    await BackgroundTaskService.end(token);
  }

  /// Fills the current track's cache, then warms the queue's next track.
  ///
  /// The two downloads are deliberately sequential: on a slow link they would
  /// otherwise compete, and the current track's own cache would be the one
  /// that suffered. A track already on disk skips the first step, so the next
  /// one starts immediately.
  Future<void> _cacheCurrentThenNext(MyAudioMetadata song) async {
    if (!autoCacheSongsNotifier.value) {
      return;
    }
    // LAN direct neither reads nor fills the cache.
    if (isStreamSource && lanDirectActive) {
      return;
    }
    final generation = ++_cacheFlowGeneration;
    if (sourceType == .local) {
      return;
    }

    if (!song.cacheExist) {
      await Future.delayed(const Duration(seconds: 3));
      if (generation != _cacheFlowGeneration ||
          currentSongNotifier.value != song) {
        return;
      }
      // The switch can be turned on during the delay.
      if (isStreamSource && lanDirectActive) {
        return;
      }
      try {
        final cached = await library.tryAddCache(song);
        if (cached) {
          library.changeNotifier.value++;
        }
      } catch (e) {
        logger.output('[cache] while-playing cache failed for ${song.id}: $e');
      }
    }

    // A newer track load owns the flow now; it will prefetch its own next.
    if (generation != _cacheFlowGeneration ||
        currentSongNotifier.value != song) {
      return;
    }
    _cacheNextSong();
  }

  Future<void> load({Duration? start}) async {
    // A queued switch can reach load() with the track it already opened: a
    // completion handler and a command must never open the same index twice,
    // which is what played a song a second time before moving on.
    if (_loading) {
      if (start == null && currentIndex == _loadingIndex) {
        _completionLog(
          'load already opening index=$currentIndex '
          'id=${playQueue.isNotEmpty ? playQueue[currentIndex].id : '-'}, '
          'ignored duplicate request',
        );
        return;
      }
      _completionLog(
        'load requested while index=$_loadingIndex is still opening',
      );
    }
    // Every track switch takes a generation of its own. A load that is still
    // waiting for artwork, lyrics or the player to open when the user presses
    // next again must not touch the session afterwards: that late work is what
    // published the previous track over the current one and reset the
    // position, which a head unit then walks through track by track.
    final loadGeneration = ++_loadGeneration;
    // A new broadcast generation too: artwork started for the track announced
    // before this one must never be written into this track's snapshot. The
    // generation was bumped by nobody after an earlier refactor, so a cover
    // that finished late was applied to whichever song was current by then -
    // exactly how a track could show the previous one's cover.
    _broadcast.nextGeneration();
    _loading = true;
    _exclusiveEndScheduled = false;
    abLoop.clear();
    _clearGaplessNext();
    _cancelTrackFade();
    _loadingIndex = currentIndex;
    _fakeCompleteResumes = 0;
    _lastCompletionKey = null;
    _lastSwitchAt = DateTime.now();
    // iOS only: request background execution time for the lyrics fetch,
    // stream ping, player open and buffering below.
    await _beginLoadGrace();

    if (currentSongNotifier.value != null) {
      if (_playLastSyncTime != null) {
        _playedDuration += DateTime.now().difference(_playLastSyncTime!);
      }
      if (getCurrentDuration().inSeconds > 0) {
        // The share listened to is measured in *played* time, not by how far
        // the progress bar moved: dragging it to the end adds nothing, and a
        // pause does not count either.
        double times =
            _playedDuration.inSeconds / getCurrentDuration().inSeconds;
        if (times > 0.5 &&
            autoCacheSongsNotifier.value &&
            !(isStreamSource && lanDirectActive)) {
          library.tryAddCache(currentSongNotifier.value!);
        }
        // Past two thirds of the track it is a finished listen: the play count,
        // the server's scrobble and the listening report all take it from here,
        // without having to run to the very end.
        if (times > 0.67) {
          history.addSongTimes(currentSongNotifier.value!, times.round());
          // Local listening report: one entry per mostly-finished listen,
          // aggregated across every source (see ListeningStats).
          unawaited(
            stats.recordPlay(currentSongNotifier.value!, _playedDuration),
          );
        }
      }
    }
    _recordJournalTrack(_trackEndReason);
    _trackEndReason = 'switch';
    _playLastSyncTime = null;
    _playedDuration = Duration.zero;
    _trackStartedAt = DateTime.now();
    _personalScrobbledSongId = null;

    // save currentIndex
    savePlayState();

    final currentSong = playQueue[currentIndex];

    loadingSong = true;
    _applyReplayGain();
    _applyPlaybackSpeed();

    // Announce the track before anything else. What a car shows comes from the
    // media session, so it has to switch in the same instant as the song - not
    // once the artwork has been fetched and the stream opened.
    //
    // Announce the track first, then let the relay re-confirm its LAN address
    // in the background. Announcing must never wait on the network: the media
    // session is updated through the main isolate's message loop, and holding
    // this up is exactly what leaves a head unit showing the previous track
    // while the phone has already moved on. Losing the cover for a moment is
    // far cheaper than losing the title, the artist and the lyric line.
    currentSongNotifier.value = currentSong;
    // The published-artwork state still belongs to the previous track at this
    // point; the cover wait below and `_artworkFor` both read it.
    _resetPublishedArtFor(currentSong);
    unawaited(
      personalScrobble.updateNowPlaying(
        currentSong,
        duration: currentSong.duration,
      ),
    );
    if (!_journalSuppressed && _isCurrentLoad(loadGeneration)) {
      unawaited(
        playbackJournal.noteSong(currentSong, index: currentIndex).then((_) {
          return playbackJournal.captureQueue(
            playQueue,
            index: currentIndex,
            playMode: playModeNotifier.value,
          );
        }),
      );
    }

    currentLyricsIndexNotifier.value = -1;
    _publishedLyric = null;
    // Only the load that is still opening the queue's track may announce it:
    // a load superseded a moment ago has nothing to say to the session.
    //
    // No artwork is waited for here. The old code held the publish for up to
    // half a second to have the cover ready, which was exactly the delay a
    // head unit showed on every local track; the small copy is now made from
    // the cover the list already has, and a cover that has to be fetched is
    // published once it lands instead of holding the title back.
    if (_isCurrentLoad(loadGeneration)) {
      if (isMobile) {
        // Give the broadcast-sized cover a short chance to be ready, so the
        // track is announced in a single item *with* its artwork. For a
        // prefetched neighbour this returns instantly; a cover that has to be
        // fetched does not hold the switch longer than this.
        if (_useLocalBroadcast) {
          // A local cover may still need extracting from the file's tags. A
          // classic-Bluetooth unit reads the artwork from the first item it
          // sees for a track, so the bitmap must be in that item - a cover that
          // arrives later on a same-id update is what never showed on the car.
          await _prepareLocalCoverBeforePublish(
            currentSong,
            const Duration(milliseconds: 700),
          );
        } else {
          final coverPath = currentSong.picture.path;
          final coverOnDisk =
              coverPath.isNotEmpty && File(coverPath).existsSync();
          await _prepareSmallArt(
            currentSong,
            _broadcast.generation,
            onDisk: coverOnDisk,
          ).timeout(const Duration(milliseconds: 300), onTimeout: () {});
        }
      }
      if (_isCurrentLoad(loadGeneration)) {
        // A classic Bluetooth unit gets its first item only after the player
        // has opened. Publishing while the session is still inactive leaves
        // the unit on "not provided" until something else forces a re-read;
        // the post-open publish below is the first item it sees.
        if (!_useClassicPublisher) {
          updateServiceMediaItem(currentSong, kind: MediaUpdateKind.track);
        }
      }
    }

    // Lyrics and the artwork are what a head unit shows, so on a phone both are
    // fetched before the stream starts: a track that plays for fifteen seconds
    // with nothing on screen is worse than a short wait. The neighbouring tracks
    // were preheated, so this normally returns at once. On a desktop there is no
    // head unit to keep waiting for, so playback is not held back at all.
    //
    // Streamed sources are the exception on a phone too: their artwork and
    // lyrics arrive with the stream, and holding the stream back for them would
    // stall the first play of every track. They are parsed in parallel instead.
    //
    // A superseded load gives up here: preparing (or opening) a track the user
    // has already skipped past would only queue more work behind the one that
    // matters.
    final gatesPlayback = isMobile && isNotStreamSource;
    final prepared = gatesPlayback
        ? await _prepareForPlayback(currentSong)
        : true;
    if (!_isCurrentLoad(loadGeneration)) {
      _completionLog('load of index=$currentIndex superseded, abandoned');
      return;
    }
    if (!gatesPlayback) {
      unawaited(setParsedLyrics(currentSong));
    }

    // The artwork's colour is cosmetic, so it is computed on its own and never
    // holds the stream back.
    unawaited(_updateColorsFor(currentSong));

    if (isMobile) {
      await HomeWidgetService.updateNowPlayingWidget();
      await HomeWidgetService.reloadPlaylistsWidget();
    }

    // Warm the tracks either side, so next/previous are instant.
    _prefetchNeighbours();

    if (!prepared) {
      // Artwork/lyrics timed out. That used to stop here, which left the app
      // sitting on a track that never opened: an automatic advance (the song
      // before it finishing) could not be retried by itself, so the queue
      // looked stuck on repeat until the user pressed next. Playing now and
      // filling the artwork/lyrics in afterwards is what the stream sources
      // already do, and a track with a late cover beats a track that never
      // starts.
      unawaited(setParsedLyrics(currentSong));
      _mediaLog('playing ${currentSong.id} without waiting for artwork/lyrics');
    }

    // A switch starts silently and ramps up once the new file is open. Opening
    // at full level is what makes a track change click on a head unit.
    final longFadeIn = _pendingFadeInSeconds;
    _pendingFadeInSeconds = 0;
    final fadeEnabled = _fadeEnabled || longFadeIn > 0;
    if (fadeEnabled) {
      _cancelFade();
      _setPlayerVolume(0);
    } else {
      _restorePlayerVolume();
    }

    final willUseExclusive = _isExclusiveCandidate(currentSong);
    if (_exclusiveActive && !willUseExclusive) {
      await _stopExclusiveSession();
    }
    var startedExclusive = false;
    try {
      if (willUseExclusive) {
        final path = _exclusiveCandidatePath(currentSong)!;
        startedExclusive = await _startExclusiveTrack(
          currentSong,
          path,
          start: start,
          fadeEnabled: fadeEnabled,
        );
      }
      if (startedExclusive) {
        // The native engine owns the audio output; mpv stays idle.
      } else if (currentSong.cacheExist && !(isStreamSource && lanDirectActive)) {
        await _player.open(
          Media(currentSong.cachePath!, start: start),
          play: isPlayingNotifier.value,
        );
      } else {
        final source = await _resolvePlaybackUri(currentSong);

        // Stream diagnostics (see [_probeStream]): a song that reports the end
        // of a buffered segment as the end of the track is very hard to catch
        // live, so the response mpv is about to read is measured once per
        // source URI and written to the log with the values that decide it.
        if (source.isStream) {
          unawaited(_probeStream(currentSong, source));
        }

        await _player.open(
          Media(
            source.playbackUrl,
            httpHeaders: source.playbackHeaders,
            start: start,
          ),
          play: isPlayingNotifier.value,
        );
        // This track is not on disk, so it is being streamed: warn once when
        // that happens over a cellular connection.
        if (!isNotStreamSource) {
          unawaited(mobileDataNotice.maybeWarn(usesNetwork: true));
        }
      }

      // Cache the track that just started; when that finishes, the queue's
      // next track is fetched so the switch can open a local file.
      unawaited(_cacheCurrentThenNext(currentSong));

      if (longFadeIn > 0 && isPlayingNotifier.value) {
        unawaited(
          _fadeTo(
            _volumeTarget,
            from: 0,
            duration: Duration(milliseconds: (longFadeIn * 1000).round()),
          ),
        );
      } else if (fadeEnabled && isPlayingNotifier.value) {
        unawaited(_fadeTo(_volumeTarget, from: 0, duration: _fadeHalf));
      } else if (!fadeEnabled) {
        _restorePlayerVolume();
      }

      if (isPlayingNotifier.value) {
        _playLastSyncTime = DateTime.now();
      }
    } catch (error) {
      logger.output('[media] ${currentSong.title} $error');
      var recovered = false;
      if (isStreamSource) {
        final local = await equivalentTrackFinder.findLocal(currentSong);
        final path = local?.path;
        if (path != null) {
          try {
            await _player.open(
              Media(path, start: start),
              play: isPlayingNotifier.value,
            );
            recovered = true;
            _mediaLog('server failed, playing local equivalent $path');
            if (fadeEnabled && isPlayingNotifier.value) {
              unawaited(_fadeTo(_volumeTarget, from: 0));
            }
          } catch (e) {
            logger.output('[media] local fallback failed: $e');
          }
        }
      }
      // Leaving home or arriving back changes which of the server's addresses
      // answers; the one baked into the stream URL then fails. Re-probe the
      // server once and, if another address works, reload the same track
      // instead of stopping at an error the listener never asked for.
      if (!recovered &&
          !_retriedAfterAddressSwitch &&
          isStreamSource &&
          await config.reProbeActiveServer()) {
        _retriedAfterAddressSwitch = true;
        _mediaLog('address switched, reloading ${currentSong.id}');
        _onServerAddressChanged();
        _loading = false;
        await load(start: start);
        _retriedAfterAddressSwitch = false;
        return;
      }
      if (!recovered) {
        stop();
        _loading = false;
      }
    }

    // A superseded load must not reset the session's position: a zero there
    // is what a head unit reads as the new track starting over.
    if (!_isCurrentLoad(loadGeneration)) {
      _completionLog('load of index=$currentIndex superseded, abandoned');
      return;
    }

    updatePlaybackState(postion: Duration.zero);

    if (start == null) {
      _positionState.writeAsString(Duration.zero.inMilliseconds.toString());
    }

    loadingSong = false;
    _loading = false;

    // Publish the line the song opens on, instead of waiting for the first
    // position tick to notice it.
    _updateCurrentLyricIndex(getPosition());
    // The first announce happened before the player opened and before
    // audio_service activated the session. Re-publish after that point so a
    // head unit that ignored the early item still gets the current track (and
    // the current lyric) together with a fresh playback state.
    refreshServiceMediaItem(force: true, kind: MediaUpdateKind.track);
    _scheduleSessionAnnounce('load');
    _planNextTransition();
    if (!_exclusiveActive) {
      unawaited(_prepareGaplessNext());
    }
  }

  /// Turns the track into something the player can open: a cache file, a local
  /// path, or a server stream. A remote stream is re-served to mpv over plain
  /// localhost HTTP (libmpv's bundled ffmpeg does TLS with macOS Secure
  /// Transport, which cannot negotiate TLS 1.3, while Dart's HttpClient can
  /// and honours the system proxy), so the URL the player gets is the relay's.
  Future<_PlaybackSource> _resolvePlaybackUri(MyAudioMetadata song) async {
    String? resource;
    Map<String, String>? headers;

    switch (sourceType) {
      case .webdav:
        final tmpPath = await covertToRedirectPathIfNeed(song.path!);
        if (tmpPath == null) {
          headers = webdavClient?.headers;
          resource = WebDavClient.encodeRemoteUrl(song.path!);
        } else {
          resource = tmpPath;
        }
      case .navidrome:
      case .emby:
      case .feiniu:
        await streamClient?.ping();
        // A cached song has a local path too; without a server URL it is played
        // from the path below instead of being awaited into a stopped player.
        resource = streamClient?.getStreamUrl(song.id);
        headers = streamClient?.headers;
      default:
        break;
    }
    resource ??= song.path!;

    final uri = Uri.tryParse(resource);
    final isRemote =
        uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host != '127.0.0.1' &&
        uri.host != 'localhost' &&
        uri.host != '::1';

    final isStream = isStreamSource && streamClient != null;
    if (!isRemote) {
      return _PlaybackSource(
        sourceUrl: resource,
        playbackUrl: resource,
        playbackHeaders: headers,
        isStream: isStream,
      );
    }

    final relayUrl = await streamRelay.register(resource, headers);
    return _PlaybackSource(
      sourceUrl: resource,
      playbackUrl: relayUrl,
      playbackHeaders: null,
      relayed: true,
      isStream: isStream,
    );
  }

  /// One measurement per source URI, so a queue played end to end adds a line
  /// per new track rather than per replay.
  final Set<String> _probedStreams = {};

  /// Asks the stream source for the very same response mpv is opening, records
  /// how long the server takes to react and what the response says, and logs
  /// it. Nothing here plays anything.
  ///
  /// It is what tells the difference between the three ways a stream can look
  /// "finished" before it is: a refused or error response, a response without
  /// a length (mpv then reads until the connection closes, and a stalled
  /// transfer is indistinguishable from the end of the file), and a server
  /// that only starts streaming after a long wait.
  Future<void> _probeStream(
    MyAudioMetadata song,
    _PlaybackSource source,
  ) async {
    if (!_probedStreams.add(source.sourceUrl)) {
      return;
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    final started = DateTime.now();
    try {
      final request = await client.getUrl(Uri.parse(source.sourceUrl));
      source.playbackHeaders?.forEach(request.headers.set);
      final response = await request.close();
      final length = response.contentLength;
      final type = response.headers.contentType?.mimeType ?? '-';
      final range = response.headers.value(HttpHeaders.contentRangeHeader);
      final ms = DateTime.now().difference(started).inMilliseconds;
      final status = response.statusCode;
      final verdict = status >= 400
          ? 'refused-by-server'
          : length < 0
          ? 'UNKNOWN-LENGTH (mpv reads until the connection closes; a stall '
                'then looks exactly like the end of the song)'
          : status >= 300
          ? 'status-only (mpv treats a 3xx/2xx without a body as the end)'
          : 'normal';
      _completionLog(
        'probe id=${song.id} status=$status '
        'type=$type length=${length < 0 ? 'unknown' : length} '
        'range=${range ?? '-'} ttfb=${ms}ms $verdict',
      );
      await response.drain<void>().catchError((_) {});
    } catch (e) {
      final ms = DateTime.now().difference(started).inMilliseconds;
      _completionLog(
        'probe id=${song.id} FAILED after ${ms}ms: $e '
        '(the player would report an immediate end of track)',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Current lyric line, or null when the song has no lyrics, the position is
  /// outside the lyrics timeline, or the line is the parser's placeholder.
  ///
  /// The parser stores a localised "no lyrics"/"parsing failed" note as a line
  /// of its own; that is not a lyric, and publishing it would replace the head
  /// unit's artist line with it.
  String? _currentLyricText() {
    final lines = currentSongNotifier.value?.parsedLyrics?.lines;
    final index = currentLyricsIndexNotifier.value;
    if (lines == null || index < 0 || index >= lines.length) {
      return null;
    }
    final line = lines[index].text;
    final l10n = getAppLocalizations();
    if (line == l10n.noLyrics || line == l10n.lyricsParseFailed) {
      return null;
    }
    return line;
  }

  ({String original, String translation}) _currentCarLyricPair() {
    final lines = currentSongNotifier.value?.parsedLyrics?.lines;
    final index = currentLyricsIndexNotifier.value;
    if (lines == null || index < 0 || index >= lines.length) {
      return (original: '', translation: '');
    }
    return carLyricPair(
      text: lines[index].text,
      translations: lines[index].translates,
      englishLocale: getAppLocalizations().localeName.startsWith('en'),
    );
  }

  /// Diagnostics for the media session. Written to the app's log (exportable
  /// from the settings) and to stdout, so `adb logcat` shows the same lines
  /// while the phone - rather than a car - is under test.
  /// Starts watching the output route. A classic Bluetooth car is the only
  /// route that needs the compatibility re-publish; Android Auto, USB and the
  /// built-in speaker keep the normal gated broadcasts.
  Future<void> startClassicBluetoothMonitoring() async {
    if (!isMobile) {
      return;
    }
    _session.devicesChangedEventStream.listen((_) {
      unawaited(_onAudioDevicesChanged());
    });
    // Resolve the initial route before the first track is published. A classic
    // head unit can miss a metadata item that was written while the media
    // session was inactive; knowing the route here lets the first announce be
    // delayed until the player has opened.
    await _refreshClassicBluetoothRoute();
  }

  Future<void> _refreshClassicBluetoothRoute() async {
    try {
      final devices = await _session.getDevices(includeInputs: false);
      final bluetooth = devices.any(
        (device) =>
            device.isOutput &&
            (device.type == AudioDeviceType.bluetoothA2dp ||
                device.type == AudioDeviceType.bluetoothSco ||
                device.type == AudioDeviceType.bluetoothLe),
      );
      if (bluetooth == _classicBluetooth) {
        return;
      }
      _classicBluetooth = bluetooth;
      classicBluetoothRouteNotifier.value = bluetooth;
      _mediaLog(
        'classic Bluetooth route ${bluetooth ? 'on' : 'off'} '
        'publisher=${_useClassicPublisher ? 'classic' : 'adaptive'}',
      );
      if (!bluetooth) {
        // Invalidate staged announcements from the old route.
        _sessionAnnounceToken++;
        // The smart-link route publishes the browse queue again, so refresh
        // the current item to bring it back.
        final song = currentSongNotifier.value;
        if (song != null) {
          updateServiceMediaItem(song, kind: MediaUpdateKind.track);
        }
      }
    } catch (e) {
      _mediaLog('classic Bluetooth route check failed: $e');
    }
  }

  /// Handles an output-device change: re-read the route, then rebuild the
  /// head unit's binding when a Bluetooth unit is (still) the route.
  ///
  /// The announce is forced here. A car that connects a few seconds into a
  /// track would otherwise hit the same-song throttle and never get a second
  /// chance, because nothing else fires when the unit appears.
  Future<void> _onAudioDevicesChanged() async {
    await _refreshClassicBluetoothRoute();
    if (isPlayingNotifier.value && _classicBluetooth) {
      _scheduleSessionAnnounce('devices', force: true);
    }
  }

  /// Re-announces the current track once the session has been activated, and
  /// nudges the platform into binding the head unit to *this* session.
  ///
  /// A Bluetooth/AVRCP unit keeps showing whichever media session the phone
  /// last bound as "the player", and it re-reads only when that session makes a
  /// real playback-state transition - which is why pausing and pressing play by
  /// hand repairs a unit stuck on "not provided". The sequence below is that
  /// same transition, performed once the audio is already running, so it is
  /// done on every mobile output: smart-link cars (Android Auto / CarLink /
  /// HiCar) read the same session, and gating the repair on the classic
  /// Bluetooth route meant it never ran for a car the route detection missed.
  ///
  /// Order matters. The item goes out first and the state a beat later, because
  /// audio_service posts `setMediaItem` on a fresh executor while `setState` is
  /// synchronous - sending the state first makes the unit read the previous
  /// item and then ignore the metadata that follows it.
  void _scheduleSessionAnnounce(String reason, {bool force = false}) {
    // iOS maps the reported state onto MPNowPlayingInfo and has no AVRCP
    // binding to repair, so this is an Android-only action.
    if (!isMobile || !Platform.isAndroid) {
      return;
    }
    final song = currentSongNotifier.value;
    if (song == null || !isPlayingNotifier.value) {
      return;
    }
    final now = DateTime.now();
    final last = _lastSessionAnnounceAt;
    final sameSong = song.id == _lastSessionAnnounceSongId;
    if (!force &&
        sameSong &&
        last != null &&
        now.difference(last) < const Duration(seconds: 8)) {
      // Repeated plays of the same track were already announced; a burst of
      // steering-wheel presses must not turn into a queue of items the unit
      // walks through after the phone has moved on.
      return;
    }
    _lastSessionAnnounceAt = now;
    _lastSessionAnnounceSongId = song.id;
    _sessionAnnounceCount++;
    _lastSessionAnnounceReason = reason;
    final token = ++_sessionAnnounceToken;
    _mediaLog(
      'session announce ($reason) id=${song.id} '
      'classic=$_useClassicPublisher',
    );

    void step(int milliseconds, void Function() action) {
      Timer(Duration(milliseconds: milliseconds), () {
        if (token != _sessionAnnounceToken ||
            currentSongNotifier.value?.id != song.id ||
            !isPlayingNotifier.value) {
          return;
        }
        action();
      });
    }

    // The item now: if the session is already active this is the real first
    // item; if it is not, it is harmless and the one after the state is the one
    // the unit reads. Going through [refreshServiceMediaItem] keeps the current
    // lyric line in the item; a bare [updateServiceMediaItem] would publish the
    // song title and clear the line until the next one is reached.
    refreshServiceMediaItem(force: true, kind: MediaUpdateKind.track);
    // A paused beat, then playing again. The audio never stops; only the state
    // the session reports does, and that transition is what makes the platform
    // report a new now-playing player to the unit.
    step(120, () => _pushPlaybackState(playing: false));
    step(260, () => _pushPlaybackState(playing: true));
    // Publish the item again now that the unit is listening to this session, so
    // a unit that re-reads on the state event finds the current text.
    step(360, () {
      refreshServiceMediaItem(force: true, kind: MediaUpdateKind.track);
    });
    step(520, () => updatePlaybackState());
    // Classic Bluetooth units can additionally need one later re-send; keep
    // that as the stronger tier rather than the only one.
    if (_useClassicPublisher) {
      step(2000, () {
        refreshServiceMediaItem(force: true, kind: MediaUpdateKind.track);
        updatePlaybackState();
      });
    }
  }

  /// Publishes one playback state without touching the player.
  ///
  /// [updatePlaybackState] reads the app's playing notifier, which is what the
  /// UI must keep showing; this variant reports an explicit state, so the
  /// announce sequence can make the session look paused for a beat on purpose.
  void _pushPlaybackState({required bool playing}) {
    _publishPlaybackState(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: {MediaAction.seek},
        playing: playing,
        processingState: .ready,
        speed: _player.state.rate,
        updatePosition: getPosition(),
        queueIndex: _serviceQueueIndex,
      ),
    );
  }

  /// A reading of what the media session is publishing, for the car protocol
  /// check page. Every value comes from what this handler actually published or
  /// from route flags it already tracks, so the page cannot show guesses.
  CarSessionSnapshot get carSessionSnapshot {
    final item = _lastPublishedItem;
    final extras = item?.extras ?? const <String, Object?>{};
    final state = _lastPlaybackState;
    return CarSessionSnapshot(
      playing: state?.playing ?? isPlayingNotifier.value,
      processingState: state?.processingState.name ?? 'idle',
      title: item?.title ?? '',
      artist: item?.artist ?? '',
      album: item?.album ?? '',
      lyric: extras['android.media.metadata.LYRIC']?.toString() ?? '',
      hasArtwork:
          (extras['artCacheFile']?.toString().isNotEmpty ?? false) ||
          (extras['android.media.metadata.DISPLAY_ICON_URI']
                  ?.toString()
                  .isNotEmpty ??
              false),
      artworkCachePath: extras['artCacheFile']?.toString(),
      artworkUri: extras['android.media.metadata.DISPLAY_ICON_URI']?.toString(),
      queueIndex: state?.queueIndex ?? -1,
      queueLength: playQueue.length,
      classicRoute: _classicBluetooth,
      classicForced: classicBluetoothBroadcastNotifier.value,
      classicPublisher: _useClassicPublisher,
      publishCount: _broadcast.publishCount,
      dedupedCount: _broadcast.skipCount,
      lastPublishKind: _broadcast.lastDeliveredKind?.name,
      lastPublishAt: _broadcast.lastDeliveredAt,
      announceCount: _sessionAnnounceCount,
      lastAnnounceAt: _lastSessionAnnounceAt,
      lastAnnounceReason: _lastSessionAnnounceReason,
    );
  }

  /// Runs the head-unit rebind announce once, from the protocol check page.
  void debugReannounceSession() {
    _scheduleSessionAnnounce('manual', force: true);
  }

  /// A lyric line was force-published. A neutral playback-state update after
  /// it makes units that only re-read metadata on a state event notice the new
  /// line; it does not change playing/paused.
  void _nudgeClassicBluetoothPlaybackState(String songId) {
    if (!_useClassicPublisher) {
      return;
    }
    Future<void>.delayed(const Duration(milliseconds: 60), () {
      if (_useClassicPublisher && currentSongNotifier.value?.id == songId) {
        updatePlaybackState();
      }
    });
  }

  void _mediaLog(String message) {
    logger.output('[media] $message');
    debugPrint('[media] $message');
  }

  /// End-of-track diagnostics. Kept apart from [_mediaLog] on purpose: the
  /// media-session log is read by hand after a head-unit complaint, while this
  /// one answers "did a song advance itself twice", which needs a few lines
  /// around every completion.
  void _completionLog(String message) {
    logger.output('[playback] $message');
    debugPrint('[playback] $message');
  }

  static String _fmtDuration(Duration value) {
    final negative = value.isNegative;
    final v = negative ? -value : value;
    final ms = v.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
    final s = v.inSeconds.remainder(60).toString().padLeft(2, '0');
    final m = (v.inMinutes % 60).toString().padLeft(2, '0');
    final h = v.inHours > 0 ? '${v.inHours}:' : '';
    return '${negative ? '-' : ''}$h$m:$s.$ms';
  }

  /// Whether a user command has moved the queue in the last few seconds. When
  /// one has, a completion arriving just after it belongs to the previous
  /// track's tail and must not advance again.
  bool _hasAdvancedRecently() {
    final at = _lastSwitchAt;
    return at != null &&
        DateTime.now().difference(at) < const Duration(milliseconds: 1500);
  }

  /// Milliseconds since the song currently in the session was switched to.
  String _sinceSwitch() {
    final started = _songSwitchedAt;
    if (started == null) {
      return '';
    }
    return ' t=+${DateTime.now().difference(started).inMilliseconds}ms';
  }

  /// Loads the current cover ahead of the list thumbnails, so a track that has
  /// to fetch its artwork does not stay without one. The broadcast-sized copy
  /// is made from whatever lands on disk.
  Future<void> _whenCoverReady(MyAudioMetadata song) async {
    final started = DateTime.now();
    try {
      await loadPictureSafe(song.picture, priority: true);
    } catch (e) {
      _mediaLog('cover load failed for ${song.id}: $e');
      return;
    } finally {
      _coverLoadInFlight.remove(song.id);
    }

    final ms = DateTime.now().difference(started).inMilliseconds;
    if (currentSongNotifier.value?.id != song.id) {
      _mediaLog('cover ready for ${song.id} in ${ms}ms, song already left');
      return;
    }
    _mediaLog(
      'cover ready for ${song.id} in ${ms}ms'
      '${_sinceSwitch()} (on disk: ${song.picture.isExist})',
    );
    if (isMobile) {
      unawaited(HomeWidgetService.updateNowPlayingWidget());
    }
    // The cover is on disk now; the session still needs the broadcast-sized
    // copy of it. No item id is forced here: [_resolveSmallArt] versions the
    // artwork only when the image it publishes really changed.
    unawaited(_prepareSmallArt(song, _broadcast.generation, onDisk: true));
  }

  /// Refreshes the system media session with the current song and lyric line.
  void refreshServiceMediaItem({
    bool force = false,
    MediaUpdateKind kind = MediaUpdateKind.artwork,
  }) {
    if (_useLocalBroadcast) {
      final local = currentSongNotifier.value;
      if (local != null) {
        _publishLocalItem(local, kind: kind, force: force);
        if (force) {
          updatePlaybackState();
        }
      }
      return;
    }
    final song = currentSongNotifier.value;
    if (song != null) {
      final wantsLyrics = carLyricsEnabled(
        config: carDisplayConfigNotifier.value,
        legacySwitch: controlCenterLyricsNotifier.value,
        classicRoute: _useClassicPublisher,
      );
      updateServiceMediaItem(
        song,
        lyric: wantsLyrics ? _currentLyricText() : null,
        kind: kind,
        force: force,
      );
      if (force) {
        updatePlaybackState();
      }
    }
  }

  /// Re-publishes the MediaSession queue after the app reordered or removed a
  /// row. The audio itself did not change, so no metadata update is needed.
  void refreshQueueWindow() {
    _publishQueueWindow();
  }

  /// A different server address is in use now. The artwork files themselves are
  /// local, so the snapshot only has to be re-published.
  void _onServerAddressChanged() {
    _coverUriCache.clear();
    refreshServiceMediaItem();
  }

  /// Forgets the artwork state that belonged to the previous track.
  ///
  /// This has to happen when the track switches, before the broadcast-sized
  /// cover is waited for: that wait checks [_pubSmallArtPath], and without this
  /// reset it still held the *previous* track's thumbnail, so the wait returned
  /// instantly for every track after the first and the new item was published
  /// without its cover - which then needed a second, cover-carrying item a beat
  /// later. Every switch on a local library therefore showed the cover late.
  void _resetPublishedArtFor(MyAudioMetadata song) {
    _pubSongId = song.id;
    _pubFileArtUri = null;
    _pubCoverPath = null;
    _pubSmallArtPath = null;
    _pubFetchArtUri = null;
    _songSwitchedAt = DateTime.now();
  }

  /// Forgets the cover-service URL that belonged to the previous track.
  void _resetCoverServiceUrl(MyAudioMetadata song) {
    if (_pubCoverServiceSongId == song.id) {
      return;
    }
    _pubCoverServiceSongId = song.id;
    _pubCoverServiceUrl = null;
  }

  /// The artwork to announce for [song].
  ///
  /// A phone gets the broadcast-sized JPEG in `artCacheFile` and nothing else:
  /// audio_service decodes that file into the session's bitmap, so the head
  /// unit receives the image inside the metadata instead of fetching a URL of
  /// its own. On a Bluetooth link that is the difference between a tiny
  /// thumbnail and a multi-megabyte cover, and it removes the whole
  /// "publish, then re-publish when the URL resolves" sequence. Desktop keeps a
  /// file URI, which is what its media integration reads.
  ({String? fileUri, String? coverPath, String? smallArtPath, String? fetchUri})
  _artworkFor(MyAudioMetadata song) {
    if (_pubSongId != song.id) {
      _pubSongId = song.id;
      _pubFileArtUri = null;
      _pubCoverPath = null;
      _pubSmallArtPath = null;
      _pubFetchArtUri = null;
      _songSwitchedAt = DateTime.now();
    }
    _resetCoverServiceUrl(song);

    final path = song.picture.path;
    // Ask the file, not `picture.isExist`: that flag is only set once the
    // artwork has been loaded, and it stays false for a picture whose load
    // failed once even though the image is right there on disk.
    final onDisk = path.isNotEmpty && File(path).existsSync();

    // A copy made for an earlier play is ready without any work - also for a
    // streamed track whose large cover was never downloaded to the cache. The
    // file is checked, not just the in-memory map: the OS may have cleared the
    // cache directory since, and publishing a dead path leaves the unit without
    // artwork until the next track.
    if (path.isNotEmpty) {
      final ready = mediaArt.readyPath(path);
      if (ready != null && File(ready).existsSync()) {
        _pubSmallArtPath ??= ready;
      }
      final published = _pubSmallArtPath;
      if (published != null && !File(published).existsSync()) {
        _pubSmallArtPath = null;
      }
    }

    if (onDisk) {
      _pubCoverPath = path;
      if (!isMobile) {
        _pubFileArtUri ??= File(path).uri.toString();
      }
    }

    unawaited(_prepareSmallArt(song, _broadcast.generation, onDisk: onDisk));

    // A cover the app has not loaded yet: load it for the UI and for the copy
    // above. This never blocks the publish.
    if (!onDisk && _coverLoadInFlight.add(song.id)) {
      // Ask the file, not the flag: a picture object can say "loaded" after
      // its file was cleared from the cache, and that is a cover the head unit
      // would never get.
      unawaited(_whenCoverReady(song));
    }

    _announceCover(song, onDisk);
    unawaited(_resolveCoverServiceUrl(song));

    return (
      fileUri: _pubFileArtUri,
      coverPath: _pubCoverPath,
      smallArtPath: _pubSmallArtPath,
      fetchUri: _pubFetchArtUri,
    );
  }

  /// The mode actually used for this source. [CoverBroadcastMode.auto] picks
  /// the server for a streamed source and the local relay for a local library,
  /// so switching sources switches the artwork route without touching the
  /// setting.
  CoverBroadcastMode get _effectiveCoverMode {
    final selected = coverBroadcastModeNotifier.value;
    if (selected != CoverBroadcastMode.auto) {
      return selected;
    }
    return isStreamSource
        ? CoverBroadcastMode.server
        : CoverBroadcastMode.relay;
  }

  /// Decides which URI (if any) the head unit may fetch itself, according to
  /// [coverBroadcastModeNotifier]. The bitmap is always published as well.
  void _announceCover(MyAudioMetadata song, bool onDisk) {
    if (_useLocalBroadcast) {
      // The cover is already in the item's artUri; publishing an extra
      // artwork item is what the local path deliberately does not do.
      if (currentSongNotifier.value?.id == song.id) {
        _publishLocalItem(song);
      }
      return;
    }
    final mode = _effectiveCoverMode;
    switch (mode) {
      case CoverBroadcastMode.auto:
        return;
      case CoverBroadcastMode.bitmap:
        _pubFetchArtUri = null;
        if (isMobile) {
          _pubFileArtUri = null;
        }
        return;
      case CoverBroadcastMode.server:
        final remote = streamClient?.getPictureUrl(song.picture.id);
        _pubFetchArtUri = (remote == null || remote.isEmpty)
            ? null
            : _coverUrlWithSize(remote, MediaArt.broadcastSide);
        if (_pubFetchArtUri == null && isMobile) {
          // A local library (or a server that has no URL) still has the relay.
          _announceRelay(song, onDisk, original: false);
        }
        return;
      case CoverBroadcastMode.relay:
        _announceRelay(song, onDisk, original: false);
        return;
      case CoverBroadcastMode.relayOriginal:
        _announceRelay(song, onDisk, original: true);
        return;
      case CoverBroadcastMode.content:
        _pubFetchArtUri = null;
        final small = _pubSmallArtPath;
        if (small == null) {
          return;
        }
        final cached = _contentUriCache[small];
        if (cached != null) {
          _pubFileArtUri = cached;
          return;
        }
        unawaited(_resolveContentUri(small, song));
        return;
    }
  }

  /// Points the session at this phone's relay for [song]'s cover.
  void _announceRelay(
    MyAudioMetadata song,
    bool onDisk, {
    bool original = false,
  }) {
    if (_useLocalBroadcast) {
      return;
    }
    final small = _pubSmallArtPath;
    final key = original
        ? (onDisk ? song.picture.path : small)
        : (small ?? (onDisk ? song.picture.path : null));
    if (key == null) {
      return;
    }
    final uri = streamRelay.coverUrlSync(filePath: key);
    _pubFetchArtUri = uri;
    _mediaLog(
      'relay cover key=$key uri=${uri ?? 'not-ready'} '
      'base=${streamRelay.lanBaseUrl ?? '-'} original=$original',
    );
    if (uri == null) {
      // The LAN address may not be resolved yet (cold start, network change).
      // Publish once it is, without waiting here.
      unawaited(
        streamRelay.warmUp().then((_) {
          if (currentSongNotifier.value?.id != song.id) {
            return;
          }
          final mode = _effectiveCoverMode;
          if (mode != CoverBroadcastMode.relay &&
              mode != CoverBroadcastMode.relayOriginal) {
            return;
          }
          final resolved = streamRelay.coverUrlSync(filePath: key);
          if (resolved == null) {
            return;
          }
          _pubFetchArtUri = resolved;
          refreshServiceMediaItem();
        }),
      );
    }
  }

  /// The content URI for [path] if it is known, otherwise resolves it in the
  /// background and returns null. Classic Bluetooth modes use this to add a
  /// URI next to the bitmap, or to publish the URI instead of it.
  String? _contentUriFor(String? path, MyAudioMetadata song) {
    if (path == null || path.isEmpty) {
      return null;
    }
    final cached = _contentUriCache[path];
    if (cached != null) {
      return cached;
    }
    unawaited(_resolveContentUri(path, song));
    return null;
  }

  Future<void> _resolveContentUri(String path, MyAudioMetadata song) async {
    if (!_contentUriInFlight.add(path)) {
      return;
    }
    String? uri;
    try {
      uri = await _mediaChannel.invokeMethod<String>('getContentUri', {
        'path': path,
      });
    } catch (e) {
      _mediaLog('content URI failed: $e');
    } finally {
      _contentUriInFlight.remove(path);
    }
    if (uri == null || uri.isEmpty) {
      return;
    }
    _contentUriCache[path] = uri;
    final classicContent =
        _useClassicPublisher &&
        (classicCoverModeNotifier.value == ClassicCoverMode.bitmapUri ||
            classicCoverModeNotifier.value == ClassicCoverMode.full);
    final wantsContent =
        coverBroadcastModeNotifier.value == CoverBroadcastMode.content ||
        classicContent;
    if (wantsContent && currentSongNotifier.value?.id == song.id) {
      _pubFileArtUri = uri;
      refreshServiceMediaItem();
    }
  }

  /// A server cover sized for a head unit instead of the full original.
  String _coverUrlWithSize(String url, int size) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.queryParameters.containsKey('size')) {
      return url;
    }
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'size': '$size'})
        .toString();
  }

  /// The cover URI a classic Bluetooth unit can fetch for itself.
  ///
  /// A streamed source with query-string authentication hands out the server
  /// URL itself: both the phone and a head unit on the same network can fetch
  /// it. Everything else (a local file, WebDAV, a server without a plain URL)
  /// goes through this phone's LAN relay, with a content:// URI as the last
  /// resort. The bitmap is published as well, so a unit that reads either
  /// kind of artwork still has one.
  String? _classicCoverUri(
    MyAudioMetadata song,
    ({
      String? fileUri,
      String? coverPath,
      String? smallArtPath,
      String? fetchUri,
    })
    art,
  ) {
    if (isStreamSource && song.picture.id.isNotEmpty) {
      final remote = streamClient?.getPictureUrl(song.picture.id);
      if (remote != null && remote.isNotEmpty) {
        return _coverUrlWithSize(remote, MediaArt.broadcastSide);
      }
    }
    final key = art.smallArtPath ?? art.coverPath;
    if (key != null && key.isNotEmpty) {
      final relayed = streamRelay.coverUrlSync(filePath: key);
      if (relayed != null) {
        return relayed;
      }
    }
    return _contentUriFor(art.smallArtPath, song);
  }

  /// Drops URIs that were resolved for a network that is no longer in use.
  final Map<String, String> _coverUriCache = {};

  /// Starts making the broadcast-sized copy of [song]'s cover, once per
  /// cover, and returns the work so a caller that wants to announce the track
  /// *with* its artwork can wait for it.
  ///
  /// Announcing a track without artwork and adding it a moment later is what
  /// makes a head unit show the previous cover (or none) for the first second
  /// and, on some units, lose the artwork for the rest of the session. One item
  /// with the artwork in it is the stable shape.
  Future<void> _prepareSmallArt(
    MyAudioMetadata song,
    int generation, {
    required bool onDisk,
  }) {
    if (_pubSmallArtPath != null) {
      return Future.value();
    }
    final path = song.picture.path;
    if (path.isEmpty) {
      return Future.value();
    }
    // A copy from an earlier play - this run or a previous one - needs no
    // request at all.
    final cached = mediaArt.readyPath(path);
    if (cached != null) {
      _pubSmallArtPath ??= cached;
      return Future.value();
    }
    final key = onDisk ? path : 'stream:${song.picture.id}';
    final existing = _smallArtWork[key];
    if (existing != null) {
      return existing;
    }
    if (!_broadcast.shouldAttemptCover(
      key,
      relayGeneration: streamRelay.lanBaseUrlGeneration,
      generation: generation,
    )) {
      return Future.value();
    }

    final work = _resolveSmallArt(song, generation, onDisk: onDisk);
    _smallArtWork[key] = work;
    unawaited(
      work.whenComplete(() {
        if (identical(_smallArtWork[key], work)) {
          _smallArtWork.remove(key);
        }
      }),
    );
    return work;
  }

  /// Makes (or reuses) the downscaled copy of the current cover, then
  /// re-publishes so the car gets the small one instead of the original.
  ///
  /// The result is only applied while the broadcast it was started for is
  /// still the current one: a copy finishing after the user skipped on must
  /// not be written into the next track's snapshot (that is how a cover ended
  /// up belonging to the wrong song).
  Future<void> _resolveSmallArt(
    MyAudioMetadata song,
    int generation, {
    required bool onDisk,
  }) async {
    final path = song.picture.path;
    final key = onDisk ? path : 'stream:${song.picture.id}';
    String? small;
    try {
      // Checked before the request, not after it: a thumbnail cached by an
      // earlier run is what keeps a streamed cover from being fetched again on
      // every launch.
      small = mediaArt.readyPath(path);
      if (small != null) {
        // Reuse it below.
      } else if (onDisk) {
        small = await mediaArt.smallFor(path);
      } else if (isStreamSource && song.picture.id.isNotEmpty) {
        // The server renders a cover at the asked-for size, so the phone never
        // downloads (and decodes) the original just to shrink it.
        final bytes = await streamClient?.getPictureBytes(
          song.picture.id,
          size: MediaArt.broadcastSide,
        );
        if (bytes != null && bytes.isNotEmpty) {
          small = await mediaArt.smallFromBytes(path, bytes);
        }
      } else {
        // A local cover is extracted from the file on first play; do that
        // first, then shrink it.
        await loadPictureSafe(song.picture, priority: true);
        if (song.picture.isExist && File(path).existsSync()) {
          small = await mediaArt.smallFor(path);
        }
      }
    } catch (e) {
      _mediaLog('art preparation failed for ${song.id}: $e');
    }

    if (!_broadcast.isCurrent(generation) ||
        currentSongNotifier.value?.id != song.id) {
      _mediaLog('art for ${song.id} arrived for an older broadcast');
      return;
    }
    // The broadcast-sized copy is preferred, but a cover that cannot be
    // decoded or shrunk must not disappear from the session. For a local file
    // the original is already on disk and is a valid bitmap for audio_service;
    // publishing it is slower but far better than no artwork at all. A stream
    // that has no local file yet is retried by the cover-ready path instead.
    if (small == null && path.isNotEmpty && File(path).existsSync()) {
      small = path;
      _mediaLog('small art unavailable for ${song.id}, using original');
    }
    if (small == null) {
      final verdict = _broadcast.handleCoverOutcome(
        key,
        CoverOutcome(generation: generation, artPath: null),
      );
      _mediaLog(
        'art produced nothing for ${song.id} (retry=${verdict.retryable})',
      );
      return;
    }
    _broadcast.handleCoverOutcome(
      key,
      CoverOutcome(generation: generation, artPath: small),
    );
    _pubSmallArtPath = small;
    _mediaLog('small art${_sinceSwitch()}: $small');
    refreshServiceMediaItem(force: true, kind: MediaUpdateKind.artwork);
  }

  /// Publishes the current track to the system media session.
  ///
  /// The Android media notification, Bluetooth/AVRCP and a car head unit all
  /// read the now-playing state from here; see [buildServiceMediaItem] for how
  /// the fields map. Called as soon as the song changes - before the stream is
  /// opened - so a head unit never keeps showing the previous track while the
  /// phone fetches artwork or lyrics. Anything not known yet is re-published as
  /// soon as it is (artwork when it lands on disk, the lyric line as playback
  /// passes it).
  /// Local libraries keep the plain upstream lyric shape but share the streamed
  /// path's broadcast timing.
  ///
  /// The text shape is the one that updates a head unit accurately and
  /// immediately: the current lyric line as the title, "artist - song" as the
  /// artist. What the local route does NOT use is the queue window / cover
  /// announce items - those are for streamed sources. What it DOES share now is
  /// the broadcast gate (dedup and spacing) and a cover bitmap that is prepared
  /// before the first item, because a classic-Bluetooth car reads the artwork
  /// from the first metadata it sees for a track. See
  /// [_publishLocalItem] and [_prepareLocalCoverBeforePublish].
  bool get _useLocalBroadcast => sourceType == .local;

  /// The bitmap a local track carries into the media session.
  ///
  /// It is the phone's notification/lock-screen artwork and the only artwork
  /// this app publishes for a local library. The car-facing experiments - a
  /// content URI, a relay URL, a file URI, an untouched original - are gone:
  /// none of them ever made a head unit show a local cover reliably. A bitmap
  /// is still published because the notification needs it and because it is
  /// the only shape a classic-Bluetooth unit can read at all.
  String? _localCoverBitmap(MyAudioMetadata song) {
    final cover = song.picture.path;
    if (cover.isEmpty || !File(cover).existsSync()) {
      return null;
    }
    // A broadcast-sized copy keeps the session payload small; the original is
    // only a fallback for the notification when no copy could be made.
    return mediaArt.readyPath(cover, maxSide: MediaArt.broadcastSide) ?? cover;
  }

  /// Makes sure a local track's cover bitmap is ready *before* its first item
  /// reaches the head unit.
  ///
  /// A classic-Bluetooth unit reads the artwork from the first metadata it sees
  /// for a track; a cover that arrives later on a same-id metadata update is
  /// what never showed on the car. Extraction and downscale run in isolates and
  /// normally take a few hundred ms, and the neighbouring tracks are prefetched,
  /// so this usually returns at once. It is bounded so a slow file never holds
  /// the title/lyric back for long; whatever is not ready in time is filled in
  /// by the cover-ready republish instead.
  Future<void> _prepareLocalCoverBeforePublish(
    MyAudioMetadata song,
    Duration budget,
  ) async {
    final deadline = DateTime.now().add(budget);
    Duration left() {
      final remaining = deadline.difference(DateTime.now());
      return remaining.isNegative ? Duration.zero : remaining;
    }

    // Resolve the service URL in parallel with the bitmap: it is the artwork a
    // smart head unit actually fetches, so a first item that carries it is
    // better than one that only carries the bitmap fallback.
    final urlWarm = _ensureCoverServiceUrl(song).catchError((_) => null);
    try {
      var cover = song.picture.path;
      if (cover.isEmpty || !File(cover).existsSync()) {
        try {
          await loadPictureSafe(song.picture, priority: true).timeout(left());
        } catch (_) {}
        cover = song.picture.path;
        if (cover.isEmpty || !File(cover).existsSync()) {
          return;
        }
      }
      if (mediaArt.readyPath(cover, maxSide: MediaArt.broadcastSide) != null) {
        return;
      }
      try {
        await mediaArt
            .smallFor(cover, maxSide: MediaArt.broadcastSide)
            .timeout(left());
      } catch (_) {}
    } finally {
      try {
        final url = await urlWarm.timeout(left());
        if (url != null && currentSongNotifier.value?.id == song.id) {
          // Hand it to the item that follows instead of announcing it again:
          // the first item is the one a smart head unit reads the URL from.
          _pubCoverServiceUrl = url;
        }
      } catch (_) {}
    }
  }

  /// Loads (or extracts) a local cover and makes the adaptive broadcast copy.
  ///
  /// Both are asynchronous; when either finishes the current item is published
  /// again with the new artwork. Nothing here runs for a song that is no longer
  /// playing, and a burst of lyric updates does not queue the same work twice.
  void _prepareLocalCover(MyAudioMetadata song) {
    // The phone notification needs the bitmap even when car cover broadcast is
    // off, so the preparation is not gated on the switch.
    final cover = song.picture.path;
    if (cover.isNotEmpty && File(cover).existsSync()) {
      if (mediaArt.readyPath(cover, maxSide: MediaArt.broadcastSide) == null &&
          _localCoverLoading.add('small:${song.id}')) {
        unawaited(
          mediaArt
              .smallFor(cover, maxSide: MediaArt.broadcastSide)
              .whenComplete(() {
                _localCoverLoading.remove('small:${song.id}');
                if (currentSongNotifier.value?.id == song.id) {
                  _publishLocalItem(song, kind: MediaUpdateKind.artwork);
                }
              }),
        );
      }
      return;
    }
    // A file without an embedded cover must not retry forever: every lyric
    // update used to start another load, whose completion republished the item,
    // which started the next load. For a file with no cover that was an
    // endless loop and froze the UI; attempt it once per track and only
    // republish when a cover actually appeared.
    if (!_localCoverAttempted.add(song.id)) {
      return;
    }
    if (!_localCoverLoading.add(song.id)) {
      return;
    }
    unawaited(
      loadPictureSafe(song.picture, priority: true).whenComplete(() {
        _localCoverLoading.remove(song.id);
        final loaded = song.picture.path;
        if (loaded.isEmpty || !File(loaded).existsSync()) {
          return;
        }
        if (currentSongNotifier.value?.id != song.id) {
          return;
        }
        // Announce the cover as soon as it exists: the downscale can take
        // another moment on a large original, and waiting for it was the extra
        // delay on the first play of an album. The Android session decodes the
        // original at a bounded size, so this item is cheap too.
        _publishLocalItem(song, kind: MediaUpdateKind.artwork);
        if (mediaArt.readyPath(loaded, maxSide: MediaArt.broadcastSide) ==
            null) {
          unawaited(
            mediaArt
                .smallFor(loaded, maxSide: MediaArt.broadcastSide)
                .whenComplete(() {
                  if (currentSongNotifier.value?.id == song.id) {
                    _publishLocalItem(song, kind: MediaUpdateKind.artwork);
                  }
                }),
          );
        }
      }),
    );
  }

  /// The lyric pair of the line being sung on [song].
  ({String original, String translation}) _localCarLyricPair(
    MyAudioMetadata song,
  ) {
    final lines = song.parsedLyrics?.lines;
    var index = currentLyricsIndexNotifier.value;
    if (!identical(currentSongNotifier.value, song)) {
      index = -1;
    }
    if (lines == null || index < 0 || index >= lines.length) {
      return (original: '', translation: '');
    }
    return carLyricPair(
      text: lines[index].text,
      translations: lines[index].translates,
      englishLocale: getAppLocalizations().localeName.startsWith('en'),
    );
  }

  /// Asks the cover service for this track's cover and announces the URL.
  ///
  /// A local library has no server URL of its own, so this is what gives its
  /// car broadcast the same shape as a streamed source's: a bitmap for the
  /// notification plus a public URL the head unit can fetch. A miss uploads
  /// the image the app already has, which is why the service keeps one cover
  /// per artist and album instead of one per track.
  ///
  /// Failures are silent on purpose: the service is an optimisation of the
  /// artwork, never a reason for playback or the lyric broadcast to wait.
  Future<void> _resolveCoverServiceUrl(MyAudioMetadata song) async {
    final url = await _ensureCoverServiceUrl(song);
    if (url == null) {
      return;
    }
    _applyCoverServiceUrl(song, url);
  }

  /// Resolves this track's cover service URL without touching the session.
  ///
  /// The URL is what a smart head unit fetches, so the first item should carry
  /// it when it can: the local cover preparation resolves it alongside the
  /// bitmap, and whatever is not ready in the budget is filled in by the
  /// artwork republish. Null when the service is off or does not know the
  /// album.
  Future<String?> _ensureCoverServiceUrl(MyAudioMetadata song) async {
    if (!broadcastCoverNotifier.value || !coverService.enabled) {
      return null;
    }
    // A streamed source already gives the head unit an artwork URL of its own,
    // and that is the address it keeps. The cover service exists for the local
    // library, which has no server to point the car at.
    if (!_useLocalBroadcast) {
      return null;
    }
    final artist = getArtist(song);
    final album = getAlbum(song);
    if (artist.trim().isEmpty && album.trim().isEmpty) {
      return null;
    }
    // A remembered URL costs nothing: no lookup, no upload, not even a
    // request. Handing it out straight away is what makes switching between
    // albums of the same artist as cheap as replaying one.
    final cached = coverService.carUrlFor(artist, album);
    if (cached != null) {
      _mediaLog(
        'cover service "${getArtist(song)} - ${getAlbum(song)}" cached '
        'in 0ms',
      );
      // The remembered URL goes out immediately; the server may have lost the
      // image since it was remembered, so check that in the background and
      // republish if it has to be uploaded again.
      _revalidateCoverArtworkInBackground(song, artist, album);
      return cached;
    }
    final coverPath = song.picture.path;
    final onDisk = coverPath.isNotEmpty && File(coverPath).existsSync();
    final started = DateTime.now();
    try {
      if (!onDisk) {
        // The artwork is still being extracted: only ask whether the service
        // already knows this album. A miss here must not look like a failed
        // upload, or the album would be skipped for minutes.
        await coverService.lookupOnly(artist: artist, album: album);
      } else {
        // Local covers are uploaded as the sharp 1280 px copy (a few hundred
        // KB), not as the multi-megabyte original embedded in the file.
        await coverService.resolve(
          artist: artist,
          album: album,
          localPath: coverPath,
          bytes: () => _coverUploadBytes(coverPath),
        );
      }
    } catch (_) {
      return null;
    } finally {
      _mediaLog(
        'cover service "${getArtist(song)} - ${getAlbum(song)}" '
        'in ${DateTime.now().difference(started).inMilliseconds}ms',
      );
    }
    return coverService.carUrlFor(artist, album);
  }

  /// The bytes uploaded for a local cover: a 1280 px JPEG instead of the
  /// original. Falls back to the broadcast copy, and only then to the source
  /// file, so a cover that cannot be re-encoded still reaches the service.
  Future<List<int>?> _coverUploadBytes(String coverPath) async {
    try {
      final sharp =
          mediaArt.readyPath(coverPath, maxSide: MediaArt.uploadSide) ??
          await mediaArt.smallFor(
            coverPath,
            maxSide: MediaArt.uploadSide,
            maxBytes: MediaArt.maxUploadBytes,
          );
      final path =
          sharp ??
          mediaArt.readyPath(coverPath, maxSide: MediaArt.broadcastSide) ??
          coverPath;
      final file = File(path);
      if (!await file.exists()) {
        return null;
      }
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// Re-checks a remembered cover URL after it has been published.
  ///
  /// Publishing first keeps the track instant; this only matters when the
  /// service was cleared behind the app's back, where the cached URL answers
  /// 404 for the car. Once per album per run, and silent on failure.
  void _revalidateCoverArtworkInBackground(
    MyAudioMetadata song,
    String artist,
    String album,
  ) {
    final key = '$artist\u0000$album';
    if (_coverRevalidations.length > 500) {
      _coverRevalidations.clear();
    }
    if (!_coverRevalidations.add(key)) {
      return;
    }
    unawaited(() async {
      final coverPath = song.picture.path;
      final onDisk = coverPath.isNotEmpty && File(coverPath).existsSync();
      final path = await coverService.revalidate(
        artist: artist,
        album: album,
        localPath: onDisk ? coverPath : null,
        bytes: _useLocalBroadcast
            ? (onDisk ? () => _coverUploadBytes(coverPath) : null)
            : song.picture.remoteResolver,
      );
      if (path == null) {
        return;
      }
      final url = coverService.carUrlFor(artist, album);
      if (url == null) {
        return;
      }
      _applyCoverServiceUrl(song, url);
    }());
  }

  /// Hands [url] to the media session, unless it is already what the session
  /// carries for this track.
  void _applyCoverServiceUrl(MyAudioMetadata song, String url) {
    if (currentSongNotifier.value?.id != song.id) {
      return;
    }
    _resetCoverServiceUrl(song);
    if (_pubCoverServiceUrl == url) {
      return;
    }
    _pubCoverServiceUrl = url;
    if (_useLocalBroadcast) {
      _publishLocalItem(song, kind: MediaUpdateKind.artwork);
    } else {
      refreshServiceMediaItem(force: true, kind: MediaUpdateKind.artwork);
    }
  }

  /// Publishes the local track with the plain upstream lyric shape, but through
  /// the same broadcast gate the streamed sources use.
  ///
  /// The text shape is the one that updates the head unit accurately and
  /// immediately: the current lyric line (with its translation) as the title,
  /// "artist - title" as the artist and the album as the album, honouring a
  /// configured layout. What changed is the *artwork and the publishing*:
  ///
  /// * the cover bitmap is prepared before the first item (see
  ///   [_prepareLocalCoverBeforePublish]) and is always carried, because that is
  ///   what a classic-Bluetooth car reads and what the phone notification needs.
  ///   A cover that arrived later on a same-id update is what never showed;
  /// * publishes go through [_broadcast] like the streamed path: a lyric line is
  ///   sent at once (real-time), while artwork and track bursts are deduped and
  ///   spaced. The bitmap is the same file on every line, so the AVRCP target
  ///   keeps one image handle and the cover does not flicker;
  /// * the item carries the queue position, like the streamed path, so AVRCP
  ///   track detection matches the queue.
  void _publishLocalItem(
    MyAudioMetadata song, {
    MediaUpdateKind kind = MediaUpdateKind.artwork,
    bool force = false,
  }) {
    if (_pubSongId != song.id) {
      _pubSongId = song.id;
    }
    final pair = _localCarLyricPair(song);
    final combined = [
      pair.original,
      pair.translation,
    ].where((part) => part.isNotEmpty).join(' ').trim();
    final lines = composeCarLinesForLocalSource(
      config: carDisplayConfigNotifier.value,
      classic: _useClassicPublisher,
      title: getTitle(song),
      artist: getArtist(song),
      album: getAlbum(song),
      lyric: pair.original,
      translation: pair.translation,
      lyricsEnabled: true,
      lyricOnPrimaryLine: true,
    );
    final bitmap = _localCoverBitmap(song);
    _resetCoverServiceUrl(song);
    // A remembered URL has to be in the item that is built right here. The
    // asynchronous resolve below writes it a microtask too late, which leaves
    // the first item without it and a smart head unit waiting for seconds.
    if (_pubCoverServiceUrl == null &&
        broadcastCoverNotifier.value &&
        coverService.enabled) {
      _pubCoverServiceUrl = coverService.carUrlFor(
        getArtist(song),
        getAlbum(song),
      );
    }
    _prepareLocalCover(song);
    unawaited(_resolveCoverServiceUrl(song));
    _publishedLyric = pair.original;
    // One media id for the whole track, like the streamed path: AVRCP units
    // treat a new id as another item, and an empty id suppresses the
    // track-changed notification entirely. The lyric line changes the key, not
    // the id, so the unit keeps matching what is playing.
    final id = song.id;
    final key = Object.hashAll([lines, combined, bitmap, _pubCoverServiceUrl]);
    final snapshot = MediaSnapshot(
      id: id,
      key: key,
      hasArt: bitmap != null,
      deliver: (_) {
        final item = buildServiceMediaItem(
          id: id,
          songTitle: getTitle(song),
          artist: getArtist(song),
          album: getAlbum(song),
          duration: song.duration,
          lyric: pair.original,
          lyricInTitle: combined.isNotEmpty,
          carLines: lines,
          artCacheFile: bitmap,
          fetchableArtUri: _pubCoverServiceUrl,
          trackNumber: currentIndex >= 0 ? currentIndex + 1 : null,
          trackCount: playQueue.isEmpty ? null : playQueue.length,
        );
        _lastPublishedItem = item;
        mediaItem.add(item);
        final debugUri = bitmap == null
            ? null
            : streamRelay.coverUrlSync(filePath: bitmap);
        broadcastInspector.update(
          title: getTitle(song),
          artist: getArtist(song),
          album: getAlbum(song),
          lines: lines,
          lyric: pair.original,
          translation: pair.translation,
          coverPath: bitmap,
          fetchUri: _pubCoverServiceUrl,
          debugUri: debugUri,
          mode: 'bitmap',
          bitmap: bitmap != null,
        );
        _mediaLog(
          'local publish id=$id kind=${kind.name}'
          ' bitmap=${bitmap == null ? 'none' : 'yes'}'
          ' fetch=${_pubCoverServiceUrl ?? '-'}'
          ' mode=bitmap cover=${_pubCoverServiceUrl != null ? 'true' : 'false'}'
          ' queue=$currentIndex/${playQueue.length}'
          ' lyric=${pair.original.isEmpty ? '-' : '"${pair.original}"'}'
          '${_sinceSwitch()}',
        );
      },
    );
    if (force) {
      _broadcast.publishNow(snapshot, kind: kind);
    } else {
      _broadcast.publish(
        snapshot,
        kind: kind,
        immediate: kind == MediaUpdateKind.track,
      );
    }
    // A smart-link unit may read the now-playing row out of the session queue
    // instead of the session item itself. Giving that row the same artwork is
    // what lets it show a local cover at once; classic units still get none
    // (`_publishQueueWindow` clears it for that route).
    _queueArtSongId = song.id;
    _queueArtBitmap = bitmap;
    _queueArtFileUri = null;
    _queueArtFetchUri = _pubCoverServiceUrl;
    _publishQueueWindow();
  }

  void updateServiceMediaItem(
    MyAudioMetadata currentSong, {
    String? lyric,
    MediaUpdateKind kind = MediaUpdateKind.artwork,
    bool force = false,
  }) {
    if (_useLocalBroadcast) {
      _publishLocalItem(currentSong, kind: kind, force: force);
      return;
    }
    final art = _artworkFor(currentSong);
    final line = (lyric != null && lyric.trim().isNotEmpty) ? lyric : null;
    _publishedLyric = line;
    final classic = _useClassicPublisher;

    // The smaller broadcast copy is the normal choice, but a local cover
    // whose thumbnail could not be made still has its original on disk - and
    // an original image is far better than no artwork at all.
    // Only the broadcast-sized copy is handed to `artCacheFile` by default.
    // The original can be several megabytes and audio_service decodes it on the
    // platform side *before* the metadata reaches the session, which is exactly
    // the delay a local track used to show on a head unit. When no small copy
    // is ready yet the item is published text-first and the cover follows in a
    // later item; a fetchable relay URI still rides along for units that can
    // fetch the image themselves.
    var bitmapPath = art.smallArtPath;
    var fileUri = art.fileUri;
    var fetchUri = art.fetchUri;
    // The cover service answers with an address a car can open, but it only
    // exists for the local library: a streamed source keeps its own cover URL.
    if (!classic && _useLocalBroadcast && _pubCoverServiceUrl != null) {
      fetchUri = _pubCoverServiceUrl;
    }
    // The classic cover shapes belong to the classic Bluetooth route (or to
    // the forced switch); on the smart-link route the normal cover broadcast
    // mode decides, exactly as before.
    if (classic) {
      switch (classicCoverModeNotifier.value) {
        case ClassicCoverMode.full:
          // The cover file itself, a URI the unit can fetch, and the bitmap:
          // a unit that reads any one of the three still gets the artwork.
          final coverPath = art.coverPath ?? art.smallArtPath;
          if (coverPath != null &&
              coverPath.isNotEmpty &&
              File(coverPath).existsSync()) {
            fileUri = File(coverPath).uri.toString();
          }
          fetchUri = _classicCoverUri(currentSong, art);
        case ClassicCoverMode.bitmap:
          fileUri = null;
          fetchUri = null;
        case ClassicCoverMode.bitmapUri:
          final uri = _contentUriFor(art.smallArtPath, currentSong);
          fileUri = uri;
          fetchUri = uri;
        case ClassicCoverMode.largeBitmap:
          bitmapPath = art.coverPath ?? art.smallArtPath;
          fileUri = null;
          fetchUri = null;
        case ClassicCoverMode.relayUri:
          // Keep the server/relay URL selected by the cover broadcast mode.
          break;
      }
    }

    if (!broadcastCoverNotifier.value) {
      bitmapPath = null;
      fileUri = null;
      fetchUri = null;
    }
    _queueArtSongId = currentSong.id;
    _queueArtBitmap = bitmapPath;
    _queueArtFileUri = fileUri;
    _queueArtFetchUri = fetchUri;

    final title = getTitle(currentSong);
    final artist = getArtist(currentSong);
    final album = getAlbum(currentSong);
    final displayConfig = carDisplayConfigNotifier.value;
    final lyricsOn = carLyricsEnabled(
      config: displayConfig,
      legacySwitch: controlCenterLyricsNotifier.value,
      classicRoute: classic,
    );
    final carLyric = _currentCarLyricPair();
    final carLines = composeCarLinesForRoute(
      config: displayConfig,
      classic: classic,
      title: title,
      artist: artist,
      album: album,
      lyric: carLyric.original,
      translation: carLyric.translation,
      lyricsEnabled: lyricsOn,
      lyricOnPrimaryLine: controlCenterLyricsNotifier.value,
    );
    // One media id for the whole track. AVRCP units treat a new id as another
    // item, and the session queue publishes this track under the same id, so a
    // per-line suffix leaves the unit unable to match what is playing to its
    // queue entry. The classic Bluetooth route gets its re-reads from a direct
    // publish plus a playback-state nudge instead.
    final id = currentSong.id;
    final key = Object.hashAll([
      title,
      artist,
      album,
      line,
      lyricsOn,
      fileUri,
      bitmapPath,
      fetchUri,
      carLines,
    ]);

    // Publication goes through the broadcast gate. It coalesces a burst into
    // the last state, spaces updates the way the Bluetooth link needs, and
    // drops an item identical to what the session already holds - a repeated
    // metadata update makes AVRCP and Android Auto re-read the artwork, which
    // is the expensive part of every track change.
    //
    // A track switch is sent without the plain debounce: the head unit must
    // hear about it at once. It still waits for the gate's minimum gap, which
    // is what keeps a burst of next-presses from becoming a queue of items the
    // unit walks through one by one, long after the phone has moved on.
    final snapshot = MediaSnapshot(
      id: id,
      key: key,
      hasArt: bitmapPath != null || fetchUri != null,
      deliver: (_) {
        final item = buildServiceMediaItem(
          id: id,
          songTitle: title,
          artist: artist,
          album: album,
          duration: currentSong.duration,
          lyric: line,
          lyricInTitle: lyricsOn,
          fileArtUri: fileUri,
          artCacheFile: bitmapPath,
          fetchableArtUri: fetchUri,
          carLines: carLines,
          trackNumber: currentIndex >= 0 ? currentIndex + 1 : null,
          trackCount: playQueue.isEmpty ? null : playQueue.length,
        );
        _lastPublishedItem = item;
        mediaItem.add(item);

        // The relay URL of whatever image this item carries. It is only a
        // diagnostic for the PC inspector: it does not change what the car
        // receives, but it lets the inspector show the exact bytes behind
        // either a bitmap or a URI scheme.
        final debugUri = bitmapPath == null
            ? null
            : streamRelay.coverUrlSync(filePath: bitmapPath);
        broadcastInspector.update(
          title: title,
          artist: artist,
          album: album,
          lines: carLines,
          lyric: line,
          translation: carLyric.translation,
          coverPath: bitmapPath,
          fetchUri: fetchUri,
          debugUri: debugUri,
          mode: classicCoverModeNotifier.value.name,
          bitmap: bitmapPath != null,
        );
        _mediaLog(
          'publish id=$id kind=${kind.name}'
          ' art=${fileUri == null ? 'none' : 'uri'}'
          ' bitmap=${bitmapPath == null ? 'none' : 'yes'}'
          ' fetch=${fetchUri ?? '-'}'
          ' debug=${debugUri ?? '-'}'
          ' mode=${_effectiveCoverMode.name}'
          ' cover=${broadcastCoverNotifier.value}'
          ' relay=${streamRelay.lanBaseUrl ?? '-'}'
          ' queue=$currentIndex/${playQueue.length}'
          ' lyric=${line == null ? '-' : '"$line"'}'
          ' lines=${carLines.map((line) => '"$line"').join(' | ')}'
          '${_sinceSwitch()}',
        );
      },
    );
    if (force) {
      _broadcast.publishNow(snapshot, kind: kind);
    } else {
      _broadcast.publish(
        snapshot,
        kind: kind,
        immediate: kind == MediaUpdateKind.track,
      );
    }
    _publishQueueWindow();
  }

  @override
  Future<void> onTaskRemoved() async {
    // The app was swiped out of the recents list. Playback must not keep going
    // with no window to control it; pausing first keeps the saved position,
    // stopping releases the foreground service and the notification.
    _completionLog('task removed, stopping playback');
    try {
      await pause();
      await stop();
      // Reopening the app attaches to this same handler: the next play must
      // open the track again instead of resuming a stopped player.
      _needsReload = true;
    } catch (e) {
      _completionLog('stop on task removal failed: $e');
    }
  }

  /// The notification is not pinned any more, so Android 13+ lets the listener
  /// swipe it away. audio_service forwards that to `onNotificationDeleted`,
  /// whose default implementation stops the handler - which would silently kill
  /// playback from a dismissed panel. Dismissing the notification is not a stop
  /// command, so it is ignored here.
  @override
  Future<void> onNotificationDeleted() async {}

  /// Plays [song] on the main player for the lyric timeline editor.
  ///
  /// The editor needs the same sound and the same controls as the rest of the
  /// app, so it borrows the main player instead of opening a second one. The
  /// queue, song, position and playing state are remembered, and
  /// [stopLyricPreview] puts the listener back exactly where they were.
  Future<LyricPreviewBookmark> startLyricPreview(
    MyAudioMetadata song, {
    bool autoPlay = true,
    Duration start = Duration.zero,
  }) async {
    final bookmark = LyricPreviewBookmark(
      queue: List<MyAudioMetadata>.of(playQueue),
      queueTmp: List<MyAudioMetadata>.of(_playQueueTmp),
      index: currentIndex,
      position: getPosition(),
      wasPlaying: isPlayingNotifier.value,
      playMode: playModeNotifier.value,
    );
    await pause();
    if (!_journalSuppressed) {
      _recordJournalTrack('lyricPreview');
      unawaited(playbackJournal.end(reason: 'preview'));
    }
    _journalSuppressed = true;
    _playQueueTmp = [song];
    playQueue = [song];
    currentIndex = 0;
    await load(start: start);
    if (autoPlay) {
      await play();
    }
    // The temporary queue is not written to disk: a launch after the app was
    // killed inside the editor must restore the listener's real queue, not the
    // single song the editor was previewing.
    return bookmark;
  }

  /// Leaves the editor's single-song preview and restores the queue and
  /// position that were active before it.
  Future<void> stopLyricPreview(LyricPreviewBookmark bookmark) async {
    _journalSuppressed = false;
    await pause();
    _playQueueTmp = List<MyAudioMetadata>.of(bookmark.queueTmp);
    playQueue = List<MyAudioMetadata>.of(bookmark.queue);
    currentIndex = bookmark.index;
    playModeNotifier.value = bookmark.playMode;
    if (playQueue.isEmpty ||
        currentIndex < 0 ||
        currentIndex >= playQueue.length) {
      currentSongNotifier.value = null;
      saveAllStates();
      return;
    }
    await load(start: bookmark.position);
    if (bookmark.wasPlaying) {
      await play();
    }
    saveAllStates();
  }

  @override
  Future<void> play() async {
    _cancelOtherAudioResumeWatch();
    if (playQueue.isEmpty) return;
    // A pause released focus; every resume asks for the current mode again.
    // If Android refuses the focus request another app still owns the
    // speakers: staying paused is correct, even if this play() came from the
    // interruption watchdog.
    if (!await activateAudioSession(true) &&
        playbackModeNotifier.value != AudioPlaybackMode.mix) {
      return;
    }
    if (_needsReload) {
      _needsReload = false;
      await load();
      return;
    }
    final generation = ++_transportGeneration;

    final longFadeIn = _pendingFadeInSeconds;
    _pendingFadeInSeconds = 0;
    final fadeEnabled = _fadeEnabled || longFadeIn > 0;
    if (fadeEnabled) {
      _cancelFade();
      _setPlayerVolume(0);
    } else {
      _restorePlayerVolume();
    }
    if (_exclusiveActive) {
      unawaited(usbDacExclusive.resume());
      _startExclusiveTimer();
    } else {
      _player.play();
    }
    if (fadeEnabled) {
      unawaited(_fadeTo(_volumeTarget, from: 0, duration: _fadeHalf));
    }

    // Publish "playing" before the widget bookkeeping below, which can throw on
    // a device where the home widget is not set up - the media session would
    // then keep showing paused while the song plays.
    isPlayingNotifier.value = true;
    _playLastSyncTime ??= DateTime.now();
    updatePlaybackState();

    await updateIsPlaying(true);
    final resumeSong = currentSongNotifier.value;
    if (resumeSong != null) {
      unawaited(
        personalScrobble.updateNowPlaying(
          resumeSong,
          duration: resumeSong.duration,
        ),
      );
    }
    // The session is foreground and active now. Announce the track again so a
    // head unit that ignored the pre-activation item gets it together with the
    // playback-state transition that binds the unit to this session.
    refreshServiceMediaItem(force: true, kind: MediaUpdateKind.track);
    _scheduleSessionAnnounce('play');

    if (generation != _transportGeneration) {
      return;
    }
    _startPositionTimer();
    savePlayState();
  }

  /// Last.fm/ListenBrainz scrobble at the standard listening threshold: half
  /// the track, or four minutes for long tracks. Local play counts still go
  /// through the existing history path at the end of a listen.
  void _maybePersonalScrobble() {
    if (!isPlayingNotifier.value || loadingSong) {
      return;
    }
    final song = currentSongNotifier.value;
    if (song == null) {
      return;
    }
    final duration = song.duration ?? getCurrentDuration();
    if (duration <= const Duration(seconds: 30)) {
      return;
    }
    final played =
        _playedDuration +
        (_playLastSyncTime == null
            ? Duration.zero
            : DateTime.now().difference(_playLastSyncTime!));
    final threshold = duration > const Duration(minutes: 4)
        ? const Duration(minutes: 4)
        : Duration(seconds: duration.inSeconds ~/ 2);
    if (played < threshold || _personalScrobbledSongId == song.id) {
      return;
    }
    _personalScrobbledSongId = song.id;
    unawaited(personalScrobble.enqueue(song, 1, startedAt: _trackStartedAt));
  }

  /// Writes the resume position and keeps the media session's progress moving.
  /// A notification, a car and the OS lock screen read the position from the
  /// session; without a periodic update it only changes on play/pause/seek.
  void _startPositionTimer() {
    if (_exclusiveActive) _startExclusiveTimer();
    _positionTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _positionState.writeAsString(getPosition().inMilliseconds.toString());
      playbackJournal.notePosition(getPosition());
      if (isPlayingNotifier.value && !loadingSong) {
        updatePlaybackState();
        _maybePersonalScrobble();
      }
    });
  }

  @override
  Future<void> pause() async {
    // A pause owns the reported state from here on; an announce still in flight
    // would push `playing` again after the player has already stopped.
    _sessionAnnounceToken++;
    if (!_pausingFromInterruption) {
      _cancelOtherAudioResumeWatch();
      _interruptions?.clearPendingResume();
    }
    _cancelTrackFade();
    final generation = ++_transportGeneration;
    if (_fadeEnabled && isPlayingNotifier.value) {
      await _fadeTo(0, duration: _fadeHalf);
    }
    // A play() that arrived while the volume ramped down owns the player now.
    if (generation != _transportGeneration) {
      return;
    }
    if (_exclusiveActive) {
      unawaited(usbDacExclusive.pause());
      _exclusiveTimer?.cancel();
      _exclusiveTimer = null;
    } else {
      _player.pause();
    }
    _restorePlayerVolume();
    playbackJournal.notePosition(getPosition());
    unawaited(playbackJournal.flush());
    await activateAudioSession(false);
    await updateIsPlaying(false);
    updatePlaybackState();
    _positionTimer?.cancel();
    _positionTimer = null;
    _positionState.writeAsString(getPosition().inMilliseconds.toString());
    savePlayState();
  }

  @override
  Future<void> stop() async {
    _sessionAnnounceToken++;
    _cancelOtherAudioResumeWatch();
    _transportGeneration++;
    _cancelFade();
    _restorePlayerVolume();
    await _endLoadGrace();
    await _endStallGrace();
    await _stopExclusiveSession();
    _player.stop();
    await activateAudioSession(false);
    await updateIsPlaying(false);
    updatePlaybackState(stop: true);
    _positionTimer?.cancel();
    _positionTimer = null;
    if (!_preservePositionOnStop) {
      _positionState.writeAsString(Duration.zero.inMilliseconds.toString());
    }
    if (!_journalSuppressed) {
      _recordJournalTrack('stopped');
      unawaited(playbackJournal.end(reason: 'stopped'));
    }
  }

  @override
  Future<void> seek(Duration position) async {
    updatePlaybackState(postion: position);
    if (_exclusiveActive) {
      _exclusivePosition = position < Duration.zero ? Duration.zero : position;
      await usbDacExclusive.seek(_exclusivePosition.inMilliseconds / 1000.0);
      _positionStreamCtrl.add(_exclusivePosition);
      _updateCurrentLyricIndex(_exclusivePosition);
    } else {
      await _player.seek(position);
    }
    // ensure position is updated
    await Future.delayed(Duration(milliseconds: 50));
    updateLyricsNotifier.value++;
    _positionState.writeAsString(getPosition().inMilliseconds.toString());
  }

  @override
  Future<void> skipToNext({bool automatic = false}) async {
    if (playQueue.isEmpty) return;

    final resume =
        !automatic && resumeOnSkipNotifier.value && !isPlayingNotifier.value;
    _trackEndReason = automatic ? 'completed' : 'next';
    currentIndex = (currentIndex + 1) % playQueue.length;
    if (_hasAdvancedRecently()) {
      _completionLog(
        'next requested within a switch (another advance just happened)',
      );
    }
    await load();
    if (resume && !isPlayingNotifier.value) {
      await play();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (playQueue.isEmpty) return;

    final resume = resumeOnSkipNotifier.value && !isPlayingNotifier.value;
    _trackEndReason = 'previous';
    currentIndex = (currentIndex + playQueue.length - 1) % playQueue.length;
    await load();
    if (resume && !isPlayingNotifier.value) {
      await play();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    final target = _queueWindowStart + index;
    if (target < 0 || target >= playQueue.length) {
      return;
    }
    _trackEndReason = 'queue';
    currentIndex = target;
    await load();
    if (!isPlayingNotifier.value) {
      play();
    }
  }

  void togglePlay() {
    if (playQueue.isEmpty) return;

    if (isPlayingNotifier.value) {
      pause();
    } else {
      play();
    }
  }

  Stream<Duration> getPositionStream() {
    return _positionStreamCtrl.stream;
  }

  Stream<Duration> getDurationStream() {
    return _durationStreamCtrl.stream;
  }

  Duration getPosition() {
    if (_exclusiveActive) return _exclusivePosition;
    return _player.state.position;
  }

  Duration getCurrentDuration() {
    if (_exclusiveActive && _exclusiveDuration > Duration.zero) {
      return _exclusiveDuration;
    }
    return _player.state.duration;
  }

  void setVolume(double volume) {
    _cancelFade();
    _volumeTarget = _scaleVolume(volume);
    // Keep the duck while another app owns the speakers. The new setting is
    // applied when the duck ends instead of briefly blasting over that app.
    if (_playbackVolumeDucked) {
      _volumeBeforeDuck = _volumeTarget;
    }
    _setPlayerVolume(
      _playbackVolumeDucked ? duckedVolumeScaled * 100 : _volumeTarget,
    );
  }

  /// The player's own 0..100 scale for the user's 0..1 volume setting. The log
  /// curve is kept, since that is what the volume slider has always used.
  double _scaleVolume(double volume) =>
      (math.log(volume * 9 + 1) / math.log(10)) * 100;

  void _cancelFade() {
    _fadeToken++;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    isAudioFadingNotifier.value = false;
  }

  /// Puts the player back at the level it was playing at, e.g. after a
  /// fade-out left it at zero. Never changes the volume setting itself.
  void _restorePlayerVolume() {
    _cancelFade();
    _setPlayerVolume(_volumeTarget);
  }

  /// Single entry point for the app volume (0..100 scale). mpv always gets the
  /// value; when the exclusive engine owns the output it gets the same level
  /// (hardware DAC volume in system mode, software DSP gain otherwise).
  void _setPlayerVolume(double value) {
    _player.setVolume(value);
    if (_exclusiveActive) {
      _exclusiveVolumePercent = value.clamp(0.0, 100.0);
      unawaited(
        usbDacExclusive.setVolume(
          volume: (value / 100).clamp(0.0, 1.0),
          hardware: _exclusiveHardwareVolume,
        ),
      );
    }
  }

  bool get _exclusiveHardwareVolume => usbOutputSettings.volumeMode == 'system';

  double get _currentPlayerVolumePercent =>
      _exclusiveActive ? _exclusiveVolumePercent : _player.state.volume;

  /// Ramps the player volume from where it is now to [target]. A newer ramp or
  /// transport command cancels this one, and the future still completes so a
  /// waiting caller cannot hang.
  Future<void> _fadeTo(
    double target, {
    Duration duration = const Duration(milliseconds: 220),
    double? from,
  }) {
    _fadeTimer?.cancel();
    final token = ++_fadeToken;
    isAudioFadingNotifier.value = true;
    // A fade-in starts from silence explicitly: the player's reported volume
    // can still be the old value right after setVolume(0), which made the
    // "ramp" a no-op.
    final start = from ?? _currentPlayerVolumePercent;
    if ((start - target).abs() < 0.5) {
      _setPlayerVolume(target);
      if (token == _fadeToken) {
        isAudioFadingNotifier.value = false;
      }
      return Future.value();
    }

    final completer = Completer<void>();
    const tickMs = 16;
    final totalMs = duration.inMilliseconds <= 0
        ? tickMs
        : duration.inMilliseconds;
    var elapsed = 0;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: tickMs), (timer) {
      if (token != _fadeToken) {
        timer.cancel();
        if (token == _fadeToken) {
          isAudioFadingNotifier.value = false;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
        return;
      }
      elapsed += tickMs;
      final progress = (elapsed / totalMs).clamp(0.0, 1.0);
      final eased = 1 - math.pow(1 - progress, 3).toDouble();
      _setPlayerVolume(start + (target - start) * eased);
      if (progress >= 1) {
        timer.cancel();
        _fadeTimer = null;
        _setPlayerVolume(target);
        if (token == _fadeToken) {
          isAudioFadingNotifier.value = false;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    });
    return completer.future;
  }

  /// Replay gain is a decoder property, so it stays applied across tracks.
  void _applyReplayGain() {
    final platform = _player.platform;
    if (platform is! NativePlayer) {
      return;
    }
    platform.setProperty('replaygain', switch (replayGainModeNotifier.value) {
      ReplayGainMode.off => 'no',
      ReplayGainMode.track => 'track',
      ReplayGainMode.album => 'album',
    });
  }

  void _applyPlaybackSpeed() {
    if (_exclusiveActive) return;
    unawaited(_player.setRate(playbackSpeedNotifier.value));
  }

  // ---- Exclusive USB DAC playback ----

  String? _exclusiveCandidatePath(MyAudioMetadata song) {
    if (song.cacheExist && !(isStreamSource && lanDirectActive)) {
      return song.cachePath;
    }
    if (sourceType == SourceType.local) return song.path;
    return null;
  }

  bool _isExclusiveCandidate(MyAudioMetadata song) {
    if (!Platform.isAndroid) return false;
    if (!usbDacService.info.connected || !usbDacService.info.hasPermission) {
      return false;
    }
    if (!usbOutputSettings.enabled) return false;
    if (_exclusiveBlockedSongId != null &&
        _exclusiveBlockedSongId == song.id) {
      return false;
    }
    final path = _exclusiveCandidatePath(song);
    if (path == null) return false;
    final lower = path.toLowerCase();
    return lower.endsWith('.flac') || lower.endsWith('.wav');
  }

  Map<String, dynamic>? _exclusiveDspPayload() {
    if (!dspSettings.enabled) return null;
    final bands = dspSettings.bands;
    return {
      'enabled': true,
      'preamp': dspSettings.effectivePreamp,
      'freqs': [for (final b in bands) b.freq],
      'gains': [
        for (final b in bands)
          b.enabled && !DspSettings.isPassType(b.type) ? b.gain : 0.0,
      ],
      'qs': [for (final b in bands) b.q],
      'types': [for (final b in bands) b.type.index],
      'comp': {
        'enabled': dspSettings.dynamics.enabled,
        'threshold': dspSettings.dynamics.thresholdDb,
        'ratio': dspSettings.dynamics.ratio,
        'attack': dspSettings.dynamics.attackMs,
        'release': dspSettings.dynamics.releaseMs,
        'makeup': dspSettings.dynamics.makeupDb,
      },
    };
  }

  Future<bool> _startExclusiveTrack(
    MyAudioMetadata song,
    String path, {
    Duration? start,
    required bool fadeEnabled,
  }) async {
    _exclusiveOpening = true;
    final generation = ++_exclusivePlayGeneration;
    _exclusiveTimer?.cancel();
    _exclusiveTimer = null;
    final wasActive = _exclusiveActive;
    _exclusiveActive = false;
    _exclusiveEndScheduled = false;
    try {
      // mpv has to release the audio route before libusb claims the DAC.
      _player.stop();
      if (wasActive) {
        await usbDacExclusive.stop();
      }
      await dspSettings.ensureLoaded();
      await usbOutputSettings.ensureLoaded();
      final opened = await usbDacExclusive.open(
        fgMs: usbOutputSettings.bufferMs,
        bgMs: usbOutputSettings.backgroundBufferMs,
      );
      if (!opened || generation != _exclusivePlayGeneration) {
        await usbDacExclusive.close();
        _exclusiveOpening = false;
        return false;
      }
      double initialVolume = _volumeTarget;
      if (_playbackVolumeDucked) initialVolume = duckedVolumeScaled * 100;
      if (fadeEnabled) initialVolume = 0;
      final code = await usbDacExclusive.play(
        path: path,
        volume: (initialVolume / 100).clamp(0.0, 1.0),
        hardware: _exclusiveHardwareVolume,
        fgMs: usbOutputSettings.bufferMs,
        bgMs: usbOutputSettings.backgroundBufferMs,
        dsp: _exclusiveDspPayload(),
      );
      if (code != 0 || generation != _exclusivePlayGeneration) {
        logger.output('[usb-exclusive] engine refused $path code=$code');
        if (code == -2 || code == -1) _exclusiveBlockedSongId = song.id;
        await usbDacExclusive.close();
        _exclusiveOpening = false;
        return false;
      }
      final engineSeconds = await usbDacExclusive.duration();
      _exclusiveDuration = engineSeconds > 0.2
          ? Duration(milliseconds: (engineSeconds * 1000).round())
          : (song.duration ?? Duration.zero);
      _exclusivePosition = start ?? Duration.zero;
      _exclusiveActive = true;
      _exclusiveOpening = false;
      _exclusivePath = path;
      _exclusiveVolumePercent = initialVolume.clamp(0.0, 100.0);
      _exclusiveEndScheduled = false;
      if (start != null && start > Duration.zero) {
        await usbDacExclusive.seek(start.inMilliseconds / 1000.0);
      }
      if (!isPlayingNotifier.value) {
        await usbDacExclusive.pause();
      }
      _durationStreamCtrl.add(_exclusiveDuration);
      _positionStreamCtrl.add(_exclusivePosition);
      if (isPlayingNotifier.value) _startExclusiveTimer();
      return true;
    } catch (e) {
      logger.output('[usb-exclusive] start failed: $e');
      await usbDacExclusive.close();
      _exclusiveActive = false;
      _exclusiveOpening = false;
      return false;
    }
  }

  void _startExclusiveTimer() {
    _exclusiveTimer?.cancel();
    _exclusiveTimer = Timer.periodic(const Duration(milliseconds: 200), (
      _,
    ) async {
      if (!_exclusiveActive) return;
      final seconds = await usbDacExclusive.position();
      if (!_exclusiveActive) return;
      final pos = Duration(milliseconds: (seconds * 1000).round());
      if (pos != _exclusivePosition) {
        _exclusivePosition = pos;
        _positionStreamCtrl.add(pos);
        _updateCurrentLyricIndex(pos);
        _enforceAbLoop(pos);
        _maybeStartTrackFade(pos, _exclusiveDuration);
      }
      if (await usbDacExclusive.isFinished()) {
        unawaited(_onExclusiveFinished());
      }
    });
  }

  Future<void> _stopExclusiveSession() async {
    if (!_exclusiveActive && !_exclusiveOpening) return;
    _exclusiveActive = false;
    _exclusiveOpening = false;
    _exclusivePlayGeneration++;
    _exclusiveTimer?.cancel();
    _exclusiveTimer = null;
    _exclusivePath = null;
    _exclusivePosition = Duration.zero;
    _exclusiveDuration = Duration.zero;
    await usbDacExclusive.close();
  }

  Future<void> _fallbackFromExclusive(String reason) async {
    if (!_exclusiveActive && !_exclusiveOpening) return;
    final song = currentSongNotifier.value;
    final pos = _exclusivePosition;
    final wasOpening = _exclusiveOpening;
    _exclusiveActive = false;
    _exclusiveOpening = false;
    _exclusivePlayGeneration++;
    _exclusiveTimer?.cancel();
    _exclusiveTimer = null;
    _exclusivePath = null;
    await usbDacExclusive.close();
    if (wasOpening) return;
    if (song == null) return;
    if (reason == 'incompatible' || reason == 'file' || reason == 'stall') {
      _exclusiveBlockedSongId = song.id;
    }
    _loading = false;
    final resumePos =
        (reason == 'disconnected' || reason == 'stall' || reason == 'switch-off') &&
            pos > const Duration(seconds: 1)
        ? pos
        : null;
    logger.output('[usb-exclusive] fallback to mpv ($reason)');
    await load(start: resumePos);
  }

  void _onExclusiveEngineEvent(Map<String, dynamic> event) {
    final type = '${event['type'] ?? ''}';
    switch (type) {
      case 'finished':
        if (_exclusiveActive) unawaited(_onExclusiveFinished());
      case 'incompatible':
        final id = currentSongNotifier.value?.id;
        if (id != null) _exclusiveBlockedSongId = id;
        logger.output(
          '[usb-exclusive] format refused: ${event['reason']}',
        );
      case 'stall':
        logger.output('[usb-exclusive] USB stall fault, falling back to mpv');
        unawaited(_fallbackFromExclusive('stall'));
      case 'disconnected':
        logger.output('[usb-exclusive] DAC detached, falling back to mpv');
        unawaited(_fallbackFromExclusive('disconnected'));
      default:
        break;
    }
  }

  Future<void> _onExclusiveFinished() async {
    if (!_exclusiveActive || _exclusiveEndScheduled) return;
    if (_hasSwitchInFlight() || loadingSong || _loading) return;
    _exclusiveEndScheduled = true;
    _exclusiveTimer?.cancel();
    _exclusiveTimer = null;
    final song = currentSongNotifier.value;
    if (song == null) return;
    if (_exclusiveDuration > Duration.zero) {
      _exclusivePosition = _exclusiveDuration;
    }
    _positionStreamCtrl.add(_exclusivePosition);
    if (playModeNotifier.value == 2) {
      _loading = false;
      _completionLog('exclusive track finished, repeat one');
      await load();
    } else {
      _autoAdvanceCount++;
      _completedAdvanceCount++;
      _completionLog('exclusive track finished, advancing');
      await skipToNext(automatic: true);
    }
  }

  Timer? _dspDebounce;

  /// DSP edits arrive from sliders at high frequency; coalesce them so the
  /// mpv filter chain is rebuilt at most a few times a second.
  void _onDspChanged() {
    if (_exclusiveActive &&
        !(usbDacService.info.connected && usbDacService.info.hasPermission)) {
      unawaited(_fallbackFromExclusive('disconnected'));
      return;
    }
    if (_exclusiveActive && !usbOutputSettings.enabled) {
      unawaited(_fallbackFromExclusive('switch-off'));
      return;
    }
    _dspDebounce?.cancel();
    _dspDebounce = Timer(const Duration(milliseconds: 150), applyEqualizer);
  }

  /// Applies the DSP studio (parametric EQ + preamp + dynamics) plus the USB
  /// output stage (headroom / resample / format / dither) as one mpv lavfi
  /// chain. When DSP is off and no USB output override is active the chain is
  /// empty, leaving the normal / non-DAC path bit-for-bit untouched.
  Future<void> applyEqualizer() async {
    await dspSettings.ensureLoaded();
    await usbOutputSettings.ensureLoaded();
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    final usb = usbDacService.info.connected && usbOutputSettings.enabled;
    final filters = <String>[
      if (dspSettings.enabled) ...dspSettings.filterList(),
      ...usbOutputSettings.outputFilters(usbConnected: usb),
    ];
    final af = filters.isEmpty ? '' : 'lavfi=[${filters.join(',')}]';
    await platform.setProperty('af', af);
    await platform.setProperty(
      'audio-buffer',
      (usbOutputSettings.bufferMs / 1000).toStringAsFixed(3),
    );
    final backgroundSec = (usbOutputSettings.backgroundBufferMs / 1000)
        .toStringAsFixed(3);
    await platform.setProperty('demuxer-readahead-secs', backgroundSec);
    await platform.setProperty('cache-secs', backgroundSec);
    await platform.setProperty(
      'audio-channels',
      usb && usbOutputSettings.channelFallback ? 'stereo' : 'auto',
    );
    if (usbOutputSettings.volumeMode == 'software') {
      _setPlayerVolume(usbOutputSettings.volume * 100);
    }
    if (_exclusiveActive) {
      unawaited(usbDacExclusive.setDsp(_exclusiveDspPayload()));
      unawaited(
        usbDacExclusive.configure(
          fgMs: usbOutputSettings.bufferMs,
          bgMs: usbOutputSettings.backgroundBufferMs,
        ),
      );
      unawaited(
        usbDacExclusive.setVolume(
          volume: (_currentPlayerVolumePercent / 100).clamp(0.0, 1.0),
          hardware: _exclusiveHardwareVolume,
        ),
      );
    }
    saveEqualizerState();
    usbOutputSettings.save();
  }

  /// Live buffer ahead reported by mpv (seconds of demuxer cache ahead of the
  /// playhead), in milliseconds. Returns null when nothing is buffered or the
  /// property is unavailable, so the UI can show a real, fluctuating value.
  Future<double?> readBufferLevel() async {
    if (_exclusiveActive) {
      final snap = await usbDacExclusive.snapshot();
      final ms = (snap['waterlineMs'] as num?)?.toDouble();
      if (ms == null || ms <= 0) return null;
      return ms;
    }
    final platform = _player.platform;
    if (platform is! NativePlayer) return null;
    try {
      final raw = await platform.getProperty('demuxer-cache-duration');
      final seconds = double.tryParse('$raw');
      if (seconds == null || seconds.isNaN || seconds < 0) return null;
      return seconds * 1000;
    } catch (_) {
      return null;
    }
  }

  /// Live output parameters mpv reports (format / rate / channels), used by
  /// the DAC signal-path view.
  Future<Map<String, dynamic>> readAudioOutParams() async {
    if (_exclusiveActive) {
      final snap = await usbDacExclusive.snapshot();
      final bit = (snap['bitDepth'] as num?)?.toInt() ?? 0;
      final rate = (snap['sampleRate'] as num?)?.toInt() ?? 0;
      final ch = (snap['channels'] as num?)?.toInt() ?? 2;
      return {
        'format': bit > 0 ? '${bit}bit PCM' : 'PCM',
        'samplerate': rate > 0 ? rate : null,
        'channels': ch,
      };
    }
    final platform = _player.platform;
    if (platform is! NativePlayer) return {};
    try {
      final format = await platform.getProperty('audio-out-params/format');
      final rate = await platform.getProperty('audio-out-params/samplerate');
      final channels = await platform.getProperty('audio-out-params/channels');
      return {
        'format': format,
        'samplerate': int.tryParse('$rate'),
        'channels': int.tryParse('$channels'),
      };
    } catch (_) {
      return {};
    }
  }
}

/// What [MyAudioHandler._resolvePlaybackUri] produced: the URL the player opens
/// (the relay's, for a remote stream) and the original one, which the stream
/// diagnostics read from.
class _PlaybackSource {
  final String sourceUrl;
  final String playbackUrl;
  final Map<String, String>? playbackHeaders;
  final bool relayed;
  final bool isStream;

  const _PlaybackSource({
    required this.sourceUrl,
    required this.playbackUrl,
    this.playbackHeaders,
    this.relayed = false,
    this.isStream = false,
  });
}
