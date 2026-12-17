package com.centinela.centinela

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.content.Context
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
 */
class WifiAwareMesh(private val context: Context, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var impl: Impl? = null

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
                            impl!!.start(result)
                        }
                    }
                    "stop" -> {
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
        private var nextId = 1
        private val watchdog = Runnable { done(inFlight, ok = false) }

        fun maxMessage(): Int = manager.characteristics?.maxServiceSpecificInfoLength ?: 255

        @SuppressLint("MissingPermission")
        fun start(result: MethodChannel.Result) {
            if (session != null) {
                result.success(true)
                return
            }
            if (!manager.isAvailable) {
                result.success(false) // Wi-Fi apagado o en uso como punto de acceso
                return
            }
            manager.attach(object : AttachCallback() {
                override fun onAttached(s: WifiAwareSession) {
                    session = s
                    try {
                        startDiscovery(s)
                        result.success(true)
                    } catch (e: SecurityException) {
                        s.close()
                        session = null
                        result.error("permission", "Falta el permiso de dispositivos Wi-Fi cercanos.", null)
                    }
                }

                override fun onAttachFailed() {
                    result.success(false)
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

                    override fun onMessageSendSucceeded(messageId: Int) = done(inFlight, ok = true)
                    override fun onMessageSendFailed(messageId: Int) = done(inFlight, ok = false)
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

                    override fun onMessageSendSucceeded(messageId: Int) = done(inFlight, ok = true)
                    override fun onMessageSendFailed(messageId: Int) = done(inFlight, ok = false)
                },
                main,
            )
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
            try {
                s.sendMessage(handle, nextId++, data)
                main.postDelayed(watchdog, 3000)
            } catch (e: Exception) {
                done(peer, ok = false)
            }
        }

        private fun done(peer: String?, ok: Boolean) {
            main.removeCallbacks(watchdog)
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

        fun stop() {
            main.removeCallbacks(watchdog)
            queue.clear()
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
