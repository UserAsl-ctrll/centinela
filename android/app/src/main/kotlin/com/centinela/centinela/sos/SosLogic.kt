package com.centinela.centinela.sos

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

// Lógica del botón de emergencia sin nada de Android: se prueba en la JVM
// (src/test). Aquí se decide qué se dice, a quién, cuándo se repite y cuándo se
// reintenta; el servicio solo pone el reloj, el GPS y el SmsManager.

/** Una posición, con su hora y su radio de error. */
data class SosFix(val lat: Double, val lon: Double, val accM: Double, val atMs: Long) {
    fun distanceTo(o: SosFix): Double {
        val r = 6371000.0
        val dLat = Math.toRadians(o.lat - lat)
        val dLon = Math.toRadians(o.lon - lon)
        val a = sin(dLat / 2).pow(2) + cos(Math.toRadians(lat)) * cos(Math.toRadians(o.lat)) * sin(dLon / 2).pow(2)
        return 2 * r * asin(min(1.0, sqrt(a)))
    }

    /** Reciente y con menos de 50 m de error: sirve para ir a buscar a alguien. */
    fun good(now: Long) = accM <= SosRules.GOOD_M && fresh(now)
    fun fresh(now: Long) = now - atMs <= SosRules.FRESH_MS
}

/** Lo que se le puede decir a un contacto. Si hay dos cosas pendientes, gana la de más rango. */
enum class SosKind(val rank: Int) {
    /** Se ha movido o toca parte. */
    update(0),

    /** Batería por debajo del 15 %. */
    low(1),

    /** La posición buena, después de una primera vieja o imprecisa. */
    fix(2),

    /** Batería al 5 %: puede ser el último. */
    last(3),

    /** El primer aviso. */
    first(4),

    /** «Estoy bien». */
    ok(5),
}

enum class SosPhase { idle, countdown, active, ended }

object SosRules {
    const val GOOD_M = 50.0
    const val FRESH_MS = 2 * 60_000L
    const val MOVED_M = 200.0

    /** Sin punto bueno en un minuto, se manda el mejor que haya. */
    const val SETTLE_MS = 60_000L
    const val FIRST_HOUR_MS = 60 * 60_000L

    /** Lo que se espera a que el sistema diga si un SMS salió. */
    const val SEND_TIMEOUT_MS = 90_000L

    /** Tras parar, lo que se insiste con el «Estoy bien» si no hay cobertura. */
    const val OK_PATIENCE_MS = 30 * 60_000L

    /**
     * Android pregunta en pantalla si una app manda más de 30 SMS en media hora:
     * las actualizaciones se quedan por debajo para no gastar ese margen.
     */
    const val WINDOW_MS = 30 * 60_000L
    const val WINDOW_SMS = 24
    const val LOW_BATTERY = 15
    const val LAST_BATTERY = 5

    /** Espera antes del intento siguiente. No se rinde mientras dure la alarma. */
    fun backoffMs(tries: Int): Long = when {
        tries <= 1 -> 10_000L
        tries == 2 -> 20_000L
        tries == 3 -> 40_000L
        tries == 4 -> 60_000L
        tries == 5 -> 120_000L
        else -> 300_000L
    }

    /** Cada cuánto se manda parte sin moverse. */
    fun everyMs(sinceStart: Long): Long = if (sinceStart < FIRST_HOUR_MS) 10 * 60_000L else 30 * 60_000L

    /** Aunque se mueva mucho (un coche), no más de uno cada tanto. */
    fun minGapMs(sinceStart: Long): Long = if (sinceStart < FIRST_HOUR_MS) 2 * 60_000L else 10 * 60_000L

    /** Se ha movido de verdad: más de 200 m, y más que el error de las dos medidas. */
    fun moved(from: SosFix?, to: SosFix): Boolean =
        from == null || from.distanceTo(to) > max(MOVED_M, from.accM + to.accM)

