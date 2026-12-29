# 聆记 {{TAG}}

把会议，听成文字。**纯 Flutter 原生 + Rust FFI** 的本地会议转写应用：`dart:ffi` 直调 tinyasr / tinylid 原生核心与自研原生音频通道，不使用 WebView / WebAssembly。默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；支持导出 DOCX / Markdown / TXT 与内嵌同步歌词的 MP3。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `lingji.exe`。内置原生 `lingji_core.dll` 与中文模型，无需 WebView2、无需额外运行时。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（允许「安装未知来源应用」），内嵌 arm64-v8a / armeabi-v7a 原生库；支持锁屏/息屏持续录音转写；内置在线升级。 |

## 本版修复与新增（{{TAG}}）

- **修复会议记录始终无法自动保存（核心根因）**：历史存储 `_readHistory()` 在 `history.json` 尚不存在时返回不可变的 `const []`；首次保存调用 `removeWhere/insert` 时抛出 `UnsupportedError: Cannot modify an unmodifiable list`，异常又被静默吞掉，导致全新安装 / 首次录制后 `history.json` 永远写不出来，最近会议与全部会议均为空。现已抽取 `MeetingHistoryStore`，始终返回可变的空列表，首次保存即成功落盘；历史写入继续使用 `.tmp` 原子替换并支持崩溃恢复。
- **保存失败不再静默**：会议自动保存出现异常时会在界面明确提示“会议自动保存失败：…”，不会再出现录制正常但历史为空却毫无提示的情况。
- **修复顶部最后一个「检查更新」图标点击无反馈**：
  - 点击后立即显示“正在检查更新…”提示，避免网络慢时看起来毫无反应；
  - 更新检查请求改为独立 4 秒超时（连接、响应、读取响应体均限制），并设置 `connectionTimeout`；
  - 修复网络不可用时被当成“已是最新版本”的问题：现在所有线路都失败会抛出明确错误并提示“检查更新失败：…”，若此前已发现过新版本则直接展示该版本更新弹窗；
  - 发现新版本时提示“发现新版本 x.y.z，可立即升级”并打开更新弹窗。
- 测试总数增至 67 项，新增历史存储首次保存/多会议更新/删除、`.tmp` 恢复、音频状态核对、更新检查失败处理与顶部按钮反馈等回归测试。

## v0.3.0 修复回顾

- **修复导出与历史文件路径错误（双端同步）**：此前拼接音频目录时把 Dart `Directory` 对象直接转成字符串，实际路径变成 `Directory: '/data/.../audio'/xxx`，导致安卓/Windows 导出文档报 `PathNotFoundException`、导出 MP3 报「无法创建 MP3 输出文件」、历史音频打不开、续录失败。现已统一改为 `File.path` 拼接并确保目录存在，同时音频保存失败不再阻断文稿落盘。
- **修复安卓会议记录保存与续录**：开始录制即落盘会议，持续增量保存；历史记录列表会自动校验磁盘音频并把 `hasAudio` 同步为真实状态；打开历史会议时正确返回音频地址，**已结束或中断的会议可直接在「全部会议」或主控条点击继续录音**，在原 WAV 末尾追加音频并按原时间轴续写文稿。
- **导出路径与错误信息优化**：DOCX / Markdown / TXT / 歌词 MP3 写入临时文件后再通过系统文件选择器保存到自定义路径或默认导出目录；修复临时文件不存在、为空等异常的回调与报错，错误提示不再重复 `Exception:` 前缀。
- **MP3 导入与解码全面加固**：Rust 解码端支持探测失败后无扩展名重试、超大/异常 ID3 标签跳过重试、单帧损坏跳过容错、异常 EOF 处理、创建输出目录与明确中文错误提示；普通 MP3 声源可直接导入识别，不再因个别坏帧整体报「音频解码失败」。
- **内嵌歌词导入与可选重新识别**：新增 ID3v2.2/2.3/2.4 解析器，支持 `TIT2` 标题、`SYLT` 同步歌词（毫秒/MPEG 帧）、`USLT` 全文歌词（含 LRC 时间戳或按字符权重分配时间轴）；导入带歌词的 MP3 时弹窗可选「直接导入内嵌歌词」或「重新识别语音中的文本」，取消则放弃导入；主控条新增「重新识别语音文本」按钮，可随时用本地模型重转写当前会议并替换文稿。
- **修复 MP3 标签兼容**：`Id3Writer.usltFrame` 补齐空内容描述终止符，使本应用导出的歌词 MP3 可被标准解析器及本应用重新导入。
- **Android 权限与文件访问全面检查**：修正麦克风权限与通知权限同时申请时的结果解析（仅申请通知权限时不再误报缺少麦克风权限）；前台服务启动与唤醒锁异常保护；通知权限、麦克风权限、未知来源安装权限、明文 HTTP 自定义加速线路（`usesCleartextTraffic`）、SAF 文件选择/保存、外部私有导出目录、FileProvider 覆盖路径与 `getExternalFilesDir` 空值兜底均已核查修复；导入文件选择保留原文件名并校验非空。
- 测试总数增至 61 项，新增路径修复、历史会议续录、ID3 歌词标签往返/纯 USLT/LRC/异常标签、内嵌歌词导入与重新识别、导入选择弹窗等回归测试。
## 继承功能（自 v0.2.3 / v0.2.2 / v0.2.1 / v0.2.0）

