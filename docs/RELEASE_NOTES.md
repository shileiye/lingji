# 聆记 {{TAG}}

把会议，听成文字。**纯 Flutter 原生 + Rust FFI** 的本地会议转写应用：`dart:ffi` 直调 tinyasr / tinylid 原生核心与自研原生音频通道，不使用 WebView / WebAssembly。默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；支持导出 DOCX / Markdown / TXT 与内嵌同步歌词的 MP3。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `lingji.exe`。内置原生 `lingji_core.dll` 与中文模型，无需 WebView2、无需额外运行时。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（允许「安装未知来源应用」），内嵌 arm64-v8a / armeabi-v7a 原生库；支持锁屏/息屏持续录音转写；内置在线升级。 |

## 本版新功能与修复（{{TAG}}）

- **流水线精简**：已关闭 macOS 验证，发布流水线仅编译 Windows x64 与 Android APK，两者成功后立即发布 GitHub Release，不再受 macOS runner 可用性影响。
- **在线升级支持自选加速线路**：更新弹窗展示全部测速线路与实测速度，可选择「自动 · 选择最快线路」，也可手动指定任一可用线路下载；所选线路失败时自动回退到其他可用线路。
- **在线升级支持自定义线路**：可输入自定义镜像前缀（如 `https://gh-proxy.org/`）、`{url}` 模板（如 `https://my.proxy/?u={url}`）或完整 APK 直链；自定义线路会持久化保存、参与测速、可被优先选择并随时删除。
- **修复 v0.2.0 Android 固定签名打包失败**：修正 PKCS12 keystore 的私钥口令与 storePassword 一致，并同步更新 GitHub Actions Secrets；{{TAG}} 起固定签名构建正常。
- 测试总数增至 34 项，新增自定义线路解析、自定义线路持久化与自选线路排序测试。

## 继承功能（自 v0.2.0）

- **修复 Android「无法创建录音文件」**：录音前自动补齐目录，写入失败时自动回退到应用私有 `files/audio/` 目录，并把实际文件路径同步给识别引擎；不再依赖外部存储权限。
- **锁屏 / 息屏持续录音转写**：`FOREGROUND_SERVICE_MICROPHONE`、`POST_NOTIFICATIONS`、`WAKE_LOCK` 权限与前台录音服务（麦克风类型）+ 部分唤醒锁，息屏后 CPU 与 Dart/FFI 转写线程持续运行，通知栏常驻显示录音状态。
- **固定 Android 发布签名**：CI 从仓库 Secrets 恢复固定 keystore 签名，今后所有版本使用同一签名，可直接覆盖升级。
  > 注意：v0.1.1 及更早版本的 APK 使用 CI 临时随机密钥签名，因此从 v0.1.1 升级到 v0.2.0 需先卸载旧版再安装；从 v0.2.0 起均可直接覆盖升级到 {{TAG}}。
- **应用内在线升级**：启动自动检测 GitHub 新版本，侧边栏与顶栏也提供「检查更新」入口；可查看完整更新说明，下载前并发测速多条国内加速线路（GH-Proxy.org / GHProxy.net / GH-Proxy / GHFast / Moeyy / GHProxy CI / GitHub 官方）及自定义线路，下载完成后调用系统安装器完成升级（需允许「安装未知来源应用」）。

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
- 发布流水线仅包含 Windows 与 Android 构建；macOS / iOS 工程与 Swift 音频通道代码随仓库提供，但不做 CI 编译验证，也不发布 Apple 安装包。
- Android APK 使用固定发布密钥签名（私钥不随仓库公开，CI 通过 Secrets 读取）。
