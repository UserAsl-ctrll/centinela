package com.centinela.centinela

import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Servicio en primer plano: mantiene vivo el proceso (y con él los módulos
 * Dart) con la pantalla apagada. Tipo "connectedDevice" porque su trabajo
 * es el Bluetooth (radar y malla).
 */
class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val status = intent?.getStringExtra(EXTRA_STATUS) ?: "Vigilando"
        val notification = Notifications.status(this, status)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(Notifications.STATUS_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(Notifications.STATUS_ID, notification)
            }
        } catch (e: Exception) {
            // Sin permisos o arranque no permitido: mejor parar que cerrar la app.
            stopSelf()
            return START_NOT_STICKY
        }
        // Si el sistema lo mata por falta de memoria, que lo vuelva a crear.
        return START_STICKY
    }

    companion object {
        const val EXTRA_STATUS = "status"
    }
}
