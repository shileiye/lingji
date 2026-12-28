# 聆记 {{TAG}}

把会议，听成文字。基于 [tinyasr](https://github.com/dkaraush/tinyasr) INT4 端侧语音模型与 Flutter Web 的本地会议转写应用：默认内置中文模型，实时转写、歌词式回放联动、自动语种识别与模型热加载；音频与文字只留在本机。

## 下载

| 平台 | 文件 | 说明 |
|---|---|---|
| Windows x64 | `lingji-{{TAG}}-windows-x64.zip` | 解压后运行 `Lingji.exe`。自带 .NET 运行时；需要 Microsoft Edge WebView2 Runtime（Windows 11 已内置，Windows 10 可从微软官网安装）。首次启动在 `%LOCALAPPDATA%\Lingji\WebView2` 保存数据。 |
| Android 7.0+ | `lingji-{{TAG}}-android.apk` | 直接安装（需允许「安装未知来源应用」）。首次录音时授予麦克风权限；数据保存在应用私有目录。 |
| Web | `lingji-{{TAG}}-web.zip` | 解压后用任意静态服务器托管（如 `python -m http.server 8080`），在 Chrome / Edge 打开 `http://localhost:8080`。 |

## 本版内容

- 默认内置中文模型（简体 / 繁体），首次启动无需联网即可录音转写。
- 实时流式转写；歌词式分行、逐词高亮、当前句自动居中滚动。
- 播放联动：点击任意文字 / 时间戳跳转；上下滚动歌词并停住，音频定位到居中句；录音中可回看并「回到实时」。
- 自动语种识别（tinylid）：检测到英语、日语、韩语等语言时，自动下载并热加载对应模型，重放已录音频。
- 模型库：共 38 个模型，在线下载、缓存、热加载，可手动选择模型与语言变体。
- 导入音频 / 视频、会议历史、复制全文、导出文字稿与音频（Android 壳内导出受 WebView 限制，建议使用「复制全文」）。
- 版本号：`{{TAG}}`。

## 说明

- Windows 与 Android 发行版是内置同一份 Flutter Web 构建的原生 WebView 壳（WebView2 / Android WebView），Flutter 源码位于仓库 `app/`；并非 Flutter 原生 FFI 重写。
- 语音引擎与模型：dkaraush/tinyasr，GPL-3.0-or-later；本项目代码 Apache-2.0（见 `LICENSE` 与 `THIRD_PARTY_NOTICES.md`）。
- Android APK 由 CI 使用自动生成的发布密钥签名，仅用于本次开源发行；如需长期升级请配置并使用固定的签名密钥。
