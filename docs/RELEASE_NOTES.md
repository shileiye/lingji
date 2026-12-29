# 聆记 {{TAG}}

把会议，听成文字。**v0.1.0 是纯 Flutter 原生重写版本**：通过 `dart:ffi` 直接调用 Rust 编译的 tinyasr / tinylid 原生核心与自研原生音频通道，彻底移除了 WebView / WebAssembly 壳。默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；音频与文字只留在本机。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `lingji.exe`。内置原生 `lingji_core.dll` 与中文模型，无需 WebView2、无需额外运行时。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（允许「安装未知来源应用」），内嵌 arm64-v8a / armeabi-v7a 原生库；首次录音授予麦克风权限。 |

## 本版内容

- **原生 FFI 推理**：Dart 后台 isolate → Rust 原生核心（tinyasr v10 + Silero VAD + tinypar），按 CPU 性能核设置多线程，UI 保持 60 fps。
- **自研原生音频通道**：Windows WinMM（waveIn/waveOut）、Android AudioRecord/MediaPlayer，直接输出 16 kHz mono float PCM；支持 seek、倍速、实时电平与波形定位。
- **歌词同步为主 + 段落纪要切换**：逐行大字高亮与词级高亮、当前句居中滚动、点击文字/时间戳跳转、滚动歌词定位音频、录音中回看与「回到实时」。
- **自动语种识别（tinylid）**：录音中 1/2/5/10/20 秒判定；检测到其他语种时后台切换模型并重排已录音频，界面不阻塞。
- **模型库**：默认内置中文（简/繁），其余 37 个 INT4 模型在线多镜像下载、本地缓存、热加载，支持手动选择模型与语言变体。
- **导出文档**：DOCX / Markdown / TXT，含会议标题、时间、时长、语种、模型元信息与可开关的逐行时间戳。
- **导出嵌入歌词的 MP3**：原始录音由内置 libmp3lame 编码为 MP3，写入 ID3v2.4 `SYLT`（逐行毫秒级同步歌词）+ `USLT`（全文静态歌词），支持同步歌词的播放器可逐行滚动。
- **导入音视频与会议历史**：symphonia 解码 mp3/wav/m4a/flac/ogg/aac；文字与音频保存在应用私有目录，刷新/重启可回听。

## 说明

- 全仓按 **GPL-3.0-or-later** 授权（与 tinyasr 一致），见 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`；完整源码随仓库公开，满足 GPL 分发义务。
- 依赖组件：tinyasr（GPL-3.0-or-later）、libmp3lame 3.100（LGPL-2.1）、symphonia（MIT）、Noto Sans/Serif SC（OFL 1.1）。
- macOS / iOS 的原生工程与 Swift 音频通道代码已随仓库提供，Rust 核心与 macOS 工程纳入 CI 编译检查；因缺少 Apple 签名环境，{{TAG}} 不发布 Apple 安装包。
- Android APK 由 CI 使用自动生成的发布密钥签名，长期升级请配置固定签名密钥。
