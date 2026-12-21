package net.yoshida.morebettergakujo

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Opens the system installer for an APK the app downloaded into its own cache. */
internal class AppInstaller(private val activity: Activity) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "canInstall" -> result.success(canInstall())
                "openInstallSettings" -> result.success(openInstallSettings())
                "install" -> install(call.argument<String>("path"), result)
                else -> result.notImplemented()
            }
        }
    }

    private fun canInstall(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            activity.packageManager.canRequestPackageInstalls()

    private fun openInstallSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${activity.packageName}"),
        )
        return try {
            activity.startActivity(intent)
            true
        } catch (error: ActivityNotFoundException) {
            false
        }
    }

    private fun install(path: String?, result: MethodChannel.Result) {
        val file = path?.let { File(it) }
        if (file == null || !isUpdateApk(file)) {
            result.error("invalid_apk", "The update file is missing or not in the update folder", null)
            return
        }
        if (!canInstall()) {
            result.error("install_not_allowed", "Installing apps from this app is not allowed", null)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updatefileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, APK_MIME_TYPE)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(intent)
            result.success(null)
        } catch (error: ActivityNotFoundException) {
            result.error("installer_unavailable", "No installer could open the update", null)
        } catch (error: IllegalArgumentException) {
            result.error("invalid_apk", "The update file cannot be shared", null)
        }
    }

    // Only the file the app itself downloaded may be handed to the installer.
    private fun isUpdateApk(file: File): Boolean {
        val folder = File(activity.cacheDir, UPDATE_FOLDER).canonicalFile
        val canonical = file.canonicalFile
        return canonical.isFile && canonical.parentFile == folder && canonical.extension == "apk"
    }

    private companion object {
        const val CHANNEL = "net.yoshida.morebettergakujo/app_installer"
        const val UPDATE_FOLDER = "app_update"
        const val APK_MIME_TYPE = "application/vnd.android.package-archive"
    }
}