- **在线升级安装修复**：APK 下载到 `getApplicationSupportDirectory()/updates`（FileProvider `<files-path>`），历史 `app_flutter/updates` 路径自动回退复制到 `cacheDir/updates`；版本号读取 `BuildConfig.VERSION_NAME` 与构建期 `--dart-define=LINGJI_APP_VERSION`，同版本不误报；内置加速线路含 GH-Proxy.org / HK-GH-Proxy / GHProxy.net / GH-Proxy / GHFast / wget.la / GH-Monlor / Moeyy / GHProxy CI / GitHub 官方，并支持自选与自定义。
- **全部会议与录制健壮性**：侧边栏「全部会议」支持搜索、打开、续录、删除；开始录制即保存并增量落盘；录音暂停/继续；WAV 头定时刷新与按真实 PCM 长度修复；锁屏/息屏前台服务持续录音转写。
- **流水线精简**：仅编译 Windows x64 与 Android APK，两者成功后立即发布 GitHub Release，已关闭 macOS 验证。
- **固定 Android 发布签名**：CI 从 Secrets 恢复固定 keystore，从 v0.2.0 起均可直接覆盖升级。
  > 注意：v0.1.1 及更早版本的 APK 使用 CI 临时随机密钥签名，因此从 v0.1.1 升级到 v0.2.0 需先卸载旧版再安装；从 v0.2.0 起均可直接覆盖升级到 {{TAG}}。

## 主要功能

- **原生 FFI 推理**：Dart 后台 isolate → Rust 原生核心（tinyasr v10 + Silero VAD + tinypar），按 CPU 性能核设置多线程。
- **自研原生音频通道**：Windows WinMM、Android AudioRecord/MediaPlayer（Apple 代码就绪），16 kHz mono float PCM，支持 seek、倍速、实时电平与波形定位。
- **歌词同步为主 + 段落纪要切换**：逐词高亮、当前句居中滚动、点击文字/时间戳跳转、滚动歌词定位音频、录音中回看与「回到实时」。
- **自动语种识别（tinylid）**：录音中 1/2/5/10/20 秒判定；检测到其他语种时后台切换模型并重排已录音频，界面不阻塞。
- **模型库**：默认内置中文（简/繁），其余 37 个 INT4 模型在线多镜像下载、本地缓存、热加载。
- **导出文档**：DOCX / Markdown / TXT，含元信息与可开关的逐行时间戳。
- **导出嵌入歌词的 MP3**：libmp3lame 编码，写入 ID3v2.4 `SYLT`（逐行毫秒同步歌词）+ `USLT`（全文歌词）。
- **导入音视频与内嵌歌词**：symphonia 解码 mp3/wav/m4a/flac/ogg/aac；支持导入 MP3 内嵌歌词（SYLT/USLT/LRC 时间戳）或重新识别语音文本；文字与音频保存在应用私有目录。

## 说明

- 全仓按 **GPL-3.0-or-later** 授权（与 tinyasr 一致），见 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`。
- 依赖组件：tinyasr（GPL-3.0-or-later）、libmp3lame 3.100（LGPL-2.1）、symphonia（MIT）、Noto Sans/Serif SC（OFL 1.1）。
- 发布流水线仅包含 Windows 与 Android 构建；macOS / iOS 工程与 Swift 音频通道代码随仓库提供，但不做 CI 编译验证，也不发布 Apple 安装包。
- Android APK 使用固定发布密钥签名（私钥不随仓库公开，CI 通过 Secrets 读取）。
