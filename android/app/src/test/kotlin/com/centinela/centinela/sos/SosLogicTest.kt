package com.centinela.centinela.sos

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDateTime
import java.time.ZoneOffset

/** Mundo falso: nada sale de aquí. */
private class FakeWorld : SosWorld {
    var clock = LocalDateTime.of(2026, 12, 23, 14, 2).toInstant(ZoneOffset.UTC).toEpochMilli()
    var charge = 63
    var off = false
    var refuse: String? = null
    val out = mutableListOf<SosOut>()
    override fun now() = clock
    override fun zone() = ZoneOffset.UTC
    override fun battery() = charge
    override fun locationOff() = off
    override fun parts(text: String) = if (text.length <= 160) 1 else 2
    override fun send(out: SosOut): String? {
        this.out.add(out)
        return refuse
    }
}

class SosLogicTest {
    private val world = FakeWorld()
    private val ana = SosPerson("Ana", "+32470000001")
    private val leo = SosPerson("Leo", "+32470000002")
    private val cfg = SosConfig(name = "José", contacts = listOf(ana, leo))

    private fun fix(acc: Double = 12.0, lat: Double = 50.85034, lon: Double = 4.35171) = SosFix(lat, lon, acc, world.clock)

    private fun machine(c: SosConfig = cfg) = SosMachine(SosRun(), c, world)

    private fun SosMachine.pass(ms: Long, step: Long = 1000) {
        val end = world.clock + ms
        while (world.clock < end) {
            world.clock += step
            tick()
        }
    }

    private fun SosMachine.confirmAll() = run.lines.forEach { l -> repeat(l.partsLeft) { onPart(l.phone, l.lastId, true, "") } }

    /** Alarma en marcha, con el primer aviso ya confirmado. */
    private fun started(c: SosConfig = cfg, f: SosFix? = fix()): SosMachine = machine(c).apply {
        begin(false, f)
        pass(5000)
        confirmAll()
    }

    // ── El mensaje ──

    @Test fun `el primer aviso cabe en un SMS y dice quien, que, donde, cuando, precision y bateria`() {
        val t = SosText.compose("es", SosKind.first, "José", fix(), world.clock, ZoneOffset.UTC, 63, false)
        assertEquals(
            "SOS José: necesito ayuda. https://maps.google.com/?q=50.85034,4.35171 (50.85034 N, 4.35171 E) a las 14:02, +-12 m. Bateria 63%. Aviso de la app Centinela.",
            t,
        )
        assertTrue(SosText.isGsm7(t))
        assertTrue("${t.length}", t.length <= 160)
    }

    @Test fun `en todos los idiomas va en el alfabeto barato`() {
        for (l in SosText.languages) for (k in SosKind.entries) for (f in listOf(null, fix(), fix().copy(atMs = world.clock - 3_600_000))) {
            for (off in listOf(true, false)) {
                val t = SosText.compose(l, k, "Íñigo Muñoz", f, world.clock, ZoneOffset.UTC, 7, off)
                assertTrue("$l $k: $t", SosText.isGsm7(t))
                assertTrue("$l $k: ${t.length}", t.length <= 306)
            }
        }
    }

    @Test fun `una posicion vieja se dice que es vieja`() {
        val t = SosText.compose("es", SosKind.first, "Ana", fix().copy(atMs = world.clock - 42 * 60_000), world.clock, ZoneOffset.UTC, 63, false)
        assertTrue(t, t.contains("Ultima posicion conocida, de las 13:20 (hace 42 min)"))
    }

    @Test fun `sin posicion se dice, y si esta apagada tambien`() {
        val none = SosText.compose("es", SosKind.first, "Ana", null, world.clock, ZoneOffset.UTC, 63, false)
        assertTrue(none, none.contains("Aun sin posicion"))
        assertFalse(none.contains("maps"))
        val off = SosText.compose("es", SosKind.first, "Ana", null, world.clock, ZoneOffset.UTC, 63, true)
        assertTrue(off, off.contains("apagada"))
    }

