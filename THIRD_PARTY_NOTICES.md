# Third-Party Notices（v0.1.0 原生版）

聆记（Lingji）整体按 **GPL-3.0-or-later** 授权（见根目录 `LICENSE`），与静态链接的 tinyasr 保持一致。发行包所包含的第三方组件如下：

## tinyasr（语音识别、语种识别、分段引擎与模型）

- 项目：<https://github.com/dkaraush/tinyasr>
- 许可：**GNU GPL-3.0-or-later**，全文见 `licenses/tinyasr-GPL-3.0.txt`
- 包含内容：`native/tinyasr/`（Rust 源码，零依赖）、`app/assets/models/zh.tzf`、`silero_vad.onnx`、`tinylid.bin`、`tinypar.tpar`，以及在线下载的其余 INT4 模型。
- Silero VAD（MIT）；训练数据主要来自 YODAS v3（CC BY 3.0），见 tinyasr 项目说明。
- 本仓库提供完整对应源码，满足 GPL 分发要求。

## libmp3lame 3.100（MP3 编码）

- 项目：<https://lame.sourceforge.io/>（源码镜像 `allyourcodebase/libmp3lame`）
- 许可：**GNU LGPL-2.1-or-later**
- 包含内容：`native/lame/`（由 `native/lingji_core/build.rs` 通过 `cc` 静态编译进原生核心，用于导出嵌入歌词的 MP3）。
- 静态链接时已在本仓库提供完整 C 源码与构建脚本，便于重新链接；许可全文见 <https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html>。

## symphonia（音频文件解码）

- 项目：<https://github.com/pdeljanov/Symphonia>
- 许可：**MIT**，用于解码导入的 mp3 / wav / m4a / flac / ogg / aac 为 16 kHz mono PCM。

## Dart / Rust 构建依赖

- `archive`（Dart，BSD-3-Clause，生成 DOCX ZIP 与 gzip 解压）、`ffi`（BSD-3-Clause）、`path_provider`（BSD-3-Clause）、`material_ui` / `cupertino_icons`（BSD-3-Clause）。
- `serde_json`（MIT/Apache-2.0）、`cc`（MIT/Apache-2.0），仅参与 Rust 原生核心构建。

## 字体

- Noto Sans SC / Noto Serif SC（Google / Adobe，**SIL Open Font License 1.1**），见 `app/assets/fonts/`。

## 其他

- Material / Cupertino Icons：Flutter SDK 内置字体（BSD-3-Clause）。
- 测试语音 `test_samples/*.mp3` / `*.wav` 由 edge-tts 合成，仅用于本地验证，不进入发行包。
