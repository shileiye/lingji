# 聆记（lingji）Flutter 工程

基于 tinyasr WebAssembly 的本地会议语音转写应用。完整说明、架构、验证记录见仓库根目录 [README.md](../README.md)，tinyasr 调研笔记见 [docs/tinyasr-analysis.md](../docs/tinyasr-analysis.md)。

```bash
flutter pub get
flutter run -d chrome        # 开发
flutter test                 # 单元测试
flutter build web --release  # 产物：build/web
```

关键位置：

- `lib/controllers/meeting_controller.dart`：录音/回放状态、歌词分行、自动语种、模型库、历史。
- `lib/ui/`：启动页、侧栏、歌词视图（点击/滚动/播放联动）、控制台、现场面板、模型库。
- `web/engine/`：tinyasr WASM Worker、tinylid Worker 与 `tinyasr_engine.js` 桥接。
- `web/models/`：内置中文模型（`cache/zh.tzf.gz`）与运行时资源（`runtime/`）。
