package com.centinela.centinela

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.wifi.aware.AttachCallback
import android.net.wifi.aware.DiscoverySession
import android.net.wifi.aware.DiscoverySessionCallback
import android.net.wifi.aware.PeerHandle
import android.net.wifi.aware.PublishConfig
import android.net.wifi.aware.PublishDiscoverySession
import android.net.wifi.aware.SubscribeConfig
import android.net.wifi.aware.SubscribeDiscoverySession
import android.net.wifi.aware.WifiAwareManager
import android.net.wifi.aware.WifiAwareSession
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Malla por Wi-Fi Aware (NAN), como Knit: los móviles se descubren y se
 * envían mensajes cortos directamente, sin router ni internet, con más
 * alcance que el Bluetooth. Solo Android 8+ con hardware compatible.
 *
 * Cada móvil publica y se suscribe al servicio [SERVICE]. Los mensajes de
 * descubrimiento son pequeños (≈255 B): el troceado se hace en Dart.
 *
 * Ids de vecino: "s:<n>" = descubierto por mi suscripción (se le escribe con
 * ella); "p:<n>" = me escribió a mi publicación (se le responde con ella).
 *
 * Si se apaga el Wi-Fi (o el sistema cierra la sesión), se avisa a Dart con
 * un evento "state" y se vuelve a enganchar solo cuando Wi-Fi Aware vuelve.
 */