    /** De dos posiciones, la que más ayuda a encontrar a alguien ahora. */
    fun better(a: SosFix?, b: SosFix?, now: Long): SosFix? {
        if (a == null) return b
        if (b == null) return a
        val aFresh = a.fresh(now)
        val bFresh = b.fresh(now)
        if (aFresh != bFresh) return if (aFresh) a else b
        if (!aFresh) return if (b.atMs > a.atMs) b else a
        // Las dos recientes: la nueva, salvo que sea mucho más imprecisa.
        val (older, newer) = if (a.atMs <= b.atMs) a to b else b to a
        return if (newer.accM > older.accM * 2 && newer.accM > GOOD_M) older else newer
    }

    /**
     * Número al que llamar. Vale el país visto por GPS hace poco; si es viejo,
     * el de la red a la que está enganchado el móvil; si no, el último sabido; y
     * si no se sabe nada, el 112.
     */
    fun emergencyNumber(saved: String?, savedAtMs: Long, network: String?, now: Long): String {
        if (!saved.isNullOrBlank() && now - savedAtMs < 6 * 60 * 60_000L) return saved
        if (!network.isNullOrBlank()) return network
        return if (saved.isNullOrBlank()) "112" else saved
    }

    /** Solo cifras y el «+» del principio, y con longitud de número de verdad (nunca un 112). */
    fun validPhone(phone: String): Boolean = Regex("""\+\d{7,15}""").matches(phone)
}

/** Los mensajes. Sin tildes a propósito: con ellas un SMS baja de 160 a 70 letras. */
object SosText {
    val languages = listOf("es", "en", "fr", "nl", "de")

    private class Words(
        val help: String, val still: String, val okay: String, val low: String, val last: String,
        val at: String, val lastKnown: String, val ago: String, val none: String, val off: String,
        val battery: String, val by: String,
    )

    private val words = mapOf(
        "es" to Words(
            "necesito ayuda", "sigo necesitando ayuda", "estoy bien. He parado la alarma.",
            "me queda poca bateria", "bateria casi agotada: puede ser mi ultimo aviso",
            "a las", "Ultima posicion conocida, de las", "hace", "Aun sin posicion: te la mando en cuanto la tenga.",
            "Sin posicion: la ubicacion del movil esta apagada.", "Bateria", "Aviso de la app Centinela.",
        ),
        "en" to Words(
            "I need help", "I still need help", "I am OK. I have stopped the alarm.",
            "my battery is low", "battery almost empty: this may be my last message",
            "at", "Last known position, from", "ago:", "No position yet: I will send it as soon as I have it.",
            "No position: location is switched off on the phone.", "Battery", "Sent by the Centinela app.",
        ),
        "fr" to Words(
            "j'ai besoin d'aide", "j'ai toujours besoin d'aide", "je vais bien. J'ai coupé l'alarme.",
            "ma batterie est faible", "batterie presque vide: c'est peut-etre mon dernier message",
            "à", "Derniere position connue, de", "il y a", "Pas encore de position: je l'envoie des que je l'ai.",
            "Pas de position: la localisation du telephone est coupée.", "Batterie", "Envoyé par l'app Centinela.",
        ),
        "nl" to Words(
            "ik heb hulp nodig", "ik heb nog steeds hulp nodig", "alles is goed met mij. Ik heb het alarm gestopt.",
            "mijn batterij is bijna leeg", "batterij vrijwel leeg: dit kan mijn laatste bericht zijn",
            "om", "Laatst bekende positie, van", "geleden:", "Nog geen positie: ik stuur ze zodra ik ze heb.",
            "Geen positie: de locatie van de telefoon staat uit.", "Batterij", "Verstuurd door de app Centinela.",
        ),
        "de" to Words(
            "ich brauche Hilfe", "ich brauche weiter Hilfe", "mir geht es gut. Ich habe den Alarm beendet.",
            "mein Akku ist schwach", "Akku fast leer: das ist vielleicht meine letzte Nachricht",
            "um", "Letzte bekannte Position, von", "vor", "Noch keine Position: ich schicke sie, sobald ich sie habe.",
            "Keine Position: der Standort des Handys ist aus.", "Akku", "Gesendet von der App Centinela.",
        ),
    )

    fun link(f: SosFix): String = String.format(Locale.ROOT, "https://maps.google.com/?q=%.5f,%.5f", f.lat, f.lon)

    fun coords(f: SosFix): String = String.format(
        Locale.ROOT, "%.5f %s, %.5f %s",
        Math.abs(f.lat), if (f.lat >= 0) "N" else "S", Math.abs(f.lon), if (f.lon >= 0) "E" else "W",
    )

