# tinyasr 调研笔记

> 仓库：<https://github.com/dkaraush/tinyasr>（分析时 main 分支最新提交 `39021c5`，2026-12-23）
> 说明：仓库模型总大小约 1.3 GB，本次没有整仓 clone，而是按需拉取了 `include/`、`src/` 关键文件、`web/` 演示页和运行时资源（见 `tinyasr_ref/` 与 `app/web/models/`）。

## 1. 它是什么

tinyasr 是一个**轻量级、端侧运行的语音识别库 + INT4 量化模型集合**：

- 单个模型约 **30–38 MiB**（gzip 后），加载到内存约 40–46 MB，权重以 INT4 保持量化。
- 覆盖 **75 种语言 / 文字变体**，共 **38 个 `.tzf` 模型文件**（多语言模型会把语系相近的语言放在一起，例如 `en-ru-uk`、`fr-de`、`hi-mr-ur`）。
- 核心用 Rust 实现，带 SIMD 内核（ARM NEON/i8mm、x86 AVX2/AVX-512、WASM SIMD/Relaxed SIMD），**零第三方运行时依赖**。
- 同时提供 **C API**（`include/tinyasr.h`、`include/tinylid.h`）与 **WebAssembly 构建**（`web/tinyasr*.wasm`，tinylid 也编进同一个 wasm 里）。
- 许可证：**GPL-3.0-or-later**（库与 `models/` 下的模型文件均适用）。如果分发集成它的应用，需要按 GPL 开源应用源码。

## 2. 能力拆解

| 能力 | 实现 / 接口 | 对应用的意义 |
|---|---|---|
| 流式识别 | `tinyasr_session_new` → `session_push(pcm)` → `session_finish` | 40 ms 分片持续推入，边说边出字；内置 Silero VAD 与 end-of-turn 检测 |
| 全文重解码 | 流式事件里的 `replace`；文件接口 `tinyasr_file_*` | 结束后自动补标点、分段；文件转写使用滑动窗口，长音频内存恒定（约 2–3 MB） |
| 词级时间戳 | 每个 word 都有 `start` / `end`（秒） | 歌词式高亮、点击文字跳转、滚动定位的基石 |
| 中文分词 | 中文以「一个计时单元对应一个字符」输出，`join:true` 表示前面不加空格 | 中文逐字高亮、无空格拼接；英文单词 `join` 缺省，自动补空格 |
| 自动分段 | 可选 `tinypar.tpar`（约 700 KB）；`replace` / 文件结果中插入 `\n`、`\n\n` 词元 | 长会议自动分段，歌词行间距按段落区分 |
| 语种识别 | `tinylid`（78 语言，4-bit Whisper-tiny 编码器，约 4 MB）；`tinylid_detect` / `tinylid_predict` | 先听声辨语，再选对应模型 |
| 单语言约束 | `tinyasr_session_new` / `tinyasr_file_new` **只接受一个语言代码**；多语言或空字符串直接报错 | 应用必须自己做「语言 → 模型」路由；切换语言要新建 session 并重放已有音频 |

## 3. 流式事件模型（应用直接消费）

`tinyasr_session_push` / `finish` 返回 JSON 数组：

```json
[
  {"type":"commit","words":[{"text":"大家","start":0.00,"end":0.40,"join":true}]},
  {"type":"partial","open":[{"text":"欢迎","start":0.90,"end":1.30,"join":true}],
                    "tail":[{"text":"参加","start":1.30,"end":1.70,"join":true}]},
  {"type":"replace","words":[...]},
  {"type":"eou","at":3.1,"p":0.93}
]
```

- `commit`：已确认的词，追加到正文。
- `partial`：未确认的开放句，每次整体替换上一帧 `partial`；停顿处模型可能给出 `...`。
- `replace`：结束（或全文重解码）时用带标点/分段的结果替换整个会话的已提交词。
- `eou`：end-of-turn 概率，`>0.5` 表示一句话说完。

