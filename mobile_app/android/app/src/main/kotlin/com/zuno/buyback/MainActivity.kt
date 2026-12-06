package com.zuno.buyback

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.zuno.buyback/whatsapp"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createHighImportanceNotificationChannel()
    }

    private fun createHighImportanceNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelId = "zuno_high_importance"
            val channelName = "ZUNO Alerts & Order Updates"
            val channelDescription = "Important order, pickup, payout, and system notifications."
            val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            val channel = NotificationChannel(
                channelId,
                channelName,
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = channelDescription
                enableLights(true)
                enableVibration(true)
                setSound(soundUri, audioAttributes)
            }

            val manager = getSystemService(NotificationManager::class.java)
            manager?.createNotificationChannel(channel)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "shareDirectWhatsAppPdf") {
                val filePath = call.argument<String>("filePath")
                val rawPhone = call.argument<String>("phone") ?: ""
                val text = call.argument<String>("text") ?: ""

                if (filePath == null) {
                    result.error("INVALID_PATH", "File path is required", null)
                    return@setMethodCallHandler
                }

                try {
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "PDF file not found at $filePath", null)
                        return@setMethodCallHandler
                    }

                    val uri: Uri = try {
                        FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            file
                        )
                    } catch (e: Exception) {
                        FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.flutter.share_provider",
                            file
                        )
                    }

                    val cleanPhone = rawPhone.replace("+", "").replace(" ", "").replace("-", "")
                    val targetPhone = if (cleanPhone.length == 10) "91$cleanPhone" else cleanPhone

                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "application/pdf"
                        putExtra(Intent.EXTRA_STREAM, uri)
                        putExtra(Intent.EXTRA_TEXT, text)
                        putExtra("jid", "$targetPhone@s.whatsapp.net")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }

                    try {
                        intent.setPackage("com.whatsapp")
                        startActivity(intent)
                        result.success(true)
                    } catch (e1: Exception) {
                        try {
                            intent.setPackage("com.whatsapp.w4b")
                            startActivity(intent)
                            result.success(true)
                        } catch (e2: Exception) {
                            result.error("WHATSAPP_NOT_INSTALLED", "WhatsApp is not installed", null)
                        }
                    }
                } catch (e: Exception) {
                    result.error("INTENT_ERROR", e.localizedMessage, null)
                }
            } else if (call.method == "openPdfFile") {
                val filePath = call.argument<String>("filePath")
                if (filePath.isNullOrBlank()) {
                    result.error("INVALID_PATH", "File path is required", null)
                    return@setMethodCallHandler
                }
                try {
                    val file = File(filePath)
                    if (!file.exists()) {
                        result.error("FILE_NOT_FOUND", "PDF file not found at $filePath", null)
                        return@setMethodCallHandler
                    }
                    val uri: Uri = try {
                        FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.fileprovider",
                            file
                        )
                    } catch (e: Exception) {
                        FileProvider.getUriForFile(
                            this,
                            "${applicationContext.packageName}.flutter.share_provider",
                            file
                        )
                    }
                    val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/pdf")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    val chooser = Intent.createChooser(viewIntent, "Open Bill PDF")
                    chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(chooser)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("OPEN_FAILED", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }
}
