package com.centinela.centinela.sos

import android.content.Context
import android.content.Intent
import android.telephony.TelephonyManager
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * Lo que el botón de emergencia guarda en el móvil, y solo en el móvil (la
 * copia de seguridad de Android está apagada para toda la app).
 *
 * El servicio vive en su propio proceso (`:sos`) para que un fallo de la app no
 * se lleve la alarma por delante. Las preferencias de Android no valen entre
 * procesos, así que son tres ficheros, cada uno con un solo dueño:
 * - `config.json`: contactos y ajustes. Lo escribe la app.
 * - `last.json`: la última posición vista por la app. Lo escribe la app.
 * - `run.json`: la alarma. Lo escribe solo el servicio.
 */
object SosStore {
    /** El servicio avisa a la app de que [run] ha cambiado. */
    const val ACTION_CHANGED = "com.centinela.centinela.sos.CHANGED"

    private fun file(ctx: Context, name: String) =
        AtomicFile(File(File(ctx.applicationContext.filesDir, "sos").apply { mkdirs() }, name))

    private fun read(ctx: Context, name: String): JSONObject = try {
        JSONObject(String(file(ctx, name).readFully(), Charsets.UTF_8))
    } catch (_: Exception) {
        JSONObject()
    }

    @Synchronized
    private fun write(ctx: Context, name: String, o: JSONObject) {
        val f = file(ctx, name)
        val out = f.startWrite()
        try {
            out.write(o.toString().toByteArray(Charsets.UTF_8))
            f.finishWrite(out)
        } catch (e: Exception) {
            f.failWrite(out)
            throw e
        }
    }

    // ── Ajustes ──

    fun configJson(ctx: Context): JSONObject = read(ctx, "config.json")

    fun saveConfig(ctx: Context, o: JSONObject) {
        // El número del país lo pone otro camino: no se pierde al guardar los ajustes.
        val old = configJson(ctx)
        for (k in listOf("emergency", "emergencyAt", "country")) if (!o.has(k) && old.has(k)) o.put(k, old.get(k))
        write(ctx, "config.json", o)
    }

    /** País visto por Centinela. [live]: con el GPS de ahora, no de memoria. */
    fun saveEmergency(ctx: Context, number: String, country: String, live: Boolean) {
        if (number.isBlank() || !number.all { it.isDigit() }) return
        val o = configJson(ctx)
        o.put("emergency", number).put("country", country)
        if (live) o.put("emergencyAt", System.currentTimeMillis())
        write(ctx, "config.json", o)
    }

    fun config(ctx: Context): SosConfig {
        val o = configJson(ctx)
        val people = o.optJSONArray("contacts") ?: JSONArray()
        return SosConfig(
            name = o.optString("name"),
            lang = o.optString("lang", "es"),
            countdownS = o.optInt("countdown", 5).coerceIn(0, 10),
            dailyCap = o.optInt("cap", 60).coerceIn(0, 500),
            discreet = o.optBoolean("discreet"),
            contacts = (0 until people.length()).mapNotNull { i ->
                people.optJSONObject(i)?.let {
                    SosPerson(it.optString("name"), it.optString("phone"), it.optBoolean("sms", true), it.optBoolean("whatsapp", true))
                }
            },
            emergencySaved = o.optString("emergency"),
            emergencyAt = o.optLong("emergencyAt"),
        )
    }

    /** El número de aquí, también sin la parte de Flutter en marcha. */
    fun emergencyNumber(ctx: Context): String {
        val c = config(ctx)
        val iso = try {
            ctx.getSystemService(TelephonyManager::class.java)?.networkCountryIso.orEmpty().lowercase()
        } catch (_: Exception) {
            ""
        }
        val network = if (iso.isEmpty()) null else numbers(ctx)[iso]
        return SosRules.emergencyNumber(c.emergencySaved, c.emergencyAt, network, System.currentTimeMillis())
    }

    private var table: Map<String, String>? = null

    /** Los mismos números que usa la app (assets/emergency/numeros.json). */
    private fun numbers(ctx: Context): Map<String, String> = table ?: try {
        val text = ctx.assets.open("flutter_assets/assets/emergency/numeros.json").use { String(it.readBytes(), Charsets.UTF_8) }
        val all = JSONObject(text).getJSONObject("paises")
        val out = HashMap<String, String>()
        for (k in all.keys()) {
            val n = all.getJSONObject(k).optString("n")
            if (n.isNotEmpty()) out[k] = n
        }
        out.also { table = it }
    } catch (_: Exception) {
        emptyMap()
    }

    // ── Última posición vista por la app ──

    fun saveLast(ctx: Context, f: SosFix) = write(ctx, "last.json", fixJson(f)!!)

    fun last(ctx: Context): SosFix? = fixOf(read(ctx, "last.json"))

    // ── La alarma ──

