# 打包指南（Android）

这份文档记录把本工程打成一个可安装的 Android APK 所需的全部环境与命令，方便换一台电脑继续打包。
命令以 Windows + Git Bash 为例；macOS/Linux 把路径写法换成对应的即可。

---

## 0. 当前版本基线（每次发版后更新这里）

| 项 | 值 |
| --- | --- |
| 应用名 | Lain（中文：临音） |
| 包名 / applicationId | `com.meidlinger.lain` |
| 显示版本 versionName | `1.0.0-beta1` |
| 发布 ABI | 只发 **arm64-v8a** |
| Flutter 产物 | `build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk` |
| 最近一次规范构建的 versionCode | **951263**（对应 `--build-number 949263`） |
| 下一次打包的 build number | **949264**（预期 versionCode **951264**） |

**当前状态（2026-12-14）**

- 规范产物是 arm64 split APK；最近一次是 versionCode 951263（已核对 `aapt dump badging`，APK 约 95.3MB，SHA-256 `878a93d6cca59f1efe91991a901be38141810476f8d715d3ec0462b3714e6769`），在 951232 的基础上：
  - 951233：统一歌曲信息弹窗——在线源只读复用本地布局并新增「刷新标签缓存」（`8e69f5e`），移除信息里的原始歌词行，本地源不显示刷新按钮；
  - 951234：自动逐字歌词保留英文单词间空格，自动逐字缓存版本升到 2（`764b324`）；
  - 951235：本地音乐广播支持封面方式与自定义歌词布局，歌曲广播设置页预览默认实时（`c581b31`）；在线源广播路径未改；
  - 951236：修复本地同步预览永远把同一批歌当作「新增」（`8f1357b`）：预览尊重「从资料库移除」的排除列表；标签读取失败的本地文件不再被丢弃，而以文件名作为标题加入资料库（已有标签的歌曲读取失败时保留原标签并下次重试）；
  - 951237：封面链路改造（`9879596`）：广播封面自适应压缩（最长边 512、质量 88、上限 150KiB，小图不放大）；Emby 封面按 512 向服务器请求；Navidrome 封面 URL 会话内缓存（修复随机 salt 导致的封面闪烁）；本地封面生成自适应位图/提取封面并支持五种经典蓝牙封面方案。**此版本经车机确认封面/歌词/信息正常，作为封面协议基线。**
  - 951238：固定封面协议并移除无效设置（`d98258b`）：去掉「经典蓝牙广播」开关、「封面广播方式」、「中继地址」和五种「经典蓝牙封面」选择；封面行为固定为 951237 验证通过的完整方案（自适应位图 + 可获取 URI；在线用服务器地址，本地用中继/content URI），封面页只保留「广播封面」开关；不再读写这些旧设置；
  - 951239：修复在线源开启「自动逐字歌词」不生效（`3d7d64f`）：行级 TTML（在线源重建的 TTML、普通 TTML 侧车）也会合成逐字时间；已有真实逐字时间的 TTML/Enhanced LRC 仍不处理；
  - 951240：本地音乐广播回滚到母工程固定形态（`bda7242`）：不广播封面、不套用自定义布局，只推第一行「原词 翻译」、第二行「艺术家 - 歌名」、第三行专辑；在线源广播与封面设置路径不受影响；本地布局设置不再生效，设置页预览与本地实际推送一致；
  - 951241：本地封面按「广播封面」开关可选恢复（`282d8d8`）：关闭时保持 951240 的纯信息逻辑，开启时在同一固定布局上附带自适应位图/URI/中继；同时歌曲广播配置改为**按音源类型独立存储**（本地/WebDAV/Navidrome/Emby/飞牛各一套布局、封面开关、歌词开关），切换音源自动切换配置，互不影响；本地仍不套用自定义布局；
  - 951242：本地歌词支持自定义布局，并为本地封面提供可选广播方式（`460480d`）：本地布局默认保持母工程固定形态、配置后按自定义布局；本地「广播封面」下新增 位图/位图+URI/仅 URI/仅中继（侧车）/仅切歌位图 五种方式，全部只作用于本地封面；在线源路径未变；
  - 951243：修正本地封面实验（`31d183a`）：移除会丢手机封面/阻塞歌词的仅 URI、仅中继、仅切歌位图三种方式；所有本地方式都保留自适应位图（保证手机通知栏/流体云封面），只在附带 URI 上区分：位图 / 位图+URI / 位图+中继 URI（中继作为 artUri）/ 小位图 256；
  - 951244：手机封面与广播开关解耦 + 恢复历史文件 URI 方式（`ceb1ac7`）：本地 item 始终带自适应位图（关闭广播封面也保留手机封面），开关只控制车机额外 URI；新增「位图+文件 URI（历史）」模式复现 `c581b31`/`9879596` 的文件 URI 形态供车机测试；
  - 951245：本地扫描新增「跳过标签不完整的音频」开关（`a36b455`，默认关，开启后不完整文件不进资料库但仍可在元数据补全中处理）；并修复无封面/无中继时封面重发死循环导致播放时 APP 卡死黑屏（同提交）；
  - 951246：修复 ID3v2.4 UTF-8 标签识别（`ba76538`）：原生标签读取缺失时用内置 ID3v2.2/2.3/2.4 解析兜底，并在扫描时强制重读标签不完整的旧记录；同步预览在读标签后过滤「跳过短音频/跳过不完整标签」会跳过的文件，不再反复显示为新增；
  - 951247：本地封面读取同样走 ID3 兜底（`73e0164`）：原生图片读取为空时解析 APIC/PIC 内嵌封面并缓存，修复标签已识别但封面仍空白；测试补合成 APIC；
  - 951248：曲库体检底部留白/命名预览恢复按钮布局/同步预览「元数据变化」统计修正（`dc1f60e`）：体检页列表底部留白 120；恢复默认格式改为右对齐紧凑按钮并与预览卡片留 18 间距；同步预览 modified 比较改用与扫描一致的 >1 秒容差，避免已同步歌曲被统计为变化；
  - 951249：整理文件结构概览支持多选筛选（`4a56c84`）：点击正常/跳过/冲突/不允许卡片扩充或缩减对应列表，跳过默认未选中；目录预览与「开始整理」只使用当前显示的行，隐藏分组不参与整理；
  - 951250：整理页信息可读性（`fe161d4`）：路径改为相对资料库根目录显示；变更行显示「当前/整理后」目录、重命名箭头和原因；目录预览两行相对路径，不再显示 emulated 全路径；
  - 951251：整理页大小写冲突与冲突处理（`99bd601`）：同一文件仅大小写不同时按正常改名（临时名两步、后续再检查目标）不再误报冲突；真正的目标已存在冲突可点行选择「覆盖目标文件」或「保留目标跳过」，并支持「覆盖全部冲突」；覆盖会删除目标文件，撤销无法恢复目标，已有确认提示；
  - 951252：修复冲突操作弹窗无响应并返回上一页（`67fcafa`）：弹窗 ListTile 误用页面 context 执行 Navigator.pop，改为 Builder 的弹窗 context。
  - 951254：设置菜单信息架构重整与多项界面重做（`1395a3b`）：
    - 一级「音乐源」改名「音乐源和服务」；「评论」从「用户界面」「播放和歌词」移除，改在音乐源分类内显示为「评论服务」；「TTML 歌词服务」也移到该分类；
    - 分类页加入分组小标题（音源/流式播放/存储/服务、外观/布局/显示、播放/歌词/输出与设备、自动缓存），删除冗余小字（流体渐变、罗马音歌词、暂停时切歌自动播放、跳过标签不完整音频、罗马音说明等）；
    - 删除「歌词对齐」「歌曲切换过渡」「每日推荐入口」「车机协议自检」「调试」；「歌词页封面动效」改到播放大屏三点菜单，改名「封面动效」，仅方形封面时显示；
    - 流体渐变背景重做：按封面采样出 3–4 个真实主色绘制流动色场，逐曲不同，修复此前几乎不可见的问题；年度回顾改为按封面调色板上色、限宽居中，并重做统计组件（大数字+单位、三栏统计、真实月度柱图高亮、年度歌手/专辑/歌曲卡、连续天数）；
    - 服务器列表合并源健康：直接显示连接信息、正常/不可达、延迟、待上报数与刷新按钮，长按菜单可进服务器信息；服务器信息页底部自适应播放条遮挡，能力标签上下间距对称；删除独立「源健康」页与入口；
    - 专辑/艺术家列表视图新增信息行：播放次数（按次数排序时，播放图标）、添加时间（按时间排序时，时钟图标）、年份、文件大小，最右喜爱状态图标；专辑列表视图偏好持久化；
    - 主页布局改为每种音乐源独立保存（按钮/货架顺序与隐藏），旧全局配置迁移为各源共用，切源自动应用；
    - 日志弹窗加宽（手机近全宽/宽屏 760）并打开即定位到最新行；「本地音乐源」改名「本地音乐」。
  - 951255：移除四个失效的上报功能并把缓存存储归位（`5c7af9d`）：删除「上报播放进度」「播放上报队列」「同步播放队列」「从服务器恢复」，连同设置入口、队列页面、两个后台服务与队列模型、各客户端的 `scrobble`/`reportPlaybackProgress`/服务器队列接口、服务器列表的「待上报」计数与能力标签；本地播放计数、Last.fm/ListenBrainz 记录、本地播放队列不受影响。设置页「音乐源和服务」里的「缓存存储」移到「缓存和下载」分类。
  - 951253：本地音乐车机封面可靠性重做（`dafb1fa`）：依据 AOSP AVRCP 源码定位——车机只从「切歌后第一帧元数据」读封面位图（手机侧 AVRCP 把位图重编码成 200×200 JPEG 经 BIP 推送，车机不会去抓 URL），本地封面异步提取导致首帧常无图、后续同 id 补图车机不认；默认模式还在元数据里塞 artUri（原生 AOSP 不抓 URI，小米 HyperOS 对本地文件 URI 会异常）。改为：本地首帧前同步提取+压缩封面（≤700ms，邻曲已预热通常即时返回）；所有本地方式都带自适应位图（≤512px/150KiB），默认「位图」不带任何 URI；本地发布走与在线一致的广播 gate（去重/节流），歌词仍逐行即时推送（与在线一致、保持实时），位图每行同一文件→AVRCP 同一图像句柄→封面不再闪烁；item 带队列序号便于 AVRCP 匹配。本地封面方式由旧 5 种改为 6 种位图优先方案（位图/小图200/位图+内容URI/位图+局域网URL/位图+全部URI/原图），旧持久化名称自动迁移。**手机通知栏封面与在线源广播路径未改。**
  - 951256：年度回顾统计项扩充 + 在线源首页冷启动快照 + 收藏图标统一爱心 + 播放大屏流畅度/顶部颜色修复（`f45d246`）：
    - 年度回顾新增 14 项真实数据统计（收听人格与峰值时段、单日最长/最专注、平均每次时长、单日循环单曲/专辑、年度单曲占比、每首平均播放、新艺术家/新歌占比、最常听新艺术家、同日艺术家组合、四项同比），无数据的页自动不出现；统计逻辑独立在 `annual_report_stats.dart`（纯计算，只读 StatsYear 与播放 journal，不改统计写入）；
    - 在线源主页新增每源一份的冷启动快照（源类型+服务器 id+账号校验），`runApp` 前读入、首帧即用快照行渲染，资料库读取完成后覆盖式换成真实数据，并在加载/刷新结束时后台重写；本地与 WebDAV 源在 951256 时不读写（951257 起也使用快照），快照损坏或换服务器/账号即静默丢弃；
    - 收藏图标统一为爱心：歌单/专辑/艺术家/歌曲列表行、横屏歌曲列表与播放器收藏按钮不再用五角星（尺寸 20/22/25 与详情页一致）；「歌曲品质」改为「歌曲品质徽标」；
    - 播放大屏三点菜单新增「流体渐变背景」开关（设置页入口保留）；
  - 951257：冷启动不再空白 + 列表爱心可点收藏 + 移除设置页流体渐变开关（`ee4d447`）：
    - 启动链路并发化：三个目录句柄、屏幕圆角/桌面小组件、系统代理、音源与设置读取同时开始；字体、媒体服务、玻璃 shader 三者并行；存储/音频权限改为首帧之后再申请，不再挡住启动窗口；
    - 首页快照扩展到本地与 WebDAV 源（此前只有在线源）：本地库同样是在 `Loader.load` 里从磁盘读取，所以首帧之前也是空白；快照里的歌曲保留 `path`，首帧即可显示、也能直接开始播放，资料库读取完成后再覆盖式更新；
    - 专辑/艺术家列表行右端的爱心现在可直接点击收藏，带轻震动反馈，不再是纯状态指示；
    - 设置「用户界面」移除流体渐变背景开关；播放大屏三点菜单里的同名开关保留。
  - 951258：详情页交叉推荐移到底部 + 播放条底部留白统一自适应 + 长列表自动显隐滚动条 + Emby 探活修复（`526699c`）：
    - 艺术家详情「相似艺人」、专辑详情「更多来自这位艺术家」移到歌曲列表之后（四个源共用该页）；
    - 新增 `contentBottomInset`/`PlayerInsetScope`：只有窄屏普通视图且当前有歌曲时才为浮动播放条补 90（减去 SafeArea 已消耗部分），无歌曲冷启动不再留下空白；约 45 个滚动页面从硬编码 130/120/110/106/100/90/80 改为「自然间距 + 自适应」，主页删掉无理由的额外 60；
    - 艺术家列表、专辑列表、所有歌曲（标题排序 1/2 除外）、歌单内歌曲新增自动显隐滚动条：1.2 秒内连续滚动 3 次 / 超过 1.5 屏 / 速度超过 1500px/s 时淡入，可拖动跳转，停手 1.5 秒淡出；桌面平台保持系统滚动条；
    - Emby `ping()` 改为免鉴权的 `/System/Info/Public`，不再先登录；`Login failed` 弹窗只对当前音源显示——修复源健康定时探活空闲 Emby 时误弹失败并把列表标成不可达。
  - 951259：歌词时间标签兼容卡拉 OK 范围后缀（`975b531`）：新增 `lib/base/utils/lrc_time.dart` 作为播放解析与时间轴编辑器共用的时间标签模式，接受 `[mm:ss]`（无小数）、`[mm:ss:xx]`、`<mm:ss.xx>`、三位分钟数，以及 `[00:12.30-1]`、`[00:12.30-00:15.20]` 这类「时间-范围后缀」写法——后缀只表示分句/结束位置，被忽略而不是当作第二个开始时间。此前 `-1` 在括号内导致整行不匹配时间标签、所有行被跳过，界面只显示「歌词解析失败」。
  - 951260：相似艺人改为横向头像行（`d6eaa61`）：把原来的 `Wrap` 文字胶囊换成一行固定宽度（78）的头像块——64 圆形封面（没有艺术家图时回退到专辑封面）+ 下方 12px 单行歌名，可横向滑动、点击进艺术家页；高度按系统字号计算。原来的胶囊每行宽度不齐、行间距像空洞，且名字越多整块越高，会把下方歌曲越推越远。
  - 951261：清理遗留品牌与隐私政策入口（`b7e43f7`）：帮助和反馈（关于页）删除「隐私政策」跳转与其文案 key；应用内不再保留任何产权方历史命名——本地广播内部标识符改为中性名，iOS 中文显示名改为「临音」并同步关于页备案条件，macOS 方法通道与 Windows 版权元数据改用新身份，仓库内一次性改名报告删除；上游版权归属仍保留在 `NOTICE`/`LICENSE` 与 README 的工程参考段落。
  - 951262：艺术家头像缺失时回退专辑封面（`d1b4be1`）：专辑详情「参与创作的艺术家」、缓存分组页、艺术家选择弹窗里，艺术家自身图片缺失或尚未加载完成时不再显示黑色音符，改为立即显示该艺术家的专辑封面（专辑页则用当前专辑封面）；图片加载完成后照常切换。
  - 951263：生动模式弹层跟随所在页面的封面色调（`5063ca0`）：页面通过 `BackdropTintScope` 发布自己的封面色调（根页面与路由页来自图层信息，播放大屏用当前歌曲封面）；歌曲三个点抽屉、歌曲信息弹窗、歌词样式等底部弹层改用该色调上色，弹层再把自己的色调借给它打开的子弹窗，不再复用「最后绘制的那一页」的全局封面色。
