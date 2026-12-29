package com.lingji.lingji

import android.app.Activity
import android.content.Intent
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.concurrent.thread

/** Lightweight native audio channel: 16 kHz mono PCM16 capture + WAV playback + SAF file dialogs. */
class AudioChannel(
    private val activity: Activity,
    flutterEngine: FlutterEngine,
) : MethodChannel.MethodCallHandler {

    private val method = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lingji/audio")
    private val pcmEvents = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "lingji/audio/pcm")
    private val stateEvents = EventChannel(flutterEngine.dartExecutor.binaryMessenger, "lingji/audio/state")
    private val handler = Handler(Looper.getMainLooper())

    private var pcmSink: EventChannel.EventSink? = null
    private var stateSink: EventChannel.EventSink? = null
    private var recorder: AudioRecord? = null
    private var recordThread: Thread? = null
    private var recordOut: FileOutputStream? = null
    private var recordPath: String? = null
    private var recordBytes = 0L
    @Volatile private var recording = false

    private var player: MediaPlayer? = null
    private var playbackRate = 1.0
    @Volatile private var playing = false
    @Volatile private var paused = false

    private var pendingPick: MethodChannel.Result? = null
    private var pendingSave: MethodChannel.Result? = null
    private var pendingSaveBytes: ByteArray? = null
    private var pendingRecordPath: String? = null
    private var pendingRecordResult: MethodChannel.Result? = null

    private data class RecordStart(val path: String? = null, val error: String? = null)

    companion object {
        private const val REQ_PICK = 4101
        private const val REQ_SAVE = 4102
        private const val REQ_MIC = 4103
        const val SAMPLE_RATE = 16000
        const val FRAME_BYTES = 1280 // 40 ms PCM16 mono

        fun register(activity: Activity, engine: FlutterEngine): AudioChannel {
            val ch = AudioChannel(activity, engine)
            ch.method.setMethodCallHandler(ch)
            ch.pcmEvents.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) = ch.setPcmSink(events)
                override fun onCancel(arguments: Any?) = ch.setPcmSink(null)
            })
            ch.stateEvents.setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) = ch.setStateSink(events)
                override fun onCancel(arguments: Any?) = ch.setStateSink(null)
            })
            return ch
        }
    }

    init {
        startStateTicker()
    }

    private fun emit(map: Map<String, Any?>) {
        handler.post { stateSink?.success(map) }
    }

    private fun startStateTicker() {
        val tick = object : Runnable {
            override fun run() {
                val dur = player?.duration?.div(1000.0) ?: 0.0
                val pos = if (playing || paused) (player?.currentPosition ?: 0) / 1000.0 else 0.0
                emit(
                    mapOf(
                        "recording" to recording,
                        "playing" to (playing && !paused),
                        "paused" to paused,
                        "position" to pos,
                        "duration" to dur,
                        "rate" to playbackRate,
                    )
                )
                handler.postDelayed(this, 120)
            }
        }
        handler.postDelayed(tick, 120)
    }

    fun setPcmSink(sink: EventChannel.EventSink?) { pcmSink = sink }
    fun setStateSink(sink: EventChannel.EventSink?) { stateSink = sink }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startRecording" -> {
                val path = call.argument<String>("path")
                if (path == null) return result.error("ARG", "missing path", null)
                val permissions = mutableListOf(android.Manifest.permission.RECORD_AUDIO)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    permissions.add(android.Manifest.permission.POST_NOTIFICATIONS)
                }
                val missing = permissions.filter {
                    activity.checkSelfPermission(it) !=
                        android.content.pm.PackageManager.PERMISSION_GRANTED
                }
                if (missing.isNotEmpty()) {
                    pendingRecordPath = path
                    pendingRecordResult = result
                    activity.requestPermissions(missing.toTypedArray(), REQ_MIC)
                    return
                }
                val outcome = startRecording(path)
                if (outcome.error == null) {
                    result.success(outcome.path)
                } else {
                    result.error("RECORD", outcome.error, null)
                }
            }
            "stopRecording" -> {
                val dur = stopRecording()
                result.success(dur)
            }
            "startPlayback" -> {
                val path = call.argument<String>("path")
                if (path == null) return result.error("ARG", "missing path", null)
                val ok = startPlayback(path)
                if (ok) result.success(null) else result.error("PLAY", "cannot play audio", null)
            }
            "pausePlayback" -> {
                player?.pause()
                paused = true
                result.success(null)
            }
            "resumePlayback" -> {
                player?.start()
                paused = false
                result.success(null)
            }
            "stopPlayback" -> {
                stopPlayback()
                result.success(null)
            }
            "seek" -> {
                val seconds = call.argument<Double>("seconds") ?: 0.0
                player?.seekTo((seconds * 1000).toInt())
                result.success(null)
            }
            "setRate" -> {
                playbackRate = (call.argument<Double>("rate") ?: 1.0).coerceIn(0.5, 3.0)
                applyRate()
                result.success(null)
            }
            "pickAudioFile" -> {
                pendingPick = result
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "audio/*"
                }
                activity.startActivityForResult(intent, REQ_PICK)
            }
            "saveFile" -> {
                val name = call.argument<String>("suggestedName") ?: "lingji.txt"
                val raw = call.argument<Any>("data")
                val bytes = when (raw) {
                    is ByteArray -> raw
                    is List<*> -> ByteArray(raw.size) { (raw[it] as Number).toInt().toByte() }
                    else -> ByteArray(0)
                }
                pendingSave = result
                pendingSaveBytes = bytes
                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_TITLE, name)
                }
                activity.startActivityForResult(intent, REQ_SAVE)
            }
            else -> result.notImplemented()
        }
    }

    private fun wavHeader(dataBytes: Int): ByteArray {
        val b = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray())
        b.putInt(36 + dataBytes)
        b.put("WAVEfmt ".toByteArray())
        b.putInt(16)
        b.putShort(1)
        b.putShort(1)
        b.putInt(SAMPLE_RATE)
        b.putInt(SAMPLE_RATE * 2)
        b.putShort(2)
        b.putShort(16)
        b.put("data".toByteArray())
        b.putInt(dataBytes)
        return b.array()
    }

    /** Starts AudioRecord capture + foreground service; returns the actual WAV path on success. */
    private fun startRecording(path: String): RecordStart {
        if (recording) stopRecording()
        stopPlayback()
        if (activity.checkSelfPermission(android.Manifest.permission.RECORD_AUDIO) !=
            android.content.pm.PackageManager.PERMISSION_GRANTED
        ) {
            return RecordStart(error = "需要麦克风权限才能录音，请在系统设置中允许「聆记」使用麦克风")
        }
        val minBuf = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuf <= 0) return RecordStart(error = "设备不支持 16 kHz 单声道录音（错误码 $minBuf）")
        val bufSize = maxOf(minBuf, FRAME_BYTES * 4)
        // Try sources in order of speech-optimized quality; some OEM devices reject MIC while
        // another source works, so fall back instead of failing outright.
        val sources = intArrayOf(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.MIC,
            MediaRecorder.AudioSource.DEFAULT,
        )
        var rec: AudioRecord? = null
        var lastError: String? = null
        for (source in sources) {
            val candidate = (try {
                AudioRecord(
                    source,
                    SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    bufSize,
                )
            } catch (e: SecurityException) {
                lastError = "麦克风权限被拒绝"
                null
            } catch (e: Exception) {
                lastError = e.message ?: "AudioRecord 初始化失败"
                null
            }) ?: continue
            if (candidate.state != AudioRecord.STATE_INITIALIZED) {
                candidate.release()
                lastError = "AudioRecord 未初始化（source=$source）"
                continue
            }
            try {
                candidate.startRecording()
            } catch (e: Exception) {
                lastError = e.message ?: "AudioRecord 启动失败"
                candidate.release()
                continue
            }
            if (candidate.recordingState == AudioRecord.RECORDSTATE_RECORDING) {
                rec = candidate
                break
            }
            lastError = "麦克风被其他应用占用或不可用（source=$source）"
            candidate.release()
        }
        if (rec == null) {
            return RecordStart(error = "无法启动录音：${lastError ?: "未知错误"}")
        }
        val target = File(path)
        var actualPath = path
        var out: FileOutputStream? = null
        try {
            val parent = target.parentFile
            if (parent != null && !parent.exists() && !parent.mkdirs()) {
                throw java.io.IOException("无法创建录音目录 ${parent.absolutePath}")
            }
            out = FileOutputStream(target).also { it.write(wavHeader(0)) }
        } catch (e: Exception) {
            // Internal app-private directory needs no storage permission on any Android version.
            val fallbackDir = File(activity.filesDir, "audio").apply { mkdirs() }
            val fallback = File(fallbackDir, target.name)
            try {
                out = FileOutputStream(fallback).also { it.write(wavHeader(0)) }
                actualPath = fallback.absolutePath
            } catch (e2: Exception) {
                rec.release()
                return RecordStart(error = "无法创建录音文件：${e2.message ?: "IO 错误"}")
            }
        }
        val output = out ?: run {
            rec.release()
            return RecordStart(error = "无法创建录音文件：输出流不可用")
        }
        // Foreground service + partial wake lock keep recording & transcription alive
        // while the screen is off or the app is in the background.
        RecordingService.start(activity)
        recorder = rec
        recordOut = output
        recordPath = actualPath
        recordBytes = 0
        recording = true
        recordThread = thread(name = "lingji-record", priority = Thread.MAX_PRIORITY) {
            val chunk = ByteArray(FRAME_BYTES)
            while (recording) {
                val n = try {
                    rec.read(chunk, 0, chunk.size)
                } catch (_: Exception) {
                    -1
                }
                if (n < 0) break
                if (n == 0) continue
                val data = chunk.copyOf(n)
                try {
                    output.write(data)
                    recordBytes += n
                } catch (_: Exception) {
                    break
                }
                handler.post { pcmSink?.success(data) }
                if (n >= 2) {
                    var peak = 0
                    var i = 0
                    while (i + 1 < n) {
                        val v = ((data[i + 1].toInt() shl 8) or (data[i].toInt() and 0xFF)).toShort()
                        peak = maxOf(peak, kotlin.math.abs(v.toInt()))
                        i += 2
                    }
                    emit(mapOf("level" to (peak / 32768.0)))
                }
            }
        }
        emit(mapOf("recording" to true))
        return RecordStart(path = actualPath)
    }

    private fun stopRecording(): Double {
        if (!recording) return recordBytes / 2.0 / SAMPLE_RATE
        recording = false
        RecordingService.stop(activity)
        try { recorder?.stop() } catch (_: Exception) {}
        try { recordThread?.join(1000) } catch (_: Exception) {}
        try { recorder?.release() } catch (_: Exception) {}
        recorder = null
        recordThread = null
        try {
            recordOut?.close()
            recordPath?.let { p ->
                RandomAccessFile(p, "rw").use { f ->
                    f.seek(4)
                    f.writeInt((36 + recordBytes).toInt())
                    f.seek(40)
                    f.writeInt(recordBytes.toInt())
                }
            }
        } catch (_: Exception) {}
        recordOut = null
        emit(mapOf("recording" to false))
        return recordBytes / 2.0 / SAMPLE_RATE
    }

    private fun applyRate() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                val params = android.media.PlaybackParams().setSpeed(playbackRate.toFloat())
                player?.playbackParams = params
            } catch (_: Exception) {}
        }
    }

    private fun startPlayback(path: String): Boolean {
        stopPlayback()
        return try {
            val mp = MediaPlayer()
            mp.setDataSource(path)
            mp.setAudioAttributes(
                android.media.AudioAttributes.Builder()
                    .setUsage(android.media.AudioAttributes.USAGE_MEDIA)
                    .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            mp.prepare()
            applyRateFor(mp)
            mp.start()
            player = mp
            playing = true
            paused = false
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun applyRateFor(mp: MediaPlayer) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            try {
                mp.playbackParams = android.media.PlaybackParams().setSpeed(playbackRate.toFloat())
            } catch (_: Exception) {}
        }
    }

    private fun stopPlayback() {
        playing = false
        paused = false
        try { player?.stop() } catch (_: Exception) {}
        try { player?.release() } catch (_: Exception) {}
        player = null
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != REQ_MIC) return
        val path = pendingRecordPath
        val pending = pendingRecordResult
        pendingRecordPath = null
        pendingRecordResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED
        if (!granted) {
            pending?.error("PERMISSION", "需要麦克风权限才能录音，请在系统设置中允许「聆记」使用麦克风", null)
            return
        }
        if (path == null) {
            pending?.success(null)
            return
        }
        val outcome = startRecording(path)
        if (outcome.error == null) {
            pending?.success(outcome.path)
        } else {
            pending?.error("RECORD", outcome.error, null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (resultCode != Activity.RESULT_OK || data == null) {
            pendingPick?.success(null)
            pendingSave?.success(null)
            pendingPick = null
            pendingSave = null
            pendingSaveBytes = null
            return
        }
        val uri: Uri = data.data ?: return
        when (requestCode) {
            REQ_PICK -> {
                val name = queryName(uri) ?: "audio"
                val ext = name.substringAfterLast('.', "bin")
                val target = File(activity.cacheDir, "import_${System.currentTimeMillis()}.$ext")
                try {
                    activity.contentResolver.openInputStream(uri)?.use { input ->
                        FileOutputStream(target).use { output -> input.copyTo(output) }
                    }
                    pendingPick?.success(target.absolutePath)
                } catch (e: Exception) {
                    pendingPick?.error("IO", e.message, null)
                }
                pendingPick = null
            }
            REQ_SAVE -> {
                try {
                    activity.contentResolver.openOutputStream(uri)?.use { out ->
                        pendingSaveBytes?.let { out.write(it) }
                    }
                    pendingSave?.success(true)
                } catch (e: Exception) {
                    pendingSave?.error("IO", e.message, null)
                }
                pendingSave = null
                pendingSaveBytes = null
            }
        }
    }

    private fun queryName(uri: Uri): String? {
        activity.contentResolver.query(uri, null, null, null, null)?.use { c ->
            val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (idx >= 0 && c.moveToFirst()) return c.getString(idx)
        }
        return null
    }
}