    private val clock = DateTimeFormatter.ofPattern("HH:mm", Locale.ROOT)
    private val dayClock = DateTimeFormatter.ofPattern("dd/MM HH:mm", Locale.ROOT)

    fun hour(ms: Long, zone: ZoneId): String = clock.format(Instant.ofEpochMilli(ms).atZone(zone))

    private fun ago(ms: Long): String {
        val m = max(0L, ms) / 60_000
        return when {
            m < 60 -> "$m min"
            m < 48 * 60 -> "${m / 60} h"
            else -> "${m / (24 * 60)} d"
        }
    }

    fun compose(
        lang: String, kind: SosKind, name: String, fix: SosFix?, now: Long, zone: ZoneId,
        battery: Int, locationOff: Boolean,
    ): String {
        val w = words[lang] ?: words.getValue("es")
        val who = plain(name.trim())
        val head = if (who.isEmpty()) "SOS" else "SOS $who"
        if (kind == SosKind.ok) return plain(if (who.isEmpty()) w.okay.replaceFirstChar { it.uppercase() } else "$who: ${w.okay}")
        val what = when (kind) {
            SosKind.first, SosKind.fix -> w.help
            SosKind.low -> "${w.still}, ${w.low}"
            SosKind.last -> "${w.still}. ${w.last}"
            else -> w.still
        }
        val b = StringBuilder("$head: $what. ")
        if (fix == null) {
            b.append(if (locationOff) w.off else w.none).append(" (${hour(now, zone)})")
        } else {
            val acc = "+-${max(1, fix.accM.roundToInt())} m"
            if (fix.fresh(now)) {
                b.append("${link(fix)} (${coords(fix)}) ${w.at} ${hour(fix.atMs, zone)}, $acc.")
            } else {
                val far = now - fix.atMs > 20 * 60 * 60_000L
                val whenText = if (far) dayClock.format(Instant.ofEpochMilli(fix.atMs).atZone(zone)) else hour(fix.atMs, zone)
                val old = ago(now - fix.atMs)
                // «hace 40 min», «vor 40 min», «il y a 40 min»; «40 min ago:», «40 min geleden:».
                val rel = if (w.ago.endsWith(":")) "$old ${w.ago.dropLast(1)}" else "${w.ago} $old"
                b.append("${w.lastKnown} $whenText ($rel): ${link(fix)} (${coords(fix)}), $acc.")
            }
        }
        if (battery in 0..100) b.append(" ${w.battery} $battery%.")
        if (kind == SosKind.first) b.append(" ${w.by}")
        return plain(b.toString())
    }

    private const val GSM7 =
        "@£\$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !\"#¤%&'()*+,-./0123456789:;<=>?¡" +
            "ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà"

    /**
     * Quita las tildes que obligarían a mandar el SMS en UCS-2 (70 letras por
     * parte en vez de 160). Lo que no es latino se deja como está.
     */
    fun plain(s: String): String = buildString {
        for (c in s) {
            if (c in GSM7) {
                append(c)
                continue
            }
            val base = java.text.Normalizer.normalize(c.toString(), java.text.Normalizer.Form.NFD)
                .filter { Character.getType(it) != Character.NON_SPACING_MARK.toInt() }
            append(if (base.isNotEmpty() && base.all { it in GSM7 }) base else c.toString())
        }
    }

    /** ¿Cabe en el alfabeto de 160 letras? */
    fun isGsm7(s: String): Boolean = s.all { it in GSM7 }

    /** Enlace de WhatsApp: abre la conversación con el texto escrito; enviar, lo toca la persona. */
    fun whatsapp(phone: String, text: String): String =
        "https://wa.me/${phone.filter { it.isDigit() }}?text=" +
            java.net.URLEncoder.encode(text, "UTF-8").replace("+", "%20")
}

/** Un contacto de la alarma y cómo le va. */
class SosLine(val name: String, val phone: String) {
    /** Lo que falta por salir; null, nada. */
    var pending: SosKind? = null
    var tries = 0
    var nextAt = 0L

