package com.centinela.centinela

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    /** Usa el motor creado por [CentinelaApplication] y no lo destruye al cerrarse. */
    override fun getCachedEngineId(): String = CentinelaApplication.ENGINE_ID
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "centinela/activity").setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> requestNotifications(result)
                "requestNearbyWifi" -> requestNearbyWifi(result)
                else -> result.notImplemented()
            }
        }
    }

    /** El motor sobrevive a la actividad: soltamos el canal para no retenerla. */
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "centinela/activity").setMethodCallHandler(null)
        pendingPermission?.success(false)
        pendingPermission = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        pendingPermission = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    /** Wi-Fi Aware: Android 13+ pide "dispositivos Wi-Fi cercanos"; antes, la ubicación. */
    private fun requestNearbyWifi(result: MethodChannel.Result) {
        val permission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Manifest.permission.NEARBY_WIFI_DEVICES
        } else {
            Manifest.permission.ACCESS_FINE_LOCATION
        }
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        pendingPermission?.success(false)
        pendingPermission = result
        requestPermissions(arrayOf(permission), REQUEST_NEARBY_WIFI)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS || requestCode == REQUEST_NEARBY_WIFI) {
            pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
    }

    companion object {
        private const val REQUEST_NOTIFICATIONS = 4711
        private const val REQUEST_NEARBY_WIFI = 4712
    }
}
