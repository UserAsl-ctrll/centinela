package com.centinela.centinela.sos

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.location.LocationManager
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import java.time.ZoneId

/**
 * La alarma a pantalla completa, también sobre la pantalla de bloqueo: cuenta
 * atrás que se puede cancelar y, después, qué ha salido y qué no, llamar,
 * WhatsApp y parar. Es nativa y sin Flutter para abrirse al instante.
 *
 * Aquí se abre el marcador porque Android solo deja abrir otra app a quien
 * tiene la pantalla delante. Llamar lo toca siempre la persona.
 */
class SosActivity : Activity() {
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var box: LinearLayout
    private var drawn = ""
    private var visible = false
    private var closing = false
    private var touching = false

    /** Se ha pedido empezar y el servicio aún no ha contestado: desde cuándo. */
    private var asked = 0L

    private fun run(): SosRun = SosService.live?.machine?.run ?: SosStore.run(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setShowWhenLocked(true)
        val quiet = SosStore.config(this).discreet
        if (!quiet) {
            setTurnScreenOn(true)
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.attributes = window.attributes.apply { screenBrightness = 0.02f }
        }
        window.decorView.setBackgroundColor(BACK)
        box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        val scroll = ScrollView(this).apply {
            isFillViewport = true
            addView(box)
        }
        scroll.setOnApplyWindowInsetsListener { _, insets ->
            val i = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
            box.setPadding(dp(24) + i.left, dp(32) + i.top, dp(24) + i.right, dp(24) + i.bottom)
            insets
        }
        box.setPadding(dp(24), dp(48), dp(24), dp(24))
        setContentView(scroll)
        // Al recrearse la pantalla el encargo es el mismo: no se repite.
        if (savedInstanceState == null) handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handle(intent)
    }

    private fun handle(i: Intent) {
        closing = false
        val r = run()
        val on = r.phase == SosPhase.countdown || r.phase == SosPhase.active
        when (i.action) {
            BEGIN -> {
                val drill = i.getBooleanExtra(SosService.EXTRA_DRILL, false)
                if (!on || (r.drill && !drill) || SosService.live == null) {
                    asked = System.currentTimeMillis()
                    SosService.send(this, SosService.intent(this, if (on && !r.drill) SosService.RESUME else SosService.BEGIN).putExtra(SosService.EXTRA_DRILL, drill))
                }
            }
            STOP -> if (on) handler.post { askStop() }
            WHATSAPP -> SosStore.config(this).chatted.singleOrNull()?.let { if (on && !r.drill) whatsapp(it) }
        }
    }

    override fun onResume() {
        super.onResume()
        visible = true
        val r = run()
        if (r.phase == SosPhase.active || r.phase == SosPhase.countdown) {
            // Con la pantalla delante, Android devuelve la ubicación al servicio.
            if (SosService.live == null || SosService.live?.needsTouch == true) {
                SosService.send(this, SosService.intent(this, SosService.SYNC))
            }
        }
        drawn = ""
        loop.run()
    }

    /** Con el dedo puesto no se redibuja: se perdería el toque. */
    override fun dispatchTouchEvent(e: MotionEvent): Boolean {
        touching = e.actionMasked != MotionEvent.ACTION_UP && e.actionMasked != MotionEvent.ACTION_CANCEL
        return super.dispatchTouchEvent(e)
    }

    override fun onPause() {
        visible = false
        handler.removeCallbacks(loop)
        super.onPause()
    }

    private val loop = object : Runnable {
        override fun run() {
            draw()
            maybeDial()
            handler.postDelayed(this, 250)
        }
    }

    // ── Llamar ──