文件转写 `tinyasr_file_next` 则按块返回 `[{"text","start","end"}]`，`tinyasr_file_position` 可报告已解码秒数。

## 4. WebAssembly 运行时

- `web/tinyasr.wasm`（约 886 KB，SIMD128）与 `web/tinyasr-relaxed.wasm`（约 881 KB，Relaxed SIMD；数值结果相同、更快）。
- 单线程版本无需 COOP/COEP，直接 `new Worker()` + `WebAssembly.instantiate` 即可；多线程版本需要 `SharedArrayBuffer` 与跨源隔离响应头，官方演示页用 `sw.js` 补头。
- 内存：单线程实例从 64 MiB 起，上限 1 GiB；每个已加载模型常驻约 40–46 MB。
- 官方 README 给出的参考速度：单线程 WASM 约 65× 实时（M5 Pro）；本次在 headless Chrome（1440×900、单线程 WASM）实测 23.5 秒中文会议音频全文转写约 **10.5–10.6× 实时**，流式录音时实时出字流畅。

## 5. 模型与语言（应用内置 38 个模型的目录）

- **默认内置**：`zh.tzf`（简体 `zh-Hans` / 繁体 `zh-Hant`，37.2 MB）——随应用打包，首次启动直接加载。
- 其余 37 个模型在线按需下载（约 30–38 MB/个），缓存到浏览器 `Cache Storage`，热加载到 WASM Worker，无需刷新页面。
- 常用模型：`en-ru-uk`（英/俄/乌）、`en-es-it-pt`（西/意/葡）、`ja`（日语标准/平假名/片假名）、`ko`、`fr-de`、`ar`（标准语 + 11 方言）、`yue`（粤语）、`vi`、`th-lo`、`id-ms` 等。
- 模型下载镜像按顺序回退：
  1. `https://gh-proxy.com/https://raw.githubusercontent.com/dkaraush/tinyasr/main/`
  2. `https://raw.githubusercontent.com/dkaraush/tinyasr/main/`
  3. `https://hf-mirror.com/TelegramMessenger/TinyASR/resolve/main/`

## 6. 官方 Web Demo 参考实现

`web/index.html` 给出了完整的浏览器端参考：AudioWorklet 以设备采样率采集并线性插值重采样到 16 kHz、40 ms 分片、`getUserMedia` 原始音频约束、tinylid 语音段过滤（30 ms 帧、噪声底 +12 dB、200 ms 扩展）、自动语言检查阈值（1 s→0.85、2 s→0.75、5/10/20 s→0.6）、不确定时 0.4 的迁移阈值、WAV 合成、文件拖入解码等。

「聆记」复用了这些经过验证的参数与算法（见 `app/web/engine/tinyasr_engine.js`），并重写了产品层：模型目录与缓存、热加载、歌词分行、滚动/点击/播放三向联动、历史持久化与完整 UI。

## 7. 架构取舍

1. **为什么用 Flutter Web + WASM**：tinyasr 官方只提供 C API 与现成 WASM，没有 Dart/Flutter 包；本机没有 Visual Studio C++ 工具链和 Android SDK，而 Flutter Web + 现成 WASM 可以完整跑通并被真实浏览器验证。Dart 侧保留 `EngineBridge` 抽象，后续接原生 FFI 时 UI/控制器无需改动。
2. **为什么用独立 Worker**：模型加载、流式识别、重解码都在 `engine/worker.js` 中执行，tinylid 在 `engine/lid_worker.js` 中独立运行，主线程只做 UI 与动画，录音/回放不卡顿。
3. **为什么「重放」实现语言切换**：tinyasr 一个 session 只能有一种语言，切换语言只能新建 session；把已录到的 16 kHz 分片按顺序重放进新 session，即可无缝得到目标语言的完整文稿，时间戳仍从 0 开始、与录音对齐。
4. **为什么不用多线程 WASM**：多线程需要跨源隔离，静态托管（如 GitHub Pages）无法发 COOP/COEP；单线程已满足实时性，换来部署零配置。
