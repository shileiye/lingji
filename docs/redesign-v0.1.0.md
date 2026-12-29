# 聆记 v0.1.0 原生重构规格（经 grill-me 逐项确认）

## 1. 已锁定的决策

| 维度 | 决策 |
|---|---|
| 实现方式 | **纯 Flutter 原生调用 Rust 原生核心**（`dart:ffi`），彻底移除 Web 引擎与 WebView 壳 |
| 平台范围 | v0.1.0 发布 **Windows x64 + Android arm64**；macOS / iOS 工程与 FFI 代码一并交付、纳入 CI 编译，但不进 v0.1.0 Release（无 Apple 签名环境） |
| 主视图 | 歌词同步滚动为主 + 一键切换段落纪要视图；两视图共享时间戳并可互相同步 |
| 文档导出 | DOCX / Markdown / TXT，含元信息（标题、日期、时长、语种、模型）与可开关时间戳 |
| 音频导出 | 原始录音重编码 MP3，**ID3v2.4 SYLT（逐行同步）+ USLT（全文静态）** 内嵌歌词 |
| 自动语种 | `tinylid` 在 1/2/5/10/20 s 判定；切换模型时后台 isolate 重排已录音频，顶部提示，UI 不阻塞 |
| 音频栈 | 自研轻量原生通道：Windows WinMM (waveIn/waveOut)、Android AudioRecord/MediaPlayer、Apple AVAudioEngine/AVAudioPlayer |
| 本地验证 | 本机安装 VS Build Tools 构建 Windows 发行包，并跑真实 FFI / 导出 / UI 测试 |
| 仓库迁移 | main 分支整体替换为原生版，保留 `v0.0.1` tag 与 Release 作为历史；打 `v0.1.0` |
| 许可证 | 根目录 LICENSE 改为 GPL-3.0-or-later，附 `THIRD_PARTY_NOTICES.md` 与 tinyasr / LAME / symphonia 声明 |

## 2. 原生核心架构

```
Dart UI (60fps isolate)
  │  MethodChannel("lingji/audio")   原生录音/播放/seek/倍速/电平
  │  EventPort / Isolate             增量事件（commit/partial/lid/progress）
  ▼
Dart FFI isolate  ──dart:ffi──▶  liblingji_core (Rust cdylib / staticlib)
                                   ├─ tinyasr (GPL-3.0, 零依赖, c-api)
                                   │    tinyasr_load / session_push / file_push
                                   │    tinylid_detect / tinylid_speech
                                   ├─ symphonia (MIT) 解码 mp3/wav/m4a/flac → 16k mono f32
                                   ├─ libmp3lame (LGPL-2.1) 编码 16k mono → MP3 128/192kbps
                                   └─ WAV 写入 / PCM 重采样
```

**线程与性能**
- 录音回调在原生线程写 WAV 并环形缓冲 16 kHz mono float；每 40 ms 推给 Rust session，FFI 调用在后台 isolate。
- `tinyasr_set_threads(m, n)`：Windows 取物理核心数上限 4；Android 读 `/sys/devices/system/cpu/cpu*/cpu_capacity` 绑大核（官方推荐的 1.5× 加速路径）；Apple 走高 QoS 线程。
- `beam=4` 全上下文重解码；实时流保持贪心解码。长音频文件走 `tinyasr_file_*` 滑动窗口（约 2–3 MiB 内存）。
- UI 侧：`const` 构造、`ListView.builder`/`CustomScrollView`、行级 `RepaintBoundary`、歌词高亮用 `AnimatedContainer` 限局部重绘、进度每秒仅广播必要精度。

## 3. 模块清单

