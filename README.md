# 聆记 · 把会议听成文字

基于 [tinyasr](https://github.com/dkaraush/tinyasr) INT4 端侧语音模型与 WebAssembly 的 **Flutter 会议转写应用**：默认内置中文模型，录音时实时出字；回放时文字像歌词一样逐词高亮、自动居中滚动；点击文字或上下滚动歌词，录音会跳到对应位置；说话约 1 秒后由 tinylid 自动判断语种，按需下载并热加载对应模型，重放已录内容。

所有语音识别与语种判断都在浏览器本地完成，**音频与文字不会上传到任何服务器**。

![首页](docs/screenshots/lyrics.png)

| 实时录音 + 歌词分行 | 模型库 | 自动识别英语并热切换 |
|---|---|---|
| ![录音](docs/screenshots/recording.png) | ![模型库](docs/screenshots/library.png) | ![自动英语](docs/screenshots/auto_english.png) |

## 功能

- **录音 → 实时转写**：AudioWorklet 采集麦克风并重采样到 16 kHz 单声道，40 ms 分片推入流式引擎；边说边出字，开放句（未确认词）与已确认词分开渲染，结束后用全文重解码结果替换并自动补标点、分段。
- **歌词式滚动联动**
  - 播放时逐词高亮（琥珀色标记），当前句自动居中滚动，已读句变淡、未读句稍亮。
  - **点击任意文字 / 行首时间戳**：录音立刻跳到该词或该句并开始播放。
  - **上下滚动歌词并停住**：约 0.33 秒后自动定位到视口居中的那一句（播放中继续播放，暂停时仅跳转位置并高亮）。
  - 录音过程中向上滚动可回看前文，右下角出现「回到实时」，点击回到正在说的话。
  - 波形进度条支持点击、拖动定位；支持 1.0× / 1.25× / 1.5× / 2.0× 倍速。
- **自动语种识别 + 模型热切换**：默认「自动识别」模式，tinylid 在约 1 / 2 / 5 / 10 / 20 秒语音处判断语种；与当前语言不同且置信度足够时，自动下载（若未缓存）、热加载目标模型，并把已录音频重放进新会话。也可关闭自动识别，在「模型库」里手动选择模型与语言变体（例如中文简体 / 繁体、日语标准 / 假名）。
- **默认内置中文模型**：`zh.tzf.gz`（简体 / 繁体，37.2 MB）与运行时（wasm、Silero VAD、tinylid、tinypar）随应用打包，首次启动无需联网。
- **37 个其他模型在线下载**：模型库支持搜索、筛选（全部 / 已加载 / 已下载）、下载进度（MB 与百分比）、加载 / 热加载 / 切换 / 手动使用 / 清除离线缓存；下载后存入浏览器 `Cache Storage`，之后刷新页面可直接从缓存加载。
- **导入音频 / 视频**：除录音外，可导入本地音频/视频文件（mp3、wav、m4a、mp4 等浏览器可解码格式），同样自动识别语种、全文转写，并支持歌词式回放联动。
- **会议历史**：每次录音或导入自动保存文字稿与音频（IndexedDB）；侧边栏可回看、重命名、删除；刷新页面后仍可打开并联动回放。
- **导出与复制**：一键复制全文、导出 `.txt` 文字稿、导出当前会议音频。
- **响应式界面**：桌面（侧栏 + 歌词 + 现场面板）、平板（侧栏 + 歌词）、手机（抽屉 + 紧凑控制台）均可用；推荐 Chrome / Edge（需要支持 AudioWorklet 与 DecompressionStream）。

## 发行版下载（v0.0.1）

GitHub Releases：<https://github.com/shileiye/lingji/releases/tag/v0.0.1>

| 平台 | 产物 | 说明 |
|---|---|---|
| Windows x64 | `lingji-v0.0.1-windows-x64.zip` | 解压运行 `Lingji.exe`（WebView2 壳，Win11 自带 WebView2 Runtime） |
| Android 7.0+ | `lingji-v0.0.1-android.apk` | 直接安装（Android WebView 壳） |
| Web | `lingji-v0.0.1-web.zip` | 静态托管后浏览器打开 |

## 快速开始

### 直接运行已构建版本（推荐）

构建产物在 `app/build/web`，包含全部运行时与内置中文模型（约 125 MB）。用任意静态服务器启动即可（麦克风需要 `localhost` 或 HTTPS）：

```bash
cd E:/Code/AIWork/tinyasr
python -m http.server 8080 -d app/build/web
# 打开 http://localhost:8080
```

> 当前工作区里已启动了一个本地服务：<http://127.0.0.1:8080>。

### 从源码运行 / 重新构建

```bash
cd app
flutter pub get
flutter run -d chrome          # 开发调试
flutter build web --release    # 产物在 app/build/web
flutter test                   # 15 个单元测试
```

环境：Flutter 3.50.4 / Dart 3.14.4（`E:/flutter_sdk/flutter`），Chrome / Edge。项目不依赖任何第三方 Flutter 包（除官方 `material_ui` 与图标字体），JS 互操作使用 `dart:js_interop`。

### 使用说明

1. 首次打开：深色启动页显示内置中文模型加载进度，完成后进入首页。
2. 点击「开始录音」并允许麦克风权限，对着麦克风说话即可看到文字逐句浮现；点击底部方形按钮停止，等待约 1 秒完成全文整理。
3. 停止后：点击播放按钮或任意文字/时间戳回放；上下滚动歌词并停手，音频会跳到居中的那句。
4. 模型库：点击顶部语言胶囊、右侧「模型库」或侧边栏「模型与语言」打开；下载其他模型后可直接热加载。自动模式下，提前下载常用模型可让自动切换零等待。
5. 手动模式：在模型库关闭「自动识别语言」，在模型卡片上点击「下载并使用 / 切换使用」，或在右侧「当前模型」卡片点击语言变体。

## 架构

```
┌──────────────────────────── Flutter (Dart) ────────────────────────────┐
│  AppShell / Sidebar / LyricsView / ControlDock / Inspector / Library   │
│                              │ ChangeNotifier                          │
│                    MeetingController                                   │
│       (录音/回放状态、歌词分行、活跃词、历史、模型库、通知)              │
│                              │ EngineBridge (dart:js_interop)          │
└──────────────────────────────┼─────────────────────────────────────────┘
                               ▼
┌──────────────────── web/engine/tinyasr_engine.js ──────────────────────┐
│  麦克风 AudioWorklet → 16 kHz / 40 ms 分片   音频播放 (HTMLAudioElement)│
│  tinylid 自动语种调度 / 重放重解码              IndexedDB 音频 + 本地历史 │
│  Cache Storage 模型缓存 / 多镜像下载 / 热加载                           │
│        │ postMessage                          │ postMessage            │
│        ▼                                      ▼                        │
│  engine/worker.js (tinyasr.wasm)        engine/lid_worker.js (wasm)     │
│  模型加载 / 流式 session / 文件转写        tinylid 语种概率               │
└─────────────────────────────────────────────────────────────────────────┘
```

- **Dart 侧**：`lib/models/`（模型目录、转写词/歌词行模型、会议记录）、`lib/controllers/meeting_controller.dart`（全部业务状态）、`lib/services/engine_bridge*.dart`（JS 互操作，含 VM 测试用 stub）、`lib/ui/`（界面组件）、`lib/theme/app_theme.dart`（暖纸色 + 松绿 + 朱红 + 琥珀的编辑部风格主题）。
- **JS 侧**：`web/engine/worker.js` 只搬运字节和 tinyasr 的 C API；`lid_worker.js` 跑 tinylid；`tinyasr_engine.js` 负责模型缓存/下载、麦克风、语言自动切换、文件解码、播放、历史与导出。
- **内置资源**：`web/models/runtime/`（`tinyasr.wasm`、`tinyasr-relaxed.wasm`、`silero_vad.onnx.gz`、`tinylid.bin.gz`、`tinypar.tpar.gz`）与 `web/models/cache/zh.tzf.gz`。
- **字体**：`assets/fonts/NotoSansSC-VF.ttf`、`NotoSerifSC-VF.ttf`，随应用打包，离线可用。

更详细的 tinyasr 能力、事件模型、C API 与取舍见 [docs/tinyasr-analysis.md](docs/tinyasr-analysis.md)。

## 模型与语种

- 目录共 38 个模型，覆盖 75 种语言/文字变体；`zh` 内置，其余按需下载（约 30–38 MB/个）。
- 模型下载源按顺序回退：`gh-proxy.com` 镜像 → `raw.githubusercontent.com` → `hf-mirror.com`（HuggingFace 镜像）。
- 语种 → 模型映射按目录顺序解析：例如 `en → en-ru-uk`、`ja → ja`、`fr/de → fr-de`、`zh → zh`、`kk/ky → kk-ky`、`sr_latn → bg-sr-hr-bs-sl-mk`。
- 模型文件来自 `dkaraush/tinyasr`（GPL-3.0-or-later）；分发本应用时需遵守 GPL 开源义务。

## 验证情况

本次在真实浏览器（Playwright + 本机 Chrome，headless）中完成端到端验证，全部无控制台错误：

| 场景 | 结果 |
|---|---|
| 中文实时录音（模拟麦克风播放 23.5 s 合成会议语音） | 实时逐句出字、VAD/语种确认中文 97%、结束后全文重排为 7 行歌词；点击后段文字音频从 13.46 s 开始播放 |
| 点击文字 / 暂停 / 滚动定位 / 倍速 | 点击文字跳到对应时间并播放；暂停保持位置；暂停时向上滚动歌词音频从 13.81 s 跳到 10.82 s；从行首 1.07 s 向下滚动跳到 13.38 s；倍速 1× → 1.25× |
| 导入 `zh_meeting.mp3` | 自动识别中文 97%，全文 115 字、7 行，约 10.5× 实时；点击文字 14.79 s 起播 |
| 历史与音频持久化 | 刷新页面后侧边栏保留会议；点击后文字与音频恢复并可播放 |
| 自动识别英语并热切换 | 用英文会议语音录音：tinylid 判为英语 96%，请求 `en-ru-uk.tzf.gz`（gh-proxy 镜像 URL；该用例用本地副本拦截响应以缩短测试耗时），热加载后重放录音，输出英文文稿并继续实时识别 |
| 真实在线下载 | 在模型库点击「下载并加载」英语模型：33.4 MB 下载约 73 秒，进度条/百分比实时更新，加载完成后卡片显示「已加载」并提供「手动使用 / 清除缓存」，`Cache Storage` 出现 `en-ru-uk.tzf` |
| 手动模式与繁体中文 | 关闭自动识别 → 选择「中文（繁体）」→ 导入同一音频输出繁体文稿；再切回新建会议并重新导入，播放倍速自动重置为 1× |
| 响应式 | 1440×900、1024×768、390×844 下首页、抽屉、模型库、歌词/播放界面均无溢出或控制台错误 |

自动化测试：

- `app/test/widget_test.dart`：歌词分行、活跃行/词定位、纯文本段落、模型目录与语言解析（7 个）。
- `app/test/controller_test.dart`：使用 Fake Engine 覆盖启动、录音事件流、自动语种切换、下载失败回退、文件导入、回放定位、手动模式/变体、历史加载与新建（8 个）。
- `e2e/`：可复跑的 Playwright 脚本（`flow_zh2.mjs`、`flow_file.mjs`、`flow_en.mjs`、`flow_download.mjs`、`flow_manual.mjs`、`final_check.mjs`、`responsive.mjs`）与截图；测试音频在 `test_samples/`（由 edge-tts 合成）。

## Windows / Android 发行版与自动发布

`.github/workflows/release.yml` 在推送 `v*` 标签（或在 Actions 手动触发并指定标签）时自动：

1. `build-web`：安装 Flutter 3.50.4，执行 `flutter analyze`、`flutter test`、`flutter build web --release`，上传 Web 构建产物。
2. `build-windows`：在 `windows-latest` 下载 Web 构建，拷贝到 `platforms/windows/Lingji.Windows/wwwroot`，用 `dotnet publish -r win-x64 --self-contained` 编译 WebView2 壳，打包 `lingji-<tag>-windows-x64.zip`。
3. `build-android`：在 `ubuntu-latest` 下载 Web 构建，拷贝到 `platforms/android/app/src/main/assets/www`，生成发布签名密钥并用 Gradle 8.9 / AGP 8.7.3 编译 `lingji-<tag>-android.apk`。
4. `release`：汇总三份产物与发版说明，创建/更新 GitHub Release。

Windows 与 Android 壳各自内置一个仅监听 `127.0.0.1` 的静态 HTTP 服务，把同一份 Flutter Web 构建以安全本地源提供给 WebView2 / Android WebView，并授予麦克风权限；录音、转写、语种识别、模型下载与缓存、歌词联动、历史持久化与浏览器版完全一致。这样只需维护一份 Dart/JS 代码，即可发布桌面、移动和 Web 三端产物。

已知限制：Android WebView 内 `<a download>` 的 blob 下载（导出 `.txt` / 音频）不受支持，可用「复制全文」；Windows 需要 WebView2 Runtime（Win11 自带）；签名密钥由 CI 自动生成，若需长期升级请改用固定密钥（可通过仓库 Secrets 配置）。

## 平台范围与已知限制

- **核心应用为 Flutter Web**；Windows / Android 为内置同一份 Flutter Web 构建的原生 WebView 壳（见上一节）。tinyasr 官方提供的是 C 头文件与 WebAssembly 构建，未做 `dart:ffi` 原生重写。
- Dart 侧 `EngineBridge` 已抽象；如需原生 FFI 版，可按 `tinyasr.h` / `tinylid.h` 实现同一接口（录音、播放、文件选择、本地存储分别替换），`MeetingController` 与全部 UI 无需改动。
- WASM 使用单线程版本（不要求跨源隔离），文件转写约 10× 实时，足够会议场景；如需更高吞吐可在带 COOP/COEP 的部署中接入官方 `tinyasr-mt.wasm` 与线程池。
- 自动语种依赖 tinylid 的输出；`ar`、`yue` 等模型已在目录中，但 tinylid 是否稳定输出对应语种取决于其模型版本。
- 首次打开需要加载约 42 MB 字体与 37 MB 内置模型，本机 headless 冷启动约 8–10 秒（有启动进度页）；之后由浏览器缓存加速。
- 识别准确率受模型本身限制（例如个别近音词可能出错）；未做说话人分离、实时翻译、云端同步。

## 目录结构

```
tinyasr/
├─ app/                         Flutter 工程（lib/、web/、test/、assets/、build/web/）
│  ├─ lib/                      Dart 源码（models/controllers/services/ui/theme）
│  ├─ web/engine/               tinyasr WASM 桥接：worker.js、lid_worker.js、tinyasr_engine.js
│  ├─ web/models/               内置中文模型 + 运行时资源
│  └─ build/web/                可直接部署的构建产物
├─ platforms/
│  ├─ windows/Lingji.Windows/   Windows x64 WebView2 壳（C# WinForms + 本地静态服务）
│  └─ android/                  Android WebView 壳（Java + Gradle）
├─ .github/workflows/release.yml  v0.0.1 标签触发的自动编译与发版流水线
├─ docs/
│  ├─ tinyasr-analysis.md       tinyasr 调研笔记
│  ├─ RELEASE_NOTES.md          发版说明模板
│  └─ screenshots/              README 截图
├─ scripts/gen_icons.py         Windows/Android 图标生成脚本
├─ e2e/                         Playwright 端到端脚本与截图
├─ test_samples/                合成中/英文会议语音（mp3/wav）与测试用英文模型
├─ licenses/tinyasr-GPL-3.0.txt tinyasr 许可全文
├─ THIRD_PARTY_NOTICES.md       第三方组件说明
└─ tinyasr_ref/                 按需拉取的 tinyasr 参考源码/头文件/Web 演示页
```

## 许可与致谢

- 本项目代码：[Apache License 2.0](LICENSE)（沿用仓库初始许可）。
- 语音引擎与模型：[dkaraush/tinyasr](https://github.com/dkaraush/tinyasr)，GPL-3.0-or-later；VAD 使用 Silero VAD（MIT）；训练数据主要来自 YODAS v3（CC BY 3.0）。详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 与 `licenses/tinyasr-GPL-3.0.txt`。
- 界面字体：Noto Sans SC / Noto Serif SC（SIL Open Font License 1.1）。
- 测试语音由 edge-tts 合成，仅用于本地验证。
