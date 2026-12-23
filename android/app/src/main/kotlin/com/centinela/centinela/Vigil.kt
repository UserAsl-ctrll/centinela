package com.centinela.centinela

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.os.SystemClock

/**
 * Que la vigilancia no se quede parada sin que nadie lo sepa.
 *
 * - [ensure] levanta el servicio si no está. Desde el fondo, Android 12+ solo
 *   lo permite en casos contados: al encender el móvil, al actualizar la app, o
 *   si la persona quitó a Centinela de la optimización de batería. Si no lo
 *   permite, se pone un aviso «Toca para que Centinela vuelva a vigilar».
 * - [schedule] pide a Android que despierte a la app cada cuarto de hora, para
 *   comprobar que el servicio vive y dar la vuelta que toque: con la pantalla
 *   apagada, los temporizadores de Dart se paran con el procesador.
 * - [hold] y [release]: el móvil no se duerme a mitad de una vuelta, con tope.
 */
object Vigil {
    private const val PREFS = "vigil"
    private const val KEY_WANTED = "wanted"
    private const val EVERY_MS = 15 * 60 * 1000L

    /** Tope de una vuelta: aunque nadie lo suelte, el procesador queda libre. */
    private const val HOLD_MS = 10 * 60 * 1000L

    /** Lo justo para que Dart se despierte y, si toca vuelta, pida su propio [hold]. */
    private const val TICK_MS = 20 * 1000L

    /** Lo ponen a true el servicio y la pantalla mientras viven. */
    @Volatile var serviceAlive = false
    @Volatile var screenVisible = false

    private var cycleLock: PowerManager.WakeLock? = null

    /** La app ha vigilado alguna vez y nadie la ha parado a propósito. */
    fun wanted(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY_WANTED, false)

    fun setWanted(ctx: Context, on: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY_WANTED, on).apply()
        if (on) schedule(ctx) else cancel(ctx)
    }

    /** Quien viene de una versión que no apuntaba esto también quiere seguir vigilando. */
    fun wantedAfterUpdate(ctx: Context) {
        val known = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).contains(KEY_WANTED)
        if (!known) setWanted(ctx, true)
    }

    fun start(ctx: Context) {
        val intent = Intent(ctx, KeepAliveService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) ctx.startForegroundService(intent) else ctx.startService(intent)
    }

    /** true si la vigilancia está (o queda) en marcha. */
    fun ensure(ctx: Context): Boolean {
        if (serviceAlive) return true
        return try {
            start(ctx)
            true
        } catch (_: Exception) {
            // ForegroundServiceStartNotAllowedException: Android no deja desde aquí.
            Notifications.askToOpen(ctx)
            false
        }
    }

    private fun alarmIntent(ctx: Context): PendingIntent = PendingIntent.getBroadcast(
        ctx, 1, Intent(ctx, VigilReceiver::class.java).setAction(VigilReceiver.ACTION_CHECK),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    /** Alarma inexacta: no necesita permiso y Android la agrupa con otras para gastar menos. */
    fun schedule(ctx: Context) {
        ctx.getSystemService(AlarmManager::class.java)
            .setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, SystemClock.elapsedRealtime() + EVERY_MS, alarmIntent(ctx))
    }

    private fun cancel(ctx: Context) = ctx.getSystemService(AlarmManager::class.java).cancel(alarmIntent(ctx))

    @Synchronized
    fun hold(ctx: Context) {
        val lock = cycleLock ?: ctx.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "centinela:vuelta")
            .apply { setReferenceCounted(false) }
            .also { cycleLock = it }
        lock.acquire(HOLD_MS)
    }

    @Synchronized
    fun release() {
        cycleLock?.let { if (it.isHeld) it.release() }
    }

    fun holdBriefly(ctx: Context) {
        ctx.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "centinela:despertar")
            .acquire(TICK_MS)
    }
}

/**
 * El móvil se ha encendido, la app se ha actualizado o toca la comprobación
 * periódica. Que Android cree el proceso ya arranca Centinela entera: el motor
 * de Flutter lo pone en marcha [CentinelaApplication], sin pantalla. Aquí solo
 * falta el servicio que evita que el sistema la vuelva a cerrar.
 */
class VigilReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, ACTION_CHECK -> Unit
            else -> return
        }
        val app = ctx.applicationContext
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) Vigil.wantedAfterUpdate(app)
        if (!Vigil.wanted(app)) return
        Vigil.holdBriefly(app)
        Vigil.schedule(app)
        Vigil.ensure(app)
        (app as? CentinelaApplication)?.tick()
    }

    companion object {
        const val ACTION_CHECK = "com.centinela.centinela.VIGIL_CHECK"
    }
}
