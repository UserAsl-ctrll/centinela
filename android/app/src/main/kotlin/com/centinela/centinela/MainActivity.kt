package com.centinela.centinela

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    /** La situación de la notificación que se acaba de tocar, hasta que Dart la recoja. */
    private var opens: String? = null

    /** Usa el motor creado por [CentinelaApplication] y no lo destruye al cerrarse. */
    override fun getCachedEngineId(): String = CentinelaApplication.ENGINE_ID
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "centinela/activity").setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> requestNotifications(result)
                "takeOpens" -> {
                    result.success(opens)
                    opens = null
                }
                "requestNearbyWifi" -> requestNearbyWifi(result)
                "batteryExempt" -> result.success(batteryExempt())
                "requestBatteryExemption" -> requestBatteryExemption(result)
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Al girar la pantalla el intent es el mismo: solo cuenta la primera vez.
        if (savedInstanceState == null) opens = intent?.getStringExtra(EXTRA_OPENS)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(EXTRA_OPENS)?.let { opens = it }
    }

    override fun onStart() {
        super.onStart()
        Vigil.screenVisible = true
    }

    /**
     * Con la app delante, Android deja arrancar el servicio siempre: si estaba
     * parado vuelve, y si arrancó solo al encender el móvil recupera la ubicación.
     */
    override fun onResume() {
        super.onResume()
        if (!Vigil.wanted(this)) return
        try {
            Vigil.start(this)
        } catch (_: Exception) {
            Notifications.askToOpen(this)
        }
    }

    override fun onStop() {
        Vigil.screenVisible = false
        super.onStop()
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

    /** ¿Android deja a Centinela trabajar en segundo plano sin recortes? */
    private fun batteryExempt(): Boolean {
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    /**
     * Pide al usuario que quite a Centinela de la optimización de batería
     * (para que los barridos de 15 min no se retrasen). Abre el diálogo del
     * sistema; devuelve el estado actual.
     */
    private fun requestBatteryExemption(result: MethodChannel.Result) {
        if (batteryExempt()) {
            result.success(true)
            return
        }
        try {
            startActivity(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).setData(Uri.parse("package:$packageName")),
            )
        } catch (_: Exception) {
            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
        }
        result.success(false)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS || requestCode == REQUEST_NEARBY_WIFI) {
            pendingPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pendingPermission = null
        }
    }

    companion object {
        const val EXTRA_OPENS = "opens"
        private const val REQUEST_NOTIFICATIONS = 4711
        private const val REQUEST_NEARBY_WIFI = 4712
    }
}