    @Test fun `hemisferios sur y oeste`() {
        assertEquals("33.45000 S, 70.66000 W", SosText.coords(SosFix(-33.45, -70.66, 5.0, 0)))
        assertEquals("https://maps.google.com/?q=-33.45000,-70.66000", SosText.link(SosFix(-33.45, -70.66, 5.0, 0)))
    }

    @Test fun `el enlace de WhatsApp lleva el numero sin mas y el texto codificado`() {
        assertEquals("https://wa.me/32470000001?text=a%20b%26c%2B%3F", SosText.whatsapp("+32 470 00 00 01", "a b&c+?"))
    }

    // ── Cuenta atrás ──

    @Test fun `la cuenta atras no manda nada hasta el final`() {
        val m = machine()
        assertTrue(m.begin(false, fix()))
        m.pass(4000)
        assertEquals(SosPhase.countdown, m.run.phase)
        assertTrue(world.out.isEmpty())
        m.pass(1000)
        assertEquals(SosPhase.active, m.run.phase)
        assertEquals(listOf(ana.phone, leo.phone), world.out.map { it.phone })
    }

    @Test fun `cancelar a tiempo no manda nada`() {
        val m = machine()
        m.begin(false, fix())
        m.pass(3000)
        assertTrue(m.cancel())
        m.pass(60_000)
        assertEquals(SosPhase.idle, m.run.phase)
        assertTrue(world.out.isEmpty())
        assertFalse(m.cancel())
    }

    @Test fun `cuenta atras de cero sale al momento`() {
        val m = machine(cfg.copy(countdownS = 0))
        m.begin(false, fix())
        assertEquals(2, world.out.size)
    }

    @Test fun `tocar otra vez con la alarma en marcha no la repite`() {
        val m = started()
        assertFalse(m.begin(false, fix()))
        assertEquals(2, world.out.size)
    }

    // ── Posición ──

    @Test fun `con la primera posicion vieja, la buena sale en cuanto llega`() {
        val m = started(f = fix().copy(atMs = world.clock - 3_600_000))
        m.onFix(fix(acc = 9.0))
        m.tick()
        assertEquals(4, world.out.size)
        assertEquals(SosKind.fix, world.out.last().kind)
        assertTrue(world.out.last().text.contains("+-9 m"))
        m.confirmAll()
        m.onFix(fix(acc = 8.0))
        m.tick()
        assertEquals("no se repite", 4, world.out.size)
    }

    @Test fun `si solo hay una posicion mala se manda al minuto, y luego la buena`() {
        val m = started(f = null)
        m.onFix(fix(acc = 900.0))
        m.pass(30_000)
        assertEquals(2, world.out.size)
        m.onFix(fix(acc = 900.0))
        m.pass(31_000)
        assertEquals(4, world.out.size)
        m.confirmAll()
        m.onFix(fix(acc = 10.0))
        m.tick()
        assertEquals(6, world.out.size)
    }

    @Test fun `quieta, manda parte cada 10 minutos la primera hora y luego cada 30`() {
        val m = started(cfg.copy(contacts = listOf(ana), dailyCap = 500))
        fun during(min: Int): Int {
            val before = world.out.size
            repeat(min * 6) {
                m.onFix(fix())
                m.pass(10_000)
                m.confirmAll()
            }
            return world.out.size - before
        }
        assertEquals(5, during(59))
        assertEquals(4, during(121))
    }

    @Test fun `moverse mas de 200 m manda otra, pero no a cada paso`() {
        val m = started(cfg.copy(contacts = listOf(ana)))
        m.onFix(fix(lat = 50.86))
        m.tick()
        assertEquals("aún no han pasado dos minutos", 1, world.out.size)
        m.pass(120_000)
        m.onFix(fix(lat = 50.86))
        m.tick()
        assertEquals(2, world.out.size)
        assertEquals(SosKind.update, world.out.last().kind)
        // Un baile del GPS con mucho error no es moverse.
        assertFalse(SosRules.moved(fix(), fix(acc = 900.0, lat = 50.855)))
    }

