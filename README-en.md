# [简体中文](./README.md) | English

<div align="center">
  <img src="./app_icons/icon.png" width="160" alt="Lain Icon"/>

  <br />

  # Lain (临音)

  _"Radio waves toward the past"_

</div>

Lain is a music player for local libraries and self-hosted media services.

Supported sources:

- Local
- WebDAV
- Navidrome
- Emby
- Feiniu Music

## Features

### Library and sources

- Multiple servers, each with its own public and LAN address, certificate options and display mode; addresses can be selected automatically.
- Server status page shows connection state, address and latency, can re-check every source at once, pick the fastest route and ask a server to scan its library immediately.
- Server status page reads the OpenSubsonic extension list and shows the interfaces a server really offers, such as lyrics and similar artists; Emby lists its own endpoints.
- Local library incremental scan checks folders after startup, on returning to foreground and at the configured interval, re-reading only modified files.
- Local scanning can skip short audio files and files with incomplete tags.
- Local tools cover audio quality statistics, library health check, metadata completion, file organization and batch renaming; check pages only report problems and never modify files.
- Sync preview lists additions, removals, metadata changes and affected caches and playlists before a manual sync runs.
- Online sources and the local library can both remove songs from the library. Removed songs stay out of the library and normal lists, and a sync keeps them hidden. Hidden songs can be restored one by one or in a batch from the Music sources and services settings.
- Global search covers songs, albums, artists and playlists, with category filters, match highlighting, pinyin and English initials, recent searches and suggestions.
- Lyric full-text search indexes local tags and lyric files, Emby lyrics and cached stream lyrics, and can play from a matched lyric line.
- When playback from an online source fails, the same song is matched in the local library by title, artist, duration and size and played as a fallback; ambiguous matches are skipped.

### Playback

- Play modes include list loop, shuffle and repeat-one, and the queue marks the song in repeat-one.
- The queue supports drag sorting, play next, play later and full reversal, and can be restored from the undo bar after clearing.
- Volume normalization can be off, per track or per album, reading ReplayGain tags from files.
- Playback speed supports 0.5x to 2.0x, keeps pitch and applies immediately.
- Fade in and fade out can be toggled separately, fading in at the start and out on pause and track change.
- Gapless playback uses the mpv playlist to pre-join the next track, so consecutive queue playback has no silence between tracks.
- Track transition supports a fixed total duration and an adaptive mode based on outro and intro space.
- The player menu supports A–B loop, with two points set on the timeline; playback returns from B to A.
- Audio focus offers exclusive, ducking and mixed modes.
- Pre-cache next track writes the next song to cache before the current one ends, so stream playback switches without buffering.
- Each music source keeps its own playback queue, current song, progress and play state when you switch away, and restores them when you switch back.
- The audio output page shows output type, system sample rate, buffer and latency, as well as the current song's format, bitrate and source sample rate.
- Full-screen driving mode provides a cover-blur background that follows the theme, in portrait and landscape.

### Lyrics

- Enhanced LRC and TTML lyrics support word-by-word display, translation and romaji, with romaji aligned per word.
- TTML lyric services can be configured and searched to apply word-level lyrics, and the built-in timeline editor saves the result.
- Songs without word-level lyrics can generate a word-by-word effect through automatic segmentation, with a toggle and independent cache.
- Lyric timestamps accept karaoke range suffixes, angle brackets and several decimal notations.
- The lyric page supports smooth scrolling, word-by-word sweep and adjustments for font size, weight and alignment.
- The lyric share card composes the current lyrics, cover and song information into a 9:16 image, with configurable header text, background effect, lyric size and cover size.

### Interface and motion