- 签名：`android/lain-release.jks`（沿用旧测试证书，alias `lain`），与手机已装版本一致，可直接覆盖安装。
- 方向盘长按收藏功能已整体回滚（`bd3100c`），不再出现在包里。
- `build/app/outputs/flutter-apk/app-release.apk` 是误打的全量包（约 213MB、versionCode 1），**不要分发，也不要把它当作版本基线**；可以直接删除。
- 下一次打包用 `--build-number 949264`，得到 versionCode 951264；成功后把本节的“最近一次 versionCode”和“下一次 build number”各加 1。

**版本号规则**

- versionName 来自 `pubspec.yaml` 的 `version: 1.0.0-beta1+1`，同时必须同步 `lib/base/app.dart` 的 `const String versionNumber`（设置 → 关于页显示的是这个常量）。
- versionCode 由 `--build-number` 加 ABI 偏移得到；arm64-v8a 是 `buildNumber + 2000`。
- 不带 `--build-number` 时才会使用 `pubspec.yaml` 里的 `+1` 作为 versionCode（本工程曾因此打出 versionCode=1 的包）。**发版必须显式传 `--build-number`。**
- 不要改包名，不要打 universal APK，不要发 armeabi-v7a/x86_64。

---

## 1. 需要安装的东西

| 组件 | 版本 / 要求 | 说明 |
| --- | --- | --- |
| Flutter | 3.4x（本工程用 3.47.8 验证过） | `flutter --version` 能跑即可 |
| JDK | **17**（不要用 8/11） | Gradle 9 + AGP 9 要求 ≥17 |
| Android SDK | platforms;android-37.0、build-tools 37.x、NDK、CMake | 缺什么 Gradle 会提示 |
| Gradle | 用工程自带的 wrapper（`android/gradlew`） | 不要自己装 |

