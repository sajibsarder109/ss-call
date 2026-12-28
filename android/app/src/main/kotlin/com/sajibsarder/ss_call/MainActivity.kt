package com.sajibsarder.ss_call

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ss_call/native")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "supportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
                        "shareText" -> {
                            val text = call.argument<String>("text") ?: ""
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, text)
                            }
                            startActivity(Intent.createChooser(intent, "Share"))
                            result.success(true)
                        }
                        "startCall" -> {
                            val intent = Intent(this, CallActivity::class.java).apply {
                                putExtra("url", call.argument<String>("url") ?: "")
                                putExtra("host", call.argument<String>("host") ?: "")
                                putExtra("audioOnly", call.argument<Boolean>("audioOnly") ?: false)
                                putExtra("inviteText", call.argument<String>("inviteText") ?: "")
                            }
                            startActivity(intent)
                            result.success(true)
                        }
                        "canInstallPackages" -> result.success(
                            Build.VERSION.SDK_INT < 26 ||
                                packageManager.canRequestPackageInstalls()
                        )
                        "requestInstallPermission" -> {
                            if (Build.VERSION.SDK_INT >= 26) {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            }
                            result.success(true)
                        }
                        "installApk" -> {
                            val path = call.argument<String>("path") ?: ""
                            val file = File(path)
                            val uri = FileProvider.getUriForFile(
                                this, "$packageName.fileprovider", file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_ACTIVITY_NEW_TASK
                                )
                            }
                            startActivity(intent)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("native_error", e.message, null)
                }
            }
    }
}