- Light, dark and pastel themes. The main page and lyrics page each have their own background color, text color, pastel ratio, cover blend, text size and font weight, with weights from 500 to 800 in 25-unit steps. In pastel mode sheets, drawers and backgrounds follow the current page or song cover colors and blurred variation.
- On the pastel lyrics theme, the player background can switch to a fluid gradient drawn from the cover colors with drifting light ribbons. Light and dark themes hide the option and never enable the flowing background.
- Immersive mode hides the top status bar and bottom system bar everywhere, and restores both when turned off, across portrait, landscape and big-picture modes.
- Cover motion includes playback breathing, lyric page parallax, cross-fade on track change and a shared transition from list to detail.
- The player cover can switch to a vinyl style, with the record spinning during playback and stopping on pause.
- Song and collection lists show skeleton placeholders while loading, and long lists reveal a draggable scrollbar while scrolling.
- The play bar carries a thin progress line and a cover, and swiping up opens the play queue; dragging the progress bar shows the target time.
- Album and artist lists provide an info row showing added time, play count, years and size according to the sort order.
- The all-songs list provides an A–Z edge index, grouped by pinyin initial, with tap or drag to jump.
- Song and player three-dot menus are unified as bottom card panels, and the song info card supports copying.
- The settings home supports search and grouping, and the home layout can be reordered by long press and drag.
- The in-app log viewer keeps the tail of the previous session, so the last run can still be reviewed after a restart.
- Play queue rows use an explicit drag handle, lifting and enlarging on grab, springing back and giving haptic feedback on drop.

### Car and media session

- Broadcast content is split into layout, cover and lyrics: layout supports two or three lines, free ordering of original lyrics, translation, title, artist and album, a custom separator and a live preview.
- With the lyric switch on, the main line shows the current lyric and the secondary line shows artist and title; a custom layout that contains original lyric or translation fields is treated as requesting lyrics.
- Cover supports bitmap, content provider URI, LAN address and original image, broadcast uses a compressed thumbnail, and the phone notification cover is unaffected.
- The classic Bluetooth route uses stable media item ids and a direct publish rhythm, and does not publish the browse queue, so the car never reads a queue item without lyrics.
- The media session publishes a queue window of 60 songs around the current one, and positions still show the full queue numbering.
- The LAN relay lets the phone provide covers to the car directly, without the car accessing the server.
- Local songs extract and compress the cover before the first frame of a track change, so the car receives the bitmap in the first metadata frame.

### Cache, downloads and offline

- Automatic caching can be controlled separately for songs, playlists and artists.
- Cache and download directories can be customized, with a prompt to migrate existing files when changed.
- The cache limit supports unlimited and 1, 2, 5, 8 GB, evicting the oldest first when exceeded.
- Cache tasks show waiting, caching, paused, completed and failed states per song, with per-song pause, resume and delete plus global stop and clear.
- Caching follows the online quality and transcode format, and the task page shows the current quality and format.
- The cache storage dashboard shows audio, cover, lyric and metadata usage, limit usage, download tasks and the storage path.
- Downloads can choose a bitrate, enter the queue on mobile networks and continue automatically on Wi-Fi or app launch.
- Stream sources can batch-download original server files, naming files by artist and title and appending a number on duplicates.
- The download manager page contains the task queue and completion records, with per-task and global resume, pause and delete.
- LAN direct connects to the server inside the local network without transcoding or reading the cache.
- Offline mode can use the local library or the songs already cached from the current server without trimming the database, and disables online cover, lyric, scrape and romaji services.

### Home, statistics and data

- Home buttons and section order can be customized, with the layout saved per source.
- Home includes shelves such as recently added, recently played, most played, playlists, random play, daily recommendations, rediscovery and the listening diary.
- On cold start Home renders the previous snapshot first, then overlays the latest data once loading finishes.
- Random play draws 100 songs each time, and stream sources can use the server's random list.
- Daily recommendations generate 20 songs on the first launch of each day, combining play counts, recent plays, favorites and preferences, with history kept by day.
- Rediscovery picks songs that were played repeatedly but have not been heard for a long time, by play count and time away.
- The listening diary records continuous listening, play ratio and skips, queue snapshots, source and end reason, can restore the queue and shows the same day in previous years.
- Listening reports include yearly statistics, a monthly heatmap and top songs, albums and artists, counting a play at two thirds.
- The yearly review shows total time, top artist, top songs and albums, monthly rhythm, streak, listening persona, loop records and year-over-year comparison across multiple pages.
- The listening report includes a local album timeline under Listening Memory, showing albums arranged by date.
- Data and backup exports settings, server addresses, playlists and favorites, and listening statistics into a single JSON file, saves a rollback file before restoring, and never writes server passwords.
- Home screen widgets come in 2×2 and 4×2 sizes, showing the cover, song information, current lyric and playback controls. On Android each size independently configures a light, dark or pastel theme, plus pastel ratio, cover blend, cover side and lyric visibility, with a live preview in Settings.

