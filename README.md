# 简体中文 | [English](./README-en.md)

<div align="center">
  <img src="./app_icons/icon.png" width="160" alt="Lain Icon"/>

  <br />

  # 临音 (Lain)

  _"朝向过往的电波"_

</div>

临音是一款面向本地曲库与自建媒体服务的音乐播放器

目前支持的音源：

- 本地
- WebDAV
- Navidrome
- Emby
- 飞牛音乐

## 截图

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

## 功能

### 曲库与音源

- 本地、WebDAV、Navidrome、Emby、飞牛音乐
- 多服务器管理，公网与局域网地址自动选路，状态页显示连接、延迟与可用接口
- 本地增量扫描，启动、回到前台与定时检查，可跳过短音频与不完整标签
- 在线源与本地均可移出曲库，隐藏状态在同步时保留，可在设置中还原
- 同步预览列出新增、移除、元数据变化及受影响的缓存与歌单
- 全局搜索支持分类、拼音缩写、高亮、最近搜索与建议
- 歌词全文搜索覆盖本地、Emby 与缓存歌词，可从命中行直接播放
- 在线播放失败时按标题、艺术家、时长与大小回退到本地曲库
- 本地工具提供音质统计、曲库体检、元数据补全、文件整理与批量命名

### 播放

- 列表循环、随机与单曲循环
- 队列支持拖拽排序、下一首、稍后播放、整队反转与清空撤销
- 无缝播放、淡入淡出、变速保调、ReplayGain 与 A–B 循环
- 音频焦点提供独占、避让与混合模式，支持预缓存下一首
- 切换音乐源时保留各自队列、当前歌曲、进度与播放状态
- 音频输出页显示输出类型、采样率、缓冲、延迟与当前歌曲格式
- 全屏驾驶模式提供跟随主题的封面模糊背景

### 歌词

- Enhanced LRC 与 TTML 逐字歌词、翻译、按词罗马音
- 自动逐字歌词、TTML 歌词服务与时间轴编辑器
- 歌词时间标签兼容范围后缀、尖括号与多种小数位
- 歌词页平滑滚动、逐字扫光，字体大小、粗细与对齐独立设置
- 歌词分享卡可配置顶栏文字、背景效果、字号与封面大小

### 界面与主题

- 浅色、深色、粉彩三套主题
- 主界面和歌词页分别设置背景色、文字颜色、粉彩比例、封面透出、文字大小与字体粗细
- 字体粗细 500–800，每 25 一档；主界面默认 600，歌词页默认 650
- 全局沉浸模式隐藏顶部状态栏与底部系统栏，关闭后同时恢复
- 粉彩歌词页可开启流体渐变背景，颜色取自封面并带流动光带；浅色和深色不显示该选项，也不生效
- 封面阴影、模糊背景与歌词过渡首帧完整
- 播放器封面支持黑胶样式，带呼吸、视差与切歌过渡
- 播放条显示封面、进度与当前歌词，上滑打开播放队列
- 列表提供骨架占位、滚动条、A–Z 索引与专辑艺术家信息行
- 设置首页支持搜索与分组，首页布局可拖动排序
- 应用内日志查看器保留上次会话尾部，重启后可查看上次运行日志

### 歌曲广播与媒体会话

- 按音源保存布局、封面与歌词配置
- 布局支持两行或三行，每行自由组合歌词原文、翻译、歌名、艺术家与专辑，并设置分隔符
- 预览跟随当前歌曲、歌词与封面实时更新
- 默认布局沿用广播歌词开关，自定义布局包含歌词字段时自动广播歌词
- 本地源只显示布局与歌词页签，封面随媒体项携带广播尺寸位图
- 本地封面可由封面服务解析可访问地址，在线源可开关广播封面并使用服务器地址或局域网中继
- 媒体项统一携带广播尺寸封面位图与可获取封面地址
- 经典蓝牙路由使用稳定媒体项 id 与直接发布节奏，不发布浏览队列
- 智能车机从媒体会话与队列窗口读取当前歌词，窗口覆盖前后共 60 首，位置仍按完整队列显示
- 本地封面在切歌首帧前完成提取与压缩，车机首帧即可获取位图

