package com.centinela.centinela.sos

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.telephony.SmsMessage

/** Qué ha sido de cada SMS, el móvil que se enciende y la comprobación periódica. */
class SosReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        when (intent.action) {
            SMS_SENT -> SosService.live?.onSent(intent.getStringExtra(EXTRA_PHONE) ?: return, intent.getIntExtra(EXTRA_ID, 0), resultCode)
            SMS_DELIVERED -> if (arrived(intent)) {
                SosService.live?.onDelivered(intent.getStringExtra(EXTRA_PHONE) ?: return, intent.getIntExtra(EXTRA_ID, 0))
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> SosService.reviveIfNeeded(ctx)
            CHECK -> {
                val p = SosStore.run(ctx).phase
                if (p == SosPhase.active || p == SosPhase.countdown) {
                    SosService.scheduleCheck(ctx)
                    SosService.reviveIfNeeded(ctx)
                }
            }
        }
    }

    /** El informe de la red también llega cuando NO se entregó: hay que leerlo. */
    private fun arrived(intent: Intent): Boolean = try {
        val pdu = intent.getByteArrayExtra("pdu")
        val m = if (pdu == null) null else SmsMessage.createFromPdu(pdu, intent.getStringExtra("format") ?: "3gpp")
        m != null && m.status == 0
    } catch (_: Exception) {
        false
    }

    companion object {
        const val SMS_SENT = "com.centinela.centinela.sos.SMS_SENT"
        const val SMS_DELIVERED = "com.centinela.centinela.sos.SMS_DELIVERED"
        const val CHECK = "com.centinela.centinela.sos.CHECK"
        const val EXTRA_PHONE = "phone"
        const val EXTRA_ID = "id"
    }
}
