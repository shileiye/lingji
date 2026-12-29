package com.lingji.lingji

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Handles APK installation for the in-app updater and reports the native version. */
class UpdateChannel(
    private val activity: Activity,
    engine: FlutterEngine,
) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "lingji/update")

    companion object {
        fun register(activity: Activity, engine: FlutterEngine): UpdateChannel {
            val ch = UpdateChannel(activity, engine)
            ch.channel.setMethodCallHandler(ch)
            return ch
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getVersion" -> result.success(
                mapOf(
                    "version" to BuildConfig.VERSION_NAME,
                    "versionCode" to BuildConfig.VERSION_CODE,
                ),
            )
            "installApk" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrEmpty()) {
                    return result.error("ARG", "missing apk path", null)
                }
                val file = File(path)
                if (!file.exists()) {
                    return result.error("IO", "安装包不存在，请重新下载", null)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    !activity.packageManager.canRequestPackageInstalls()
                ) {
                    try {
                        activity.startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${activity.packageName}"),
                            ),
                        )
                    } catch (_: Exception) {
                    }
                    return result.error(
                        "PERMISSION",
                        "请在系统设置中允许「聆记」安装未知来源应用，然后再次点击安装",
                        null,
                    )
                }
                try {
                    val uri = resolveApkUri(file)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("INSTALL", e.message ?: "无法打开安装器", null)
                }
            }
            "getExportDir" -> {
                val base = activity.getExternalFilesDir(null) ?: activity.filesDir
                val dir = File(base, "exports").apply { mkdirs() }
                result.success(dir.absolutePath)
            }
            else -> result.notImplemented()
        }
    }

    /** Resolves a FileProvider URI even for legacy download locations outside configured roots. */
    private fun resolveApkUri(file: File): Uri {
        val authority = "${activity.packageName}.fileprovider"
        return try {
            FileProvider.getUriForFile(activity, authority, file)
        } catch (_: IllegalArgumentException) {
            val dir = File(activity.cacheDir, "updates").apply { mkdirs() }
            val copy = File(dir, "lingji-update.apk")
            file.copyTo(copy, overwrite = true)
            FileProvider.getUriForFile(activity, authority, copy)
        }
    }
}
