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

    companion object {
        private const val REQ_PICK = 4101
        private const val REQ_SAVE = 4102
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
                val ok = startRecording(path)
                if (ok) result.success(null) else result.error("RECORD", "cannot start AudioRecord", null)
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

    private fun startRecording(path: String): Boolean {
        if (recording) stopRecording()
        stopPlayback()
        val minBuf = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val bufSize = maxOf(minBuf, FRAME_BYTES * 4)
        val rec = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufSize,
            )
        } catch (e: SecurityException) {
            return false
        } catch (e: Exception) {
            return false
        }
        if (rec.state != AudioRecord.STATE_INITIALIZED) {
            rec.release()
            return false
        }
        val out = try {
            FileOutputStream(File(path)).also { it.write(wavHeader(0)) }
        } catch (e: Exception) {
            rec.release()
            return false
        }
        recorder = rec
        recordOut = out
        recordPath = path
        recordBytes = 0
        recording = true
        rec.startRecording()
        recordThread = thread(name = "lingji-record", priority = Thread.MAX_PRIORITY) {
            val chunk = ByteArray(FRAME_BYTES)
            while (recording) {
                val n = rec.read(chunk, 0, chunk.size)
                if (n <= 0) continue
                val data = chunk.copyOf(n)
                try {
                    out.write(data)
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
        return true
    }

    private fun stopRecording(): Double {
        if (!recording) return recordBytes / 2.0 / SAMPLE_RATE
        recording = false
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