1. `native/tinyasr` — tinyasr 官方源码（vendored，未改动逻辑，仅 Cargo.toml 增加 `cdylib` 以便本机 Dart FFI 测试）。
2. `native/lingji_core` — Rust 桥接 crate，导出 C ABI：模型加载/热切换、流式与文件识别、LID、音频解码/重采样、MP3 编码、WAV 写入。通过 `cc` crate 编译 vendored `libmp3lame`。
3. `app/windows/runner` — C++ `AudioChannel`：`waveInOpen` 采集 16 kHz PCM16 并回调 Dart；`waveOutOpen` 播放 WAV，支持 seek 与倍速（重采样缓冲）。
4. `app/android/app/src/main/kotlin` — `AudioChannel`：`AudioRecord` 采集，`MediaPlayer` 播放本地 WAV/MP3（seek、倍速 API 23+），`AudioManager` 电平。
5. `app/macos` / `app/ios` — Swift `AudioChannel`：AVAudioEngine + AVAudioPlayer；静态库链接与符号导出配置就绪（不进 v0.1.0 Release）。
6. `app/lib/ffi` — Dart FFI 绑定与 `NativeEngine`（独立 isolate）。
7. `app/lib/audio` — 统一 `AudioService` 抽象，屏蔽各端通道差异。
8. `app/lib/services` — `ModelManager`（内置中文模型 + 在线多镜像下载 + Cache 目录 + 热加载）、`ExportService`（DOCX/Markdown/TXT + MP3/ID3）、`MeetingRepository`（本地 SQLite/文件系统）。
9. `app/lib/ui` — 重设计界面：歌词同步舞台、段落纪要、历史侧栏、模型库、导出弹窗、实时语言面板。

## 4. 导出规格

### 文档（DOCX / Markdown / TXT）
- 元信息：会议标题、创建时间、时长、识别语种、使用模型、词数。
- 正文逐行输出，每行前可带 `[mm:ss]`（导出弹窗勾选）。
- DOCX 为纯 Dart 生成的 OOXML ZIP（`[Content_Types].xml`、`word/document.xml`、`_rels/.rels`、`word/_rels/document.xml.rels`、`word/styles.xml`），中文字体 Noto Sans SC，段落样式区分标题/元信息/时间戳/正文。

### MP3（ID3v2.4 SYLT + USLT）
- 音频：原始录音 WAV → LAME 编码 MP3（128 kbps，16 kHz mono，CBR）。
- ID3v2.4 帧：
  - `TIT2` 标题、`TALB`「聆记」、`TDRC` 日期、`TENC`/`TXXX:Model`、`TPE1`「聆记本地转写」；
  - `USLT`（编码 3=UTF-8，语言 `zho`/`eng`）：完整纯文本歌词；
  - `SYLT`（编码 3=UTF-8，语言按会议语种，时间格式 2=ms，内容类型 1=逐行歌词）：每行 `\r\n` + 4 字节大端毫秒时间戳，播放器可逐行同步滚动；
  - 页脚不写，pad 到 4 字节对齐；SYLT 帧标记 unsynchronisation bit 关闭（ID3v2.4 不使用）。
- 纯 Dart 写 ID3 标签，便于单元测试直接解析验证帧结构与时间戳。

## 5. CI / 发布

`.github/workflows/release.yml`（`v*` 标签与手动触发）：
- `Build Rust core`：按目标编译 `native/lingji_core` 静态库（windows-x64-msvc、aarch64-linux-android、armv7-linux-androideabi、aarch64-apple-darwin、x86_64-apple-darwin、aarch64-apple-ios）并上传产物。
- `Build Windows x64`：windows-latest + Flutter 3.50.4 + VS C++ → `flutter build windows --release`，打包 zip（含内置中文模型与运行时）。
- `Build Android arm64/armv7`：ubuntu-latest + NDK 交叉编译 Rust → `flutter build apk --release --target-platform android-arm,android-arm64`，签名打包 APK。
- `Compile-check Apple`（不发布）：macos-latest 编译 macOS `.app` 与 iOS simulator 构建，验证 Apple 工程与 FFI 符号导出。
- `Publish GitHub Release`：汇总 Win zip + Android APK + Web 说明，补全 GPL-3.0 源码声明。

## 6. 风险与已确认的边界

- Apple 端仅编译验证，未在真机运行；v0.1.0 不提供 Apple 安装包。
- Android 导出到外部目录通过系统文件选择器 SAF / 应用私有 Downloads 目录实现；部分定制 ROM 限制后台写入。
- 首次启动需拷贝约 37 MB 内置中文模型与 5 MB 运行时到应用数据目录，启动时展示进度页。
- 自动语种热切换的后台重解码期间，已确认文字会短暂保持旧结果，完成后一次性平滑替换。
