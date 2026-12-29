# 聆记 · 把会议听成文字（v0.3.1 原生版）

基于 [tinyasr](https://github.com/dkaraush/tinyasr) INT4 端侧语音模型的 **Flutter 原生会议转写应用**：通过 `dart:ffi` 直接调用 Rust 编译的原生核心（tinyasr + tinylid + libmp3lame + symphonia），配合各平台自研轻量音频通道，**不使用 WebView / WebAssembly**。

默认内置中文模型，录音时实时出字；回放时文字像歌词一样逐词高亮、自动居中滚动；点击文字或上下滚动歌词，音频跳到对应位置；说话约 1 秒后由 tinylid 自动判断语种，按需下载并热加载对应模型，后台重排已录音频。支持导出 DOCX / Markdown / TXT 与**内嵌同步歌词的 MP3**。所有识别在本机完成，音频与文字不会上传。

![歌词同步](docs/screenshots/lyrics.png)

| 录音与歌词分行 | 模型库 | 自动识别英语并热切换 |
|---|---|---|
| ![录音](docs/screenshots/recording.png) | ![模型库](docs/screenshots/library.png) | ![自动英语](docs/screenshots/auto_english.png) |

> 以上截图来自 v0.0.1（Web 版）；v0.1.0 沿用暖纸色 / 松绿 / 朱红主题，并新增「歌词 / 纪要」视图切换与导出弹窗，界面结构见 `docs/ux-research.md`、`docs/redesign-v0.1.0.md` 与 `app/test/goldens/`。

## 核心功能

- **原生 FFI 推理**：Dart 后台 isolate → `native/lingji_core` Rust 静态/动态库（tinyasr v10 + Silero VAD + tinypar）。按平台 CPU 性能核设置 `tinyasr_set_threads`，流式 40 ms 分片，UI isolate 只处理绘制与状态。
- **自研原生音频通道**：Windows WinMM（waveIn/waveOut）、Android AudioRecord/MediaPlayer、Apple AVAudioEngine/AVAudioPlayer（代码就绪）；直出 16 kHz mono float PCM，支持 seek、1.0×–2.0× 倍速、实时电平与波形定位。录音过程中持续刷新 WAV 头并按真实 PCM 长度校验时长；支持暂停/继续录音、开始录制即保存会议并增量落盘音频与文稿，以及随时续录中断或已结束的会议，避免碎片化。Android 端使用麦克风类型前台服务 + 部分唤醒锁，锁屏、息屏时持续录音转写；录音文件写入失败会自动回退到应用私有目录。
- **应用内在线升级**：按真实 `BuildConfig.VERSION_NAME` 与 GitHub 最新 Release 比较（同版本不误报），展示完整更新说明；下载前并发测速多条国内加速线路（GH-Proxy.org / HK-GH-Proxy / GHProxy.net / GH-Proxy / GHFast / wget.la / GH-Monlor / Moeyy / GHProxy CI / GitHub 官方）及自定义线路；可选「自动 · 最快线路」或自行选择任一线路，也支持添加/保存/删除自定义加速线路（镜像前缀、`{url}` 模板或完整 APK 直链），所选线路失败自动回退，APK 下载目录与 FileProvider 兼容并自动回退，完成后调用系统安装器升级。Android 发布 APK 从 v0.2.0 起使用固定签名，后续版本可直接覆盖安装。
- **歌词同步为主 + 段落纪要切换**：逐词高亮、当前句居中滚动、点击文字/时间戳跳转、滚动歌词定位音频、录音中回看与「回到实时」；一键切到带时间戳的会议文档视图。
- **自动语种识别 + 热切换**：tinylid 在 1/2/5/10/20 秒语音处判定；命中其他语种时后台下载（若未缓存）、热加载目标模型并重排已录音频，顶部提示且录音不中断。
- **模型库**：默认内置中文（`zh.tzf`，简体/繁体）与运行时；其余 37 个 INT4 模型在线多镜像下载、本地缓存、热加载，可手动选择模型与语言变体。
- **导入音视频与内嵌歌词**：symphonia 容错解码 mp3 / wav / m4a / aac / flac / ogg 为 16 kHz mono PCM，自动判语种并全文转写；导入带 ID3v2 歌词的 MP3 时可选择「直接导入内嵌歌词」（SYLT 同步歌词 / USLT 全文 / LRC 时间戳）或「重新识别语音中的文本」，主控条可随时重新识别当前会议语音文本。
- **导出文档**：DOCX（纯 Dart OOXML ZIP）/ Markdown / TXT，含会议标题、时间、时长、语种、模型元信息与可开关的逐行时间戳；可选「自选保存路径」或「默认导出目录」。
- **导出嵌入歌词的 MP3**：原始录音由 libmp3lame 编码为 MP3，写入 ID3v2.4 `SYLT`（逐行毫秒级同步歌词）+ `USLT`（全文歌词）；支持同步歌词的播放器可逐行滚动，同样支持可选保存路径与中文错误诊断。
- **会议历史与全部会议**：文字与 WAV 音频保存在应用私有目录，开始录制即同步落盘，录制中串行原子增量写入；修复首次安装时历史列表为不可变空列表导致保存静默失败的问题，保存异常会明确提示；侧边栏「全部会议」提供完整会议列表与搜索，重启后可回听、续录、重命名、删除。
- **在线更新体验**：顶部「检查更新」按钮立即反馈“正在检查更新…”，网络请求独立超时（4 秒/线路），失败会明确提示并保留上次发现的版本，不再长时间无响应或误报已是最新。

## 发行版下载（v0.3.1）

GitHub Releases：<https://github.com/shileiye/lingji/releases/tag/v0.3.1>

| 平台 | 产物 | 说明 |
|---|---|---|
| Windows x64 | `lingji-v0.3.1-windows-x64.zip` | 解压运行 `lingji.exe`，内置 `lingji_core.dll` 与中文模型，无需 WebView2 |
| Android 7.0+ | `lingji-v0.3.1-android.apk` | 直接安装，内嵌 arm64-v8a / armeabi-v7a 原生库；修复会议首次保存失败与更新检查反馈；含锁屏录音、续录、导出路径修复、MP3 内嵌歌词导入 |

历史版本：[v0.3.0](https://github.com/shileiye/lingji/releases/tag/v0.3.0)、[v0.2.3](https://github.com/shileiye/lingji/releases/tag/v0.2.3)、[v0.2.2](https://github.com/shileiye/lingji/releases/tag/v0.2.2)、[v0.2.1](https://github.com/shileiye/lingji/releases/tag/v0.2.1)、[v0.2.0](https://github.com/shileiye/lingji/releases/tag/v0.2.0)、[v0.1.1](https://github.com/shileiye/lingji/releases/tag/v0.1.1)、[v0.1.0](https://github.com/shileiye/lingji/releases/tag/v0.1.0)、[v0.0.1（Web/WASM 版）](https://github.com/shileiye/lingji/releases/tag/v0.0.1) 仍保留在 Releases 与 tag 中。

## 从源码构建

环境：Flutter 3.50.4 / Dart 3.14.4、Rust 1.85+（含对应平台 target）、Windows 需 Visual Studio C++ 生成工具、Android 需 JDK 17 + Android SDK/NDK 27。

```bash
# 1) 编译 Rust 原生核心
cd native/lingji_core
cargo build --release --target x86_64-pc-windows-msvc   # Windows
# 或 cargo build --release --target aarch64-linux-android  # Android（需设置 CC/AR 指向 NDK clang）

# 2) Windows 原生构建（CMake 会自动把 lingji_core.dll 复制到可执行文件目录）
cd ../../app
flutter pub get
flutter analyze
flutter test                   # 67 项测试，含真实 FFI / 导出 / UI / 在线升级 / 录制续录 / 歌词导入 / 历史持久化
flutter build windows --release

# 3) Android 原生构建（先把 liblingji_core.so 放入 jniLibs/<abi>/）
flutter build apk --release
```

本机 FFI 集成测试使用 `LINGJI_CORE_DLL` 指向编译出的 `lingji_core.dll`，直接加载中文字模型跑真实识别与 MP3 编码；CI 仅在 Windows 与 Android 两个 runner 上编译并测试对应产物（已关闭 macOS 验证）。

## 架构

```
Flutter UI (60 fps isolate)
  │ ChangeNotifier / ValueListenable   AppShell · LyricsView · TranscriptView · ControlDock · ModelLibrary
  │ MeetingController  (转写状态、歌词分行、活跃词、历史、导出)
  ├── MethodChannel("lingji/audio") ──▶ 原生音频通道（WinMM / AudioRecord / AVAudioEngine）
  │      PCM16 40 ms ──▶ Float32List
  └── NativeEngine (独立 Dart isolate)
         │ dart:ffi
         ▼
  liblingji_core (Rust cdylib/staticlib)
    ├─ tinyasr v10  (GPL-3.0, 零依赖 Rust)  : tinyasr_session_* / tinyasr_file_* / tinylid_detect
    ├─ symphonia    (MIT)                   : mp3/wav/m4a/flac/ogg → 16 kHz mono PCM
    └─ libmp3lame   (LGPL-2.1)              : WAV → MP3
```

- `app/lib/ffi/`：C ABI 绑定、后台 isolate、事件流。
- `app/lib/audio/audio_service.dart`：统一音频抽象。
- `app/lib/services/`：`native_engine_bridge.dart`（实现 `EngineBridge`）、`model_manager.dart`（内置模型解压 + 多镜像下载缓存）、`export_service.dart`（DOCX/MD/TXT + ID3v2.4 SYLT/USLT）。
- `app/windows/runner/audio_channel.cpp`：WinMM 采集/播放、系统文件选择框。
- `app/android/app/src/main/kotlin/.../AudioChannel.kt`：AudioRecord/MediaPlayer、SAF 文件选择/保存。
- `app/apple/AudioChannel.swift`：macOS/iOS AVAudioEngine/AVAudioPlayer 实现（代码就绪，未进 v0.1.0 发行包）。

设计依据与决策见 [docs/ux-research.md](docs/ux-research.md)、[docs/redesign-v0.1.0.md](docs/redesign-v0.1.0.md)、[docs/tinyasr-analysis.md](docs/tinyasr-analysis.md)。

## 自动发布流水线

`.github/workflows/release.yml` 在推送 `v*` 标签或手动触发时执行：

1. `prepare`：解析标签版本号与 Android `versionCode`。
2. `build-windows`：编译 Rust `x86_64-pc-windows-msvc` → `flutter analyze/test/build windows --release --dart-define=LINGJI_APP_VERSION=<version>` → 打包 `lingji-<tag>-windows-x64.zip`。
3. `build-android`：交叉编译 Rust `aarch64-linux-android` + `armv7-linux-androideabi` → 放入 `jniLibs` → 从 GitHub Actions Secrets 恢复固定发布签名 → `flutter build apk --release --dart-define=LINGJI_APP_VERSION=<version>`。
4. `release`：Windows 与 Android 两者构建成功后，通过 GitHub REST API 发布非 draft Release 并上传产物；不再包含 macOS / Apple 编译验证。

## 验证情况

- `flutter analyze`：**0 问题**；`flutter test`：**67 项全部通过**，包括：
  - `native_ffi_test.dart`：真实 `lingji_core.dll` + 中文字模型 + `zh_meeting.mp3` 端到端解码、tinylid 判定（zh 96.6%）、逐词转写与 LAME MP3 编码。
  - `export_test.dart`：DOCX OOXML ZIP 结构、Markdown/TXT 时间戳开关、ID3v2.4 SYLT 毫秒时间戳与 USLT 全文、重复标签清理。
  - `ui_golden_test.dart`：歌词视图、段落纪要切换、导出弹窗、390×844 手机布局无溢出、Android 状态栏/导航栏安全区回归（golden 图见 `app/test/goldens/`）。
  - `controller_test.dart` / `widget_test.dart`：控制器状态机、自动语种切换、历史与歌词分行。
  - `recording_resilience_test.dart`：WAV 头修复与真实时长校验、录制通道协议、开始即保存与增量持久化、暂停/继续与会议续录。
  - `update_service_test.dart`：版本号比较、Release 解析、国内镜像线路构造与测速排序、更新弹窗、自选线路排序与自定义线路解析/持久化。
  - `v023_fixes_test.dart`：同版本不误报升级与新增加速线路、旧 WAV 头规范化、导出目录去重、开始录制即保存与全部会议弹窗、导出保存位置选择。
  - `v030_fixes_test.dart`：音频目录路径拼接、历史会议加载与续录、开始录制即保存、ID3v2.4 SYLT/USLT 往返与纯 USLT/LRC/异常标签解析、内嵌歌词导入与重新识别选择、取消导入、主控条重新识别与导入弹窗。
  - `v031_fixes_test.dart`：全新安装首次保存成功并持久化、更新/多会议/删除顺序、`.tmp` 断电恢复、音频状态核对、更新检查网络失败不再误报最新、顶部检查更新按钮进度与更新弹窗反馈。

## 已知限制

- v0.3.1 发布 Windows x64 与 Android；流水线已关闭 macOS 验证，macOS / iOS 代码随仓库提供但无 CI 编译验证与安装包。
- 首次启动需要把约 55 MB 内置模型/运行时写入应用私有目录，有启动进度页。
- 自动语种依赖 tinylid；识别准确率受 tinyasr 模型限制；未做说话人分离、实时翻译、云端同步。
- Android APK 从 v0.2.0 起使用固定发布密钥签名（私钥保存在本地 `signing/` 与 GitHub Actions Secrets，不随仓库公开）；v0.1.1 及更早版本是 CI 随机签名，升级到 v0.2.0 需先卸载旧版一次，之后均可直接覆盖升级。
- 国内加速线路由第三方镜像提供，可用性会随时间变化；在线升级会并发测速并支持自选线路与自定义线路，在全部线路不可用时提示重试，也可直接前往 GitHub Releases 手动下载。

## 许可与致谢

- 本项目代码：**GPL-3.0-or-later**（[LICENSE](LICENSE)），与静态链接的 tinyasr 保持一致，完整源码随仓库公开。
- 语音引擎与模型：[dkaraush/tinyasr](https://github.com/dkaraush/tinyasr)（GPL-3.0-or-later）、Silero VAD（MIT）、YODAS v3（CC BY 3.0）；MP3 编码：libmp3lame 3.100（LGPL-2.1）；音频解码：symphonia（MIT）。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 界面字体：Noto Sans SC / Noto Serif SC（SIL Open Font License 1.1）。
