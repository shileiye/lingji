# Third-Party Notices

聆记（Lingji）在分发时包含以下第三方组件，其版权与许可归各自作者所有。

## tinyasr（语音识别引擎与模型）

- 项目：<https://github.com/dkaraush/tinyasr>
- 许可：**GNU General Public License v3.0 or later (GPL-3.0-or-later)**
- 许可全文见 `licenses/tinyasr-GPL-3.0.txt`。
- 包含内容：`app/web/models/runtime/tinyasr.wasm`、`tinyasr-relaxed.wasm` 由 tinyasr 的 Rust 源码编译而来；`app/web/models/cache/zh.tzf.gz`（中文模型）及在线下载的其余模型涉及 `models/` 下的 INT4 模型文件；`silero_vad.onnx.gz`（Silero VAD，MIT）；`tinylid.bin.gz`（语种识别模型）；`tinypar.tpar.gz`（分段模型）。
- 训练数据主要来自 YODAS v3（ESPnet，CC BY 3.0），各来源署名见 tinyasr 项目说明。

按 GPL-3.0-or-later 的要求，本仓库公开了集成 tinyasr 与模型文件的完整应用源码。

## 字体

- Noto Sans SC / Noto Serif SC（Google / Adobe，SIL Open Font License 1.1），见 `app/assets/fonts/`。
- SIL OFL 1.1：<https://openfontlicense.org/open-font-license-official-text/>

## 其他

- Material Icons / Cupertino Icons：Flutter SDK 内置字体（BSD 3-Clause）。
- Microsoft.Web.WebView2（Windows 壳使用的 NuGet 包）：Microsoft，见其包内许可。
- 测试语音 `test_samples/*.mp3` / `*.wav` 由 edge-tts 合成，仅用于本地验证，不属于发行包。
