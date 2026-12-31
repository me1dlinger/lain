# 打包指南（Android）

本文档描述把本工程打成可安装 ARM64 Android APK 所需的环境、签名与命令，以及由 GitHub Actions 完成远程打包的方式。发布记录与历史版本见 [docs/releases.md](./docs/releases.md)。

---

## 0. 版本号在哪里

`release.json` 是版本号的唯一来源，BUILDING 不再保存具体数字：

```json
{
  "versionName": "1.0.0-beta1",
  "nextBuildNumber": 949325,
  "lastVersionCode": 951324
}
```

| 字段 | 含义 |
| --- | --- |
| `versionName` | 显示给用户的版本名；同时需与 `lib/base/app.dart` 的 `versionNumber` 保持一致 |
| `nextBuildNumber` | 下一次打包使用的 Gradle build number |
| `lastVersionCode` | 最近一次发布的 arm64-v8a versionCode，仅用于对照 |

versionCode 由 build number 加 ABI 偏移得到（Flutter 的分包规则）：

| ABI | versionCode |
| --- | --- |
| arm64-v8a | `buildNumber + 2000` |
| armeabi-v7a | `buildNumber + 1000` |
| x86_64 | `buildNumber + 4000` |
| universal（不 split） | `buildNumber` |

每发一版，`nextBuildNumber` 加 1，并同步 `versionName` 与 `lastVersionCode`。历史版本号、提交与改动放在 git tag、GitHub Release 与 `docs/releases.md`，不写回本文档。

**升级安装的前提**：包名 `com.meidlinger.lain` 不变、签名密钥不变、versionCode 严格递增。三者都满足时，新包可以直接覆盖手机上的旧版本，不需要卸载。

---

## 1. 环境要求

| 组件 | 版本 / 要求 |
| --- | --- |
| Flutter | 3.47.8（stable） |
| JDK | 17，Gradle 9 与 AGP 9 要求 ≥ 17 |
| Android SDK | platform `android-37.0`、build-tools `37.0.0`、NDK（版本取 `flutter.ndkVersion`）、CMake |
| Gradle | 使用工程自带的 wrapper，不要另装 |

`android/app/build.gradle.kts` 固定 `compileSdk = 37` 与 `compileSdkMinor = 0`。

`android/app/build.gradle.kts` 通过 `externalNativeBuild.cmake` 编译 `android/app/src/main/cpp/usbdac`（tsrossa USB 音频引擎 + 随仓库提供的 libusb 1.0.30 源码），产物为 `liblainusb.so`。构建不联网下载依赖；libusb 采用 LGPL-2.1，tsrossa 引擎采用 Apache-2.0，许可证见 `usbdac/LICENSE.tsrossa` 与 `usbdac/libusb/COPYING`。SDK 把 platform 37 安装为 `android-37.0` 目录，`compileSdkMinor` 让 AGP 按 `android-37.0` 解析；不要手动把目录改名为 `android-37`。

---

## 2. 本机一次性配置

所有本机文件都不提交。

### 2.1 `JAVA_HOME`

```bash
export JAVA_HOME=/path/to/jdk17
```

### 2.2 `android/local.properties`

由 `flutter build` 自动生成；手写时只需两行：

```properties
sdk.dir=/path/to/android-sdk
flutter.sdk=/path/to/flutter
```

### 2.3 `android/key.properties`

release 构建从该文件读取签名。缺少它只能打 debug 包。

```properties
storeFile=/path/to/android/lain-release.jks
storePassword=******
keyAlias=lain
keyPassword=******
```

`android/lain-release.jks` 是手机已安装版本使用的证书（SHA-256 `b2ec669370090361d773570867e2eaeeb2950800a4277de04a1ff0b792157eac`）。替换密钥会导致已安装版本无法覆盖升级。

### 2.4 Gradle 内存（低内存机器）

在 `~/.gradle/gradle.properties` 或工程的 `android/gradle.properties` 里限制构建内存：

```properties
org.gradle.jvmargs=-Xmx2G -XX:MaxMetaspaceSize=768m -XX:ReservedCodeCacheSize=192m
org.gradle.workers.max=2
```

原生模块同时编译时容易把内存吃满，表现为 `Gradle build daemon disappeared unexpectedly`。出现时先 `cd android && ./gradlew --stop`，再重试。

---

## 3. 本机打包

### 3.1 安装依赖

```bash
flutter pub get
```

依赖未变化、只是重新打包时，加 `--no-pub` 跳过这一步。

### 3.2 只打 arm64（日常发布）

```bash
flutter build apk --release \
  --target-platform android-arm64 \
  --split-per-abi \
  --no-pub \
  --build-number 949264
```