    // ── Envíos de verdad ──

    @Test fun `sin cobertura se reintenta, se dice, y sale en cuanto vuelve`() {
        val m = machine(cfg.copy(contacts = listOf(ana)))
        m.begin(false, fix())
        m.pass(5000)
        val l = m.run.lines.single()
        m.onPart(ana.phone, l.lastId, false, "sin cobertura")
        assertEquals("sin cobertura", l.error)
        assertEquals(0L, l.sentAt)
        m.pass(9000)
        assertEquals(1, world.out.size)
        m.pass(1000)
        assertEquals(2, world.out.size)
        assertEquals("sigue siendo el primer aviso", SosKind.first, world.out.last().kind)
        assertEquals("cambia de SIM si hay otra", 1, world.out.last().attempt)
        m.confirmAll()
        assertTrue(l.sentAt > 0)
        assertEquals("", l.error)
    }

    @Test fun `no se rinde, pero espera cada vez mas`() {
        assertEquals(listOf(10, 20, 40, 60, 120, 300, 300), (1..7).map { (SosRules.backoffMs(it) / 1000).toInt() })
    }

    @Test fun `un SMS de dos partes no cuenta como enviado hasta que salen las dos`() {
        val m = machine(cfg.copy(name = "Maximiliano de la Santísima Trinidad", contacts = listOf(ana)))
        m.begin(false, fix())
        m.pass(5000)
        val l = m.run.lines.single()
        assertEquals(2, l.partsLeft)
        m.onPart(ana.phone, l.lastId, true, "")
        assertEquals(0L, l.sentAt)
        m.onPart(ana.phone, l.lastId, true, "")
        assertTrue(l.sentAt > 0)
    }

    @Test fun `si el sistema no contesta se da por no enviado`() {
        val m = machine(cfg.copy(contacts = listOf(ana)))
        m.begin(false, fix())
        m.pass(5000)
        m.pass(91_000)
        assertTrue(m.run.lines.single().error.contains("no ha confirmado"))
        assertNull(m.run.lines.single().sentKind)
    }

    @Test fun `sin permiso se dice y no cuenta como enviado`() {
        world.refuse = "falta el permiso de SMS"
        val m = machine()
        m.begin(false, fix())
        m.pass(5000)
        assertTrue(m.run.lines.all { it.error == "falta el permiso de SMS" && it.sentAt == 0L })
        assertTrue(m.run.sentTimes.isEmpty())
    }

    @Test fun `sin contactos la alarma arranca igual y lo dice`() {
        val m = machine(SosConfig())
        m.begin(false, fix())
        m.pass(5000)
        assertEquals(SosPhase.active, m.run.phase)
        assertTrue(world.out.isEmpty())
        assertTrue(m.run.log.any { it.second.startsWith("No hay contactos") })
    }

    @Test fun `el tope del dia frena las actualizaciones, no los avisos importantes`() {
        val m = started(cfg.copy(contacts = listOf(ana), dailyCap = 2))
        repeat(6) {
            m.onFix(fix())
            m.pass(10 * 60_000, 10_000)
            m.confirmAll()
        }
        assertEquals("el primero y una actualización", 2, world.out.size)
        assertTrue(m.run.log.any { it.second.startsWith("Tope de 2 SMS") })
        world.charge = 4
        m.tick()
        assertEquals(SosKind.last, world.out.last().kind)
    }

    // ── Batería ──

    @Test fun `avisa una vez al 15 y otra al 5`() {
        val m = started(cfg.copy(contacts = listOf(ana)))
        world.charge = 15
        m.pass(5000)
        m.confirmAll()
        m.pass(5000)
        world.charge = 5
        m.pass(5000)
        m.confirmAll()
        m.pass(5000)
        assertEquals(listOf(SosKind.first, SosKind.low, SosKind.last), world.out.map { it.kind })
    }

