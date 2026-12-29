package com.centinela.centinela

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build

/** Canales y notificaciones, sin dependencias externas. */
object Notifications {
    const val STATUS_ID = 1
    private const val ASK_ID = 2

    /** Los avisos van con su etiqueta (el id del hecho): la misma sustituye a la anterior. */
    private const val ALERT_ID = 3

    private const val DOWNLOAD_ID = 4

    private const val CH_STATUS = "status"
    private const val CH_ACT = "act"
    private const val CH_IMPORTANT = "important"
    private const val CH_QUIET = "quiet"
    private const val CH_MESSAGES = "messages"
    private const val CH_DOWNLOAD = "download"

    /** Canales de versiones anteriores: el sonido de un canal no se puede cambiar una vez creado. */
    private val OLD_CHANNELS = listOf("alerts", "urgent")

    /** Lo que no suena se retira solo al día siguiente, para no acumular. */
    private const val QUIET_LIFE_MS = 24 * 60 * 60 * 1000L

    private fun ensureChannels(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        OLD_CHANNELS.forEach { nm.deleteNotificationChannel(it) }
        nm.createNotificationChannel(NotificationChannel(CH_STATUS, "Estado de vigilancia", NotificationManager.IMPORTANCE_LOW))
        nm.createNotificationChannel(
            NotificationChannel(CH_ACT, "Actuar y emergencias", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "Confirmado y urgente, o tu seguridad inmediata. Suena como una alarma."
                setSound(
                    RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                        ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 900)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_IMPORTANT, "Importante y confirmado", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Tres al día como mucho. Lo que no cabe espera a mañana."
            },
        )
        nm.createNotificationChannel(
            NotificationChannel(CH_QUIET, "Para saber (sin sonido)", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Sin confirmar, actualizaciones, y lo que ya se acabó."
            },
        )
        nm.createNotificationChannel(NotificationChannel(CH_DOWNLOAD, "Descargas", NotificationManager.IMPORTANCE_LOW))
        nm.createNotificationChannel(NotificationChannel(CH_MESSAGES, "Mensajes del grupo", NotificationManager.IMPORTANCE_DEFAULT))
    }

    /** Con [opens], tocarla abre esa situación; sin él, la app. */
    private fun builder(ctx: Context, channel: String, opens: String? = null): Notification.Builder {
        ensureChannels(ctx)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, channel) else Notification.Builder(ctx)
        val open = PendingIntent.getActivity(
            // Un número distinto por situación: si no, todas abrirían la última.
            ctx, opens?.hashCode() ?: 0,
            Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK)
                .putExtra(MainActivity.EXTRA_OPENS, opens),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return b.setSmallIcon(R.drawable.ic_stat_centinela).setContentIntent(open)
    }

    fun status(ctx: Context, text: String): Notification =
        builder(ctx, CH_STATUS)
            .setContentTitle("Centinela activo")
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()

    /** Lo último que se dijo: es lo que enseña el servicio al volver a arrancar. */
    @Volatile var lastStatus = "Vigilando"
        private set

    fun updateStatus(ctx: Context, text: String) {
        lastStatus = text
        // Sin servicio no se dice «activo»: sería mentira.
        if (!Vigil.serviceAlive) return
        ctx.getSystemService(NotificationManager::class.java).notify(STATUS_ID, status(ctx, text))
    }

    fun alert(ctx: Context, id: String, title: String, body: String, channel: String, opens: String? = null) {
        val ch = if (channel in listOf(CH_ACT, CH_IMPORTANT, CH_MESSAGES)) channel else CH_QUIET
        val b = builder(ctx, ch, opens)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setShowWhen(true)
        if (ch == CH_ACT) b.setCategory(Notification.CATEGORY_ALARM)
        if (ch == CH_QUIET) b.setTimeoutAfter(QUIET_LIFE_MS)
        ctx.getSystemService(NotificationManager::class.java).notify(id, ALERT_ID, b.build())
    }

    /** Android no ha dejado volver a vigilar desde el fondo: que lo haga un toque. */
    fun askToOpen(ctx: Context) {
        val n = builder(ctx, CH_IMPORTANT)
            .setContentTitle("Centinela no está vigilando")
            .setContentText("Toca para que Centinela vuelva a vigilar.")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "Android la ha parado y no la deja volver sola. Toca para que Centinela vuelva a vigilar. " +
                        "Si quitas el ahorro de batería para Centinela, podrá hacerlo sin ti.",
                ),
            )
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build()
        ctx.getSystemService(NotificationManager::class.java).notify(ASK_ID, n)
    }

    /** Cómo va lo que se está descargando. Sin sonido. */
    fun download(ctx: Context, line: String, percent: Int?) {
        val n = builder(ctx, CH_DOWNLOAD)
            .setContentTitle(if (percent == null) "Descargando" else "Descargando · $percent %")
            .setContentText(line)
            .setProgress(100, percent ?: 0, percent == null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
        ctx.getSystemService(NotificationManager::class.java).notify(DOWNLOAD_ID, n)
    }

    fun clearDownload(ctx: Context) = ctx.getSystemService(NotificationManager::class.java).cancel(DOWNLOAD_ID)

    fun clearAskToOpen(ctx: Context) = ctx.getSystemService(NotificationManager::class.java).cancel(ASK_ID)
}