    fun saveRun(ctx: Context, r: SosRun) {
        write(ctx, "run.json", runJson(r))
        ctx.sendBroadcast(Intent(ACTION_CHANGED).setPackage(ctx.packageName))
    }

    fun runJsonText(ctx: Context): String = read(ctx, "run.json").toString()

    fun run(ctx: Context): SosRun = try {
        runOf(read(ctx, "run.json"))
    } catch (_: Exception) {
        SosRun()
    }

    private fun fixJson(f: SosFix?): JSONObject? =
        f?.let { JSONObject().put("lat", it.lat).put("lon", it.lon).put("acc", it.accM).put("at", it.atMs) }

    private fun fixOf(o: JSONObject?): SosFix? {
        if (o == null || !o.has("lat") || !o.has("lon")) return null
        return SosFix(o.getDouble("lat"), o.getDouble("lon"), o.optDouble("acc", 9999.0), o.optLong("at"))
    }

    private fun kind(o: JSONObject, k: String): SosKind? =
        o.optString(k).let { s -> SosKind.entries.firstOrNull { it.name == s } }

    private fun runJson(r: SosRun) = JSONObject().apply {
        put("phase", r.phase.name)
        put("drill", r.drill)
        put("startedAt", r.startedAt)
        put("fireAt", r.fireAt)
        put("endedAt", r.endedAt)
        putOpt("fix", fixJson(r.fix))
        putOpt("toldFix", fixJson(r.toldFix))
        put("toldAt", r.toldAt)
        put("goodTold", r.goodTold)
        put("lowSaid", r.lowSaid)
        put("lastSaid", r.lastSaid)
        put("capSaid", r.capSaid)
        put("seq", r.seq)
        put("dialed", r.dialed)
        put("sentTimes", JSONArray(r.sentTimes))
        put("log", JSONArray().apply { r.log.forEach { (at, text) -> put(JSONObject().put("at", at).put("text", text)) } })
        put("lines", JSONArray().apply {
            for (l in r.lines) {
                put(JSONObject().apply {
                    put("name", l.name)
                    put("phone", l.phone)
                    putOpt("pending", l.pending?.name)
                    put("tries", l.tries)
                    put("nextAt", l.nextAt)
                    put("flyingId", l.flyingId)
                    putOpt("flying", l.flying?.name)
                    put("flyingSince", l.flyingSince)
                    put("partsLeft", l.partsLeft)
                    put("lastId", l.lastId)
                    putOpt("lastKind", l.lastKind?.name)
                    put("unsure", l.unsure)
                    put("sentAt", l.sentAt)
                    putOpt("sentKind", l.sentKind?.name)
                    put("deliveredAt", l.deliveredAt)
                    put("error", l.error)
                })
            }
        })
    }

    private fun runOf(o: JSONObject) = SosRun(
        phase = SosPhase.entries.firstOrNull { it.name == o.optString("phase") } ?: SosPhase.idle,
        drill = o.optBoolean("drill"),
        startedAt = o.optLong("startedAt"),
        fireAt = o.optLong("fireAt"),
        endedAt = o.optLong("endedAt"),
        fix = fixOf(o.optJSONObject("fix")),
        toldFix = fixOf(o.optJSONObject("toldFix")),
        toldAt = o.optLong("toldAt"),
        goodTold = o.optBoolean("goodTold"),
        lowSaid = o.optBoolean("lowSaid"),
        lastSaid = o.optBoolean("lastSaid"),
        capSaid = o.optBoolean("capSaid"),
        seq = o.optInt("seq"),
        dialed = o.optBoolean("dialed"),
    ).apply {
        o.optJSONArray("sentTimes")?.let { a -> for (i in 0 until a.length()) sentTimes.add(a.getLong(i)) }
        o.optJSONArray("log")?.let { a ->
            for (i in 0 until a.length()) a.getJSONObject(i).let { log.add(it.getLong("at") to it.getString("text")) }
        }
        o.optJSONArray("lines")?.let { a ->
            for (i in 0 until a.length()) {
                val j = a.getJSONObject(i)
                lines.add(
                    SosLine(j.getString("name"), j.getString("phone")).apply {
                        pending = kind(j, "pending")
                        tries = j.optInt("tries")
                        nextAt = j.optLong("nextAt")
                        flyingId = j.optInt("flyingId")
                        flying = kind(j, "flying")
                        flyingSince = j.optLong("flyingSince")
                        partsLeft = j.optInt("partsLeft")
                        lastId = j.optInt("lastId")
                        lastKind = kind(j, "lastKind")
                        unsure = j.optBoolean("unsure")
                        sentAt = j.optLong("sentAt")
                        sentKind = kind(j, "sentKind")
                        deliveredAt = j.optLong("deliveredAt")
                        error = j.optString("error")
                    },
                )
            }
        }
    }
}