    /** El SMS que el sistema tiene entre manos; 0, ninguno. */
    var flyingId = 0
    var flying: SosKind? = null
    var flyingSince = 0L
    var partsLeft = 0

    /** El último mandado, aunque ya se diera por perdido: su confirmación puede llegar tarde. */
    var lastId = 0
    var lastKind: SosKind? = null

    /** Uno se dio por perdido sin saberlo seguro: quizá llegó. */
    var unsure = false

    var sentAt = 0L
    var sentKind: SosKind? = null
    var deliveredAt = 0L

    /** Por qué no salió el último intento; vacío si salió. */
    var error = ""
}

/** Todo lo que hay que recordar de una alarma para seguir si el móvil se reinicia. */
class SosRun(
    var phase: SosPhase = SosPhase.idle,
    var drill: Boolean = false,
    var startedAt: Long = 0,
    var fireAt: Long = 0,
    var endedAt: Long = 0,
    var fix: SosFix? = null,

    /** La última posición que se ha contado a los contactos. */
    var toldFix: SosFix? = null,
    var toldAt: Long = 0,
    var goodTold: Boolean = false,
    var lowSaid: Boolean = false,
    var lastSaid: Boolean = false,
    var capSaid: Boolean = false,
    var seq: Int = 0,

    /** El marcador ya se ha abierto en esta alarma. */
    var dialed: Boolean = false,
    val lines: MutableList<SosLine> = mutableListOf(),

    /** Hora de cada parte de SMS mandada en las últimas 24 h. */
    val sentTimes: MutableList<Long> = mutableListOf(),
    val log: MutableList<Pair<Long, String>> = mutableListOf(),
)

data class SosPerson(val name: String, val phone: String, val sms: Boolean = true, val whatsapp: Boolean = true)

data class SosConfig(
    val name: String = "",
    val lang: String = "es",
    val countdownS: Int = 5,
    /** Partes de SMS al día que pueden gastar las actualizaciones. */
    val dailyCap: Int = 60,
    val discreet: Boolean = false,
    val contacts: List<SosPerson> = emptyList(),
    val emergencySaved: String = "",
    val emergencyAt: Long = 0,
) {
    val texted get() = contacts.filter { it.sms && SosRules.validPhone(it.phone) }
    val chatted get() = contacts.filter { it.whatsapp && SosRules.validPhone(it.phone) }
}

/** Un SMS listo para salir. */
class SosOut(val id: Int, val phone: String, val text: String, val kind: SosKind, val attempt: Int)

/** Lo que la máquina necesita del mundo. En las pruebas es falso. */
interface SosWorld {
    fun now(): Long
    fun zone(): ZoneId
    fun battery(): Int
    fun locationOff(): Boolean

    /** En cuántas partes sale este texto. */
    fun parts(text: String): Int

    /**
     * Entrega el SMS al sistema; el resultado llega por [SosMachine.onPart].
     * Devuelve por qué no se ha podido ni intentar, o null.
     */
    fun send(out: SosOut): String?
}

/** La alarma. Se la llama con [tick] cada pocos segundos y con cada novedad. */
class SosMachine(var run: SosRun, var cfg: SosConfig, private val world: SosWorld) {
    private fun say(text: String) {
        run.log.add(world.now() to text)
        while (run.log.size > 60) run.log.removeAt(0)
    }

    /** Empieza la cuenta atrás. Con una alarma de verdad en marcha no hace nada. */
    fun begin(drill: Boolean, lastKnown: SosFix?): Boolean {
        val now = world.now()
        val on = run.phase == SosPhase.countdown || run.phase == SosPhase.active
        if (on && (!run.drill || drill)) return false
        val spent = run.sentTimes.filter { now - it < DAY_MS }
        // Los números de SMS siguen donde iban: así una confirmación de la alarma anterior no se confunde.
        run = SosRun(
            phase = SosPhase.countdown, drill = drill, startedAt = now, fireAt = now + cfg.countdownS * 1000L,
            fix = lastKnown, seq = run.seq,
        )
        run.sentTimes.addAll(spent)
        for (c in cfg.texted.distinctBy { it.phone }) run.lines.add(SosLine(c.name.ifBlank { c.phone }, c.phone))
        tick()
        return true
    }

