package com.remotesend.remote_send

import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest

/** Reject a different package, downgrade, changed signing cert, or mismatched signed feed. */
internal object AndroidUpdateApkVerifier {
    fun verify(
        packageManager: PackageManager,
        installedPackageName: String,
        apk: File,
        expectedVersionName: String,
        expectedVersionCode: Int,
    ): Boolean {
        if (expectedVersionCode <= 0 || !apk.isFile || !apk.canRead()) return false
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val installed = try {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(installedPackageName, flags)
        } catch (_: PackageManager.NameNotFoundException) {
            return false
        }
        @Suppress("DEPRECATION")
        val candidate = packageManager.getPackageArchiveInfo(apk.absolutePath, flags)
            ?: return false
        val installedSigners = certificateDigests(installed)
        val candidateSigners = certificateDigests(candidate)
        return identityMatches(
            installedPackageName = installedPackageName,
            installedVersionCode = versionCode(installed),
            installedSigners = installedSigners,
            candidatePackageName = candidate.packageName,
            candidateVersionName = candidate.versionName,
            candidateVersionCode = versionCode(candidate),
            candidateSigners = candidateSigners,
            expectedVersionName = expectedVersionName,
            expectedVersionCode = expectedVersionCode.toLong(),
        )
    }

    internal fun identityMatches(
        installedPackageName: String,
        installedVersionCode: Long,
        installedSigners: Set<String>,
        candidatePackageName: String,
        candidateVersionName: String?,
        candidateVersionCode: Long,
        candidateSigners: Set<String>,
        expectedVersionName: String,
        expectedVersionCode: Long,
    ): Boolean = installedPackageName == candidatePackageName &&
        candidateVersionName == expectedVersionName &&
        candidateVersionCode == expectedVersionCode &&
        candidateVersionCode > installedVersionCode &&
        installedSigners.isNotEmpty() && installedSigners == candidateSigners

    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }

    private fun certificateDigests(info: PackageInfo): Set<String> {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            info.signatures
        } ?: return emptySet()
        return signatures.map { signature ->
            MessageDigest.getInstance("SHA-256")
                .digest(signature.toByteArray())
                .joinToString("") { byte -> "%02x".format(byte.toInt() and 0xff) }
        }.toSet()
    }
}