`android/app/build.gradle.kts` 里写死了 `compileSdk = 37`，`minSdk`/`targetSdk` 跟随 Flutter。

---

## 2. 一次性配置

### 2.1 `JAVA_HOME`

打包前把 JDK 17 指给 Gradle（每次新开终端都要设）：

```bash
export JAVA_HOME='D:\Work\JDK17'        # Windows 示例
# macOS/Linux 例：export JAVA_HOME=$(/usr/libexec/java_home -v 17)
```

### 2.2 `android/local.properties`（不提交，每台机器自己的）

内容是 SDK 与 Flutter 路径，`flutter build` 一般会自动生成；也可手写：

```properties
sdk.dir=E:\\android-sdk
flutter.sdk=E:\\Work\\flutter
```

### 2.3 `android/key.properties`（不提交，签名用）

`app/build.gradle.kts` 里 release 用这里的签名；缺少它只能打 debug。示例：

```properties
storeFile=E:/Fun/code/lain/android/app/lain.jks
storePassword=******
keyAlias=lain
keyPassword=******
```

### 2.4 `~/.gradle/gradle.properties`（本机 Gradle 设置）

```properties
# 内存
# 8G 内存以下的机器务必压到 2G：rive_native / media_kit / CMake 三套原生构建
# 同时拉起时，-Xmx4G 或更高会把物理内存和 swap 吃满，Gradle daemon 会被
# OOM killer 干掉，报 "Gradle build daemon disappeared unexpectedly"。
org.gradle.jvmargs=-Xmx2G -XX:MaxMetaspaceSize=768m -XX:ReservedCodeCacheSize=192m

# 必须关掉并行：并行时 :jni 的 CMake 配置任务会互相抢临时文件
org.gradle.parallel=false

# 限制 worker 数，避免同时开太多原生编译进程
org.gradle.workers.max=2

# 跨盘 Kotlin 缓存会崩，关掉增量
kotlin.incremental=false
kotlin.compiler.execution.strategy=in-process

# 保持 daemon，冷启动很慢
org.gradle.daemon.idletimeout=86400000

# 国内网络：走代理（按自己的代理端口改）
systemProp.http.proxyHost=127.0.0.1
systemProp.http.proxyPort=7897
systemProp.https.proxyHost=127.0.0.1
systemProp.https.proxyPort=7897
systemProp.http.nonProxyHosts=localhost|127.*|[::1]|maven.aliyun.com|mirrors.cloud.tencent.com
```

