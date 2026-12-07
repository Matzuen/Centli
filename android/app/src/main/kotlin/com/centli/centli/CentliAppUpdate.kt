package com.centli.centli

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File

class CentliUpdateFileProvider : FileProvider()

internal class CentliAppUpdate(private val activity: Activity) :
    MethodChannel.MethodCallHandler {

    override fun onMethodCall(
        call: io.flutter.plugin.common.MethodCall,
        result: MethodChannel.Result,
    ) {
        try {
            when (call.method) {
                "supportedAbis" -> result.success(
                    if (BuildConfig.DEBUG) emptyList<String>() else Build.SUPPORTED_ABIS.toList(),
                )
                "install" -> result.success(install())
                "openInstallSettings" -> {
                    activity.startActivity(
                        Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.fromParts("package", activity.packageName, null),
                        ),
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("update_unavailable", e.message, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun install(): String {
        check(!BuildConfig.DEBUG)
        val apk = File(activity.cacheDir, "centli-update/update.apk")
        if (!apk.isFile) return "missing"
        val packages = activity.packageManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packages.canRequestPackageInstalls()) {
            return "permission"
        }
        val candidate = packages.getPackageArchiveInfo(apk.path, 0) ?: return "incompatible"
        val installed = packages.getPackageInfo(activity.packageName, 0)
        if (candidate.packageName != activity.packageName ||
            versionCode(candidate) <= versionCode(installed)
        ) {
            return "incompatible"
        }
        // Android's installer confirms the action and enforces signing compatibility.
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", apk)
        activity.startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
        return "opened"
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
        else info.versionCode.toLong()
}