## About this project

Lain is a derivative work of [Sylvakru](https://github.com/AfalpHy/sylvakru), created by [AfalpHy](https://github.com/AfalpHy). This repository is maintained as an independent project with its own application identifier, release channel and development direction, and it no longer follows the upstream repository automatically.

It stays open source under the same [Apache License 2.0](./LICENSE), the upstream copyright notices are kept in [NOTICE](./NOTICE), and every change made here is recorded in the git history.

## Supported formats

| Format | Metadata |
|--------|----------|
| AAC (ADTS) | `ID3v2`, `ID3v1` |
| Ape | `APE`, `ID3v2`\*, `ID3v1` |
| AIFF | `ID3v2`, `Text Chunks` |
| FLAC | `Vorbis Comments`, `ID3v2`\* |
| MP3 | `ID3v2`, `ID3v1`, `APE` |
| MP4 | `iTunes-style ilst` |
| MPC | `APE`, `ID3v2`\*, `ID3v1`\* |
| Opus | `Vorbis Comments` |
| Ogg Vorbis | `Vorbis Comments` |
| Speex | `Vorbis Comments` |
| WAV | `ID3v2`, `RIFF INFO` |
| WavPack | `APE`, `ID3v1` |

\* These tags are **read-only**, because the official format does not support writing them.

## Run and build

Install Flutter following the [official guide](https://docs.flutter.dev/install/manual), along with [Android Studio](https://developer.android.com/studio) and the Android SDK command-line tools.

```shell
git clone git@github.com:me1dlinger/lain.git
cd lain
# Accept the SDK licenses
flutter doctor --android-licenses
# Check the development environment
flutter doctor -v
# Debug run
flutter run
# Release run
flutter run --release
# Build
flutter build apk
# Split by ABI
flutter build apk --split-per-abi
# Build the TV version
flutter build apk --dart-define=TV=true
```

Toolchain requirements and Gradle configuration for low-memory machines are described in [BUILDING.md](./BUILDING.md).

## Screenshots

<div>
  <img src="./screenshots/mobile1.jpg" width="270" />
  <img src="./screenshots/mobile2.jpg" width="270" />
  <img src="./screenshots/mobile3.jpg" width="270" />
</div>

<div>
  <img src="./screenshots/mobile4.jpg" width="270" />
  <img src="./screenshots/mobile5.jpg" width="270" />
  <img src="./screenshots/mobile6.jpg" width="270" />
</div>

<div>
  <img src="./screenshots/mobile7.jpg" width="270" />
  <img src="./screenshots/mobile8.jpg" width="270" />
  <img src="./screenshots/mobile9.jpg" width="270" />
</div>

<div>
  <img src="./screenshots/mobile10.jpg" width="270" />
  <img src="./screenshots/mobile11.jpg" width="270" />
  <img src="./screenshots/mobile12.jpg" width="270" />
</div>

<div>
  <img src="./screenshots/mobile13.jpg" width="270" />
  <img src="./screenshots/mobile14.jpg" width="270" />
  <img src="./screenshots/mobile15.jpg" width="270" />
</div>

<div>
  <img src="./screenshots/mobile16.jpg" width="270" />
  <img src="./screenshots/mobile17.jpg" width="270" />
  <img src="./screenshots/mobile18.jpg" width="270" />
</div>

<div>
  <img src="./screenshots/mobile19.jpg" width="270" />
  <img src="./screenshots/mobile20.jpg" width="270" />
  <img src="./screenshots/mobile21.jpg" width="270" />
</div>

## License

[Apache License 2.0](./LICENSE). Lain is a derivative work of Sylvakru by [AfalpHy](https://github.com/AfalpHy), and the upstream copyright notices are kept in [NOTICE](./NOTICE).
