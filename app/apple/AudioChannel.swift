import Foundation
import AVFoundation
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Lightweight native audio channel for macOS / iOS (AVAudioEngine capture + AVAudioPlayer playback).
/// Integration: add to the Runner target and call `AudioChannel.register(in: flutterEngine)` from AppDelegate.
final class AudioChannel: NSObject {
    private let methodChannel: FlutterMethodChannel
    private let pcmChannel: FlutterEventChannel
    private let stateChannel: FlutterEventChannel
    private var pcmSink: FlutterEventSink?
    private var stateSink: FlutterEventSink?

    private let engine = AVAudioEngine()
    private var recordFile: FileHandle?
    private var recordPath: String?
    private var recordBytes: UInt64 = 0
    private var isRecording = false

    private var player: AVAudioPlayer?
    private var rate: Double = 1.0
    private var stateTimer: Timer?

    private let sampleRate: Double = 16000
    private let frameBytes = 1280

    init(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "lingji/audio", binaryMessenger: messenger)
        pcmChannel = FlutterEventChannel(name: "lingji/audio/pcm", binaryMessenger: messenger)
        stateChannel = FlutterEventChannel(name: "lingji/audio/state", binaryMessenger: messenger)
        super.init()
        methodChannel.setMethodCallHandler(handle)
        pcmChannel.setStreamHandler(self)
        stateChannel.setStreamHandler(self)
        stateTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            self?.emitState()
        }
    }

    static func register(in engine: FlutterEngine) {
        _ = AudioChannel(messenger: engine.binaryMessenger)
    }

    private func wavHeader(_ dataBytes: Int) -> Data {
        var d = Data()
        d.append(contentsOf: "RIFF".utf8)
        d.append(contentsOf: UInt32(36 + dataBytes).littleEndianBytes)
        d.append(contentsOf: "WAVEfmt ".utf8)
        d.append(contentsOf: UInt32(16).littleEndianBytes)
        d.append(contentsOf: UInt16(1).littleEndianBytes)
        d.append(contentsOf: UInt16(1).littleEndianBytes)
        d.append(contentsOf: UInt32(16000).littleEndianBytes)
        d.append(contentsOf: UInt32(32000).littleEndianBytes)
        d.append(contentsOf: UInt16(2).littleEndianBytes)
        d.append(contentsOf: UInt16(16).littleEndianBytes)
        d.append(contentsOf: "data".utf8)
        d.append(contentsOf: UInt32(dataBytes).littleEndianBytes)
        return d
    }

    private func emitState() {
        let dur = player?.duration ?? 0
        let pos = player?.currentTime ?? 0
        stateSink?([
            "recording": isRecording,
            "playing": (player?.isPlaying ?? false),
            "paused": false,
            "position": pos,
            "duration": dur,
            "rate": rate,
        ])
    }

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "startRecording":
            guard let path = args?["path"] as? String else { return result(FlutterError(code: "ARG", message: "missing path", details: nil)) }
            result(startRecording(path) ? nil : FlutterError(code: "RECORD", message: "cannot record", details: nil))
        case "stopRecording":
            result(stopRecording())
        case "startPlayback":
            guard let path = args?["path"] as? String else { return result(FlutterError(code: "ARG", message: "missing path", details: nil)) }
            result(startPlayback(path) ? nil : FlutterError(code: "PLAY", message: "cannot play", details: nil))
        case "pausePlayback":
            player?.pause(); emitState(); result(nil)
        case "resumePlayback":
            player?.play(); emitState(); result(nil)
        case "stopPlayback":
            player?.stop(); player = nil; emitState(); result(nil)
        case "seek":
            let s = (args?["seconds"] as? Double) ?? 0
            player?.currentTime = s
            emitState(); result(nil)
        case "setRate":
            rate = min(3.0, max(0.5, (args?["rate"] as? Double) ?? 1.0))
            player?.rate = Float(rate)
            emitState(); result(nil)
        case "pickAudioFile", "saveFile":
            result(nil) // Implement with NSOpenPanel / UIDocumentPickerViewController in Runner.
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func startRecording(_ path: String) -> Bool {
        if isRecording { _ = stopRecording() }
        player?.stop(); player = nil
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { return false }
        FileManager.default.createFile(atPath: path, contents: wavHeader(0))
        guard let fh = FileHandle(forWritingAtPath: path) else { return false }
        fh.seekToEndOfFile()
        recordFile = fh
        recordPath = path
        recordBytes = 0
        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        guard let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: true) else { return false }
        guard let converter = AVAudioConverter(from: format, to: target) else { return false }
        isRecording = true
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in
            guard let self, self.isRecording else { return }
            let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: 640)
            var err: NSError?
            converter.convert(to: out!, error: &err) { _, outStatus in outStatus.pointee = .haveData; return buffer }
            guard let data = out?.int16ChannelData else { return }
            let bytes = Data(bytes: data[0], count: Int(out!.frameLength) * 2)
            self.recordFile?.write(bytes)
            self.recordBytes += UInt64(bytes.count)
            self.pcmSink?(bytes)
        }
        do { try engine.start() } catch { isRecording = false; return false }
        emitState()
        return true
    }

    private func stopRecording() -> Double {
        guard isRecording else { return Double(recordBytes / 2) / sampleRate }
        isRecording = false
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        recordFile?.closeFile()
        recordFile = nil
        if let p = recordPath {
            let fh = FileHandle(forUpdatingAtPath: p)
            fh?.seek(toFileOffset: 4)
            var riff = UInt32(36 + recordBytes).littleEndian
            fh?.write(Data(bytes: &riff, count: 4))
            fh?.seek(toFileOffset: 40)
            var len = UInt32(recordBytes).littleEndian
            fh?.write(Data(bytes: &len, count: 4))
            fh?.closeFile()
        }
        emitState()
        return Double(recordBytes / 2) / sampleRate
    }

    private func startPlayback(_ path: String) -> Bool {
        do {
            player = try AVAudioPlayer(contentsOf: URL(fileURLWithPath: path))
            player?.rate = Float(rate)
            player?.play()
            emitState()
            return true
        } catch { return false }
    }
}

extension AudioChannel: FlutterStreamHandler {
    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        // The same channel name is used for PCM and state; distinguish by listener order.
        if pcmSink == nil { pcmSink = events } else { stateSink = events }
        return nil
    }
    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        stateSink = nil
        pcmSink = nil
        return nil
    }
}

private extension UInt32 {
    var littleEndianBytes: [UInt8] { [UInt8(self & 0xFF), UInt8((self >> 8) & 0xFF), UInt8((self >> 16) & 0xFF), UInt8((self >> 24) & 0xFF)] }
}
private extension UInt16 {
    var littleEndianBytes: [UInt8] { [UInt8(self & 0xFF), UInt8((self >> 8) & 0xFF)] }
}