### 缓存、下载与离线

- 自动缓存分别控制歌曲、歌单与艺术家
- 缓存与下载目录可自定义，缓存上限不限或 1、2、5、8 GB，超出按最旧顺序淘汰
- 缓存任务逐曲显示等待、缓存、暂停、完成与失败，支持单曲与全局控制
- 缓存仪表盘显示音频、封面、歌词与元数据占用、上限使用率与下载任务
- 下载可选码率，移动网络入队，连上 Wi-Fi 或启动后继续
- 流媒体可批量下载服务器原文件，自动命名并处理重名
- 下载管理保留任务队列与完成记录，支持继续、暂停与删除
- 局域网直连不转码、不读缓存
- 离线模式可使用本地曲库或当前服务器缓存，数据库不裁剪，在线服务自动停用

### 首页、统计与数据

- 首页按钮与分区按音乐源自定义顺序，冷启动先渲染上次快照
- 首页包含最近添加、最近播放、最多播放、歌单、随机播放、每日推荐、久别重逢与听歌日记
- 随机播放每次 100 首，流媒体可使用服务器随机列表
- 每日推荐每天首次生成 20 首，综合播放、收藏与偏好，历史按天保存
- 久别重逢按播放次数与离开时间挑选旧歌
- 听歌日记记录连续收听、播放比例、跳过、队列快照与结束原因，可恢复队列并显示往年同日
- 听歌报告以年度热力图、当日播放排行、年度统计和歌曲、艺人、专辑热门榜单为主，热力图自动定位当前月份，可左右滑动与点按日期，榜单可切换并展开
- 年度回顾展示总时长、年度歌手、歌曲专辑、月度节奏、连续天数、收听人格、循环记录与同比
- 音乐记忆下方提供本地专辑时间轴
- 数据与备份把设置、服务器地址、歌单收藏与统计导出为单个 JSON，恢复前保存回滚，不写入密码

### 桌面小组件

- Android 2×2 与 4×2 两种尺寸，展示封面、歌曲信息、当前歌词与播放控制
- 两种尺寸分别配置主题、粉彩比例、封面透出、封面左右位置与歌词显示
- 支持调整文字大小、字体粗细与封面大小
- 粉彩背景使用当前封面的模糊位图，可调封面透出程度
- 尺寸与内容随桌面格子缩放，与预览保持同一比例
- 提供实时预览，修改后即时刷新桌面已添加的组件

## 关于本工程

临音基于 [Sylvakru](https://github.com/AfalpHy/sylvakru) 二次开发，由 [AfalpHy](https://github.com/AfalpHy) 创建。本仓库作为独立工程维护，拥有独立的应用标识、发行渠道与发展方向，也不再自动跟随上游仓库的改动。

本工程沿用上游的 [Apache License 2.0](./LICENSE) 开源，上游版权声明保留在 [NOTICE](./NOTICE) 中，本工程的每处改动都记录在 git 历史里。

## 支持的格式

| 文件格式 | 可写元数据 | 只读元数据 |
|----------|------------|------------|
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

只读元数据受文件格式规范限制，无法写入。

## 运行与构建

按照 [Flutter 官方安装文档](https://docs.flutter.dev/install/manual) 安装 Flutter，并安装 [Android Studio](https://developer.android.com/studio) 与 Android SDK 命令行工具。

```shell
git clone git@github.com:me1dlinger/lain.git
cd lain
# 接受 SDK 许可
flutter doctor --android-licenses
# 检查开发环境
flutter doctor -v
# 调试运行
flutter run
# 发布模式运行
flutter run --release
# 构建
flutter build apk
# 按 ABI 拆分
flutter build apk --split-per-abi
# 构建 TV 版
flutter build apk --dart-define=TV=true
```

Android 侧的工具链要求与低内存机器的 Gradle 配置见 [BUILDING.md](./BUILDING.md)。
## 许可证

[Apache License 2.0](./LICENSE)。临音是基于 [AfalpHy](https://github.com/AfalpHy) 的 [Sylvakru](https://github.com/AfalpHy/sylvakru) 的二次开发工程，上游版权声明见 [NOTICE](./NOTICE)。

> AI生成
