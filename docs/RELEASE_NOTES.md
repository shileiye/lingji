# 聆记 {{TAG}}

把会议，听成文字。**纯 Flutter 原生 + Rust FFI** 的本地会议转写应用：`dart:ffi` 直调 tinyasr / tinylid 原生核心与自研原生音频通道，不使用 WebView / WebAssembly。默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；支持导出 DOCX / Markdown / TXT 与内嵌同步歌词的 MP3。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `lingji.exe`。内置原生 `lingji_core.dll` 与中文模型，无需 WebView2、无需额外运行时。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（允许「安装未知来源应用」），内嵌 arm64-v8a / armeabi-v7a 原生库；首次录音时弹出麦克风权限请求。 |

## 本版修复（{{TAG}}）

- **Android 录音报错 `PlatformException(RECORD, cannot startAudioRecord)`**：此前只在 Manifest 声明了 `RECORD_AUDIO`，未在运行时申请权限。现在首次点击录音会弹出系统麦克风授权；授权后自动继续录音，拒绝时给出明确中文提示，可再次点击触发授权。
- **Android 录音健壮性**：依次尝试 `VOICE_RECOGNITION` → `MIC` → `DEFAULT` 三种音源（部分 OEM 机型会拒绝其中一种）；启动后校验 `RECORDSTATE_RECORDING`；失败时返回具体原因（权限被拒 / 设备不支持 / 麦克风被占用）而不是笼统报错。
- **Android 15+ 边到边状态栏重叠**：主内容区、右侧面板与启动页加入 `SafeArea`，页头标题、按钮与底部控制台不再被状态栏/手势导航栏遮挡；按页面明暗切换状态栏图标深浅（主界面深色图标、启动页浅色图标），系统栏透明融入背景。
- 新增 Android 状态栏/导航栏安全区回归测试，测试总数 24 项。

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
- Android APK 由 CI 使用自动生成的发布密钥签名，长期升级请配置固定签名密钥。