    /** Orden pensado: primero se entregan los SMS al sistema; luego se abre el teléfono, una vez. */
    private fun maybeDial() {
        val m = SosService.live?.machine ?: return
        val r = m.run
        if (r.phase != SosPhase.active || r.dialed || !visible) return
        if (m.cfg.discreet) {
            // Nada que se vea: la pantalla se quita y todo sigue detrás.
            r.dialed = true
            if (!r.drill) handler.postDelayed({ finish() }, 1500)
            return
        }
        val since = System.currentTimeMillis() - r.startedAt
        val handed = r.lines.all { it.lastId > 0 }
        if (!(handed && since > 1200) && since < 3000) return
        r.dialed = true
        SosService.live?.save()
        // Volver a abrir la pantalla mucho después no debe sacar el teléfono.
        if (!r.drill && since < 60_000) dial()
    }

    private fun dial() = unlocked {
        try {
            startActivity(Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", SosStore.emergencyNumber(this), null)))
        } catch (_: Exception) {
            say("Este móvil no tiene aplicación de teléfono.")
        }
    }

    /** Con el móvil bloqueado Android pide antes el PIN; esa misma pantalla tiene su botón de emergencia. */
    private fun unlocked(then: () -> Unit) {
        val kg = getSystemService(KeyguardManager::class.java)
        if (!kg.isKeyguardLocked) {
            then()
            return
        }
        kg.requestDismissKeyguard(
            this,
            object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() = then()
            },
        )
    }

    // ── WhatsApp ──

