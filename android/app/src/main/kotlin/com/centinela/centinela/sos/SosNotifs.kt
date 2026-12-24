package com.centinela.centinela.sos

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.centinela.centinela.R
import java.time.ZoneId

/** La notificación fija de la alarma, y el aviso si algo quedó sin salir. */
object SosNotifs {
    const val ID = 41
    private const val ASK_ID = 42
    private const val END_ID = 43
    private const val CH = "sos"
    private const val CH_DISCREET = "sos_discreto"

    /** Lo que pide un toque ya: este sí asoma por encima. La fija no, que taparía la cuenta atrás. */
    private const val CH_ASK = "sos_aviso"
    private var shown = ""

    private fun channels(ctx: Context) {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(
            NotificationChannel(CH, "Botón de emergencia", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "La alarma que tú pones en marcha: qué ha salido y cómo pararla."
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_ASK, "La alarma te necesita", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Android ha parado la alarma, o un «Estoy bien» no ha salido."
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_DISCREET, "Emergencia, modo discreto", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Sin sonido, sin asomarse y sin salir en la pantalla de bloqueo."
                setShowBadge(false)
                lockscreenVisibility = Notification.VISIBILITY_SECRET
            },
        )
    }

    private fun screen(ctx: Context, action: String, code: Int) = PendingIntent.getActivity(
        ctx, code, SosActivity.intent(ctx, action), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun action(title: String, pi: PendingIntent) = Notification.Action.Builder(null, title, pi).build()

    /** Qué ha pasado con cada contacto, en una línea por persona. */
    fun lines(m: SosMachine): List<String> = m.run.lines.map { l ->
        val hour = SosText.hour(l.sentAt, ZoneId.systemDefault())
        val sent = if (m.run.drill) "simulado, sin enviar" else "SMS enviado a las $hour"
        when {
            l.error.isNotEmpty() && l.sentAt > 0 -> "${l.name}: $sent; el siguiente no sale, ${l.error}"
            l.error.isNotEmpty() -> "${l.name}: no ha salido, ${l.error}. Reintento"
            l.deliveredAt >= l.sentAt && l.sentAt > 0 -> "${l.name}: $sent y entregado"
            l.sentAt > 0 -> "${l.name}: $sent"
            else -> "${l.name}: enviando"
        }
    }

    private fun text(m: SosMachine, needsTouch: Boolean): String = when {
        m.run.phase == SosPhase.countdown -> "Empieza en unos segundos. Aún puedes cancelar."
        m.run.phase == SosPhase.ended -> "Enviando «Estoy bien»."
        needsTouch -> "Toca aquí: Android no me deja leer la ubicación hasta que abras esta pantalla. Los SMS siguen saliendo."
        m.run.lines.isEmpty() -> "Sin contactos con SMS. Llama tú: botón de abajo."
        else -> lines(m).joinToString("\n")
    }

    fun build(ctx: Context, m: SosMachine, needsTouch: Boolean): Notification {
        channels(ctx)
        val quiet = m.cfg.discreet
        val open = screen(ctx, SosActivity.SHOW, 1)
        val b = Notification.Builder(ctx, if (quiet) CH_DISCREET else CH)
            .setSmallIcon(R.drawable.ic_stat_centinela)
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            // Grupo propio: si Android la juntara con los demás avisos, «Estoy bien» quedaría escondido.
            .setGroup("sos")
            .setForegroundServiceBehavior31()
            .setVisibility(if (quiet) Notification.VISIBILITY_SECRET else Notification.VISIBILITY_PUBLIC)
        if (quiet) {
            // Nada que delate qué es: al tocarla se abre la alarma.
            return b.setContentTitle("Centinela").setContentText("En marcha").build()
        }
        val body = text(m, needsTouch)
        b.setContentTitle(
            when {
                m.run.drill -> "Simulacro de emergencia"
                m.run.phase == SosPhase.ended -> "Alarma parada"
                else -> "Alarma de emergencia en marcha"
            },
        )
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setCategory(Notification.CATEGORY_ALARM)
            .setColor(0xFFC62828.toInt())
        when (m.run.phase) {
            SosPhase.countdown -> b.addAction(
                action(
                    "Cancelar",
                    PendingIntent.getForegroundService(ctx, 2, SosService.intent(ctx, SosService.CANCEL), PendingIntent.FLAG_IMMUTABLE),
                ),
            )
            SosPhase.active -> {
                b.addAction(action("Estoy bien, parar", screen(ctx, SosActivity.STOP, 3)))
                val number = SosStore.emergencyNumber(ctx)
                b.addAction(
                    action(
                        "Llamar al $number",
                        // Abre el marcador con el número; llamar, lo toca la persona. En simulacro, ni eso.
                        if (m.run.drill) {
                            screen(ctx, SosActivity.SHOW, 4)
                        } else {
                            PendingIntent.getActivity(
                                ctx, 5, Intent(Intent.ACTION_DIAL, Uri.fromParts("tel", number, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                            )
                        },
                    ),
                )
                if (m.cfg.chatted.isNotEmpty() && SosActivity.whatsappPackage(ctx) != null) b.addAction(action("WhatsApp", screen(ctx, SosActivity.WHATSAPP, 6)))
            }
            else -> Unit
        }
        return b.build()
    }

    private fun Notification.Builder.setForegroundServiceBehavior31(): Notification.Builder {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
            setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return this
    }

    fun update(ctx: Context, m: SosMachine, needsTouch: Boolean) {
        val sign = "${m.run.phase}${m.run.drill}${m.cfg.discreet}${text(m, needsTouch)}"
        if (sign == shown) return
        shown = sign
        ctx.getSystemService(NotificationManager::class.java).apply {
            notify(ID, build(ctx, m, needsTouch))
            cancel(ASK_ID)
        }
    }

    /** Android no deja volver a la alarma sin que alguien la toque. */
    fun askToOpen(ctx: Context) {
        channels(ctx)
        val quiet = SosStore.config(ctx).discreet
        ctx.getSystemService(NotificationManager::class.java).notify(
            ASK_ID,
            Notification.Builder(ctx, if (quiet) CH_DISCREET else CH_ASK)
                .setSmallIcon(R.drawable.ic_stat_centinela)
                .setContentTitle(if (quiet) "Centinela" else "Tu alarma de emergencia se ha parado")
                .setContentText(if (quiet) "Toca para seguir" else "Android la ha cerrado. Toca para que siga.")
                .setContentIntent(screen(ctx, SosActivity.SHOW, 1))
                .setAutoCancel(true)
                .build(),
        )
    }

    /** Solo si un «Estoy bien» no salió: quien recibió la alarma sigue preocupado. */
    fun finished(ctx: Context, m: SosMachine) {
        shown = ""
        val bad = m.run.lines.filter { m.run.phase == SosPhase.ended && !m.run.drill && it.lastKind == SosKind.ok && it.sentKind != SosKind.ok }
        if (bad.isEmpty()) return
        val body = "El «Estoy bien» no ha salido a ${bad.joinToString(", ") { it.name }}. Llama para que no se preocupen."
        ctx.getSystemService(NotificationManager::class.java).notify(
            END_ID,
            Notification.Builder(ctx, if (m.cfg.discreet) CH_DISCREET else CH_ASK)
                .setSmallIcon(R.drawable.ic_stat_centinela)
                .setContentTitle(if (m.cfg.discreet) "Centinela" else "Falta avisar de que estás bien")
                .setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setContentIntent(screen(ctx, SosActivity.SHOW, 1))
                .setAutoCancel(true)
                .build(),
        )
    }
}
