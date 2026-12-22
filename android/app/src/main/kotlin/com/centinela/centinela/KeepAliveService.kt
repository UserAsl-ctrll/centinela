package com.centinela.centinela

import android.Manifest
import android.app.Service
import android.content.pm.PackageManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Servicio en primer plano: mantiene vivo el proceso (y con él los módulos
 * Dart) con la pantalla apagada. Tipo "connectedDevice" por el Bluetooth
 * (radar y malla) y, si hay permiso de ubicación, también "location" para
 * seguir grabando el camino de vuelta con el móvil en el bolsillo.
 */
class KeepAliveService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val status = intent?.getStringExtra(EXTRA_STATUS) ?: "Vigilando"
        val notification = Notifications.status(this, status)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(Notifications.STATUS_ID, notification, serviceTypes())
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

    /**
     * Android 14 rechaza un tipo cuyo permiso no esté concedido: solo se pide lo que hay.
     * Con el radar y el grupo en pausa no se pide Bluetooth y basta con la ubicación.
     */
    private fun serviceTypes(): Int {
        var types = 0
        val bt = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
        if (bt) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
        val gps = checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (gps) types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
        // La vigilancia de noticias no depende de ningún permiso: en Android 14+
        // va con «specialUse» (antes no hace falta tipo). Sin esto, quien no
        // daba ubicación se quedaba sin segundo plano.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
        }
        return types
    }

    companion object {
        const val EXTRA_STATUS = "status"
    }
}
