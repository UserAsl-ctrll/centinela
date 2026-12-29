package com.centinela.centinela

import android.app.Application
import android.content.Intent
import com.centinela.centinela.sos.SosChannel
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
    private var keepAlive: MethodChannel? = null

    override fun onCreate() {
        super.onCreate()
        // El botón de emergencia vive en su propio proceso (`:sos`) y no necesita
        // a Flutter: allí no se carga, para que se abra al instante.
        if (getProcessName() != packageName) return
        val engine = FlutterEngine(this)
        registerKeepAliveChannel(engine)
        Compass(this).register(engine.dartExecutor.binaryMessenger)
        DeviceInfo.register(this, engine.dartExecutor.binaryMessenger)
        Eyes(this, engine.dartExecutor.binaryMessenger)
        Downloads(this, engine.dartExecutor.binaryMessenger)
        Backup(this, engine.dartExecutor.binaryMessenger)
        SosChannel(this, engine.dartExecutor.binaryMessenger)
        aware = WifiAwareMesh(this, engine.dartExecutor.binaryMessenger)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
    }

    /** La alarma periódica ha despertado el móvil: que Dart mire si toca una vuelta. */
    fun tick() {
        keepAlive?.invokeMethod("tick", null)
    }

    private fun registerKeepAliveChannel(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "centinela/keepalive")
        keepAlive = channel
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        // Ya no hace falta Bluetooth ni ubicación: el servicio usa el tipo
                        // «specialUse» (Android 14+) para la vigilancia de noticias.
                        // Se apunta antes de intentarlo: si Android no deja ahora,
                        // la comprobación periódica lo volverá a probar.
                        Vigil.setWanted(this, true)
                        Notifications.updateStatus(this, call.argument<String>("status") ?: "")
                        // Si ya lo levantó el arranque del móvil, no se toca:
                        // Android podría no dejar volver a arrancarlo desde el fondo.
                        if (Vigil.ensure(this)) {
                            result.success(null)
                        } else {
                            result.error("keepalive", "Android no deja vigilar en segundo plano hasta que abras Centinela.", null)
                        }
                    }
                    "update" -> {
                        // Solo refresca el texto: no reinicia el servicio.
                        Notifications.updateStatus(this, call.argument<String>("status") ?: "")
                        result.success(null)
                    }
                    "notify" -> {
                        Notifications.alert(
                            this,
                            call.argument<String>("id") ?: "aviso",
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                            call.argument<String>("channel") ?: "",
                            call.argument<String>("opens"),
                        )
                        result.success(null)
                    }
                    "hold" -> {
                        Vigil.hold(this)
                        result.success(null)
                    }
                    "release" -> {
                        Vigil.release()
                        result.success(null)
                    }
                    "stop" -> {
                        Vigil.setWanted(this, false)
                        Vigil.release()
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

    companion object {
        const val ENGINE_ID = "centinela"
    }
}
