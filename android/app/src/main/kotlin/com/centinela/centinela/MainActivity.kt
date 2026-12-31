package com.centinela.centinela

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import com.centinela.centinela.sos.SosChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingPermission: MethodChannel.Result? = null

    /** Botón de emergencia: permisos y contacto que se están pidiendo ahora. */
    private var sosPermission: MethodChannel.Result? = null
    private var sosContact: MethodChannel.Result? = null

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
                "autostart" -> result.success(autostartScreen() != null)
                "openAutostart" -> result.success(openAutostart())
                "sosPermission" -> requestSos(call.arguments as String, result)
                "sosPickContact" -> pickSosContact(result)
                else -> result.notImplemented()
            }
        }
    }

    /** Los permisos del botón de emergencia se piden al configurarlo, de uno en uno y con su motivo. */
    private fun requestSos(which: String, result: MethodChannel.Result) {
        val wanted = when (which) {
            "sms" -> arrayOf(Manifest.permission.SEND_SMS)
            "location" -> arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)
            "background" -> arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
            else -> emptyArray()
        }
        if (wanted.isEmpty() || checkSelfPermission(wanted[0]) == PackageManager.PERMISSION_GRANTED) {
            result.success(wanted.isNotEmpty())
            return
        }
        sosPermission?.success(false)
        sosPermission = result
        requestPermissions(wanted, REQUEST_SOS)
    }

    /** La agenda del sistema: devuelve solo el contacto elegido, sin permiso para leer los demás. */
    private fun pickSosContact(result: MethodChannel.Result) {
        sosContact?.success(null)
        sosContact = result
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(SosChannel.PICK, REQUEST_CONTACT)
        } catch (_: Exception) {
            sosContact = null
            result.error("sos", "Este móvil no tiene agenda: escribe el número a mano.", null)
        }
    }

    @Deprecated("La de siempre: FlutterActivity no usa la nueva")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CONTACT) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        sosContact?.success(
            try {
                if (resultCode == RESULT_OK) SosChannel.picked(this, data) else null
            } catch (_: Exception) {
                null
            },
        )
        sosContact = null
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
        sosPermission?.success(false)
        sosPermission = null
        sosContact?.success(null)
        sosContact = null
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

    /**
     * La pantalla de «inicio automático» de cada fabricante. Android no la
     * tiene, pero Xiaomi, Oppo, Vivo o Huawei sí: sin ese permiso cierran la app
     * al rato y nada la vuelve a abrir. No se puede saber si está dado.
     */
    private fun autostartScreen(): Intent? = AUTOSTART
        .map { (pkg, cls) -> Intent().setClassName(pkg, cls).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
        .firstOrNull { it.resolveActivity(packageManager) != null }

    private fun openAutostart(): Boolean = try {
        autostartScreen()?.let { startActivity(it) } != null
    } catch (_: Exception) {
        false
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
        if (requestCode == REQUEST_SOS) {
            sosPermission?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            sosPermission = null
        }
    }

    companion object {
        const val EXTRA_OPENS = "opens"
        private val AUTOSTART = listOf(
            "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
            "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
            "com.oppo.safe" to "com.oppo.safe.permission.startup.StartupAppListActivity",
            "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
            "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        )
        private const val REQUEST_NOTIFICATIONS = 4711
        private const val REQUEST_NEARBY_WIFI = 4712
        private const val REQUEST_SOS = 4713
        private const val REQUEST_CONTACT = 4714
    }
}
