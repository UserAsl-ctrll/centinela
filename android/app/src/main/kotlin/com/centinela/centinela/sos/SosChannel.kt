package com.centinela.centinela.sos

import android.Manifest
import android.app.Activity
import android.app.StatusBarManager
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.ContactsContract
import android.provider.Settings
import android.telephony.PhoneNumberUtils
import android.telephony.TelephonyManager
import com.centinela.centinela.R
import com.centinela.centinela.Vigil
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/** Puente con la parte de Flutter: ajustes, estado y órdenes. La alarma no lo necesita para funcionar. */
class SosChannel(private val ctx: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "centinela/sos")

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "get" -> result.success(state())
                    "setConfig" -> {
                        SosStore.saveConfig(ctx, JSONObject(call.arguments as String))
                        result.success(state())
                    }
                    "setEmergency" -> {
                        SosStore.saveEmergency(
                            ctx, call.argument<String>("number") ?: "", call.argument<String>("country") ?: "",
                            call.argument<Boolean>("live") ?: false,
                        )
                        result.success(null)
                    }
                    "rememberFix" -> {
                        // Sin nadie a quien avisar no se guarda dónde está la persona.
                        if (SosStore.config(ctx).contacts.isNotEmpty()) {
                            SosStore.saveLast(
                                ctx,
                                SosFix(
                                    call.argument<Double>("lat")!!, call.argument<Double>("lon")!!,
                                    call.argument<Double>("acc")!!, call.argument<Number>("at")!!.toLong(),
                                ),
                            )
                        }
                        result.success(null)
                    }
                    "begin" -> {
                        begin(call.argument<Boolean>("drill") ?: false)
                        result.success(null)
                    }
                    "stop" -> {
                        val i = SosService.intent(ctx, SosService.STOP).putExtra(SosService.EXTRA_TELL_OK, call.argument<Boolean>("tellOk") ?: false)
                        if (SosService.send(ctx, i)) result.success(null) else result.error("sos", "Android no deja parar la alarma desde aquí: hazlo en su notificación.", null)
                    }
                    "resume" -> {
                        resume()
                        result.success(null)
                    }
                    "normalize" -> result.success(normalize(call.arguments as String))
                    "open" -> {
                        open(call.arguments as String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("sos", e.message, null)
            }
        }
        val changed = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                channel.invokeMethod("state", state())
            }
        }
        val filter = IntentFilter(SosStore.ACTION_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ctx.registerReceiver(changed, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            // Los datos no viajan en el aviso: quien lo imite solo provoca una lectura.
            @Suppress("UnspecifiedRegisterReceiverFlag")
            ctx.registerReceiver(changed, filter)
        }
    }

    private fun begin(drill: Boolean) {
        if (Vigil.screenVisible) {
            ctx.startActivity(SosActivity.intent(ctx, SosActivity.BEGIN, drill))
        } else if (!SosService.send(ctx, SosService.intent(ctx, SosService.BEGIN).putExtra(SosService.EXTRA_DRILL, drill))) {
            throw IllegalStateException("Android no deja empezar la alarma con la app cerrada: usa el widget.")
        }
    }

    /** La app se abre y la alarma estaba en marcha (por ejemplo, tras forzar el cierre): que siga. */
    private fun resume() {
        val p = SosStore.run(ctx).phase
        if (p == SosPhase.active || p == SosPhase.countdown) SosService.send(ctx, SosService.intent(ctx, SosService.RESUME))
    }

    private fun granted(p: String) = ctx.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    private fun state(): String {
        val pm = ctx.packageManager
        val can = JSONObject()
            .put("sms", granted(Manifest.permission.SEND_SMS))
            .put("fine", granted(Manifest.permission.ACCESS_FINE_LOCATION))
            .put("background", granted(Manifest.permission.ACCESS_BACKGROUND_LOCATION))
            .put("notifications", Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || granted(Manifest.permission.POST_NOTIFICATIONS))
            .put("telephony", pm.hasSystemFeature(PackageManager.FEATURE_TELEPHONY))
            .put("sim", ctx.getSystemService(TelephonyManager::class.java).simState == TelephonyManager.SIM_STATE_READY)
            .put("locationOn", ctx.getSystemService(LocationManager::class.java).isLocationEnabled)
            .put("battery", ctx.getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(ctx.packageName))
            .put("whatsapp", SosActivity.WHATSAPPS.any { installed(it) })
            .put("widget", widgets() > 0)
            .put("number", SosStore.emergencyNumber(ctx))
        return JSONObject()
            .put("config", SosStore.configJson(ctx))
            .put("run", JSONObject(SosStore.runJsonText(ctx)))
            .put("can", can)
            .toString()
    }

    private fun widgets(): Int = AppWidgetManager.getInstance(ctx)?.let { m ->
        listOf(SosWidget::class.java, SosWidgetWide::class.java).sumOf { m.getAppWidgetIds(ComponentName(ctx, it)).size }
    } ?: 0

    private fun installed(p: String) = try {
        ctx.packageManager.getPackageInfo(p, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    private fun normalize(raw: String): String? = normalize(ctx, raw)

    private fun open(what: String) {
        val i = when (what) {
            "app" -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", ctx.packageName, null))
            "location" -> Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
            "screen" -> SosActivity.intent(ctx, SosActivity.SHOW)
            "widget" -> {
                val m = AppWidgetManager.getInstance(ctx)
                if (m != null && m.isRequestPinAppWidgetSupported) m.requestPinAppWidget(ComponentName(ctx, SosWidget::class.java), null, null)
                return
            }
            "tile" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    ctx.getSystemService(StatusBarManager::class.java).requestAddTileService(
                        ComponentName(ctx, SosTile::class.java), "Emergencia",
                        Icon.createWithResource(ctx, R.drawable.ic_sos), ctx.mainExecutor,
                    ) {}
                }
                return
            }
            else -> Intent(Settings.ACTION_SETTINGS)
        }
        ctx.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    companion object {
        /** Número con prefijo de país, o null si no se entiende. El país que falte es el de la SIM. */
        fun normalize(ctx: Context, raw: String): String? {
            val clean = PhoneNumberUtils.stripSeparators(raw).replaceFirst(Regex("^00"), "+")
            if (clean.startsWith("+")) return clean.takeIf { SosRules.validPhone(it) }
            val tm = ctx.getSystemService(TelephonyManager::class.java)
            val iso = tm.simCountryIso.ifEmpty { tm.networkCountryIso }.uppercase()
            if (iso.isEmpty()) return null
            return PhoneNumberUtils.formatNumberToE164(clean, iso)?.takeIf { SosRules.validPhone(it) }
        }

        /**
         * El contacto que la persona ha elegido en la agenda del sistema: Android
         * nos deja leer solo ese, sin permiso para ver los demás.
         */
        fun picked(activity: Activity, data: Intent?): Map<String, String?>? {
            val uri = data?.data ?: return null
            val columns = arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER)
            activity.contentResolver.query(uri, columns, null, null, null)?.use {
                if (!it.moveToFirst()) return null
                val raw = it.getString(1) ?: ""
                return mapOf("name" to (it.getString(0) ?: ""), "raw" to raw, "phone" to normalize(activity, raw))
            }
            return null
        }

        val PICK: Intent get() = Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)
    }
}
