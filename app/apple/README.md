# Apple 原生接入说明（v0.1.0 代码就绪，未发布安装包）

本目录提供 macOS / iOS 的 Swift 原生音频通道 `AudioChannel.swift`，与 Windows / Android 实现同一套 `lingji/audio` MethodChannel / EventChannel 协议（16 kHz mono PCM16、seek、倍速、电平、文件选择/保存）。

## Rust 核心交叉编译

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin aarch64-apple-ios
cargo build --release --target aarch64-apple-darwin --manifest-path native/lingji_core/Cargo.toml
# 产物：liblingji_core.a（macOS arm64）
```

CI 的 `compile-apple` job 已在 `macos-latest` 对三个 Apple target 与 `flutter build macos --release` 做编译检查。

## Xcode 集成步骤（待 Apple 签名环境）

1. 把 `app/apple/AudioChannel.swift` 添加到 macOS Runner 与 iOS Runner 目标。
2. 在 `AppDelegate`（macOS / iOS）的 `applicationDidFinishLaunching` / `didFinishLaunchingWithOptions` 中调用：
   ```swift
   AudioChannel.register(in: FlutterEngine(name: "lingji")) // 使用已创建的 flutterEngine
   ```
   并在 Info.plist 添加麦克风使用说明 `NSMicrophoneUsageDescription`。
3. 将 `liblingji_core.a` 链接进 Runner，并在 `Other Linker Flags` 中导出符号：
   `-Wl,-exported_symbol,_lj_version -Wl,-exported_symbol,_lj_load_models ...`（或使用 `-exported_symbols_list` 列出 `native/lingji_core` 的全部 `lj_*` 符号），以便 `DynamicLibrary.process()` 在 Dart 中可解析。
4. 按平台补齐 `pickAudioFile` / `saveFile`：macOS 用 `NSOpenPanel` / `NSSavePanel`，iOS 用 `UIDocumentPickerViewController`。
5. 配置 Apple Developer Team ID、签名证书与 provisioning profile 后，即可产出 `.app` / `.ipa` 发行包。