产物：

```text
build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk
```

Gradle 已把输出重命名为 `lain-*`，`app-*.apk` 是 Flutter 工具额外复制的一份，分发时使用 `lain-` 文件。

### 3.3 打多个架构（需要时）

```bash
flutter build apk --release \
  --split-per-abi \
  --target-platform android-arm,android-arm64,android-x64 \
  --no-pub \
  --build-number 949264
```

一次产出 arm64-v8a、armeabi-v7a、x86_64 三个 APK，版本号按 0 节的偏移表计算。绝大多数手机安装 arm64-v8a 即可，GitHub Actions 默认也只打 arm64，需要其它架构时再打开 `all_abis` 选项。

不要打 universal 包：体积大、且 versionCode 取 `pubspec.yaml` 的 `+1`，会破坏覆盖安装。

### 3.4 核对产物

```bash
AAPT=$(ls "$ANDROID_SDK_ROOT"/build-tools/*/aapt2 | sort -V | tail -1)
"$AAPT" dump badging build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk | head -1
sha256sum build/app/outputs/flutter-apk/lain-arm64-v8a-release.apk
```

设备连接时也可以直接查看已安装版本：

```bash
adb shell dumpsys package com.meidlinger.lain | grep -E "versionCode|versionName"
```

---

## 4. 用 GitHub Actions 打包

工作流：`.github/workflows/android-release.yml`。在仓库的 Actions 页面手动触发，参数都可留空，构建完成后在 Actions 运行页或 Releases 页直接下载 APK。默认只打 arm64-v8a，保持产物清爽。

| 输入 | 说明 |
| --- | --- |
| `version_name` | 显示版本名，留空取 `release.json` |
| `version_code` | 直接指定 arm64-v8a 的 versionCode，留空按 `release.json` |
| `build_number` | 直接指定 Gradle build number，优先于 `version_code` |
| `bump_release_json` | 构建成功后把下一个 build number 提交回 `release.json` |
| `all_abis` | 打开后额外打进 armeabi-v7a 与 x86_64，默认关闭 |

工作流会：

1. 用 JDK 17 与 Flutter 3.47.8 构建；
2. 默认打出 arm64-v8a 的 release APK，打开 `all_abis` 时同时打出 armeabi-v7a、x86_64；
3. 校验版本号并生成 `SHA256SUMS.txt`；
4. 创建以 `v<versionName>-b<buildNumber>` 为 tag 的 GitHub Release，附带构建出的 APK 与校验和；
5. 可选地把 `nextBuildNumber` 加 1 提交回主分支。

### 4.1 首次使用前配置 Secrets

仓库 Settings → Secrets and variables → Actions → New repository secret：

| Secret | 值 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 android/lain-release.jks` 的输出 |
| `ANDROID_KEYSTORE_PASSWORD` | 证书库密码 |
| `ANDROID_KEY_PASSWORD` | 证书密码 |
| `ANDROID_KEY_ALIAS` | `lain` |

工作流用这些值在临时环境还原 `android/lain-release.jks` 与 `android/key.properties`，构建完成后即丢弃，不会写入仓库。

因为签名与包名与手机已安装版本一致，从 Release 下载的 arm64 APK 可以直接覆盖升级，不需要卸载。

---

## 5. 改代码后的生成步骤

### 5.1 数据库表（`lib/base/data/database.dart`）

```bash
dart run build_runner build
```

重新生成 `database.g.dart`。改表结构时必须同时把 `schemaVersion` 加 1，并在 `onUpgrade` 写迁移。

### 5.2 本地化（`lib/l10n/*.arb`）

```bash
flutter gen-l10n
```

`app_en.arb` 与 `app_zh.arb` 必须加同一个 key。

### 5.3 版本名

改 `release.json` 的 `versionName` 时，同步改 `lib/base/app.dart` 的 `const String versionNumber`，否则关于页与安装包显示不一致。

---

## 6. 检查与测试

```bash
flutter analyze lib
flutter test
```

`flutter analyze` 必须 0 error。测试基线以当前分支为准。

---

## 7. 提交边界

**可以提交**：`lib/`、`android/*.gradle.kts`、`android/gradle.properties`、`android/gradle/wrapper/*`、`pubspec.yaml`、`pubspec.lock`、资源、`release.json`、`.github/workflows/`。

**不要提交**：

- `android/key.properties`（签名密码）
- `android/local.properties`（本机 SDK 与 Flutter 路径）
- `android/lain-release.jks`（签名证书）
- `build/`、`.dart_tool/`
- `test/music/`（本地测试音频）

> AI生成
