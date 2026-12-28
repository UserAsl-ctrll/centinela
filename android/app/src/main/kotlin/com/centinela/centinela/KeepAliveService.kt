package com.centinela.centinela

import android.Manifest
import android.app.Notification
import android.app.Service
import android.content.pm.PackageManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Servicio en primer plano: mantiene vivo el proceso (y con él los módulos
 * Dart) con la pantalla apagada.
 *
 * Tipos: la vigilancia de fuentes públicas va como «specialUse», que es el
 * único que encaja y que Android 14 y 15 dejan arrancar al encender el móvil
 * (al arrancar prohíben los de datos, cámara, micrófono, multimedia y llamada).
 * Con la app en pantalla se añaden, si hay permiso, «connectedDevice» por el
 * Bluetooth y «location» para grabar el camino de vuelta; este último Android
 * no lo da nunca desde el fondo, así que se recupera al abrir la app.
 */
class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = Notifications.status(this, Notifications.lastStatus)
        // Primero con todo lo que haya permiso; si Android lo rechaza (por
        // ejemplo, la ubicación desde el fondo), solo la vigilancia.
        val ok = foreground(notification, fullTypes()) || foreground(notification, baseTypes())
        // Ya estaba en marcha y solo no se pudo cambiar de tipo: sigue igual.
        if (!ok && Vigil.serviceAlive) return START_STICKY
        if (!ok) {
            // Mejor parar y decirlo que cerrar la app o callar.
            Vigil.serviceAlive = false
            Notifications.askToOpen(this)
            stopSelf()
            return START_NOT_STICKY
        }
        Vigil.serviceAlive = true
        Notifications.clearAskToOpen(this)
        // Si el sistema lo mata por falta de memoria, que lo vuelva a crear.
        return START_STICKY
    }

    override fun onDestroy() {
        Vigil.serviceAlive = false
        super.onDestroy()
    }

    private fun foreground(notification: Notification, types: Int): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && types != 0) {
            startForeground(Notifications.STATUS_ID, notification, types)
        } else {
            startForeground(Notifications.STATUS_ID, notification)
        }
        true
    } catch (_: Exception) {
        false
    }

    /** La vigilancia de noticias no depende de ningún permiso (antes de Android 14 no hace falta tipo). */
    private fun baseTypes(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0

    /** Android 14 rechaza un tipo cuyo permiso no esté concedido: solo se pide lo que hay. */
    private fun fullTypes(): Int {
        var types = baseTypes()
        if (!Vigil.screenVisible) return types
        val bt = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
        if (bt) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
        val gps = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (gps) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        return types
    }
}
