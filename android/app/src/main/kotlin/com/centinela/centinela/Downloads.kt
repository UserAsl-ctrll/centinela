package com.centinela.centinela

import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.StatFs
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Lo que las descargas necesitan de Android: que el móvil no se duerma ni
 * apague la wifi a mitad, que el proceso siga vivo con la app cerrada, la
 * notificación con el progreso y calcular huellas deprisa (con las
 * instrucciones del procesador: 2,6 GB en segundos).
 */
class Downloads(private val ctx: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val slow = Executors.newSingleThreadExecutor()
    private var cpu: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    /** El servicio lo levantó una descarga, no la vigilancia: al acabar se quita. */
    private var ownService = false

    init {
        MethodChannel(messenger, "centinela/descargas").setMethodCallHandler { call, result ->
            when (call.method) {
                "work" -> {
                    work(call.argument<String>("line") ?: "", call.argument<Int>("percent"))
                    result.success(null)
                }
                "rest" -> {
                    rest()
                    result.success(null)
                }
                "done" -> {
                    Notifications.alert(ctx, "descarga", call.argument<String>("title") ?: "", "Ya está en el móvil y funciona sin internet.", "")
                    result.success(null)
                }
                "free" -> result.success(StatFs(ctx.filesDir.path).availableBytes)
                "sha256" -> {
                    val path = call.argument<String>("path") ?: ""
                    slow.execute {
                        val out = runCatching { sha256(File(path)) }
                        main.post {
                            out.fold({ result.success(it) }, { result.error("sha256", it.message, null) })
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun work(line: String, percent: Int?) {
        // Con tope: si algo se queda colgado, el móvil acaba descansando.
        (cpu ?: ctx.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "centinela:descarga")
            .apply { setReferenceCounted(false) }.also { cpu = it }).acquire(HOLD_MS)
        @Suppress("DEPRECATION")
        val w = wifi ?: ctx.applicationContext.getSystemService(WifiManager::class.java)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "centinela:descarga")
            .apply { setReferenceCounted(false) }.also { wifi = it }
        if (!w.isHeld) runCatching { w.acquire() }
        if (!Vigil.serviceAlive) {
            // Desde el fondo Android puede no dejar: la descarga sigue mientras viva la app.
            runCatching { Vigil.start(ctx) }.onSuccess { ownService = !Vigil.wanted(ctx) }
        }
        Notifications.download(ctx, line, percent)
    }

    private fun rest() {
        cpu?.let { if (it.isHeld) it.release() }
        wifi?.let { if (it.isHeld) it.release() }
        Notifications.clearDownload(ctx)
        if (ownService && !Vigil.wanted(ctx)) ctx.stopService(Intent(ctx, KeepAliveService::class.java))
        ownService = false
    }

    private fun sha256(f: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        val buf = ByteArray(1 shl 20)
        FileInputStream(f).use { s ->
            while (true) {
                val n = s.read(buf)
                if (n < 0) break
                md.update(buf, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private companion object {
        const val HOLD_MS = 10 * 60 * 1000L
    }
}
