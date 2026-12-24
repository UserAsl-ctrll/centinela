package com.centinela.centinela.sos

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.widget.RemoteViews
import com.centinela.centinela.R

/**
 * El botón en la pantalla de inicio. Tocarlo no manda nada todavía: abre la
 * cuenta atrás a pantalla completa, que se puede cancelar.
 */
open class SosWidget : AppWidgetProvider() {
    protected open val layout = R.layout.sos_widget

    override fun onUpdate(ctx: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(ctx))
    }

    fun views(ctx: Context): RemoteViews {
        val r = SosService.live?.machine?.run ?: SosStore.run(ctx)
        val on = r.phase == SosPhase.active || r.phase == SosPhase.countdown
        val quiet = SosStore.config(ctx).discreet
        return RemoteViews(ctx.packageName, layout).apply {
            setTextViewText(R.id.sos_title, if (on && !quiet) "Alarma en marcha" else "Emergencia")
            setTextViewText(R.id.sos_detail, if (on && !quiet) "Toca para verla o pararla" else "Toca para pedir ayuda")
            setOnClickPendingIntent(
                R.id.sos_root,
                PendingIntent.getActivity(
                    ctx, 20, SosActivity.intent(ctx, SosActivity.BEGIN),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                ),
            )
        }
    }

    companion object {
        fun refresh(ctx: Context) {
            try {
                val m = AppWidgetManager.getInstance(ctx) ?: return
                for (w in listOf(SosWidget(), SosWidgetWide())) {
                    val ids = m.getAppWidgetIds(ComponentName(ctx, w.javaClass))
                    if (ids.isNotEmpty()) m.updateAppWidget(ids, w.views(ctx))
                }
                TileService.requestListeningState(ctx, ComponentName(ctx, SosTile::class.java))
            } catch (_: Exception) {
                // El widget nunca puede parar la alarma.
            }
        }
    }
}

/** El mismo, ancho y bajo. */
class SosWidgetWide : SosWidget() {
    override val layout = R.layout.sos_widget_wide
}

/** Acceso en el panel rápido de Android (el de la linterna). También abre la cuenta atrás. */
class SosTile : TileService() {
    override fun onStartListening() {
        val tile = qsTile ?: return
        val r = SosService.live?.machine?.run ?: SosStore.run(this)
        val on = r.phase == SosPhase.active || r.phase == SosPhase.countdown
        tile.state = if (on && !SosStore.config(this).discreet) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = "Emergencia"
        tile.updateTile()
    }

    override fun onClick() {
        val i = SosActivity.intent(this, SosActivity.BEGIN)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(PendingIntent.getActivity(this, 21, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(i)
        }
    }
}
