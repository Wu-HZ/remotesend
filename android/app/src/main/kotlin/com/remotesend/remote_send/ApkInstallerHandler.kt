package com.remotesend.remote_send

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Opens APKs in Android's package installer, requesting per-app permission first. */
internal class ApkInstallerHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "remote_send/apk_installer")
    private var pendingPath: String? = null
    private var pendingResult: MethodChannel.Result? = null
    private var pendingUpdateVersionName: String? = null
    private var pendingUpdateVersionCode: Int? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "install" && call.method != "installUpdate") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            val versionName = if (call.method == "installUpdate") {
                call.argument<String>("versionName")
            } else null
            val versionCode = if (call.method == "installUpdate") {
                call.argument<Int>("versionCode")
            } else null
            if (path.isNullOrBlank() ||
                (call.method == "installUpdate" &&
                    (versionName.isNullOrBlank() || versionCode == null || versionCode <= 0))
            ) {
                result.success("failed")
                return@setMethodCallHandler
            }
            requestOrStartInstall(path, result, versionName, versionCode)
        }
    }

    private fun requestOrStartInstall(
        path: String,
        result: MethodChannel.Result,
        versionName: String?,
        versionCode: Int?,
    ) {
        val file = File(path)
        if (!file.isAbsolute || !file.isFile || !file.canRead() ||
            !file.extension.equals("apk", ignoreCase = true)
        ) {
            result.success("failed")
            return
        }
        if (pendingResult != null) {
            result.success("unavailable")
            return
        }
        if (versionCode != null &&
            (versionName == null ||
                !AndroidUpdateApkVerifier.verify(
                    activity.packageManager,
                    activity.packageName,
                    file,
                    versionName,
                    versionCode,
                ))
        ) {
            result.success("untrusted")
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            pendingPath = file.absolutePath
            pendingResult = result
            pendingUpdateVersionName = versionName
            pendingUpdateVersionCode = versionCode
            try {
                activity.startActivity(
                    Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:${activity.packageName}"),
                    ),
                )
            } catch (_: ActivityNotFoundException) {
                finishPending("unavailable")
            } catch (_: SecurityException) {
                finishPending("unavailable")
            }
            return
        }
        startInstaller(file, result)
    }

    /** Called when the user returns from Android's per-source install settings. */
    fun onResume() {
        val path = pendingPath ?: return
        val result = pendingResult ?: return
        val versionName = pendingUpdateVersionName
        val versionCode = pendingUpdateVersionCode
        pendingPath = null
        pendingResult = null
        pendingUpdateVersionName = null
        pendingUpdateVersionCode = null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            result.success("permission_denied")
            return
        }
        val file = File(path)
        if (versionCode != null &&
            (versionName == null ||
                !AndroidUpdateApkVerifier.verify(
                    activity.packageManager, activity.packageName,
                    file, versionName, versionCode,
                ))
        ) {
            result.success("untrusted")
            return
        }
        startInstaller(file, result)
    }

    private fun startInstaller(file: File, result: MethodChannel.Result) {
        val uri = try {
            FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                file,
            )
        } catch (_: IllegalArgumentException) {
            result.success("failed")
            return
        }
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        intent.clipData = ClipData.newUri(activity.contentResolver, file.name, uri)
        try {
            activity.startActivity(intent)
            result.success("started")
        } catch (_: ActivityNotFoundException) {
            result.success("unavailable")
        } catch (_: SecurityException) {
            result.success("failed")
        }
    }

    private fun finishPending(status: String) {
        val result = pendingResult
        pendingPath = null
        pendingResult = null
        pendingUpdateVersionName = null
        pendingUpdateVersionCode = null
        result?.success(status)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        finishPending("unavailable")
    }
}
