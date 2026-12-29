# 聆记 {{TAG}}

把会议，听成文字。**纯 Flutter 原生 + Rust FFI** 的本地会议转写应用：`dart:ffi` 直调 tinyasr / tinylid 原生核心与自研原生音频通道，不使用 WebView / WebAssembly。默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；支持导出 DOCX / Markdown / TXT 与内嵌同步歌词的 MP3。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `lingji.exe`。内置原生 `lingji_core.dll` 与中文模型，无需 WebView2、无需额外运行时。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（允许「安装未知来源应用」），内嵌 arm64-v8a / armeabi-v7a 原生库；支持锁屏/息屏持续录音转写；内置在线升级。 |

## 本版修复与新增（{{TAG}}）

- **修复 Android 在线升级安装报错**：`Failed to find configured root that contains .../app_flutter/updates/...apk` 的根因是下载目录与 FileProvider 配置不在同一路径。新版下载 APK 到 `getApplicationSupportDirectory()/updates`（对应 `<files-path>`），并在原生安装通道加入兼容回退：历史下载路径也可自动复制到 `cacheDir/updates` 再交给 FileProvider，旧安装包同样可正常升级。
- **修复同版本仍提示升级**：升级检查不再使用硬编码版本号，改为读取原生 `BuildConfig.VERSION_NAME`（Android）与构建期 `--dart-define=LINGJI_APP_VERSION`（Windows/Android）；同版本与旧版本均不再弹升级提示。同时修复更新弹窗关闭共享 `HttpClient` 导致重复检查失败的问题。
- **内置加速线路扩充**：新增 `https://hk.gh-proxy.org/`、`https://ghfast.top/`、`https://wget.la/`、`https://gh.monlor.com/`，原有自定义与自选线路能力保持不变。
- **修复新会议开始录制未保存 + 新增「全部会议」**：点击录制的瞬间即同步落盘会议记录（即使随后麦克风启动失败也能在历史中看到），历史写入改为串行 + 原子替换，避免增量保存并发覆盖或 JSON 损坏；侧边栏「全部会议」入口打开可搜索的完整会议列表，支持打开、续录与删除。
- **修复 MP3 编码失败**：WAV 头统一重写为标准 44 字节 PCM16 头（同时修复旧文件损坏的 `byteRate` / `blockAlign`）；Rust 编码端放宽并校验采样率、按真实文件长度裁剪 data 块、对 16 kHz 语音采用更稳妥的 64 kbps MPEG-2 LAME 参数，并返回可定位的中文错误原因，双端同步生效。
- **导出文件可选保存路径**：导出弹窗新增「保存位置」选择——「自选保存路径」（系统文件对话框）或「默认导出目录」（Windows 为程序目录 `exports/`，Android 为外部私有目录 `exports/`），DOCX / Markdown / TXT / 歌词 MP3 均支持，并在导出成功后提示完整路径。
- 测试总数增至 48 项，新增版本号/镜像线路、WAV 头规范化、导出路径去重、开始即保存与全部会议弹窗回归测试。

## 继承功能（自 v0.2.1 / v0.2.0）

- **流水线精简**：仅编译 Windows x64 与 Android APK，两者成功后立即发布 GitHub Release，已关闭 macOS 验证。
- **在线升级支持自选与自定义加速线路**：测速后可选「自动 · 最快线路」或任一可用线路，支持添加/保存/删除自定义镜像前缀、`{url}` 模板或完整 APK 直链。
- **锁屏 / 息屏持续录音转写**：麦克风类型前台服务 + 部分唤醒锁 + 必要权限，息屏后持续录音转写。
- **固定 Android 发布签名**：CI 从 Secrets 恢复固定 keystore，从 v0.2.0 起均可直接覆盖升级。
  > 注意：v0.1.1 及更早版本的 APK 使用 CI 临时随机密钥签名，因此从 v0.1.1 升级到 v0.2.0 需先卸载旧版再安装；从 v0.2.0 起均可直接覆盖升级到 {{TAG}}。
- **应用内在线升级**：启动自动检测 GitHub 新版本，侧边栏与顶栏也提供「检查更新」入口；可查看完整更新说明，下载前并发测速多条国内加速线路（GH-Proxy.org / HK-GH-Proxy / GHProxy.net / GH-Proxy / GHFast / wget.la / GH-Monlor / Moeyy / GHProxy CI / GitHub 官方）及自定义线路，下载完成后调用系统安装器完成升级（需允许「安装未知来源应用」）。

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