class WifiAwareMesh(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var impl: Impl? = null

    /** Wi-Fi Aware se enciende y se apaga con el Wi-Fi: reengancharse solo. */
    private val stateReceiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            impl?.onAvailabilityChanged()
        }
    }
    private var receiverRegistered = false

    init {
        MethodChannel(messenger, "centinela/aware").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "isSupported" -> result.success(isSupported())
                    "maxMessage" -> result.success(impl?.maxMessage() ?: 0)
                    "start" -> {
                        if (!isSupported()) {
                            result.success(false)
                        } else {
                            if (impl == null) impl = Impl()
                            registerReceiver()
                            impl!!.start(result)
                        }
                    }
                    "stop" -> {
                        unregisterReceiver()
                        impl?.stop()
                        impl = null
                        result.success(null)
                    }
                    "send" -> {
                        val peer = call.argument<String>("peer") ?: ""
                        val data = call.argument<ByteArray>("data") ?: ByteArray(0)
                        result.success(impl?.send(peer, data) ?: false)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: SecurityException) {
                result.error("permission", "Falta el permiso de dispositivos Wi-Fi cercanos.", null)
            } catch (e: Exception) {
                result.error("aware", e.message, null)
            }
        }
        EventChannel(messenger, "centinela/aware/events").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                sink = events
            }

            override fun onCancel(arguments: Any?) {
                sink = null
            }
        })
    }

    private fun isSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_AWARE)

    private fun emit(event: Map<String, Any>) {
        main.post { sink?.success(event) }
    }

    @TargetApi(Build.VERSION_CODES.O)
    private fun registerReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter(WifiAwareManager.ACTION_WIFI_AWARE_STATE_CHANGED)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(stateReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(stateReceiver, filter)
        }
        receiverRegistered = true
    }

    private fun unregisterReceiver() {
        if (!receiverRegistered) return
        try {
            context.unregisterReceiver(stateReceiver)
        } catch (_: Exception) {
        }
        receiverRegistered = false
    }

    @TargetApi(Build.VERSION_CODES.O)
    private inner class Impl {
        private val manager = context.getSystemService(Context.WIFI_AWARE_SERVICE) as WifiAwareManager
        private var session: WifiAwareSession? = null
        private var publish: PublishDiscoverySession? = null
        private var subscribe: SubscribeDiscoverySession? = null
        private val peers = HashMap<String, PeerHandle>()
        private val failures = HashMap<String, Int>()

        /** Un mensaje en vuelo cada vez: la cola del chip es corta. */
        private val queue = ArrayDeque<Triple<String, PeerHandle, ByteArray>>()
        private var inFlight: String? = null
        private var inFlightId = 0
        private var nextId = 1
        private val watchdog = Runnable { done(inFlightId, ok = false) }
        private var attaching = false

        fun maxMessage(): Int = manager.characteristics?.maxServiceSpecificInfoLength ?: 255

        fun start(result: MethodChannel.Result) {
            if (session != null) {
                result.success(true)
                return
            }
            if (!manager.isAvailable) {
                // Wi-Fi apagado o en uso como punto de acceso: se engancha al volver.
                result.success(false)
                return
            }
            attach(result)
        }

        /** [result] null = reenganche automático: el resultado va como evento. */
        @SuppressLint("MissingPermission")
        private fun attach(result: MethodChannel.Result?) {
            attaching = true
            manager.attach(object : AttachCallback() {
                override fun onAttached(s: WifiAwareSession) {
                    attaching = false
                    session = s
                    try {
                        startDiscovery(s)
                        if (result != null) result.success(true) else emit(mapOf("type" to "state", "active" to true))
                    } catch (e: SecurityException) {
                        s.close()
                        session = null
                        result?.error("permission", "Falta el permiso de dispositivos Wi-Fi cercanos.", null)
                    }
                }

                override fun onAttachFailed() {
                    attaching = false
                    result?.success(false)
                }
            }, main)
        }

        @SuppressLint("MissingPermission")
        private fun startDiscovery(s: WifiAwareSession) {
            s.publish(
                PublishConfig.Builder().setServiceName(SERVICE).build(),
                object : DiscoverySessionCallback() {
                    override fun onPublishStarted(p: PublishDiscoverySession) {
                        publish = p
                    }

                    override fun onMessageReceived(peerHandle: PeerHandle, message: ByteArray) {
                        received("p", peerHandle, message)
                    }

                    override fun onMessageSendSucceeded(messageId: Int) = done(messageId, ok = true)
                    override fun onMessageSendFailed(messageId: Int) = done(messageId, ok = false)
                    override fun onSessionTerminated() {
                        if (session === s) lost() // no una sesión vieja ya cerrada
                    }
                },
                main,
            )
            s.subscribe(
                SubscribeConfig.Builder().setServiceName(SERVICE).build(),
                object : DiscoverySessionCallback() {
                    override fun onSubscribeStarted(sub: SubscribeDiscoverySession) {
                        subscribe = sub
                    }

                    override fun onServiceDiscovered(
                        peerHandle: PeerHandle,
                        serviceSpecificInfo: ByteArray,
                        matchFilter: List<ByteArray>,
                    ) {
                        val id = "s:${peerHandle.hashCode()}"
                        val isNew = !peers.containsKey(id)
                        peers[id] = peerHandle
                        failures.remove(id)
                        if (isNew) emit(mapOf("type" to "peer", "peer" to id))
                    }

                    override fun onMessageReceived(peerHandle: PeerHandle, message: ByteArray) {
                        received("s", peerHandle, message)
                    }

                    override fun onMessageSendSucceeded(messageId: Int) = done(messageId, ok = true)
                    override fun onMessageSendFailed(messageId: Int) = done(messageId, ok = false)
                    override fun onSessionTerminated() {
                        if (session === s) lost() // no una sesión vieja ya cerrada
                    }
                },
                main,
            )
        }

        /** El Wi-Fi se apagó o volvió. */
        fun onAvailabilityChanged() {
            if (manager.isAvailable) {
                if (session == null && !attaching) attach(null)
            } else {
                lost()
            }
        }

        /** Sesión perdida: se olvidan los vecinos y se espera a que vuelva. */
        private fun lost() {
            if (session == null && publish == null && subscribe == null) return
            close()
            emit(mapOf("type" to "state", "active" to false))
        }

        private fun received(kind: String, peer: PeerHandle, message: ByteArray) {
            val id = "$kind:${peer.hashCode()}"
            peers[id] = peer
            emit(mapOf("type" to "data", "peer" to id, "data" to message))
        }

        fun send(peer: String, data: ByteArray): Boolean {
            val handle = peers[peer] ?: return false
            queue.addLast(Triple(peer, handle, data))
            if (queue.size > MAX_QUEUE) queue.removeFirst()
            pump()
            return true
        }

        private fun pump() {
            if (inFlight != null) return
            val next = queue.removeFirstOrNull() ?: return
            val (peer, handle, data) = next
            val s: DiscoverySession? = if (peer.startsWith("s:")) subscribe else publish
            if (s == null) {
                pump()
                return
            }
            inFlight = peer
            inFlightId = nextId++
            try {
                s.sendMessage(handle, inFlightId, data)
                main.postDelayed(watchdog, 3000)
            } catch (e: Exception) {
                done(inFlightId, ok = false)
            }
        }

        /** Resultado del envío [messageId]. Uno que llega tarde (tras el
         *  vigilante) se ignora para no dar por enviado el siguiente. */
        private fun done(messageId: Int, ok: Boolean) {
            if (messageId != inFlightId || inFlight == null) return
            main.removeCallbacks(watchdog)
            val peer = inFlight
            inFlight = null
            if (peer != null) {
                if (ok) {
                    failures.remove(peer)
                } else {
                    val n = (failures[peer] ?: 0) + 1
                    failures[peer] = n
                    if (n >= 3 && peers.remove(peer) != null) {
                        queue.removeAll { it.first == peer }
                        emit(mapOf("type" to "lost", "peer" to peer))
                    }
                }
            }
            pump()
        }

        fun stop() = close()

        private fun close() {
            main.removeCallbacks(watchdog)
            inFlight = null
            queue.clear()
            failures.clear()
            publish?.close()
            subscribe?.close()
            session?.close()
            publish = null
            subscribe = null
            session = null
            peers.clear()
        }
    }

    companion object {
        const val SERVICE = "centinela-mesh"
        const val MAX_QUEUE = 400
    }
}