---

## 3. 打包命令

### 3.1 首次 / 换了依赖后

```bash
flutter pub get
```

> Windows 上 `pub get` 如果报 **“Building with plugins requires symlink support / 请启用开发者模式”**：
> 打开「设置 → 隐私和安全性 → 开发者选项 → 开发者模式」。启用一次即可。

依赖没变化、只是重新打包时，用 `--no-pub` 跳过这一步更快。

### 3.2 打 arm64 包（唯一发布方式）

```bash
export JAVA_HOME='D:\Work\JDK17'
flutter build apk --release \
  --target-platform android-arm64 \
  --split-per-abi \
  --no-pub \
  --build-number 944105
```

产物固定为：

```text
build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk
```

> Gradle 已经按 `lain-` 命名输出；`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`
> 是 Flutter 工具按模块名额外复制的一份，可以忽略或删除。分发时使用 `lain-` 文件。

预期版本：versionName `1.0.0-beta1`，versionCode `946105`。打包后必须核对：

```bash
AAPT=/e/android-sdk/build-tools/37.0.0/aapt.exe
"$AAPT" dump badging build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk | head -1
```

> **不要省略 `--target-platform android-arm64 --split-per-abi`，也不要省略 `--build-number`。**
> 省略它们会产出 `app-release.apk` 全量包，versionCode 变成 pubspec 的 `+1`（曾出现 versionCode=1、约 213MB 的包），既不是发布产物，也会导致覆盖安装失败。

