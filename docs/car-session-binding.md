# 车机显示的会话绑定与本地源实时性（2026-12-03）

## 现象

- 手机上后台有视频类 App（bilibili 等）时上车，蓝牙自动连接后打开临音播本地音乐，
  车机显示 `not provided`，曲名/艺人为空；关掉视频 App、重启临音都不恢复。
- 先用手机自带音乐 App 播一首（车机正常），再切到临音才正常；若自带 App 处于暂停态再开
  临音，又变回 `not provided`。
- 视频 App 播过视频再切回音乐也 `not provided`，但暂停再播放即可恢复。
- Car+ 车机（非纯蓝牙协议）上，本地音乐源的歌词/封面与歌曲信息延迟很高；流媒体源
  （navidrome）正常。

## 根因

**车机显示的不是「任意一个播放器」的元数据，而是手机当前 AVRCP 绑定的那一个会话。**
Android 侧 `MediaSessionStack.getPriorityList` 只列 active 会话，「正在播放」排前；蓝牙
AVRCP target 把列表首位那一个 `MediaController` 当作车机的 now-playing 源。因此：

- 出声（A2DP）与元数据（会话）是两条独立路径 —— 解释了「有声音没信息」。
- 只要临音的会话不是「active + 正在播放」的首位，`setMetadata` 发多少次也到不了车机；
  只有一次真实的播放状态跃迁（换绑 player）才会让车机重读。用户手动「暂停→播放」能
  修好，正是这个原因。
- 临音原有的「多重补发」只在 `_useClassicPublisher`（A2DP/SCO/BLE 路由或手动开关）
  下执行，智能互联/未识别路由完全没有等价动作。

叠加的 App 侧缺陷：

1. `androidStopForegroundOnPause` 用默认 true：暂停时退前台，下次播放要从后台
   `startForegroundService` 重启；Android 12+ 会抛
   `ForegroundServiceStartNotAllowedException`，audio_service 的
   `enterPlayingState()` 在 `setActive(true)` 之前中断 → 有声音、会话非 active。
2. 会话只由 `playbackState.playing` 跃迁激活（`enterPlayingState()` 是全库唯一
   `setActive(true)` 的地方），首条 item 常写在会话未激活窗口里。
3. Manifest 缺 `android.media.browse.MediaBrowserService` intent-filter 与
   `com.ryanheise.audioservice.MediaButtonReceiver` → browse 类车机拿不到 browse 树，
   媒体按键也会丢。
4. 本地源：`_prepareForPlayback`（抽图 + 歌词解析）最多阻塞 open 8s；切歌时
   `_pubSmallArtPath` 残留上一首，导致小图等待空转、首项必须二次发布；小图未就绪时
   直接把原图塞进 `artCacheFile`，audio_service 在 Java 侧解码大图后才 `setMetadata`。
5. `_publishQueueWindow` 的当前项不带歌词行，读队列项的智能互联车机永远看不到歌词。

## 修复（本次提交）

| 文件 | 改动 |
| --- | --- |
| `android/app/src/main/AndroidManifest.xml` | AudioService 加 `MediaBrowserService` intent-filter；补 `MediaButtonReceiver`（`MEDIA_BUTTON`） |
| `lib/base/audio_handler.dart` | `AudioServiceConfig(androidStopForegroundOnPause: false)`（同时去掉 `androidNotificationOngoing`，两者互斥），暂停不再退前台 |
| 同上 | 新增 `_scheduleSessionAnnounce()`：play / load / gapless / 蓝牙路由出现时，**所有手机路由**执行 item → 120ms paused → 260ms playing → 360ms item → 520ms state（classic 额外 2s 补发），按 songId 8s 节流。这是把用户手动「暂停→播放」的修复动作自动化 |
| 同上 | 新增 `_pushPlaybackState()`：只推 state、不动播放器，让会话做一次「暂停→播放」跃迁 |
| 同上 | 新增 `_resetPublishedArtFor()`，切歌即清空上一首的已发布封面状态（修小图等待空转） |
| 同上 | `bitmapPath` 只发广播尺寸小图，不再回退原图；本地源首项文本先到、封面随后 |
| 同上 | `_prepareTimeout` 8s → 3s（仅本地源门控）；`_publishQueueWindow` 当前项带 carLines/lyric，并把歌词行/开关/封面状态纳入签名 |
| 同上 | `onNotificationDeleted()` 改为空实现：通知不再常驻后可被划掉，而 audio_service 默认会把它转发为 `onStop()`，划掉通知不应该停歌 |
| `lib/base/services/media_session_item.dart` | 自定义布局第二/三行为空时回退真实 artist/album，避免 AVRCP 空字段显示 `not provided` |

## 验证

- `flutter analyze lib`：0 error（47 issues 与基线一致）。
- `flutter test`：258 项全部通过。
- 打包：`--build-number 949219` → versionCode **951219**，versionName `1.0.0-beta1`，
  arm64-v8a，`lain-test.jks` 签名（可覆盖安装）。

真机取证（车机仍异常时）：

```bash
adb shell dumpsys media_session | grep -A30 com.meidlinger.lain   # 会话 active / metadata
adb shell dumpsys bluetooth_manager | grep -i -A5 avrcp          # 绑定的 player
adb logcat -s flutter | grep -E "\[media\] session announce|\[media\] publish"
```

日志里应能看到 `session announce (play|load|route|gapless)` 以及随后的 `publish id=...`。
若 `dumpsys media_session` 显示 `active=false`，说明是 Android 侧激活被拒；若
`active=true state=PLAYING` 但车机仍不刷新，则瓶颈在车机/AVRCP 厂商实现，可再考虑
「车机路由下临时申请音频焦点」的实验项。

## 设计边界

- 未改变播放模式语义：临音仍是 mix-only，不申请音频焦点。
- 未改动流媒体源（navidrome/emby/feiniu/webdav）的封面与发布路径；announce 是额外
  的状态跃迁，对所有手机路由一致，不改变音频输出。
- 通知不再常驻（`androidNotificationOngoing` 与 `androidStopForegroundOnPause:false`
  互斥），Android 13+ 可划掉；划掉只移除通知面板，不会停止播放（见 `onNotificationDeleted`）。
- 代价：暂停期间前台服务常驻，audio_service 的 wakelock 也要到服务销毁才释放，会有
  轻微待机耗电；换来的是后台/车机发起的播放不会再因 Android 12+ 前台服务限制而丢失
  `setActive(true)`。
- announce 会在会话上制造约 160ms 的「暂停→播放」状态，通知/锁屏的暂停图标可能瞬闪一次，
  但不影响实际出声，也不会改动 `isPlayingNotifier`（界面与桌面小部件读的是它）。