    private fun message(): String {
        val r = run()
        val c = SosStore.config(this)
        val battery = getSystemService(android.os.BatteryManager::class.java)
            .getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY)
        return SosText.compose(c.lang, SosKind.first, c.name, r.fix, System.currentTimeMillis(), ZoneId.systemDefault(), battery, locationOff())
    }

    private fun whatsapp(p: SosPerson) = unlocked {
        try {
            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(SosText.whatsapp(p.phone, message()))).setPackage(whatsappPackage(this)))
        } catch (_: Exception) {
            say("No se ha podido abrir WhatsApp.")
        }
    }

    /** Sin permiso de SMS queda la app de mensajes, con todo escrito. */
    private fun writeSms(people: List<SosPerson>) = unlocked {
        try {
            startActivity(
                Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + people.joinToString(";") { Uri.encode(it.phone) }))
                    .putExtra("sms_body", message()),
            )
        } catch (_: Exception) {
            say("No se ha podido abrir la app de mensajes.")
        }
    }

    private fun locationOff() = !getSystemService(LocationManager::class.java).isLocationEnabled

    // ── Parar ──

    private fun askStop() {
        val r = run()
        if (r.drill) {
            stop(true)
            return
        }
        // Con el móvil bloqueado, parar exige el PIN: que no la apague otra persona.
        unlocked {
            if (isFinishing) return@unlocked
            AlertDialog.Builder(this)
                .setTitle("¿Estás bien de verdad?")
                .setMessage("Si paras, dejo de mandar tu ubicación.")
                .setPositiveButton("Parar y avisar de que estoy bien") { _, _ -> stop(true) }
                .setNeutralButton("Parar sin avisar") { _, _ -> stop(false) }
                .setNegativeButton("Seguir con la alarma", null)
                .show()
                .let { d ->
                    for (b in listOf(AlertDialog.BUTTON_POSITIVE, AlertDialog.BUTTON_NEUTRAL, AlertDialog.BUTTON_NEGATIVE)) d.getButton(b)?.isAllCaps = false
                }
        }
    }

    private fun stop(tellOk: Boolean) {
        SosService.send(this, SosService.intent(this, SosService.STOP).putExtra(SosService.EXTRA_TELL_OK, tellOk))
    }

    // ── Dibujo ──

    private fun draw() {
        val c = SosService.live?.machine?.cfg ?: SosStore.config(this)
        val r = run()
        if (touching) return
        if (r.phase == SosPhase.countdown || r.phase == SosPhase.active) {
            asked = 0L
        } else if (asked > 0) {
            waiting(c)
            return
        }
        val left = ((r.fireAt - System.currentTimeMillis() + 999) / 1000).coerceAtLeast(0)
        val off = locationOff()
        val key = "${r.phase}$left$off${r.fix}${r.log.size}${r.dialed}" +
            r.lines.joinToString { "${it.sentAt}${it.error}${it.deliveredAt}${it.flyingId}" }
        if (key == drawn || closing) return
        drawn = key
        box.removeAllViews()
        when (r.phase) {
            SosPhase.countdown -> countdown(r, c, left)
            SosPhase.active -> active(r, c, off)
            else -> over(r)
        }
    }

    /** Entre el toque y la respuesta del servicio. Si no contesta, se dice y queda el teléfono. */
    private fun waiting(c: SosConfig) {
        val late = System.currentTimeMillis() - asked > 5000
        val key = "espera$late"
        if (key == drawn) return
        drawn = key
        box.removeAllViews()
        if (!late) return
        text("Android no ha dejado empezar la alarma. No se ha enviado nada.", if (c.discreet) 16f else 22f, Color.WHITE, top = 40)
        button("Llamar al ${SosStore.emergencyNumber(this)}", RED, Color.WHITE, big = true, top = 24) { dial() }
        if (c.texted.isNotEmpty()) button("Escribir yo el SMS", CARD, Color.WHITE) { writeSms(c.texted) }
    }

    private fun countdown(r: SosRun, c: SosConfig, left: Long) {
        if (c.discreet) {
            text("$left", 28f, FAINT, top = 80)
            button("Cancelar", Color.BLACK, FAINT) { cancel() }
            return
        }
        text(if (r.drill) "Simulacro" else "Alarma de emergencia", 22f, SOFT, top = 24)
        text("$left", 120f, Color.WHITE, bold = true, top = 24)
        text(
            when {
                r.drill -> "Es un ensayo: no se envía nada ni se llama a nadie."
                r.lines.isEmpty() -> "No tienes contactos: se abrirá el teléfono con el ${SosStore.emergencyNumber(this)}."
                else -> "Voy a mandar tu ubicación por SMS a ${r.lines.joinToString(", ") { it.name }}."
            },
            18f, SOFT, top = 8,
        )
        button("Cancelar", Color.WHITE, Color.BLACK, big = true, top = 40) { cancel() }
    }

    private fun cancel() {
        SosService.live?.let { startService(SosService.intent(this, SosService.CANCEL)) }
    }

    private fun active(r: SosRun, c: SosConfig, off: Boolean) {
        val number = SosStore.emergencyNumber(this)
        val m = SosService.live?.machine
        val soft = c.discreet
        text(if (r.drill) "Simulacro en marcha" else "Alarma en marcha", if (soft) 16f else 26f, if (soft) FAINT else Color.WHITE, bold = !soft, top = 8)
        text(
            r.fix?.let { "Tu posición: ±${it.accM.toInt()} m, de las ${SosText.hour(it.atMs, ZoneId.systemDefault())}" }
                ?: if (off) "La ubicación del móvil está apagada." else "Buscando tu posición…",
            16f, SOFT, top = 6,
        )
        if (off) button("Encender la ubicación", CARD, Color.WHITE) { unlocked { startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)) } }
        if (r.lines.isEmpty()) {
            text("No hay contactos con SMS: no ha salido ningún mensaje. Llama tú.", 17f, Color.WHITE, top = 18)
        } else {
            val lines = if (m == null) r.lines.map { it.name } else SosNotifs.lines(m)
            lines.forEachIndexed { i, l -> text(l, 17f, if (r.lines[i].error.isEmpty()) Color.WHITE else AMBER, top = if (i == 0) 18 else 6) }
            text("Un SMS puede tardar o perderse. Si hay peligro, llama.", 14f, SOFT, top = 10)
        }
        if (r.drill) text("En una alarma de verdad ahora se abriría el teléfono con el $number. Llamar lo tocas tú.", 16f, SOFT, top = 14)
        button("Llamar al $number", RED, Color.WHITE, big = true, top = 24) {
            if (r.drill) say("Simulacro: no se llama.") else dial()
        }
        val noSms = checkSelfPermission(Manifest.permission.SEND_SMS) != PackageManager.PERMISSION_GRANTED
        if (noSms && c.texted.isNotEmpty() && !r.drill) button("Escribir yo el SMS", CARD, Color.WHITE) { writeSms(c.texted) }
        if (c.chatted.isNotEmpty()) {
            if (r.drill || whatsappPackage(this) != null) {
                for (p in c.chatted) {
                    button("WhatsApp a ${p.name.ifBlank { p.phone }}", CARD, Color.WHITE) {
                        if (r.drill) say("Simulacro: aquí se abriría WhatsApp con el mensaje escrito.") else whatsapp(p)
                    }
                }
                text("WhatsApp se abre con el mensaje escrito: enviar lo tocas tú.", 14f, SOFT, top = 6)
            } else {
                text("WhatsApp no está instalado en este móvil.", 14f, SOFT, top = 6)
            }
        }
        button(if (r.drill) "Terminar el simulacro" else "Estoy bien, parar", Color.WHITE, Color.BLACK, big = true, top = 24) { askStop() }
    }

    private fun over(r: SosRun) {
        closing = true
        text(
            when {
                r.phase == SosPhase.idle && r.log.isEmpty() -> "No hay ninguna alarma en marcha"
                r.phase == SosPhase.idle -> "Cancelada"
                r.drill -> "Simulacro terminado"
                else -> "Alarma parada"
            },
            26f, Color.WHITE, bold = true, top = 80,
        )
        r.log.lastOrNull()?.let { text(it.second, 17f, SOFT, top = 10) }
        handler.postDelayed({ if (closing) finish() }, if (r.phase == SosPhase.ended) 3500 else 1200)
    }

    private fun text(s: String, size: Float, color: Int, bold: Boolean = false, top: Int = 0) {
        box.addView(
            TextView(this).apply {
                text = s
                setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
                setTextColor(color)
                gravity = Gravity.CENTER
                if (bold) typeface = Typeface.DEFAULT_BOLD
            },
            row(top),
        )
    }

    private fun button(s: String, back: Int, front: Int, big: Boolean = false, top: Int = 10, onTap: () -> Unit) {
        box.addView(
            Button(this).apply {
                text = s
                isAllCaps = false
                setTextSize(TypedValue.COMPLEX_UNIT_SP, if (big) 21f else 17f)
                setTextColor(front)
                minHeight = dp(if (big) 72 else 54)
                stateListAnimator = null
                background = GradientDrawable().apply {
                    setColor(back)
                    cornerRadius = dp(20).toFloat()
                }
                setOnClickListener { onTap() }
            },
            row(top),
        )
    }

    private fun row(top: Int) = LinearLayout.LayoutParams(
        LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
    ).apply { topMargin = dp(top) }

    private fun dp(v: Int) = (v * resources.displayMetrics.density).toInt()

    private fun say(s: String) = android.widget.Toast.makeText(this, s, android.widget.Toast.LENGTH_LONG).show()

    companion object {
        const val BEGIN = "com.centinela.centinela.sos.screen.BEGIN"
        const val SHOW = "com.centinela.centinela.sos.screen.SHOW"
        const val STOP = "com.centinela.centinela.sos.screen.STOP"
        const val WHATSAPP = "com.centinela.centinela.sos.screen.WHATSAPP"
        private val WHATSAPPS = listOf("com.whatsapp", "com.whatsapp.w4b")

        /** El WhatsApp instalado (normal o de empresa), o null. */
        fun whatsappPackage(ctx: Context): String? = WHATSAPPS.firstOrNull {
            try {
                ctx.packageManager.getPackageInfo(it, 0)
                true
            } catch (_: PackageManager.NameNotFoundException) {
                false
            }
        }

        private val BACK = 0xFF101114.toInt()
        private val CARD = 0xFF25272C.toInt()
        private val RED = 0xFFC62828.toInt()
        private val AMBER = 0xFFFFC46B.toInt()
        private val SOFT = 0xFFB9BDC6.toInt()
        private val FAINT = 0xFF6D717A.toInt()

        fun intent(ctx: Context, action: String, drill: Boolean = false): Intent =
            Intent(ctx, SosActivity::class.java).setAction(action)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(SosService.EXTRA_DRILL, drill)
    }
}