    fun cancel(): Boolean {
        if (run.phase != SosPhase.countdown) return false
        run.phase = SosPhase.idle
        say("Cancelada antes de empezar. No se ha enviado nada.")
        return true
    }

    /** Se acabó. [tellOk]: «Estoy bien» a quien recibió, o pudo recibir, la alarma. */
    fun stop(tellOk: Boolean) {
        if (run.phase == SosPhase.countdown) {
            cancel()
            return
        }
        if (run.phase != SosPhase.active) return
        run.phase = SosPhase.ended
        run.endedAt = world.now()
        for (l in run.lines) {
            val knew = l.sentAt > 0 || l.flyingId != 0 || l.unsure
            l.pending = if (tellOk && knew) SosKind.ok else null
            l.tries = 0
            l.nextAt = 0
        }
        say(if (run.drill) "Simulacro terminado." else "Alarma parada.")
        pump()
    }

    /** Queda algún «Estoy bien» por salir. */
    val finishing: Boolean
        get() = run.phase == SosPhase.ended && run.lines.any { it.pending != null || it.flying == SosKind.ok }

    fun onFix(f: SosFix) {
        run.fix = SosRules.better(run.fix, f, world.now())
        if (run.phase == SosPhase.active) review()
    }

    fun tick() {
        val now = world.now()
        when (run.phase) {
            SosPhase.countdown -> if (now >= run.fireAt) fire()
            SosPhase.active -> {
                review()
                pump()
            }
            SosPhase.ended -> {
                if (finishing && now - run.endedAt > SosRules.OK_PATIENCE_MS) {
                    for (l in run.lines) {
                        if (l.pending == null && l.flying != SosKind.ok) continue
                        l.pending = null
                        l.flying = null
                        l.flyingId = 0
                        say("El «Estoy bien» a ${l.name} no ha salido. Llámale.")
                    }
                }
                pump()
            }
            SosPhase.idle -> Unit
        }
    }

    private fun fire() {
        run.phase = SosPhase.active
        run.startedAt = world.now()
        say(if (run.drill) "Simulacro en marcha: no se envía ni se llama a nadie." else "Alarma en marcha.")
        if (run.lines.isEmpty()) say("No hay contactos con SMS: no sale ningún mensaje.")
        enqueue(SosKind.first)
        pump()
    }

    /** Cuenta la posición actual a todos. */
    private fun enqueue(kind: SosKind) {
        val now = world.now()
        run.toldAt = now
        run.toldFix = run.fix
        if (run.fix?.good(now) == true) run.goodTold = true
        for (l in run.lines) {
            val p = l.pending
            if (p == null || kind.rank > p.rank) {
                l.pending = kind
                l.tries = 0
                l.nextAt = now
            }
        }
    }

    /** ¿Hay algo nuevo que contar? */
    private fun review() {
        val now = world.now()
        val since = now - run.startedAt
        val battery = world.battery()
        if (battery in 0..SosRules.LAST_BATTERY && !run.lastSaid) {
            run.lastSaid = true
            run.lowSaid = true
            say("Batería al $battery %: aviso de que puede ser el último.")
            enqueue(SosKind.last)
        } else if (battery in 0..SosRules.LOW_BATTERY && !run.lowSaid) {
            run.lowSaid = true
            say("Batería al $battery %: se lo digo a tus contactos.")
            enqueue(SosKind.low)
        }
        val fix = run.fix
        val told = run.toldFix
        if (fix != null && !run.goodTold && fix != told) {
            val vague = told == null || !told.fresh(run.toldAt)
            if (fix.good(now) || (vague && fix.fresh(now) && since >= SosRules.SETTLE_MS)) {
                say("Posición mejor: ±${fix.accM.roundToInt()} m.")
                enqueue(SosKind.fix)
                return
            }
        }
        val gap = now - run.toldAt
        val due = gap >= SosRules.everyMs(since) ||
            (fix != null && gap >= SosRules.minGapMs(since) && fix.fresh(now) && SosRules.moved(told, fix))
        if (!due) return
        if (!room(now)) return
        enqueue(SosKind.update)
    }