### 3.3 版本号（versionCode）怎么算

`android/app/build.gradle.kts` 用 `flutter.versionCode`，它来自 `pubspec.yaml` 的 `version: 1.0.0-beta1+1` 里的 `+1`，
但**打包时用 `--build-number` 覆盖**。`1.0.0-beta1` 是显示给用户的 versionName，和不带后缀的 build number 是两件事。
按 ABI 加偏移（Flutter 的分包逻辑）：

| ABI | versionCode |
| --- | --- |
| arm64-v8a | `buildNumber + 2000` |
| armeabi-v7a | `buildNumber + 1000` |
| x86_64 | `buildNumber + 4000` |
| 通用（不 split） | `buildNumber` |

**每打一个新包，`--build-number` 一定要比上一版大**，否则手机上“覆盖安装”会失败。

### 3.4 其它 ABI（只用于本地调试，不发布）

本项目只发布 arm64-v8a。需要给旧 32 位设备临时调试时：

```bash
flutter build apk --release --target-platform android-arm --split-per-abi --no-pub --build-number <下一个 build number>
```

不要打 universal（不带 `--split-per-abi`）的包：它会产出 `app-release.apk`，versionCode 取 pubspec 的 `+1`，既不是发布产物，也容易造成覆盖安装失败。

### 3.5 发版检查清单

