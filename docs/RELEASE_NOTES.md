# 聆记 {{TAG}}

把会议，听成文字。**纯 Flutter 原生 + Rust FFI** 的本地会议转写应用：`dart:ffi` 直调 tinyasr / tinylid 原生核心与自研原生音频通道，不使用 WebView / WebAssembly。默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；支持导出 DOCX / Markdown / TXT 与内嵌同步歌词的 MP3。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `lingji.exe`。内置原生 `lingji_core.dll` 与中文模型，无需 WebView2、无需额外运行时。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（允许「安装未知来源应用」），内嵌 arm64-v8a / armeabi-v7a 原生库；支持锁屏/息屏持续录音转写；内置在线升级。 |

## 本版新功能与修复（{{TAG}}）

- **修复 Android「无法创建录音文件」**：录音前自动补齐目录，写入失败时自动回退到应用私有 `files/audio/` 目录，并把实际文件路径同步给识别引擎；不再依赖外部存储权限。
- **锁屏 / 息屏持续录音转写**：新增 `FOREGROUND_SERVICE_MICROPHONE`、`POST_NOTIFICATIONS`、`WAKE_LOCK` 权限与前台录音服务（麦克风类型）+ 部分唤醒锁，息屏后 CPU 与 Dart/FFI 转写线程持续运行，通知栏常驻显示录音状态；首次录音同时申请麦克风与通知权限。
- **固定 Android 发布签名**：CI 改用仓库 Secrets 中的固定 keystore 签名，今后所有版本使用同一签名，可直接覆盖升级。
  > 注意：v0.1.1 及更早版本的 APK 使用 CI 临时随机密钥签名，因此从 v0.1.1 升级到 {{TAG}} 需先卸载旧版再安装；从 {{TAG}} 起均可直接覆盖升级。
- **应用内在线升级**：启动自动检测 GitHub 新版本，侧边栏与顶栏也提供「检查更新」入口；可查看完整更新说明，点击「立即更新」后并发测速多条国内加速线路（GH-Proxy.org / GHProxy.net / GH-Proxy / GHFast / Moeyy / GHProxy CI / GitHub 官方），自动选用最快且可用的线路下载，失败自动切换备用线路，下载完成后调用系统安装器完成升级（需允许「安装未知来源应用」）。
- 测试总数增至 31 项，新增版本比较、Release 解析、线路排序与更新弹窗测试。

## 主要功能

- **原生 FFI 推理**：Dart 后台 isolate → Rust 原生核心（tinyasr v10 + Silero VAD + tinypar），按 CPU 性能核设置多线程。
- **自研原生音频通道**：Windows WinMM、Android AudioRecord/MediaPlayer（Apple 代码就绪），16 kHz mono float PCM，支持 seek、倍速、实时电平与波形定位。
- **歌词同步为主 + 段落纪要切换**：逐词高亮、当前句居中滚动、点击文字/时间戳跳转、滚动歌词定位音频、录音中回看与「回到实时」。
- **自动语种识别（tinylid）**：录音中 1/2/5/10/20 秒判定；检测到其他语种时后台切换模型并重排已录音频，界面不阻塞。
- **模型库**：默认内置中文（简/繁），其余 37 个 INT4 模型在线多镜像下载、本地缓存、热加载。
- **导出文档**：DOCX / Markdown / TXT，含元信息与可开关的逐行时间戳。
- **导出嵌入歌词的 MP3**：libmp3lame 编码，写入 ID3v2.4 `SYLT`（逐行毫秒同步歌词）+ `USLT`（全文歌词）。
- **导入音视频与会议历史**：symphonia 解码 mp3/wav/m4a/flac/ogg/aac；文字与音频保存在应用私有目录。

## 说明

- 全仓按 **GPL-3.0-or-later** 授权（与 tinyasr 一致），见 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`。
- 依赖组件：tinyasr（GPL-3.0-or-later）、libmp3lame 3.100（LGPL-2.1）、symphonia（MIT）、Noto Sans/Serif SC（OFL 1.1）。
- macOS / iOS 工程与 Swift 音频通道代码已随仓库提供，Rust 核心与 macOS 工程纳入 CI 编译检查；因缺少 Apple 签名环境，{{TAG}} 不发布 Apple 安装包。
- Android APK 使用固定发布密钥签名（私钥不随仓库公开，CI 通过 Secrets 读取）。
