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

- Local, WebDAV, Navidrome, Emby, Feiniu Music
- Multiple servers with automatic public and LAN address selection; the status page shows connection, latency and available interfaces
- Incremental local scan on startup, return to foreground and timer; short audio and incomplete tags can be skipped
- Removed songs stay hidden across syncs on local and online sources and can be restored in Settings
- Sync preview lists additions, removals, metadata changes and affected caches and playlists
- Global search with categories, pinyin initials, highlighting, recent searches and suggestions
- Lyric full-text search across local files, Emby and cached lyrics, with playback from a matched line
- Failed online playback falls back to a local match by title, artist, duration and size
- Local tools for audio quality statistics, library health, metadata completion, file organization and batch renaming

### Playback

- List loop, shuffle and repeat-one
- Queue drag sorting, play next, play later, full reversal and undo after clearing
- Gapless playback, fades, pitch-preserving speed, ReplayGain and A–B loop
- Exclusive, ducking and mixed audio focus, with next-track pre-cache
- Each music source keeps its own queue, current song, progress and play state when switching away
- Audio output page shows output type, sample rate, buffer, latency and current song format
- Full-screen driving mode provides a cover-blur background that follows the theme

### Lyrics

- Enhanced LRC and TTML word-by-word lyrics, translations and per-word romaji
- Automatic word-level lyrics, TTML lyric services and a timeline editor
- Lyric timestamps accept range suffixes, angle brackets and several decimal forms
- Smooth scrolling, word sweep and independent font size, weight and alignment controls
- Lyric share cards with configurable header text, background, font size and cover size

### Interface and themes

- Light, dark and pastel themes
- The main page and lyrics page each set background color, text color, pastel ratio, cover blend, text size and font weight
- Font weights 500–800 in 25-unit steps; default 600 on the main page and 650 on the lyrics page
- Global immersive mode hides the top status bar and bottom system bar, and restores both when turned off
- The pastel lyrics page can enable a fluid gradient background drawn from the cover with drifting light ribbons; light and dark themes hide the option and never enable it
- Cover shadow, blurred background and lyric transitions are complete on the first expanded frame
- Vinyl cover style with breathing, parallax and track-change transitions
- Play bar with cover, progress and current lyric, swipe up to open the queue
- Lists provide skeleton placeholders, scrollbars, an A–Z index and album and artist info rows
- Settings home supports search and grouping; home layout can be dragged into order
- The in-app log viewer keeps the tail of the previous session after a restart

### Broadcast and media session

- Layout, cover and lyric settings are saved per music source
- Layouts use two or three lines, each freely combining original lyric, translation, title, artist and album with a custom separator
- Live preview follows the current song, lyric and cover
- The default layout follows the broadcast lyrics switch; custom layouts with lyric fields broadcast lyrics automatically
- Local sources show only layout and lyrics tabs, with a broadcast-sized cover bitmap carried in each media item
- Local covers can resolve a reachable address through the cover service; online sources can toggle cover broadcast and use the server address or LAN relay
- Media items carry a broadcast-sized cover bitmap and a fetchable cover address
- Classic Bluetooth uses stable media item ids and a direct publish rhythm, without a browse queue
- Smart head units read lyrics from the media session and queue window; the window covers 60 songs around the current one, with positions shown against the full queue
- Local covers are extracted and compressed before the first frame of a track change, so the car receives the bitmap in its first metadata frame

### Cache, downloads and offline

- Automatic cache for songs, playlists and artists
- Custom cache and download directories; cache limits of unlimited, 1, 2, 5 or 8 GB with oldest-first eviction
- Per-song waiting, caching, paused, completed and failed states with per-song and global controls
- Cache dashboard shows audio, cover, lyric and metadata usage, limit usage and download tasks
- Downloads choose a bitrate, queue on mobile networks and continue on Wi-Fi or app launch
- Stream sources can batch-download original server files with automatic naming and duplicate handling
- Download management keeps task queues and completion records with resume, pause and delete
- LAN direct connects inside the local network without transcoding or reading the cache
- Offline mode uses the local library or current-server cache without trimming the database and disables online services

### Home, stats and data

- Home buttons and section order are customizable per source; the previous snapshot renders first on cold start
- Home shelves include recently added, recently played, most played, playlists, random play, daily recommendations, rediscovery and the listening diary
- Random play draws 100 songs each time, with the server list available for stream sources
- Daily recommendations generate 20 songs on the first launch of each day from plays, favorites and preferences, with history kept by day
- Rediscovery picks old songs by play count and time away
- The listening diary records continuous listening, play ratio, skips, queue snapshots and end reason, restores queues and shows the same day in earlier years
- Listening reports center on a yearly heatmap, that day's ranking, yearly totals and top songs, artists and albums; the heatmap opens on the current month for swiping and date selection, and rankings switch tabs and expand
- The yearly review shows total time, top artist, songs and albums, monthly rhythm, streak, listening persona, loop records and year-over-year comparison
- A local album timeline appears under Listening Memory
- Data and backup exports settings, server addresses, playlists, favorites and statistics to one JSON file, saves a rollback before restoring and never writes passwords

### Home screen widgets

- Android 2×2 and 4×2 sizes showing cover, song info, current lyric and playback controls
- Each size independently configures theme, pastel ratio, cover blend, cover side and lyric visibility
- Text size, font weight and cover size are adjustable
- Pastel background uses the blurred current cover with adjustable blend
- Size and content scale with the launcher cell to match the preview
- Live preview updates placed widgets immediately

## About this project

Lain is a derivative work of [Sylvakru](https://github.com/AfalpHy/sylvakru), created by [AfalpHy](https://github.com/AfalpHy). This repository is maintained as an independent project with its own application identifier, release channel and development direction, and it no longer follows the upstream repository automatically.

It stays open source under the same [Apache License 2.0](./LICENSE), the upstream copyright notices are kept in [NOTICE](./NOTICE), and every change made here is recorded in the git history.

## Supported formats

| Format | Writable metadata | Read-only metadata |
|--------|-------------------|--------------------|
| AAC (ADTS) | `ID3v2`, `ID3v1` | |
| Ape | `APE`, `ID3v1` | `ID3v2` |
| AIFF | `ID3v2`, `Text Chunks` | |
| FLAC | `Vorbis Comments` | `ID3v2` |
| MP3 | `ID3v2`, `ID3v1`, `APE` | |
| MP4 | `iTunes-style ilst` | |
| MPC | `APE` | `ID3v2`, `ID3v1` |
| Opus | `Vorbis Comments` | |
| Ogg Vorbis | `Vorbis Comments` | |
| Speex | `Vorbis Comments` | |
| WAV | `ID3v2`, `RIFF INFO` | |
| WavPack | `APE`, `ID3v1` | |

Read-only metadata cannot be written because the file format does not support it.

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

> AI生成