1. 确认在 `main`，工作区干净。
2. `flutter analyze lib`，必须 0 error。
3. 用 3.2 节的命令，`--build-number` 取第 0 节的“下一次 build number”。
4. 用 aapt 核对 versionName/versionCode；versionCode 必须大于设备上已安装的版本。
5. 产物就留在 `build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk`，不要拷到工程根目录；需要分发时再自行拷出。
6. 把第 0 节的“最近一次 versionCode”和“下一次 build number”各加 1，再提交。

如果设备连接了电脑，可以先查已安装版本：

```bash
adb shell dumpsys package com.meidlinger.lain | grep -E "versionCode|versionName"
```

versionCode 必须严格递增。如果设备上曾装过更高 versionCode 的包（例如历史误出的 946088/946100），下一次构建要大于那个数。

---

## 4. 改了代码后要注意的生成步骤

### 4.1 改了数据库表（`lib/base/data/database.dart`）

```bash
dart run build_runner build
```

会重新生成 `database.g.dart`。改表结构时必须同时把 `schemaVersion` 加 1，并在 `onUpgrade` 里写迁移。

### 4.2 改了 `lib/l10n/*.arb`

```bash
flutter gen-l10n
```

会更新 `lib/l10n/generated/` 下的文件。**en 和 zh 两个 arb 都要加同一个 key**，只加一边会导致另一边回退成英文。

### 4.3 改了 `pubspec.yaml` 的版本

`version: 1.0.0-beta1+1` 中的 `1.0.0-beta1` 是显示给用户的版本名，`+1` 不用于正式打包（用 `--build-number`）。

改版本名时**必须同时改两处**，否则关于页和安装包会不一致：

1. `pubspec.yaml` 的 `version:`
2. `lib/base/app.dart` 的 `const String versionNumber = ...`

然后重新打包；Android 的 versionName 会用 pubspec 的值，关于页用 `versionNumber`。

---

## 5. 检查与测试

```bash
flutter analyze lib
flutter test
```

> 已知：`test/play_queue_logic_test.dart` 里有 8 个用例在测试环境就失败（`MyAudioMetadata` 构造需要非空 path），
> 与本工程打包无关，其余用例应全绿。

---

## 6. 常见问题

### 6.1 `:jni:configureCMakeRelWithDebInfo[...]` 报 “文件正被另一个程序使用 / 另一个程序正在使用此文件”

C++ 元数据生成会在 `build/jni/...` 写一个 timing 文件，**杀毒软件（360、Defender 等）扫描新文件时会短暂独占它**。

处理顺序：

