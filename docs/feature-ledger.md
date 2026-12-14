# 功能点台账（每个功能一个独立提交，可按需单独回滚）

开发约定：一个功能点 = 一个提交。回滚某个功能时只回滚它，不需要动其它功能。
提交哈希以 `git log --oneline` 为准；本文件在每次加功能时追加一行。

| 编号 | 功能点 | 提交 | 主要涉及文件 | 回滚注意 |
| --- | --- | --- | --- | --- |
| F68 | 艺术家头像回退专辑封面 | `d1b4be1` | `lib/portrait_view/pages/song_list_page.dart`、`lib/base/widgets/cache_group_page.dart`、`lib/base/services/interaction.dart` | 三处艺术家头像的 `CoverArtWidget` 补上 `fallbackPicture`：专辑详情参与艺术家用 `artist?.albumCoverPicture ?? album?.albumCoverPicture`，缓存分组页与艺术家选择弹窗用 `artist.albumCoverPicture`（选择弹窗同时把 `artistMap[name]!` 改为可空局部变量，避免名字对不上时崩溃）。图片缺失或加载中显示专辑封面而不是黑色音符。回滚即删除新增的 `fallbackPicture` 参数 |
| F67 | 清理遗留品牌与隐私政策入口 | `b7e43f7` | `lib/layer/about_layer.dart`、`lib/l10n/app_*.arb`、`lib/base/audio_handler.dart`、`ios/zh-Hans.lproj/InfoPlist.strings`、`macos/Runner/AppDelegate.swift`、`windows/runner/Runner.rc`、`generate_rpm.sh`、`generate_deb.sh` | 关于页删除「隐私政策」tile 与 `privacyPolicy` 文案 key（需 `flutter gen-l10n`）；本地广播标识符 `_useLocalSylvakruBroadcast`/`_publishLocalSylvakruItem` 改名为 `_useLocalBroadcast`/`_publishLocalItem`（纯重命名）；iOS 中文显示名改为「临音」、关于页备案判断随之改为 `l10n.lain == '临音'`；macOS 方法通道改为 `com.meidlinger.lain.menu`/`.system_proxy`（与 Dart 侧一致），Windows 版权元数据与 rpm/deb MAINTAINER 改为 Meidlinger；内部文档去品牌化并删除 `REBRAND_AND_REVIEW.md`。回滚时注意 `NOTICE`/`LICENSE`/README 工程参考段落的上游归属必须保留（Apache-2.0） |
| F66 | 相似艺人改为横向头像行 | `d6eaa61` | `lib/base/widgets/song_list.dart` | 原来的 `Wrap` + `ActionChip` 文字胶囊换成固定宽 78 的横向 `ListView`：64 圆形封面（无艺术家图时回退到专辑封面）+ 下方 12px 单行歌名，可横向滑动，点击打开艺术家页；高度按系统字号计算，不再硬编码。解决原组件每行宽度不齐、行间距空洞、占位偏宽的问题。回滚恢复 `artistSimilarSection` 里的 Wrap/ActionChip 与删除 `_similarArtistTile` |
| F65 | 歌词时间标签带卡拉 OK 范围后缀时不再解析失败 | `975b531` | `lib/base/utils/lrc_time.dart`（新）、`lib/base/services/lyric.dart`、`lib/base/data/lrc_document.dart`、`test/lyric_parsing_test.dart`、`test/lyrics_format_test.dart`、`test/lrc_document_test.dart` | 播放解析与时间轴编辑器共用一套时间标签模式：除 `[mm:ss.xx]` 外也接受 `[mm:ss]`（无小数）、`[mm:ss:xx]`、`<mm:ss.xx>`、超过 99 的分钟数，以及 `[00:12.30-1]` / `[00:12.30-00:15.20]` 这类「时间-范围后缀」写法（后缀只用于标记分句/结束，不作为第二个开始时间）。此前 `-1` 写在括号里导致整行匹配不到时间标签，全部行被跳过 → 界面显示「歌词解析失败」。回滚恢复各文件原有的两处私有正则 |
| F61 | 艺术家「相似艺人」与专辑「更多来自这位艺术家」移到底部 | `526699c` | `lib/portrait_view/pages/song_list_page.dart` | 详情页 sliver 顺序改为：页头 → 歌曲/专辑分组 → 专辑参与艺术家 → 更多来自这位艺术家 / 相似艺人 → 底部留白；四个源共用同一页面，因此同时生效。回滚把这 2 个 `SliverToBoxAdapter` 放回页头之后与 `artistTopSongs` 之后 |
| F62 | 播放条底部留白统一为自适应（无歌曲时不留空白） | `526699c` | `lib/base/widgets/player_inset.dart`、`lib/main.dart`、约 45 个滚动页面 | 新增 `PlayerInsetScope`（挂在 `MaterialApp.builder`，包住 Navigator，下发 `songLoaded` 与窗口 `viewPadding.bottom`）与 `contentBottomInset(context,{base})`：窄屏普通视图且当前有歌曲时返回 `base + (90 - 已被 SafeArea 消耗的底部 inset)`，否则只返回 `base`；`playBarBottomInset` 保留为兼容别名。把各页面硬编码的 130/120/110/106/100/90/80 拆成「自然间距 + 90」，删掉主页无理由的额外 60。回滚需恢复各页面字面量并移除 scope 包裹 |
| F63 | 长列表自动显隐可拖动滚动条 | `526699c` | `lib/base/widgets/auto_reveal_scrollbar.dart`（新）、`collection_list.dart`、`collection_list_page.dart`、`collection_list_panel.dart`、`song_list.dart`、`song_list_page.dart`、`song_list_panel.dart`、`albums_layer.dart`、`artists_layer.dart`、`test/auto_reveal_scrollbar_test.dart`（新） | 安卓/iOS 上拇指默认透明；1.2s 窗口内 ≥3 次滚动更新、累计 >1.5 视口或速度 >1500px/s 时淡入，停手 1.5s 后淡出；显示时可拖动跳转；手指按住时不隐藏以免中断拖动；桌面平台直接原样返回。适用：艺术家列表、专辑列表、所有歌曲（标题排序 1/2 除外，已有字母索引）、歌单内歌曲（横屏同用）。回滚删除新文件与各接入点 |
| F64 | Emby 探活不再触发登录，Login failed 弹窗只限当前音源 | `526699c` | `lib/base/services/emby_client.dart` | `ping()` 改为直接请求免鉴权的 `/System/Info/Public`（带地址 failover），不再经过会先登录的 `safeRequest`；`_login` 也走 `_runWithFailover`，失败弹窗加 `identical(this, streamClient)` 门控。修复源健康每 10 分钟探活空闲 Emby 时触发登录、失败弹「[Emby Client] Login failed」并把列表标成不可达。回滚恢复旧 `ping` 与无条件弹窗 |
| F57 | 冷启动并发化（首帧前平台步骤/字体/媒体服务/shader 并行，权限移到首帧后） | `ee4d447` | `lib/main.dart`、`lib/base/data/loader.dart` | 三个目录句柄一起取；圆角/桌面小组件/系统代理/`Loader.init` 并发；`Loader.init` 只读首帧必需内容，字体与权限拆成 `Loader.loadFonts()`/`Loader.requestStartupPermissions()`，字体/媒体服务/玻璃 shader 三者并行后再 `runApp`。回滚恢复串行 await 与 init 内的权限/字体 |
| F58 | 首页冷启动快照扩展到本地与 WebDAV 源 | `ee4d447` | `lib/base/data/home_snapshot_store.dart`、`test/home_snapshot_test.dart` | `_snapshotSources = isStreamSource || local || webdav`；非流源 fingerprint 用 `sourceType.name`+空账号；本地快照歌曲保留 `path`，首帧可显示也可直接播放。回滚只把三处 gate 改回 `isStreamSource` 并还原测试（与 F53 的 store 同时回滚） |
| F59 | 专辑/艺术家列表心形图标可点击收藏（轻震动） | `ee4d447` | `lib/base/widgets/collection_list.dart`、`lib/portrait_view/pages/collection_list_page.dart`、`lib/layer/albums_layer.dart`、`lib/layer/artists_layer.dart` | `CollectionRowInfo.onStarTap` 由层传入 `toggleEntityFavorite`；心形外包 `GestureDetector`+6px padding，点击先 `tryVibrateLight()`；层不传仍为纯指示。回滚删除字段与包装 |
| F60 | 移除设置「用户界面」的流体渐变背景开关 | `ee4d447` | `lib/base/widgets/settings_list.dart` | 播放大屏三点菜单里的同名开关保留（F55）；回滚恢复 ListTile 与 `ui_motion_settings` import |
| F52 | 年度回顾统计项扩充（14 项真实数据统计，条件页） | `f45d246` | `lib/base/data/annual_report_stats.dart`（新）、`annual_report_page.dart`、l10n、`test/annual_report_stats_test.dart`（新） | 只读 `StatsYear` 与 `playback_journal` 计算：收听人格/峰值时段、单日最长与最专注、平均每次时长、单日循环单曲/专辑、年度单曲占比、每首平均播放、新艺术家/新歌/再次听到、最常听新艺术家、同日艺术家组合、四项同比；无数据整页不出现，页数动态；不新增统计写入维度（genre/语言仍需先补数据）。回滚删除新文件与 arb 的 annual* key |
| F53 | 在线源主页冷启动快照（每源一份，覆盖式换成真实数据） | `f45d246` | `lib/base/data/home_snapshot.dart`（新）、`home_snapshot_store.dart`（新）、`loader.dart`、`home_layer.dart`、`test/home_snapshot_test.dart`（新）、`appSupportDir/home_snapshot_<source>.json` | `Loader.init` 末尾 restore，首帧用快照行；`load()/sync()` 期间 overlay，结束 `finishLoading()` 后改为 live 并后台 capture；fingerprint=源类型+`activeServerId`(退回 baseUrl)+账号，不符/损坏/半写静默丢弃；local/webdav 在 951256 时未覆盖（951257 由 F58 扩展）；tmp+rename 原子写、空不写。回滚删除新文件与 loader/home_layer 挂钩（注意 home_layer 的 `homeNavAction` 另属 F56） |
| F54 | 列表收藏图标统一为爱心 + 品质徽标文案 | `f45d246` | `collection_list_page.dart`、`selectable_song_list_tile.dart`、`song_list_panel.dart`、`portrait_lyrics_page.dart`、l10n | 歌单/专辑/艺术家/歌曲行、横屏歌曲列表、播放器收藏按钮由五角星改为爱心（尺寸 20/22/25，与详情页一致），`quality_badge.dart` 的星标不动；`songQualityBadge` 改「歌曲品质徽标」 |
| F55 | 播放大屏三点菜单新增「流体渐变背景」开关 | `f45d246` | `portrait_lyrics_page.dart`、`ui_motion_settings.dart` | 开关直连 `lyricsMeshGradientNotifier` 并 `setting.save()`；设置页原入口保留（两处同源） |
| F56 | 播放大屏拖拽/展开流畅度与主页顶部颜色修复 | `f45d246` | `portrait_lyrics_page.dart`、`mesh_gradient_background.dart`、`home_layer.dart` | 主页导航行不再跟随路由栈顶层 palette（改用主页 `textColor`/`miniViewForegroundColor`），修复展开时变浅、收起后几百 ms 才恢复；拖拽容器子层加 `RepaintBoundary`，拖拽与路由动画期间用 `meshGradientPausedNotifier` 暂停 mesh 逐帧重绘；回滚需同时移除 notifier 引用与 boundary |
| F45 | 设置菜单信息架构重整（分组小标题、去冗余小字、入口迁移与删除） | `1395a3b` | `settings_list.dart`、`settings_category.dart`（标题走 l10n）、`local_music_page.dart`、l10n | 「音乐源」改名「音乐源和服务」；评论入口合并到该分类并改名「评论服务」；TTML 歌词服务移入；分类页加分组小标题；删除歌词对齐、歌曲切换过渡、每日推荐入口、车机协议自检、调试；删除孤立页面 `car_protocol_check_page.dart`、`debug_page.dart`、`source_health_page.dart`；日志弹窗加宽且打开即到最新行 |
| F46 | 歌词页流体渐变背景重做（封面取 3–4 主色）与封面动效入口迁移 | `1395a3b` | `cover_palette.dart`（新）、`mesh_gradient_background.dart`、`portrait_lyrics_page.dart`、`audio_handler.dart`、`test/mesh_gradient_test.dart` | 新增 `coverPaletteFor` 采样封面主色并缓存；`coverPaletteNotifier` 在切歌时先给底色再换真实调色板；mesh 由 3–4 个封面色大色场 + 深色底组成，逐曲不同；「歌词页封面动效」改到播放器三点菜单并改名「封面动效」，仅方形封面显示。回滚需同时回滚测试 |
| F47 | 年度回顾统计页重设计（封面色背景 + 限宽 + 统计巧思） | `1395a3b` | `annual_report_page.dart` | 每页用代表封面的 palette 生成渐变/光斑背景；内容限宽居中；统计重做（大数字基线单位、三栏条、真实月度柱图高亮最高月、年度歌手/专辑/歌曲封面色卡、连续天数收尾）；数据全部来自 StatsYear，无新增 l10n |
| F48 | 服务器列表合并源健康 + 服务器信息页自适应 | `1395a3b` | `server_manager.dart`、`server_status_page.dart`、`player_inset.dart`（新）、`settings_list.dart`、删除 `source_health_page.dart` | 服务器行直接显示地址、健康状态、延迟、待上报数；顶部刷新按钮重新探测；长按菜单保留服务器信息；信息页底部 `playBarBottomInset` 自适应播放条，能力 chips 上下间距对称；独立源健康入口/页面删除 |
| F49 | 专辑/艺术家列表视图信息行 + 喜爱图标 | `1395a3b` | `collection_list.dart`、`collection_list_page.dart`、`albums_layer.dart`、`artists_layer.dart`、`setting.dart` | 列表视图行高自适应；专辑行：专辑艺术家、按排序显示播放次数(play 图标)/添加时间(时钟图标)、年份、文件大小、最右喜爱星标；艺术家行：专辑/歌曲数、播放次数、年份跨度、喜爱；专辑列表视图偏好持久化 `albumsIsList`。回滚删除 `albumsIsList` 键不影响 |
| F50 | 主页布局按音乐源独立保存 | `1395a3b` | `home_layout.dart`、`setting.dart`、`home_layout_settings.dart`、`home_layer.dart`、`test/home_layout_settings_test.dart`（新） | `homeLayouts` 按源类型保存按钮/货架顺序与隐藏；旧全局键迁移为各源初始布局；`Loader.stateNotifier` 变化时 apply；设置页编辑当前源并在标题下标注音源；保存前 capture 当前源。回滚会回到全局一套布局（旧全局键仍写） |
| F44 | 本地音乐车机封面可靠性重做（位图优先多方案） | `dafb1fa` | `audio_handler.dart`、`local_cover_mode.dart`、`car_broadcast_settings.dart`、`car_display_settings_page.dart`、l10n、`test/car_broadcast_settings_test.dart` | 本地首帧前同步提取+压缩封面（`_prepareLocalCoverBeforePublish`，≤700ms）；所有本地方式都带自适应位图，默认「位图」不带 URI（AOSP 不抓 artUri、小米 HyperOS 对本地 URI 异常）；本地发布走广播 gate，歌词逐行即时（force）保持实时，位图稳定→AVRCP 句柄不变→不闪烁；item 带队列序号。旧 5 种本地封面方式改为 6 种（bitmap/tiny/content/relay/full/original），`localCoverModeFromName` 迁移旧名。手机通知栏封面（始终带位图）与在线源广播路径未改；回滚只影响本地封面方式与本地发布时序 |
| F51 | 移除四个失效的上报功能（播放进度上报 / 播放上报队列 / 同步播放队列 / 从服务器恢复），缓存存储入口归位 | `5c7af9d` | `settings_list.dart`、`server_manager.dart`、`server_status_page.dart`、`source_health.dart`、`audio_handler.dart`、`view_entry.dart`、`history.dart`、`loader.dart`、`setting.dart`、`stream_client.dart`、`navidrome_client.dart`、`emby_client.dart`、`feiniu_client.dart`、`playback_effect_settings.dart`、l10n、删除 `scrobble_queue.dart`、`cloud_queue_sync.dart`、`cloud_queue_setting.dart`、`cloud_play_queue.dart`、`scrobble_queue_page.dart` 与 `test/cloud_play_queue_test.dart` | 删除全部相关入口/服务/模型/设置键/能力标签与服务器列表「待上报」；`cacheStorageStatsListTile` 从音乐源分类移到缓存和下载分类。本地播放计数、个人 scrobble（Last.fm/ListenBrainz）与本地播放队列保留。回滚需同时还原被删文件与 l10n key |
| F1 | 方向盘长按「下一首」= 收藏当前歌曲 | `cf6c40f` **已回滚（`bd3100c`）** | `lib/base/audio_handler.dart`、`lib/l10n/app_{en,zh}.arb`、`lib/l10n/generated/*` | 车机可能对一次按压上报多条 skip 命令，快速连按会被误判成长按→收藏，因此该功能已整体回滚，不再保留 |
| F3 | 歌词平滑滚动 + 逐字扫光柔化（Enhanced LRC / TTML 的逐 token 填充在既有代码里，本次升级滚动与扫光） | `d0d7089` | `lib/base/services/lyric_scroll.dart`（新）、`lib/base/widgets/lyric_list_view.dart`、`test/lyric_scroll_test.dart`（新） | 只改滚动计划与 KaraokeText 的渐变边缘，无配置/数据结构变更 |
| F8 | 修复 TTML 搜索后返回导航错乱 | `75e2078` | `edit_metadata.dart`、`lyric_timeline_page.dart`、`settings_list.dart`（去掉 TTML 服务小字） | 路由返回值改为 Object?，returnOnly 时回传文本、否则留在原页；回滚后回到 bool 弹栈会再次破坏导航 |
| F9 | 本地音乐按上游逻辑直接推送媒体会话 | `0a650ea` | `audio_handler.dart` | 仅当 `sourceType == .local`：标题=当前原词(+翻译)、艺术家="艺术家 - 歌名"、封面=artUri；屏蔽队列窗口/封面额外推送/classic 逻辑；流媒体路径不变 |
| F10 | 修复 QQ/网易云刮削无结果 | `4361fff` | `metadata_scraper.dart` | 网易云改 GET cloudsearch/pc（修 POST JSON 空结果）+ 旧接口回退；QQ 改 musicu.fcg + shc 镜像回退；修 source 被 id 遮蔽导致封面/歌词取不到 |
| F14 | 修复 Navidrome 源 TTML 中文译文不显示 | `588f2c3` | `navidrome_client.dart`、`lyric.dart`、`test/navidrome_lyrics_test.dart`（新） | 原生 `/api/song/{id}` 的 `lyrics` 分离行重建 TTML；Subsonic 结构化值是拼接文本无法拆分；流媒体歌词缓存加版本标记，旧缓存自动重取一次 |
| F16 | TTML 自带罗马音（x-roman）直接使用并按词显示 | `c7811ea` | `lyric.dart`、`lyric_list_view.dart`、`test/ttml_romanization_test.dart`（新） | 解析 x-roman 到 `LyricLine.romanization`；按 token 权重分配成逐词；全部歌词都有自带罗马音时不调用 romaji 服务、不写缓存；回滚后仍会计算/缓存 |
| F19 | 修复 Navidrome 逐字歌词译文重复/缺失 | `3898db3` | `navidrome_client.dart`、`test/navidrome_lyrics_test.dart` | 译文/罗马音从同一行 flattened 值拆分（原文由 cue 确认，随后 CJK 为译文、latin 尾为罗马音），原生行仅兜底；重复副歌不再重复 |
| F34 | 本地扫描跳过标签不完整音频 | `a36b455` | `folder_scan_settings.dart`、`library.dart`、`setting.dart`、`local_music_page.dart`、`metadata_completion_page.dart`、`metadata_utils.dart`、l10n | 开关默认关；开启后不完整文件进 `incompleteTagSongs` 而非资料库，元数据补全仍可列出；补全后下次扫描入库；切换开关立即重扫；在线源不受影响 |
| F36 | ID3v2.4 UTF-8 标签兜底识别 | `ba76538` | `tag_reader.dart`（新）、`library.dart`、`test/tag_reader_test.dart`（新） | 原生读取缺 title/artist/album 时解析 ID3v2.2/2.3/2.4 文本/USLT/APIC 并合并；扫描对标签不完整的旧记录强制重读；`test/music` 保持未跟踪 |
| F43 | 修复冲突弹窗 pop 错 context | `67fcafa` | `library_organize_page.dart` | 冲突操作弹窗改用 Builder 的 dialogContext 执行 pop；点击选项只关闭弹窗并返回选择，不再退出整理页 |
| F42 | 整理页大小写冲突与冲突处理 | `99bd601` | `library_organizer.dart`、`library_organize_page.dart`、l10n | 同一文件仅大小写不同→正常改名（临时名两步、执行再校验目标，避免覆盖独立文件）；真正目标存在可覆盖/保留跳过/全部覆盖；覆盖删除目标且撤销不可恢复，带确认；开始仍只整理可见 normal |
| F41 | 整理页路径与变更行可读性 | `fe161d4` | `library_organize_page.dart` | 路径相对资料库根目录；变更行显示当前/整理后目录、重命名箭头、原因；目录预览两行相对路径；筛选逻辑不变 |
| F40 | 整理页概览多选筛选 | `4a56c84` | `library_organize_page.dart` | 概览卡片可多选，点击扩充/缩减对应状态列表；跳过默认隐藏；目录预览/开始整理/结果汇总仅使用可见行；执行仍只移动 normal |
| F39 | 体检底部留白 + 命名恢复按钮 + 同步变化统计 | `dc1f60e` | `library_health_page.dart`、`library_naming_page.dart`、`sync_preview.dart` | 体检列表底部 120 留白避免播放控件遮挡；恢复默认格式右对齐紧凑 OutlinedButton 并留间距；同步预览 modified 用 >1 秒容差与扫描一致，修复几百个假「元数据变化」 |
| F38 | 本地内嵌封面 ID3 兜底 | `73e0164` | `tag_reader.dart`、`picture_service.dart`、`test/tag_reader_test.dart` | 原生 readPicture 为空时用 ID3 APIC/PIC 字节缓存；本地封面显示恢复正常；测试补 APIC 合成帧 |
| F37 | 同步预览过滤扫描会跳过的文件 | `ba76538` | `sync_preview.dart` | 本地源仅对未入库候选按同一标签读取逻辑判断；开启跳过短音频/不完整标签时从新增列表移除；已入库记录不重读；两开关关闭时行为不变 |
| F35 | 修复无封面/中继导致播放卡死 | `a36b455` | `audio_handler.dart` | 无封面文件每行歌词无限重试+重发；中继无地址时 warmUp 后无条件重发形成死循环；改为每首只尝试一次、仅在确实拿到封面/中继 URL 时重发；歌词/信息与在线源逻辑不变 |
| F33 | 本地手机封面常驻 + 历史文件 URI 封面方式 | `ceb1ac7` | `local_cover_mode.dart`、`audio_handler.dart`、`car_display_settings_page.dart`、l10n、测试 | 本地 item 始终含自适应位图（广播封面关闭时手机仍有封面），开关仅控制车机 URI；新增 legacyFile 模式（位图 + file:// artUri，复现 951235/951237 历史形态）；本地专属，在线源未动 |
| F32 | 本地封面模式修正：全部保留位图 | `31d183a` | `local_cover_mode.dart`、`car_broadcast_settings.dart`、`audio_handler.dart`、`car_display_settings_page.dart`、l10n、测试 | 移除仅URI/仅中继/仅切歌位图；四种方式均带自适应位图（手机封面稳定），区别为额外 URI：位图/位图+URI/位图+中继作为artUri/小位图256；本地专属、按源保存；在线源未动 |
| F31 | 本地歌词自定义布局 + 本地封面多方式（侧车可选） | `460480d` | `car_display.dart`、`car_broadcast_settings.dart`、`local_cover_mode.dart`（新）、`audio_handler.dart`、`car_display_settings_page.dart`、l10n、测试 | 本地布局默认固定、配置后自定义；本地封面 5 种方式（位图/位图+URI/仅URI/仅中继/仅切歌位图），按本地源配置独立保存；URI/中继/仅切歌模式不做逐行位图解码，旨在不阻塞歌词/信息；在线源路径未动 |
| F30 | 本地封面可选恢复 + 按音源独立的广播配置 | `282d8d8` | `audio_handler.dart`、`car_broadcast_settings.dart`（新）、`car_display.dart`、`setting.dart`、`config.dart`、`view_entry.dart`、`test/car_broadcast_settings_test.dart`（新） | 本地封面随「广播封面」开关：关=951240 纯信息，开=固定布局+自适应位图/URI/中继；本地仍忽略自定义布局；每个 SourceType 独立保存布局/封面/歌词开关，切源自动应用；旧设置一次性继承；回滚后本地封面总是无/有且所有源共用一套设置 |
| F29 | 本地广播回滚到母工程固定形态 | `bda7242` | `audio_handler.dart`、`car_display.dart`、`test/car_local_compose_test.dart` | 本地只发 MediaItem（原词+翻译 / 艺术家-歌名 / 专辑），无封面、无自定义布局、无队列/封面 announce；布局设置仅对在线源生效；本地预览同样固定；在线源路径未动；回滚后本地又会出现启动后信息延迟/封面问题 |
| F28 | 修复在线源自动逐字歌词不生效 | `3d7d64f` | `lyric.dart`、`test/auto_karaoke_test.dart` | `setParsedLyrics` 对所有来源的解析结果调用 auto 合成；行级 TTML 视为无真实逐字时间可合成，已有逐字 token（isKaraoke）的 TTML/Enhanced LRC 保持不变；回滚后在线行级 TTML 不会逐字 |
| F27 | 固定封面协议并移除无效设置 | `d98258b` | `car_display_settings_page.dart`、`settings_list.dart`、`setting.dart` | 去掉经典蓝牙广播开关/封面广播方式/中继地址/经典封面选择；固定 951237 验证通过的完整方案（自适应位图+URI，在线服务器 URL、本地中继/content）；封面页只剩广播封面开关；旧设置不再读写；封面发布代码未改 |
| F26 | 自适应封面、本地多方案封面、在线封面稳定 | `9879596` | `media_art.dart`、`emby_client.dart`、`navidrome_client.dart`、`audio_handler.dart`、`test/media_art_adaptive_test.dart`（新）、`test/navidrome_lyrics_test.dart` | 广播图最长边 512/质量 88/上限 150KiB，小图不放大；Emby maxWidth=512；Navidrome 封面 URL 缓存避免随机 salt 换 URL 导致闪封面；本地封面提取 + 自适应位图 + 五种经典蓝牙方案（位图/位图+URI/完整/原始/中继）；回滚后本地无封面、在线模糊且闪烁 |
| F25 | 修复本地同步预览「新增」永远不消失 | `8f1357b` | `library.dart`、`sync_preview.dart`、`test/local_placeholder_test.dart`（新） | 预览跳过 `_excludedSongIds`（与 sync 一致）；标签读取失败的文件以文件名占位加入（空/缺失文件不加入），已有标签歌曲读取失败保留原元数据；回滚后部分文件会再次无限「新增」 |
| F24 | 本地音乐封面广播 + 自定义歌词布局 + 实时预览 | `c581b31` | `car_display.dart`、`audio_handler.dart`、`car_display_settings_page.dart`、`test/car_local_compose_test.dart`（新） | 本地广播使用共享 builder 与本地布局组合器；默认保持原词+翻译/艺术家-歌名；封面按广播开关与模式映射到文件 URI/位图；设置页预览默认实时并监听歌曲/元数据/封面/歌词索引；在线源路径未动 |
| F23 | 自动逐字歌词保留英文空格 | `764b324` | `auto_karaoke.dart`、`test/auto_karaoke_test.dart` | 空白并入前一 token（前导空白并入首 token），零权重不占时长；缓存版本 1→2 使旧 token 失效；回滚后英文词会粘连 |
| F22 | 在线源歌曲信息复用本地布局 + 刷新标签缓存 | `8e69f5e` | `edit_metadata.dart`、`song_refresh.dart`（新）、`interaction.dart`、`stream_client.dart`、`navidrome_client.dart`、`picture_service.dart`、l10n | 在线源只读复用；刷新重取 Navidrome 原生歌曲信息、删封面/歌词缓存并重下、写库刷新会话；本地源无按钮；移除歌词原始行；其他在线源仅清缓存重下歌词/封面 |
| F21 | 无自带罗马音的 TTML 当前行罗马音恢复整行显示 | `408e2ee` | `lyric_list_view.dart`、`test/lyric_romaji_alignment_test.dart`（新） | 只有 `LyricLine.romanization`（TTML x-roman）才逐词；计算罗马音整行居中，避免按字符 token 碎片化；纯函数 4 项测试 |
| F20 | 修复逐字歌词罗马音卡死/不显示 | `60f102e` | `romaji.dart` | 逐 token Kuroshiro 转换改为整行转换 + 权重分配；20s 超时不再触发；缓存 key 仍含 token 边界；春泥棒 53 行 0.7s |
| F18 | Navidrome 流媒体 TTML 恢复逐字与自带罗马音 | `48247d6` | `navidrome_client.dart`、`lyric.dart`、`ttml_lyrics.dart`、`test/navidrome_lyrics_test.dart` | 合并 enhanced `cueLine` 与原生 `lyrics` 行，重建逐字 TTML（x-translation + x-roman）；翻译按文本匹配、罗马音取日文后的拉丁尾；缓存 v3 一次迁移；老服务器无 cueLine 时仍回退逐行 |
| F17 | 已缓存歌曲列表支持搜索 + 单独删除歌词缓存 | `00ab290` | `song_cache_page.dart`、`library.dart`、l10n | 搜索 title/artist/album/path/pinyin；行菜单可删整首缓存或只删歌词缓存（删文件、清 parsedLyrics、刷新列表）；回滚后列表无搜索、只能整首删 |
| F15 | 修复 TTML 歌曲罗马音短暂消失 | `9502a25` | `romaji.dart`、`lyric_list_view.dart` | 同步内存 LRU + `peekSong` 同帧安装；歌词签名不变不清空；回滚后切歌/播放可能闪空一下 |
| F13 | 无真实 TTML 时自动分词逐字歌词（开关 + 独立缓存） | `3795aab` | `auto_karaoke.dart`（新）、`lyrics_display_settings.dart`、`lyric.dart`、`setting.dart`、`settings_list.dart`、`lyric_list_view.dart`、l10n、`test/auto_karaoke_test.dart`（新） | 参考 folia-major `buildTimedWords`/`estimateLrcLineEndTime`；只对行级歌词生效，TTML/Enhanced LRC 不动；缓存文件与 key 命名空间独立；回滚后开关消失、歌词回到整行 |
| F12 | 修复 TTML 中文译文重载后消失 | `81f205c` | `lyric.dart`、`ttml_lyrics.dart`、`test/ttml_translation_display_test.dart`（新） | 本地 `.ttml` 侧车优先于内嵌标签；应用 TTML 同步写标签；Emby/WebDAV 写缓存并优先读；回滚后译文可能被旧标签/服务端歌词覆盖 |
| F11 | 逐词罗马音 + 持久缓存 | `92c0dae` | `romaji.dart`、`romaji_cache.dart`（新）、`lyric_list_view.dart`、`lyrics_display_settings.dart`、`test/romaji_cache_test.dart`（新） | 逐 token 显示；缓存键含歌词/歌曲信息/版本，随更新失效；回滚后恢复整行罗马音且不再缓存 |
| F7 | TTML 逐词编辑器（保真读写 + 可视化打点） | `44e807b` | 新增 `lib/base/services/ttml_editor.dart`、`lib/base/widgets/ttml_editor_page.dart`；`lyric_timeline_page.dart` 入口、l10n；`test/ttml_editor_test.dart`（新） | 编辑只改 begin/end，保留 head/metadata/译文；回滚后 TTML 回到"不可编辑"提示 |
| F6 | 歌词格式识别 + 歌词编辑入口重构（去掉外层搜索、操作栏移入页面） | `df966a3` | `lib/base/services/lyric.dart`（detectLyricsFormat）、`lib/base/widgets/edit_metadata.dart`、`lib/base/widgets/lyric_timeline_page.dart`、l10n、`test/lyrics_format_test.dart`（新） | 纯 UI/识别逻辑；回滚后编辑页操作回到顶栏、song info 重新出现外层搜索歌词 |
| F5 | 接入 lain-ttml-api：TTML 歌词服务配置 + 搜索/应用逐词歌词 | `9e5658a` | 新增 `lib/base/data/ttml_server.dart`、`ttml_setting.dart`、`lib/base/services/ttml_client.dart`、`ttml_lyrics.dart`、`lib/base/widgets/ttml_server_page.dart`、`ttml_search_dialog.dart`；`setting.dart`/`settings_list.dart`/`lyric_timeline_page.dart`/l10n；`test/ttml_client_test.dart`、`test/ttml_lyrics_test.dart` | 新增设置项 `ttmlServers`（默认空，不影响旧行为）；应用 TTML 对本地源会写 `.ttml` 并把已有 `.lrc` 改名为 `.lrc.bak`；回滚后入口与配置一起消失 |
| F4 | 播放页流体渐变背景（可开关；样式增强 `d7517b1`：更饱和的调色、screen 混合、更大位移） | `3e6a233` | `lib/base/widgets/mesh_gradient_background.dart`（新）、`lib/base/data/ui_motion_settings.dart`、`lib/base/data/setting.dart`、`portrait/landscape` 歌词页、`settings_list.dart`、l10n、`test/mesh_gradient_test.dart`（新） | 新增设置项 `lyricsMeshGradient`（默认开，存 `setting.json`）；回滚后播放页恢复纯色背景 |
| F2 | 车机协议自检页（设置 → 帮助和反馈） | `5ccef1e` | `lib/base/services/car_protocol_diagnostics.dart`（新）、`lib/base/widgets/car_protocol_check_page.dart`（新）、`audio_handler.dart`、`media_broadcast.dart`、`logger.dart`、`settings_list.dart`、l10n | 页面只读 + 两个按钮（复制诊断 / 重新绑定会话），不改播放行为；回滚后 `audio_handler` 里的诊断 getter 一并移除，需与 l10n 同步回滚 |

## 怎么回滚一个功能

```bash
cd /vol1/1000/Data/codes/lain
git revert --no-commit <提交哈希>
# 若只有 l10n arb 冲突：保留另一个功能新增的 key，然后重新生成
flutter gen-l10n
git commit -m "revert: <功能名>"
```

只回滚某个文件里的某个功能时，也可以 `git show <提交哈希> -- <文件>` 查看该功能最小 diff，手工反向应用。

## 与 bug 修复提交的关系

- `ecc2049 fix(car): bind the head unit to the session and publish local tracks on time`
  是修复（车机 `not provided`、本地源实时性），不属于功能点，但同样可以单独 revert。

## 当前未打包

本次两个功能只提交源码，没有重新出包：手机上已装版本（versionCode 951217，
旧测试证书签名）与 NAS 测试签名（`CN=Lain Build Test`）不一致，覆盖安装会报签名冲突。
出包前需要先解决签名（提供旧 keystore / 卸载重装 / 打并行 Beta 包三选一）。
