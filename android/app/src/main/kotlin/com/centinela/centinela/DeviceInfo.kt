package com.centinela.centinela

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.PowerManager
import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Memoria, espacio, procesador y calor: para elegir qué inteligencia cabe y cuándo descansa. */
object DeviceInfo {
    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "centinela/device").setMethodCallHandler { call, result ->
            if (call.method != "facts") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val memory = ActivityManager.MemoryInfo()
                (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(memory)
                val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
                val hot = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
                    power.currentThermalStatus >= PowerManager.THERMAL_STATUS_SEVERE
                result.success(
                    mapOf(
                        "ramMb" to (memory.totalMem / MB).toInt(),
                        "freeMb" to (StatFs(context.filesDir.path).availableBytes / MB).toInt(),
                        "cores" to Runtime.getRuntime().availableProcessors(),
                        "arm64" to Build.SUPPORTED_64_BIT_ABIS.contains("arm64-v8a"),
                        "hot" to hot,
                        "powerSave" to power.isPowerSaveMode,
                    ),
                )
            } catch (e: Exception) {
                result.error("device", e.message, null)
            }
        }
    }

    private const val MB = 1024L * 1024L
}
