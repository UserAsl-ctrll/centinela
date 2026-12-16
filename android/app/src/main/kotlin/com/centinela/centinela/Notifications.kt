package com.centinela.centinela

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** Canales y notificaciones, sin dependencias externas. */
object Notifications {
    const val STATUS_ID = 1
    private const val CH_STATUS = "status"
    private const val CH_ALERTS = "alerts"
    private const val CH_URGENT = "urgent"
    private var nextAlertId = 100

    private fun ensureChannels(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CH_STATUS, "Estado de vigilancia", NotificationManager.IMPORTANCE_LOW))
        nm.createNotificationChannel(NotificationChannel(CH_ALERTS, "Alertas y mensajes", NotificationManager.IMPORTANCE_DEFAULT))
        nm.createNotificationChannel(NotificationChannel(CH_URGENT, "Alertas críticas", NotificationManager.IMPORTANCE_HIGH))
    }

    private fun builder(ctx: Context, channel: String): Notification.Builder {
        ensureChannels(ctx)
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(ctx, channel) else Notification.Builder(ctx)
        val open = PendingIntent.getActivity(
            ctx, 0, Intent(ctx, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return b.setSmallIcon(R.drawable.ic_stat_centinela).setContentIntent(open)
    }

    fun status(ctx: Context, text: String): Notification =
        builder(ctx, CH_STATUS).setContentTitle("Centinela activo").setContentText(text).setOngoing(true).build()

    fun updateStatus(ctx: Context, text: String) {
        ctx.getSystemService(NotificationManager::class.java).notify(STATUS_ID, status(ctx, text))
    }

    fun alert(ctx: Context, title: String, body: String, urgent: Boolean) {
        val n = builder(ctx, if (urgent) CH_URGENT else CH_ALERTS)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .build()
        ctx.getSystemService(NotificationManager::class.java).notify(nextAlertId++, n)
    }
}
