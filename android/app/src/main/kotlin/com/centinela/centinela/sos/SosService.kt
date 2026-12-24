package com.centinela.centinela.sos

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.media.AudioAttributes
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import android.telephony.SmsManager
import android.telephony.SmsMessage
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import android.util.Log
import java.time.ZoneId

/**
 * La alarma de emergencia. Vive en su propio proceso y no necesita a Flutter,
 * ni Internet, ni la pantalla encendida: ubicación y SMS, nada más.
 *
 * Qué NO hace, porque Android no lo permite: llamar sola a un número de
 * emergencia, encender la ubicación del móvil si está apagada en los ajustes, y
 * enviar un WhatsApp sin que alguien toque «enviar».
 */
class SosService : Service(), SosWorld, LocationListener {
    private val handler = Handler(Looper.getMainLooper())
    lateinit var machine: SosMachine
        private set
    private var lock: PowerManager.WakeLock? = null
    private var listeningEvery = 0L
    private var saved = ""
    private var shownPhase: SosPhase? = null
    private var lastBuzz = 0L

    /** Android no nos deja leer la ubicación hasta que alguien abra la pantalla. */
    var needsTouch = false
        private set

    /** Android nos ha concedido el tipo «ubicación». */
    private var locating = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        machine = SosMachine(SosStore.run(this), SosStore.config(this), this)
        live = this
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Un permiso o un contacto cambiado cuenta desde la siguiente alarma; el resto, ya.
        machine.cfg = SosStore.config(this)
        if (!foreground()) {
            SosNotifs.askToOpen(this)
            if (machine.run.phase == SosPhase.active) scheduleCheck(this)
            stopSelf()
            return START_NOT_STICKY
        }
        when (intent?.action) {
            BEGIN -> {
                needsTouch = false
                machine.begin(intent.getBooleanExtra(EXTRA_DRILL, false), lastKnown())
            }
            CANCEL -> machine.cancel()
            STOP -> machine.stop(intent.getBooleanExtra(EXTRA_TELL_OK, false))
            // Con la pantalla delante Android devuelve la ubicación.
            SYNC -> needsTouch = false
            // null: el sistema nos ha vuelto a crear. RESUME: se encendió el móvil.
            else -> resumeAlone()
        }
        handler.removeCallbacks(loop)
        loop.run()
        return if (alive(machine)) START_STICKY else START_NOT_STICKY
    }

    private fun resumeAlone() {
        if (machine.run.drill) {
            machine.run.phase = SosPhase.idle
            return
        }
        val background = checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED
        // Se mira lo que Android ha concedido de verdad, no solo el permiso: si no
        // deja el tipo «ubicación», se dice (y se quita en cuanto llegue un punto).
        needsTouch = !background || !locating
        machine.onFix(lastKnown() ?: return)
    }

    override fun onDestroy() {
        handler.removeCallbacks(loop)
        stopListening()
        lock?.let { if (it.isHeld) it.release() }
        if (live === this) live = null
        super.onDestroy()
    }

    private val loop = object : Runnable {
        override fun run() {
            machine.tick()
            sync()
            if (!alive(machine)) {
                finish()
                return
            }
            handler.postDelayed(this, if (machine.run.phase == SosPhase.countdown) 250L else 3000L)
        }
    }

    /** Deja el mundo como dice la alarma: GPS, vibración, notificación, widget y fichero. */
    private fun sync() {
        val r = machine.run
        if (r.phase == SosPhase.countdown || r.phase == SosPhase.active) {
            listen(if (battery() <= SosRules.LOW_BATTERY) 60_000L else if (r.goodTold) 15_000L else 5_000L)
        } else {
            stopListening()
        }
        if (alive(machine)) hold()
        if (r.phase == SosPhase.countdown && !machine.cfg.discreet && now() - lastBuzz >= 1000) {
            lastBuzz = now()
            buzz(longArrayOf(0, 180))
        }
        if (shownPhase != r.phase) {
            if (r.phase == SosPhase.active && !machine.cfg.discreet) buzz(longArrayOf(0, 500, 200, 500))
            shownPhase = r.phase
            SosWidget.refresh(this)
            if (r.phase == SosPhase.active) scheduleCheck(this)
        }
        save()
        if (alive(machine)) SosNotifs.update(this, machine, needsTouch)
    }

    fun save() {
        val sign = signature(machine.run)
        if (sign == saved) return
        try {
            SosStore.saveRun(this, machine.run)
            saved = sign
        } catch (_: Exception) {
            // Disco lleno: la alarma sigue en memoria y se vuelve a probar.
        }
    }

    private fun signature(r: SosRun): String = buildString {
        append(r.phase).append(r.drill).append(r.startedAt).append(r.fix).append(r.toldAt).append(r.seq).append(r.dialed)
        append(r.log.size).append(r.log.lastOrNull())
        for (l in r.lines) append('|').append(l.pending).append(l.tries).append(l.flyingId).append(l.partsLeft)
            .append(l.sentAt).append(l.deliveredAt).append(l.error)
    }

    private fun finish() {
        cancelCheck(this)
        SosNotifs.finished(this, machine)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    // ── Primer plano ──

    private fun foreground(): Boolean {
        val n = SosNotifs.build(this, machine, needsTouch)
        locating = hasLocation() && start(n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
        if (locating) return true
        // Sin permiso, o desde el fondo, Android niega el tipo «ubicación»: que
        // al menos sigan saliendo los SMS con lo último que se sepa.
        val spare = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE else 0
        return start(n, spare)
    }

    private fun start(n: android.app.Notification, type: Int): Boolean = try {
        if (type != 0) startForeground(SosNotifs.ID, n, type) else startForeground(SosNotifs.ID, n)
        true
    } catch (e: Exception) {
        Log.w("centinela.sos", "Primer plano de tipo $type denegado: ${e.message}")
        false
    }

    private fun hold() {
        val l = lock ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "centinela:sos")
            .apply { setReferenceCounted(false) }
            .also { lock = it }
        l.acquire(5 * 60_000L) // se renueva en cada vuelta
    }

    @Suppress("DEPRECATION")
    private fun buzz(pattern: LongArray) {
        try {
            getSystemService(Vibrator::class.java)?.vibrate(
                VibrationEffect.createWaveform(pattern, -1),
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).build(),
            )
        } catch (_: Exception) {
            // Sin motor de vibración.
        }
    }

    // ── Ubicación: directa del sistema, sin servicios de Google ──

    private val lm get() = getSystemService(LocationManager::class.java)

    private fun hasLocation() =
        checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED ||
            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED

    private fun providers(): List<String> {
        val wanted = mutableListOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) wanted.add(LocationManager.FUSED_PROVIDER)
        val there = lm.allProviders
        return wanted.filter { it in there }
    }

    private fun lastKnown(): SosFix? {
        var best = SosStore.last(this)
        if (!hasLocation()) return best
        for (p in providers()) {
            val l = try {
                lm.getLastKnownLocation(p)
            } catch (_: Exception) {
                null
            }
            if (l != null) best = SosRules.better(best, fix(l), now())
        }
        return best
    }

    private fun listen(every: Long) {
        if (every == listeningEvery || !hasLocation()) return
        stopListening()
        for (p in providers()) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    val req = LocationRequest.Builder(every).setQuality(LocationRequest.QUALITY_HIGH_ACCURACY).build()
                    lm.requestLocationUpdates(p, req, mainExecutor, this)
                } else {
                    lm.requestLocationUpdates(p, every, 0f, this, Looper.getMainLooper())
                }
                listeningEvery = every
            } catch (_: Exception) {
                // Un proveedor que falla no quita los demás.
            }
        }
    }

    private fun stopListening() {
        if (listeningEvery == 0L) return
        lm.removeUpdates(this)
        listeningEvery = 0L
    }

    private fun fix(l: Location) =
        SosFix(l.latitude, l.longitude, if (l.hasAccuracy()) l.accuracy.toDouble() else 9999.0, minOf(l.time, now()))

    override fun onLocationChanged(l: Location) {
        needsTouch = false
        machine.onFix(fix(l))
    }

    override fun onProviderDisabled(provider: String) = Unit
    override fun onProviderEnabled(provider: String) = Unit


    // ── Lo que la alarma necesita saber y hacer ──

    override fun now() = System.currentTimeMillis()
    override fun zone(): ZoneId = ZoneId.systemDefault()
    override fun battery(): Int =
        getSystemService(BatteryManager::class.java).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY).let { if (it in 0..100) it else 100 }

    override fun locationOff(): Boolean = !hasLocation() || !lm.isLocationEnabled

    override fun parts(text: String): Int = SmsMessage.calculateLength(text, false)[0]

    override fun send(out: SosOut): String? {
        // Segundo cerrojo: en un simulacro no sale nada aunque la lógica se equivoque.
        if (machine.run.drill) return "es un simulacro"
        if (!SosRules.validPhone(out.phone)) return "el número no es válido"
        if (!packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)) return "este móvil no puede enviar SMS"
        if (checkSelfPermission(Manifest.permission.SEND_SMS) != PackageManager.PERMISSION_GRANTED) return "falta el permiso de SMS"
        return try {
            val sms = manager(out.attempt)
            val parts = sms.divideMessage(out.text)
            val sent = ArrayList<PendingIntent>()
            val delivered = ArrayList<PendingIntent>()
            for (i in parts.indices) {
                sent.add(result(SosReceiver.SMS_SENT, out, i, false))
                delivered.add(result(SosReceiver.SMS_DELIVERED, out, i, true))
            }
            if (parts.size == 1) {
                sms.sendTextMessage(out.phone, null, out.text, sent[0], delivered[0])
            } else {
                sms.sendMultipartTextMessage(out.phone, null, parts, sent, delivered)
            }
            null
        } catch (_: SecurityException) {
            // Con el permiso dado, Android lo dice cuando la SIM no está activa.
            if (airplane()) "el móvil está en modo avión" else "la SIM no está disponible ahora mismo"
        } catch (e: Exception) {
            "el móvil no ha podido enviarlo (${e.javaClass.simpleName})"
        }
    }

    private fun airplane() = Settings.Global.getInt(contentResolver, Settings.Global.AIRPLANE_MODE_ON, 0) == 1

    /** Doble SIM: primero la elegida para SMS; si falla, en cada reintento la siguiente. */
    private fun manager(attempt: Int): SmsManager {
        val ids = LinkedHashSet<Int>()
        ids.add(SubscriptionManager.getDefaultSmsSubscriptionId())
        ids.add(SubscriptionManager.getDefaultVoiceSubscriptionId())
        ids.add(SubscriptionManager.getDefaultSubscriptionId())
        try {
            val subs = getSystemService(SubscriptionManager::class.java)
            val slots = getSystemService(TelephonyManager::class.java).activeModemCount
            @Suppress("DEPRECATION")
            for (s in 0 until slots) subs.getSubscriptionIds(s)?.forEach { ids.add(it) }
        } catch (_: Exception) {
            // Sin la lista, valen las de por defecto.
        }
        val usable = ids.filter { SubscriptionManager.isValidSubscriptionId(it) }
        val id = if (usable.isEmpty()) null else usable[attempt % usable.size]
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val m = getSystemService(SmsManager::class.java)
            if (id == null) m else m.createForSubscriptionId(id)
        } else {
            @Suppress("DEPRECATION")
            if (id == null) SmsManager.getDefault() else SmsManager.getSmsManagerForSubscriptionId(id)
        }
    }

    /** Aviso del sistema con lo que ha sido de cada parte. El de entrega lo rellena el teléfono: tiene que ser mutable. */
    private fun result(action: String, out: SosOut, part: Int, mutable: Boolean): PendingIntent {
        val i = Intent(this, SosReceiver::class.java).setAction(action)
            .setData(Uri.fromParts("sos", "${out.id}/$part", null))
            .putExtra(SosReceiver.EXTRA_PHONE, out.phone)
            .putExtra(SosReceiver.EXTRA_ID, out.id)
        val flag = when {
            !mutable -> PendingIntent.FLAG_IMMUTABLE
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> PendingIntent.FLAG_MUTABLE
            else -> 0
        }
        return PendingIntent.getBroadcast(this, out.id * 32 + part, i, flag or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    fun onSent(phone: String, id: Int, code: Int) {
        machine.onPart(phone, id, code == android.app.Activity.RESULT_OK, reason(code))
        sync()
    }

    fun onDelivered(phone: String, id: Int) {
        machine.onDelivered(phone, id)
        sync()
    }

    private fun reason(code: Int): String = when (code) {
        SmsManager.RESULT_ERROR_NO_SERVICE -> "sin cobertura"
        SmsManager.RESULT_ERROR_RADIO_OFF -> "el móvil está en modo avión"
        SmsManager.RESULT_ERROR_GENERIC_FAILURE -> "la red no lo ha aceptado"
        SmsManager.RESULT_ERROR_LIMIT_EXCEEDED -> "Android ha frenado los SMS seguidos"
        SmsManager.RESULT_ERROR_FDN_CHECK_FAILURE -> "la SIM solo deja escribir a números autorizados"
        else -> "error $code del teléfono"
    }

    companion object {
        const val BEGIN = "com.centinela.centinela.sos.BEGIN"
        const val CANCEL = "com.centinela.centinela.sos.CANCEL"
        const val STOP = "com.centinela.centinela.sos.STOP"
        const val SYNC = "com.centinela.centinela.sos.SYNC"
        const val RESUME = "com.centinela.centinela.sos.RESUME"
        const val EXTRA_DRILL = "drill"
        const val EXTRA_TELL_OK = "tellOk"

        /** El servicio en marcha en este proceso (`:sos`). */
        @Volatile var live: SosService? = null

        fun intent(ctx: Context, action: String): Intent = Intent(ctx, SosService::class.java).setAction(action)

        /** true si Android ha dejado arrancarlo. */
        fun send(ctx: Context, i: Intent): Boolean = try {
            ctx.startForegroundService(i)
            true
        } catch (_: Exception) {
            false
        }

        /** La alarma aún tiene algo que hacer. */
        fun alive(m: SosMachine) =
            m.run.phase == SosPhase.countdown || m.run.phase == SosPhase.active || m.finishing

        /** Lo guardado dice que hay alarma y el servicio no está: se levanta. */
        fun reviveIfNeeded(ctx: Context) {
            if (live != null) return
            val r = SosStore.run(ctx)
            if (r.phase != SosPhase.active && r.phase != SosPhase.countdown) return
            if (!send(ctx, intent(ctx, RESUME))) SosNotifs.askToOpen(ctx)
        }

        private fun check(ctx: Context) = PendingIntent.getBroadcast(
            ctx, 7, Intent(ctx, SosReceiver::class.java).setAction(SosReceiver.CHECK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        /** Por si el sistema mata el proceso y no lo vuelve a crear. */
        fun scheduleCheck(ctx: Context) = ctx.getSystemService(AlarmManager::class.java)
            .setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, SystemClock.elapsedRealtime() + 9 * 60_000L, check(ctx))

        fun cancelCheck(ctx: Context) = ctx.getSystemService(AlarmManager::class.java).cancel(check(ctx))
    }
}
