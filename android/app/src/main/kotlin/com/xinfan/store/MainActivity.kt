package com.xinfan.store

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 原生能力：
 *  - getInstalledPackages / getInstalledVersion / openApp  -> 已安装检测与「打开」
 *  - installApk / canInstallPackages / openInstallSettings -> 调起系统应用安装器
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.xinfan.store/native"
        private const val FILE_PROVIDER_AUTHORITY_SUFFIX = ".fileprovider"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {

                    // 设置页「目标 FPS」：设置窗口首选刷新率（API 21+）
                    "setPreferredFps" -> {
                        val fps = call.argument<Double>("fps")?.toFloat() ?: 60f
                        try {
                            val attrs = window.attributes
                            @Suppress("DEPRECATION")
                            attrs.preferredRefreshRate = fps
                            window.attributes = attrs
                            result.success(true)
                        } catch (e: Exception) {
                            // 部分设备/系统不支持，静默降级为应用内节流
                            result.success(false)
                        }
                    }

                    "getInstalledPackages" -> {
                        try {
                            val list = packageManager
                                .getInstalledPackages(0)
                                .map { it.packageName }
                            result.success(list)
                        } catch (e: Exception) {
                            result.error("PKG_ERR", e.message, null)
                        }
                    }

                    // JSON 里没有 package_name 时，从下载好的 APK 反查包名
                    // 用于「已安装 / 打开」检测
                    "getApkPackageName" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty() || !File(path).exists()) {
                            result.success(null)
                        } else {
                            try {
                                val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                    packageManager.getPackageArchiveInfo(
                                        path,
                                        PackageManager.PackageInfoFlags.of(0)
                                    )
                                } else {
                                    @Suppress("DEPRECATION")
                                    packageManager.getPackageArchiveInfo(path, 0)
                                }
                                result.success(info?.packageName)
                            } catch (e: Exception) {
                                result.success(null)
                            }
                        }
                    }

                    "getInstalledVersion" -> {
                        val pkg = call.argument<String>("package")
                        if (pkg.isNullOrEmpty()) {
                            result.success(null)
                        } else {
                            try {
                                val info = packageManager.getPackageInfo(pkg, 0)
                                result.success(info.versionName)
                            } catch (e: Exception) {
                                result.success(null)
                            }
                        }
                    }

                    "openApp" -> {
                        val pkg = call.argument<String>("package")
                        val intent = if (pkg.isNullOrEmpty()) null
                        else packageManager.getLaunchIntentForPackage(pkg)
                        if (intent == null) {
                            result.success(false)
                        } else {
                            try {
                                intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }

                    "canInstallPackages" -> {
                        val ok = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else true
                        result.success(ok)
                    }

                    "openInstallSettings" -> {
                        try {
                            val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                )
                            } else {
                                Intent(Settings.ACTION_SECURITY_SETTINGS)
                            }
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.success(false)
                        } else {
                            try {
                                val file = File(path)
                                if (!file.exists()) {
                                    result.success(false)
                                    return@setMethodCallHandler
                                }
                                val uri: Uri =
                                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                                        FileProvider.getUriForFile(
                                            this,
                                            packageName + FILE_PROVIDER_AUTHORITY_SUFFIX,
                                            file
                                        )
                                    } else {
                                        Uri.fromFile(file)
                                    }

                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(
                                        uri,
                                        "application/vnd.android.package-archive"
                                    )
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                                }

                                // 给所有能处理安装 Intent 的 Activity 授予 URI 读权限
                                val targets = packageManager.queryIntentActivities(
                                    intent,
                                    PackageManager.MATCH_DEFAULT_ONLY
                                )
                                for (info in targets) {
                                    grantUriPermission(
                                        info.activityInfo.packageName,
                                        uri,
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                    )
                                }

                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.error("INSTALL_ERR", e.message, null)
                            }
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
