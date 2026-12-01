package com.zenstudyo.app

import android.app.KeyguardManager
import android.content.Context
import android.os.PowerManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Odak sayacı: güç tuşuyla kilitlemek "uygulamadan çıkmak" sayılmasın diye ekran durumunu sorar
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zen/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "isLocked" -> {
                    val power = getSystemService(Context.POWER_SERVICE) as PowerManager
                    val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                    // Ekran kapalı (kilit gecikmesi sürse bile) ya da kilit ekranı açık
                    result.success(!power.isInteractive || keyguard.isKeyguardLocked)
                }
                else -> result.notImplemented()
            }
        }
    }
}