    // ── Parar ──

    @Test fun `estoy bien va a quien supo de la alarma, y a nadie mas`() {
        val m = machine()
        m.begin(false, fix())
        m.pass(5000)
        m.onPart(ana.phone, m.run.lines[0].lastId, true, "")
        m.onPart(leo.phone, m.run.lines[1].lastId, false, "sin cobertura")
        m.stop(true)
        assertEquals(3, world.out.size)
        assertEquals(ana.phone, world.out.last().phone)
        assertEquals("José: estoy bien. He parado la alarma.", world.out.last().text)
        assertTrue(m.finishing)
        m.confirmAll()
        assertFalse(m.finishing)
        m.pass(3_600_000)
        assertEquals("parada: no pide ayuda otra vez", 3, world.out.size)
    }

    @Test fun `parar sin avisar no manda nada mas, aunque uno estuviera en el aire`() {
        val m = machine()
        m.begin(false, fix())
        m.pass(5000)
        m.stop(false)
        m.onPart(ana.phone, m.run.lines[0].lastId, false, "sin cobertura")
        m.pass(3_600_000)
        assertEquals(2, world.out.size)
        assertFalse(m.finishing)
    }

    @Test fun `el estoy bien sin cobertura insiste media hora y luego lo dice`() {
        val m = started(cfg.copy(contacts = listOf(ana)))
        world.refuse = "sin cobertura"
        m.stop(true)
        m.pass(10 * 60_000)
        assertTrue(m.finishing)
        m.pass(21 * 60_000)
        assertFalse(m.finishing)
        assertTrue(m.run.log.last().second.contains("Llámale"))
    }

    // ── Simulacro ──

    @Test fun `el simulacro lo recorre todo y no manda nada`() {
        val m = machine()
        m.begin(true, fix())
        m.pass(5000)
        assertEquals(SosPhase.active, m.run.phase)
        assertTrue(m.run.lines.all { it.sentKind == SosKind.first })
        world.charge = 4
        m.pass(20 * 60_000, 10_000)
        m.stop(true)
        m.pass(60_000)
        assertTrue(world.out.isEmpty())
        assertTrue(m.run.sentTimes.isEmpty())
        assertTrue(m.run.log.any { it.second.startsWith("Simulado, sin enviar a Ana") })
    }

    @Test fun `una alarma de verdad gana a un simulacro en marcha, y no al reves`() {
        val m = machine()
        m.begin(true, fix())
        m.pass(6000)
        assertTrue(m.begin(false, fix()))
        m.pass(5000)
        assertEquals(2, world.out.size)
        assertFalse(m.begin(true, fix()))
        assertFalse(m.run.drill)
    }

    // ── Número de emergencia y teléfonos ──

    @Test fun `numero de emergencia, el del pais mas fiable y si no el 112`() {
        val now = world.clock
        assertEquals("112", SosRules.emergencyNumber(null, 0, null, now))
        assertEquals("911", SosRules.emergencyNumber("911", now - 60_000, "112", now))
        assertEquals("911", SosRules.emergencyNumber("112", now - 7 * 3_600_000, "911", now))
        assertEquals("999", SosRules.emergencyNumber("999", 0, null, now))
    }

    @Test fun `nunca se manda un SMS a un numero corto`() {
        assertFalse(SosRules.validPhone("112"))
        assertFalse(SosRules.validPhone("+112"))
        assertFalse(SosRules.validPhone("0470000001"))
        assertTrue(SosRules.validPhone("+32470000001"))
        val m = machine(cfg.copy(contacts = listOf(SosPerson("X", "112"), ana)))
        m.begin(false, fix())
        m.pass(5000)
        assertEquals(listOf(ana.phone), world.out.map { it.phone })
    }
}