1. 关掉/停用实时扫描（最简单）。
2. 还不行就停掉 Gradle daemon 再试：`cd android && ./gradlew --stop`。
3. 若杀毒软件没法关，可临时把 `jni` 模块的中间产物挪出工程目录：在 `android/build.gradle.kts`
   末尾临时加
   ```kotlin
   subprojects {
       if (project.name == "jni") {
           project.layout.buildDirectory.set(File("E:/jni_build_1"))
       }
   }
   ```
   路径要**短且每次新建**；复用上次失败的目录或过长的 Temp 路径仍可能被扫描器锁住。
   E 盘持续被锁时可换系统盘的短目录（例如 `C:/jb8`），实测可以绕开扫描器对 E 盘的占用。
   打包成功后删掉这段临时补丁，APK 输出路径不变。

> `:jni` 这个模块不是本工程加的，它来自 `path_provider` → `path_provider_android` → `jni` 这条
> 普通插件依赖链，和 USB/DAC 分支无关，任何分支打包都会有。

### 6.2 Gradle 报 `Gradle requires JVM 17 or later ... currently JVM 8`

没设 `JAVA_HOME`。见 2.1。

### 6.3 `pub get` / 构建提示 symlink / 开发者模式

Windows 打开开发者模式（见 3.1）。临时应急可用 `--no-pub`（前提是 `.dart_tool/package_config.json` 已存在）。

### 6.4 下载依赖超时

配好 2.4 的代理；Gradle 发行版可用腾讯镜像（`android/gradle/wrapper/gradle-wrapper.properties` 里已设置）。

### 6.5 `compileSdk = 37` 提示需要 android-37.0

**这一项现在已经是工程里的固定配置，不要删。** `android/app/build.gradle.kts` 的 `android {}` 里有：

```kotlin
compileSdk = 37
compileSdkMinor = 0
```

原因：Android SDK 把 platform 37 装成了目录 `android-37.0`，`package.xml` 里写的是
`<api-level>37.0</api-level>`，而 AGP 9.0.1 按 `android-37` 这个 hash string 去查找，找不到就报：

```
Failed to find target with hash string 'android-37' in: <sdk>
```

`compileSdkMinor = 0` 让 AGP 按 `android-37.0`（即 37 + minor 0）解析，问题消失。
手动把平台目录改名成 `android-37` 是**没用的**：AGP 会重新下载一份 `android-37.0` 覆盖回去。

### 6.6 打包很慢

- 不要删 `build/`：增量构建快很多。
- 日常只打 `--target-platform android-arm64 --split-per-abi`。
- 保持 Gradle daemon 常驻（2.4 里的 `idletimeout`）。

### 6.7 `Gradle build daemon disappeared unexpectedly`

不是代码问题，是**内存被吃爆**：rive_native、media_kit、jni 三套原生构建会同时拉起
CMake / Kotlin / R8 进程，8G 内存 + 4G swap 很容易打满。按 2.4 把
`org.gradle.jvmargs` 降到 `-Xmx2G`、`org.gradle.workers.max=2`。

还要确认**工程自带的** `android/gradle.properties` 里的 `org.gradle.jvmargs` 也压下来了——
它的优先级高于 `~/.gradle/gradle.properties`，只改全局是不生效的。

彻底恢复的办法：`cd android && ./gradlew --stop`，然后重试。若之前有被中断的
`flutter build` 残留（`dartvm` / `dartaotruntime` 进程 PPID 变成 1，各占 1GB 以上），也一并清掉。

### 6.8 `No key with alias '...' found in keystore`

`android/key.properties` 里的 `keyAlias` 必须和 jks 文件里**实际生成的别名一致**。
改名后容易只改了 `key.properties` 而忘了 jks 里还是旧别名。用下面的命令查实际别名：

```bash
keytool -list -keystore android/<your>.jks -storepass <pass>
```

对不上就重新生成（旧包也就签不了名了，所以正式发布前务必确认 alias）:

---

## 7. 提交到仓库的边界

**可以提交**：`android/build.gradle.kts`、`android/app/build.gradle.kts`、`android/gradle.properties`、`android/gradle/wrapper/*`、`pubspec.yaml`/`pubspec.lock`、`lib/`、图标资源等。

**不要提交**（已在 `.gitignore`）：
- `android/key.properties`（签名密码）
- `android/local.properties`（本机 SDK/Flutter 路径）
- `build/`、`.dart_tool/`（构建产物）
