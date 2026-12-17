package com.centinela.centinela

import android.Manifest
import android.app.Application
import android.content.pm.PackageManager
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * Crea el motor de Flutter una sola vez y lo guarda en caché: así el código
 * Dart (los módulos) sigue vivo aunque se cierre la pantalla de la app,
 * mientras el servicio en primer plano mantenga el proceso.
 */
class CentinelaApplication : Application() {
    private var aware: WifiAwareMesh? = null

    override fun onCreate() {
        super.onCreate()
        val engine = FlutterEngine(this)
        registerKeepAliveChannel(engine)
        Compass(this).register(engine.dartExecutor.binaryMessenger)
        aware = WifiAwareMesh(this, engine.dartExecutor.binaryMessenger)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
    }

    private fun registerKeepAliveChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "centinela/keepalive").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        if (!hasBluetoothPermission()) {
                            // Android 14+ cerraría la app si arrancamos el servicio sin este permiso.
                            result.error("permission", "Concede los permisos de Bluetooth para vigilar en segundo plano.", null)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(this, KeepAliveService::class.java)
                            .putExtra(KeepAliveService.EXTRA_STATUS, call.argument<String>("status") ?: "")
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent) else startService(intent)
                        result.success(null)
                    }
                    "update" -> {
                        // Solo refresca el texto: no reinicia el servicio.
                        Notifications.updateStatus(this, call.argument<String>("status") ?: "")
                        result.success(null)
                    }
                    "notify" -> {
                        Notifications.alert(
                            this,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                            call.argument<Boolean>("urgent") ?: false,
                        )
                        result.success(null)
                    }
                    "stop" -> {
                        stopService(Intent(this, KeepAliveService::class.java))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("keepalive", e.message, null)
            }
        }
    }

    private fun hasBluetoothPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return listOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN)
            .any { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    }

    companion object {
        const val ENGINE_ID = "centinela"
    }
}