    /** Las actualizaciones respetan el tope; los avisos importantes salen siempre. */
    private fun room(now: Long): Boolean {
        if (run.drill) return true
        run.sentTimes.removeAll { now - it >= DAY_MS }
        val n = run.lines.size
        if (run.sentTimes.size + n > cfg.dailyCap) {
            if (!run.capSaid) {
                run.capSaid = true
                say("Tope de ${cfg.dailyCap} SMS al día alcanzado: no mando más actualizaciones. Los avisos de batería y «Estoy bien» sí salen.")
            }
            return false
        }
        return run.sentTimes.count { now - it < SosRules.WINDOW_MS } + n <= SosRules.WINDOW_SMS
    }

    private fun pump() {
        val now = world.now()
        for (l in run.lines) {
            if (l.flyingId != 0 && now - l.flyingSince > SosRules.SEND_TIMEOUT_MS) {
                l.unsure = true
                failed(l, "el móvil no ha confirmado el envío")
            }
            val kind = l.pending ?: continue
            if (l.flyingId != 0 || l.nextAt > now) continue
            val text = SosText.compose(cfg.lang, kind, cfg.name, run.fix, now, world.zone(), world.battery(), world.locationOff())
            val parts = max(1, world.parts(text))
            val id = ++run.seq
            l.pending = null
            l.flying = kind
            l.flyingId = id
            l.lastId = id
            l.lastKind = kind
            l.flyingSince = now
            l.partsLeft = parts
            if (run.drill) {
                // Aquí no se llega nunca al SmsManager.
                l.partsLeft = 0
                sent(l, kind)
                continue
            }
            val problem = world.send(SosOut(id, l.phone, text, kind, l.tries))
            if (problem != null) {
                failed(l, problem)
            } else {
                repeat(parts) { run.sentTimes.add(now) }
            }
        }
    }

    /** El sistema dice qué ha sido de una parte de un SMS. */
    fun onPart(phone: String, id: Int, ok: Boolean, reason: String) {
        val l = run.lines.firstOrNull { it.phone == phone } ?: return
        if (l.flyingId != id) {
            // Confirmación tardía de uno dado por perdido: no se repite.
            if (ok && l.lastId == id && l.flyingId == 0 && l.error.isNotEmpty()) {
                val kind = l.lastKind ?: return
                if (l.pending == kind) l.pending = null
                sent(l, kind)
            }
            return
        }
        if (!ok) {
            failed(l, reason)
            pump()
            return
        }
        l.partsLeft--
        if (l.partsLeft <= 0) sent(l, l.flying ?: SosKind.update)
        pump()
    }

    fun onDelivered(phone: String, id: Int) {
        val l = run.lines.firstOrNull { it.phone == phone } ?: return
        if (id > l.lastId) return
        if (l.deliveredAt == 0L || l.deliveredAt < l.sentAt) say("Entregado en el móvil de ${l.name}.")
        l.deliveredAt = world.now()
    }

    private fun sent(l: SosLine, kind: SosKind) {
        l.flying = null
        l.flyingId = 0
        l.sentAt = world.now()
        l.sentKind = kind
        l.error = ""
        l.tries = 0
        say("${if (run.drill) "Simulado, sin enviar" else "SMS enviado"} a ${l.name}: ${label(kind)}.")
    }

    private fun failed(l: SosLine, reason: String) {
        val kind = l.flying ?: SosKind.update
        l.flying = null
        l.flyingId = 0
        l.tries++
        // Con la alarma parada ya no se pide ayuda: solo se insiste con el «Estoy bien».
        val again = run.phase == SosPhase.active || kind == SosKind.ok
        if (l.error != reason) say("No salió a ${l.name}: $reason.${if (again) " Reintento." else ""}")
        l.error = reason
        if (!again) return
        val p = l.pending
        // Mientras tanto pudo llegar algo más importante.
        if (p == null || kind.rank > p.rank) l.pending = kind
        l.nextAt = world.now() + SosRules.backoffMs(l.tries)
    }

    companion object {
        const val DAY_MS = 24 * 60 * 60_000L

        fun label(k: SosKind): String = when (k) {
            SosKind.first -> "primer aviso"
            SosKind.fix -> "posición buena"
            SosKind.update -> "actualización"
            SosKind.low -> "poca batería"
            SosKind.last -> "batería casi agotada"
            SosKind.ok -> "«Estoy bien»"
        }
    }
}
