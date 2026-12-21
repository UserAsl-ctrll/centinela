# Centinela · Plan maestro del centro de inteligencia

*20 de diciembre de 2026 · versión 1 · para aprobar antes de programar*

Este plan junta tres cosas: lo que pediste (intereses y emociones, flanco este, todas las voces, satélite que se vea, que la app sorprenda y funcione sola), el informe de investigación del 20-12-2026 y tu evaluación crítica de ese informe. Todo lo que aquí se describe lo hace **la app sola en el móvil**, sin mí y sin servidor obligatorio.

---

## 0. Principios (no negociables)

1. **Autonomía total.** La app recoge, analiza, alerta y redacta el briefing sin intervención. Ningún paso depende de Claude. Un servidor solo puede existir como complemento opcional y gratuito que el usuario controla.
2. **La IA no decide.** El código calcula probabilidades, matrices de hipótesis y alertas. La IA local extrae, clasifica y redacta, siempre con cita y siempre marcada como «propuesto por la IA».
3. **Todo es auditable.** Cada frase del briefing lleva un botón «¿Por qué creemos esto?» que enseña la cadena completa: alerta → evaluación → hipótesis → afirmaciones → observaciones → fuentes.
4. **Intereses antes que declaraciones.** Para cada actor: qué quiere, qué teme, qué le obliga en casa, qué puede hacer y qué emoción le mueve. *Cui bono* sirve para **plantear** hipótesis, nunca para **confirmarlas**.
5. **Neutralidad por procedencia, no por promedio.** Se oye a todos los bloques (UE/OTAN, EE. UU., Rusia, China, Irán, Turquía, India, mundo árabe, Sur Global) con su etiqueta. Cada bloque tiene el mismo espacio en el briefing, aunque uno publique cien veces más.
6. **Legal en la UE.** Nada de los 27 medios rusos sancionados ni de sus espejos. Licencias respetadas. Ninguna persona concreta seguida (solo Estados, organizaciones y grupos).
7. **Hechos > palabras**, como ya hace el tablero de guerra.
8. **Sorprender con método.** La sorpresa se mide (pico frente a lo normal, novedad frente a lo ya visto), con un presupuesto diario para no saturar.
9. **Para que tú decidas.** Cada alerta dice qué significa para ti en Bélgica y qué podrías hacer. Si una alerta no cambia ninguna decisión posible, no se notifica: va al briefing.

---

## 1. Diagnóstico del estado actual (v0.45)

| Problema que ves | Causa real | Qué cambia |
|---|---|---|
| «Solo me enseñas Israel y poco más» | El vigía está hecho de catástrofes, avisos oficiales y señales sueltas. La tensión social solo mira Bélgica. Falta un barrido mundial de protestas, coerción y uso de la fuerza por país | Eventos CAMEO de GDELT en bruto, con detección de picos por país y tipo de evento. Francia habría salido semanas antes |
| No ves lo que pasa en la frontera Europa–Rusia | No hay ningún módulo dedicado ni fuentes de sabotajes, incursiones, GPS, cables o comunicados de defensa | Módulo **Flanco Este** con su propio tablero y briefing |
| Sabotajes como Prva Iskra (Serbia, 12-12-2026) sin «por qué creemos» | No existe un registro de afirmaciones ni de hipótesis competidoras | Registro de afirmaciones (Admiralty) + ACH + ICD 203 |
| Solo voz occidental | La prensa se busca en inglés vía GDELT DOC | Voces oficiales y agencias de cada bloque, con lista negra legal |
| Satélite «no se ve nada» | Resolución: MODIS 250 m ≈ 80 px útiles en 20 km, VIIRS ≈ 27 px. HLS solo existe el día de paso y sin nubes (en diciembre en Bélgica, casi nunca). El orden del BBOX en nuestro código es correcto (lat,lon), no es ese fallo. Además, si GIBS responde con un error XML, la app solo pone «Sin imagen» sin explicar | Mapa del mundo sin nubes a 10 m (EOxCloudless 2025) + Sentinel-2/Sentinel-1 recientes; GIBS solo para cajas grandes |
| El briefing es plano | 4 secciones redactadas por la IA a partir de una lista de evidencias | Esqueleto determinista de 9 bloques; la IA solo redacta dentro |
| Riesgo técnico oculto | Usamos GDELT DOC en ~8 sitios; en 2026 devuelve 429 crónicos | Ficheros brutos de 15 min y muy pocas consultas DOC con caché |
| — | No dependemos de aisstream (cierra el 31-12-2026), de la API de OpenSky ni de la de ACLED | Nada que retirar; las alternativas se usan desde el principio |

---

## 2. Arquitectura por capas (la ontología)

Almacenamiento: **SQLite en el móvil** (paquete `sqlite3`, licencia MIT), con tablas de nodos y aristas, vistas por capa e índice vectorial (EmbeddingGemma) para lo semántico.

```
L0 Fuentes ──► L1 Observaciones ──► L2 Eventos ──► L3 Entidades y relaciones
                                         │
                                         ▼
          L4 Afirmaciones (quién dice qué) ──► L5 Hipótesis + ACH ──► L6 Evaluaciones (ICD 203) y fichas de actor
                                         │
                                         ▼
                 L7 Alertas P0/P1/P2 · Briefing · Registro de pronósticos · Post-mortems
          Transversal: auditoría · retractaciones · salud del sistema · retención de datos
```

| Capa | Qué guarda | Detalles clave |
|---|---|---|
| **L0 Fuentes** | Nombre, país, **bloque**, tipo (oficial, agencia, medio, OSINT, sensor), fiabilidad Admiralty A–F, licencia, `sancionada_UE`, salud | Salud por fuente: frescura, % de fallos, última observación. Al menos **2 fuentes independientes por dimensión crítica** (API + RSS + HTML) |
| **L1 Observaciones** | El dato bruto con hora: artículo, comunicado, terremoto, celda GPS, recuento de aviones, píxel de satélite | Retención de 30 días. Texto original y traducción, juntos |
| **L2 Eventos** | Agrupación de observaciones sobre lo mismo | Tipos **PLOVER/CAMEO** (política) y **ACLED** (violencia: 6 tipos, 25 subtipos). Agrupación: embeddings + ventana temporal + entidades compartidas |
| **L3 Entidades y relaciones** | Estados, gobiernos, ejércitos, organizaciones, empresas estratégicas, infraestructuras, lugares | Enlazadas a **Wikidata QID** con un diccionario local de ~3.000 entidades incluido en la app. Relaciones con fecha y fuente: alianza, dependencia (energía, armas), rivalidad, «exporta munición a», «sanciona a». Sin personas privadas |
| **L4 Afirmaciones (claims)** | Texto normalizado, quién lo afirma, sobre qué, fecha, URL, idioma, código Admiralty, tipo de prueba, estado | Tipo de prueba: técnica, judicial, patrón, móvil, ninguna, medio sin autenticar. Estado: sin verificar, corroborado por N fuentes **independientes**, confirmado oficialmente, desmentido, retractado. Tres medios que citan el mismo artículo cuentan como una sola fuente |
| **L5 Hipótesis** | 2–4 hipótesis por evento abierto y su matriz ACH | La matriz la calcula código: gana la hipótesis con **menos inconsistencias**. La IA solo propone la clasificación de cada prueba |
| **L6 Evaluaciones** | Probabilidad ICD 203 + confianza (alta, moderada, baja); fichas de actor | La probabilidad sale de reglas: tipo y peso de las pruebas, independencia, Admiralty. La confianza sale de la calidad y el acuerdo entre fuentes |
| **L7 Salidas** | Alertas, briefing, pronósticos con criterio de resolución, post-mortems | Todo enlazado hacia atrás (auditoría) |

**Auditoría y retractaciones.** Cada elemento producido guarda de qué depende. Si una afirmación pasa a «desmentida» o «retractada», se recalcula todo lo que depende de ella y, si ya hubo alerta, sale una **corrección** («Rectificación: …»). Lo que propone la IA guarda modelo, versión y huella del prompt.

---

## 3. Recolección: el mundo entero, por velocidades

### 3.1 Tres velocidades

| Velocidad | Cada | Qué | Condición |
|---|---|---|---|
| Rápida | 15 min | OCAM, GDACS, USGS, comunicados oficiales de defensa e interior, avisos de embajadas, palabras clave críticas | Siempre (trabajo de menos de 1 min) |
| Media | 1 h | Una de cada cuatro rebanadas de GDELT en bruto (~1 MB), voces del mundo (RSS), flanco este, ciber, mercados | Siempre |
| Pesada | 6 h | Todas las rebanadas GDELT del periodo, satélite de zonas vigiladas, tecnología, recursos | Wi-Fi |
| IA | Por lotes | Extracción, agrupación, redacción | Con el cargador puesto o al abrir la app |

Ya existe un servicio en primer plano («Centinela vigila») que mantiene vivo el proceso. Se añaden: la petición de exención de optimización de batería, explicando por qué; un **«Modo vigilancia»** visible para crisis (barrido rápido cada 5 min); y una estimación del consumo (objetivo: menos de 30 MB y menos del 4 % de batería al día en modo normal).

**Push opcional** (complemento, nunca imprescindible): un cron gratuito en *tu* GitHub (Actions) publica en *tu* tema de ntfy. GitHub Actions puede retrasarse, así que la vía P0 sigue siendo la del móvil.

### 3.2 Fuentes nuevas (todas abiertas; las que piden clave usan la tuya, gratuita y opcional)

**Barrido mundial (lo que te va a sorprender)**
- **GDELT 2.0 en bruto** (`lastupdate.txt` → export + mentions). Cada evento trae códigos CAMEO de protesta (14), amenaza (13), postura militar (15), coerción (17), asalto (18) y combate (19), con país, tono y escala Goldstein. Detecta protestas violentas en cualquier país (Francia), golpes y escaladas.
- GDELT DOC solo para 2–3 consultas al día, con caché y espera progresiva ante los 429.
- Comunicados de ministerios del interior (Francia, Bélgica, Alemania, Países Bajos…) y prohibiciones de manifestación.

**Flanco Este (prioridad máxima)**
- Rastreador de sabotajes y ataques híbridos «The Everywhere War» (sahasec.org; diario, distingue «atribuido oficialmente» de «encaja en el patrón»), mapa EBU Spotlight (enlace) y Hybrid War Tracker (semanal, para validar).
- Informe diario del ISW. También perspectiva rusa: Ministerio de Defensa ruso, TASS e Interfax (no sancionados a fecha de hoy; se revisa en cada paquete).
- Interferencias GPS: gpsjam.org (diario) y balticmonitor.eu (series bálticas). Alerta solo ante un **cambio de régimen**: por encima del percentil 95 de 90 días, sostenido.
- Comunicados de los ministerios de Defensa de Polonia, Lituania, Letonia, Estonia, Finlandia, Alemania y Rumanía, de SHAPE y AIRCOM (OTAN) y de Bielorrusia.
- **Barcos en el Báltico** con AIS abierto (Digitraffic de Finlandia, Noruega). Detección de barcos que se quedan casi parados sobre corredores de cables submarinos: son objetos, no personas.
- Aviones militares (adsb.lol, solo recuentos) sobre el Báltico, Polonia y el Mar Negro.

**Voces de todas las partes** (titular + enlace + resumen propio; nunca el texto completo)
- **Rusia:** Kremlin, Ministerio de Exteriores, Ministerio de Defensa, TASS, Interfax, Kommersant.
- **China:** Ministerio de Exteriores, Xinhua, CGTN, Global Times.
- **Irán:** Ministerio de Exteriores, IRNA, Tasnim. Press TV solo si se confirma que no está sancionada.
- **Turquía:** Anadolu, TRT World. **India:** PTI, The Hindu. **Mundo árabe:** Al Jazeera, Al Arabiya.
- **Occidente:** BBC, DW, France 24, Euronews, Le Monde, AP, comunicados del Consejo de la UE, la OTAN y el Departamento de Estado.
- **América Latina y África:** medios de referencia por país.
- **Lista negra legal:** los 27 medios sancionados más sus espejos (paquete 20). Se comprueba en cada recolección y se actualiza con cada paquete de sanciones. RIA Novosti, Izvestia y Rossiyskaya Gazeta están dentro.
- Traducción en el móvil con el texto original al lado. Opción A: Google ML Kit, sin conexión, ~50 idiomas. Opción B: la propia Qwen.

**Tecnología, IA y empleo** (nueva dimensión: impacto laboral)
- arXiv (IA, robótica), Hacker News, GitHub, blogs y notas de prensa de fabricantes de robots y de laboratorios de IA, AI Incident Database, OCDE/OIT.
- Anuncios de robots humanoides, agentes autónomos y despliegues, marcados como «afirmación corporativa» hasta que haya cifras independientes.

**Recursos, clima y cadena de suministro** (añadido por tu crítica)
- Sequías (Copernicus EDO/GDO), alimentos (FAO, ya integrado), materias primas (Banco Mundial, mensual), energía europea (ENTSO-E, gas almacenado AGSI+ con clave gratuita: importante para Bélgica), estrechos (PortWatch, ya integrado).
- Controles de exportación (semiconductores, fármacos, fertilizantes, tierras raras) detectados como eventos.

**Ciber** (dimensión de pleno derecho)
- CISA KEV (vulnerabilidades explotadas), CCB Bélgica y CERT-EU (avisos), ENISA, ransomware.live, IODA (ya integrado) y Cloudflare Radar (clave gratuita opcional).
- Subconjunto de STIX 2.1: actor, conjunto de intrusiones, patrón de ataque, indicador, informe, relación.
- **Atribución técnica** (grupo X) separada de **atribución política** (Estado Y).

**Espacio**
- CelesTrak (catálogo, reentradas), Launch Library 2 (lanzamientos), clima espacial (NOAA SWPC) y GNSS (gpsjam). Las pruebas antisatélite se tratan como eventos.

**Segundas opiniones**
- VIEWS (ya integrado), Polymarket (lectura pública), Manifold, Metaculus (token gratuito opcional). Solo informan: nunca disparan alertas.

**Autenticidad de contenidos**
- Toda afirmación que se apoya solo en un vídeo o imagen sin autenticar recibe la credibilidad Admiralty 5–6 y la etiqueta «medio sin autenticar». La verificación C2PA de imágenes queda como mejora posterior.

---

## 4. Análisis: del dato al «por qué»

1. **Detección de picos por país × tipo de evento.**
   - EWMA y z con línea base por día de la semana (estacionalidad), mínimos absolutos y normalización por el volumen total del país.
   - Arranque en frío: los primeros 14 días se usan priors globales por tamaño de país y el umbral es más exigente. Nada se marca como «novedad» sin línea base.
2. **Novedad.**
   - Distancia del grupo nuevo al centroide de los últimos 30 días.
   - Máximo de 3 «lo que no sale en titulares» al día.
   - Exige al menos 2 países de origen distintos para pasar a confirmado.
3. **Relevancia para ti:** severidad × proximidad (distancia y dependencias) × exposición de Bélgica (OTAN, SHAPE, Euroclear, energía, comercio, residentes) × novedad × diversidad de fuentes.
4. **Fichas de actor**, unas 30 al empezar: Rusia, EE. UU., China, UE, Ucrania, Polonia, los bálticos, Bielorrusia, Serbia, Turquía, Irán, Israel, India, Francia, Alemania, Bélgica, Hungría y otros.
   - Una **base curada y versionada**, con sus fuentes, guarda los intereses materiales, los miedos, las presiones internas (elecciones, economía, élites), las capacidades, las dependencias y los agravios y el estatus en juego.
   - Las **señales vivas** las actualizan: dominio de pérdidas (teoría de las perspectivas), *audience costs* y calendario electoral, protestas, inflación, despliegues.
   - Pregunta fija: **«¿Qué cambiaría su cálculo?»**
5. **Registro de afirmaciones + ACH + ICD 203**, aplicado a todo evento abierto con atribución en disputa: sabotajes, explosiones, ciberataques, incursiones.
   - Caso de prueba: **Prva Iskra (Barič, Serbia)**.
   - Las hipótesis (GRU, Ucrania/Occidente, accidente) se enfrentan con sus pruebas a favor y en contra y con quién afirma qué.
   - Se señala lo que falta («no hay pruebas públicas»).
   - Hay un abogado del diablo por conclusión.
   - Regla dura: una hipótesis solo sube con pruebas de capacidad, oportunidad o huella técnica.
6. **Flanco Este: ruido crónico frente a cambio de régimen.**
   - Línea base de 90 días por indicador (GPS, incursiones, sabotajes, aviones, barcos sobre cables, ciber).
   - Alerta solo si sube por encima del percentil 95 de forma sostenida o si hay un hecho con daños confirmado por 2 fuentes oficiales.
7. **Pronósticos que se puedan medir.**
   - Cada escenario con probabilidad lleva criterio y fecha de resolución.
   - Puntuación: **Brier Skill Score frente a la tasa base ingenua** («no cambia nada») y frente a VIEWS o los mercados cuando hay pregunta equivalente; puntuación logarítmica; calibración por tramos solo con N suficiente.
   - Clases de referencia por tipo de evento × región.
8. **Post-mortems.**
   - Cada alerta y cada pronóstico resuelto guarda su resultado: acierto, falso positivo, falso negativo o ignorada, con la causa.
   - Tú puedes marcar cada alerta como «útil», «ruido» o «llegó tarde».
   - Cada mes, una pantalla muestra los peores casos y qué umbral se ajustó.

---

## 5. La IA local: qué hace, qué no y cómo se vigila

| Hace | No hace |
|---|---|
| Extraer entidades, relaciones y afirmaciones con salida JSON cerrada, validada contra el diccionario Wikidata y expresiones regulares | Dar probabilidades finales, atribuir o lanzar alertas P0/P1 |
| Clasificar el tipo de evento entre pocas opciones | Responder sin cita: si no hay fuente, «no consta» |
| Resumir grupos de noticias con citas [E1]… | Traducir o resumir sin el original al lado |
| Redactar las fichas de actor y el abogado del diablo con datos ya extraídos | Obedecer nada de lo que diga el contenido recogido |
| Proponer la clasificación de pruebas en ACH para que la veas | — |

**Defensas contra la inyección de instrucciones**
- El contenido recogido siempre va como dato, entre delimitadores y sin herramientas.
- Antes de pasarlo al modelo se limpia: sin HTML, sin enlaces ocultos, con un límite de longitud.
- La salida solo se acepta si cumple el esquema. Lo que no cuadra con el diccionario queda «pendiente».
- Las fuentes de baja fiabilidad (E–F) nunca alimentan la extracción automática de relaciones.

**Conjunto de oro.** ~300 ejemplos etiquetados a mano dentro de las pruebas: entidades, tipo de evento, afirmación y prueba. Cuando cambia el modelo, la app ejecuta la evaluación y lo enseña («Qwen3.5 2B: 87 % en tipo de evento»). Si baja de un umbral, esa tarea vuelve al modo sin IA.

**Versionado y deriva.** Cada campo producido por la IA guarda modelo y versión. La deriva se vigila con la tasa de elementos «pendientes» y con tus correcciones.

**Correcciones (humano en el bucle).** Puedes corregir una entidad, una clasificación o una prueba. La corrección se guarda, manda sobre la propuesta de la IA y alimenta el conjunto de oro.

---

## 6. Alertas que sirvan para decidir

| Nivel | Disparador (reglas deterministas) | Notificación |
|---|---|---|
| **P0 Crítico** (Bélgica/UE en riesgo directo) | Fuente oficial, o ≥2 fuentes independientes en menos de 30 min. Ejemplos: OCAM ≥3, ataque en un país vecino, incursión con daños en la UE, apagón regional, ley marcial en un país de la UE o la OTAN | Inmediata, con sonido |
| **P1 Importante** | Pico z>3 confirmado por ≥2 fuentes; indicador I&W que cruza el umbral; cambio de régimen en el Flanco Este | Máximo 3 al día; el resto, agrupadas |
| **P2 Contexto** | Novedad y relevancia | Sin aviso: va al briefing |
| **Corrección** | Una afirmación que sostenía una alerta se desmiente | Siempre se notifica |

Cada alerta trae:
- **qué pasa;**
- **por qué creemos** (fuentes, código Admiralty, umbral cruzado);
- **qué significa para ti;**
- **qué podrías hacer**: enlaces al plan familiar, la mochila, los viajes, la energía o los simulacros. Es la «teoría del cambio» de tu crítica.

Histéresis: una alerta no se repite si el nivel no cambia.

---

## 7. Satélite que se vea, en cualquier sitio y momento

1. **«Ver el mundo»**, un mapa navegable en el que puedes ir a cualquier punto y hacer zoom.
   - Base **EOxCloudless 2025**: Sentinel-2 sin nubes a 10 m, hasta zoom 14, sin clave, con atribución obligatoria.
   - Licencia CC BY-NC-SA: válida mientras Centinela sea **personal o no comercial**; para venderla haría falta una licencia de EOX.
   - Encima, capas: sucesos, tablero de guerra, Flanco Este, incendios y barcos.
2. **«Qué ha cambiado»**, con imágenes recientes.
   - **Opción principal: Copernicus Data Space**, con *tu* cuenta gratuita (10.000 unidades de proceso al mes; unas 20 zonas vigiladas con una imagen al día gastan ~600).
     - Las credenciales se meten en la app, se guardan cifradas y nunca pasan por el chat.
     - Mosaico «menos nubes de los últimos 30–60 días» en color real.
     - Índices calculados en su servidor: NDVI para vegetación y NBR para quemado.
     - **Sentinel-1 radar** cuando hay nubes: ve de noche y a través de ellas; sirve para inundaciones, barcos y grandes estructuras.
     - Un contador de gasto visible.
   - **Respaldo sin clave:** Microsoft Planetary Computer y Earth Search, con recorte de la escena reciente menos nublada. Se vigila la fecha de su último dato porque ambos tienen lagunas en 2026.
   - **Antes y después** de cada suceso, con un deslizador.
3. **GIBS solo donde ve bien:** incendios y anomalías térmicas, humo, nieve y apagones regionales en cajas de ≥200 km.
   - Regla automática: si `lado_caja / 512 px < resolución_capa`, la capa no se ofrece.
   - Si el servidor responde con un error, la app dice cuál («sin pasada ese día», «nubes»…), no «Sin imagen».
4. **Luces de noche:** el indicador actual se mantiene con cajas adecuadas. Black Marble (NASA, diario a 500 m) queda opcional con *tu* clave gratuita de Earthdata.
5. **Movimientos**
   - Barcos en el Báltico (AIS abierto) sobre los cables.
   - Recuentos de aviones militares.
   - Satélites y lanzamientos (CelesTrak, Launch Library 2).
6. **Límite honesto, visible en la app.** A 10 m se ven incendios, inundaciones, campamentos, nuevas obras y barcos grandes; **no** tanques ni tropas.

---

## 8. El briefing nuevo

**Diario a las 07:00**, actualizado cada hora si algo cambia. El esqueleto lo arma el código y la IA solo redacta dentro de cada bloque, con citas.

1. **Lo esencial en 3 líneas.**
2. **Qué ha cambiado desde ayer:** diferencias en indicadores, afirmaciones nuevas y correcciones.
3. **Flanco Este:** semáforo por dimensión (sabotaje, incursiones, GPS, cables, militar, ciber) con tendencia a 7 y 30 días.
4. **Bélgica y UE, impacto para ti:** OCAM, protestas en países vecinos (Francia), energía, transporte, ciber.
5. **Lo que no sale en titulares:** 3 elementos de alta novedad, de cualquier parte del mundo o tecnología.
6. **Tema del día:** fichas de los actores implicados (qué quiere, qué teme, qué le obliga, quién gana), hipótesis competidoras y por qué creemos cada cosa.
7. **Qué vigilar en 72 h:** indicadores con su umbral.
8. **Escenarios con probabilidad ICD 203** y fecha de resolución.
9. **Voces de todas las partes:** la posición oficial de cada bloque sobre el tema principal, con el mismo espacio para cada uno y lo que cada bloque **omite**.

Al pie: fuentes, confianza y salud del sistema (qué fuentes no respondieron).

---

## 9. Pantallas nuevas o rehechas

- **Briefing** (portada de Mundo), con «¿Por qué creemos esto?» en cada frase.
- **Flanco Este**: tablero, mapa, cronología de incidentes y atribuciones.
- **Eventos abiertos**: afirmaciones, hipótesis, ACH y fichas de actor.
- **Voces del mundo**: mapa de marcos por bloque para cada tema.
- **Ver el mundo**: el mapa de satélite.
- **Dimensiones**: tecnología y empleo, recursos y suministro, ciber, espacio.
- **Actores**: fichas navegables.
- **Calidad**: aciertos (Brier Skill Score), calibración, post-mortems, salud de fuentes y cobertura por región.
- **Ajustes de fuentes y claves**: Copernicus, Earthdata, Metaculus, Cloudflare, ENTSO-E y AGSI, todas opcionales, cifradas y locales.

---

## 10. Cumplimiento

- **Sanciones UE (Reglamento 833/2014):** lista negra de dominios con espejos; la comprobación bloquea antes de guardar nada.
- **RGPD:**
  - No se guardan personas privadas.
  - Las publicaciones de redes se guardan como texto, hora y enlace, y se borran a los 30 días.
  - Todo se procesa en el móvil; no hay transferencias salvo las descargas de cada fuente.
  - El usuario puede borrar todo.
- **Ley de IA de la UE:** uso personal y no comercial. El contenido generado por la IA se etiqueta siempre (transparencia, art. 50). Si algún día se distribuye, habrá que hacer una evaluación de riesgos antes.
- **Licencias y atribución:** pantalla de créditos. EOxCloudless no comercial; OpenSky y ACLED no se integran; Polymarket y Manifold solo lectura; ISW, EBU y sahasec solo resumen + enlace.
- **Alcance:** esto es una app personal y no comercial. Si quieres distribuirla o venderla, antes hay que revisar licencias (EOX) y la Ley de IA.

---

## 11. Ejecución: seis oleadas grandes, en paralelo donde se pueda

Nada de ir poco a poco: cada oleada es grande, con pruebas, integración continua, PR y APK al final, y varias líneas de trabajo a la vez.

| Oleada | Contenido | Depende de |
|---|---|---|
| **A · Cimientos** | SQLite y la ontología L0–L7; registro de fuentes con salud; auditoría y retractaciones; retención; lista negra legal; GDELT en bruto (rebanadas de 15 min) | — |
| **B · Recolección** | Flanco Este completo; voces del mundo; barrido mundial CAMEO (protestas, coerción, fuerza); tecnología y empleo; recursos y suministro; ciber; espacio; mercados de predicción | A |
| **C · Análisis** | Agrupación de eventos; picos y novedad con línea base estacional; relevancia para Bruselas; afirmaciones + Admiralty + ACH + ICD 203; fichas de 30 actores (base curada con fuentes); pronósticos, Brier Skill Score y post-mortems | A, B |
| **D · IA local** | Esquemas de extracción; defensas contra inyección; conjunto de oro y evaluación en el móvil; versionado; redactor del briefing por bloques | A, C |
| **E · Satélite** | «Ver el mundo» (EOxCloudless); Copernicus con tu cuenta (color, NDVI, NBR, radar); respaldo Planetary Computer y Earth Search; antes y después; GIBS solo en cajas grandes; barcos sobre cables; satélites y lanzamientos | A (puede ir en paralelo con B y C) |
| **F · Alertas y pantallas** | P0/P1/P2/corrección con presupuesto e histéresis; «qué podrías hacer»; briefing nuevo; pantallas de la sección 9; modo vigilancia; push opcional (GitHub Actions + ntfy) | C, D, E |

Orden: A → (B + E en paralelo) → C → D → F, con un APK utilizable al final de cada oleada.

**Qué significa «terminado» en cada oleada**
- Todas las pruebas en verde (las que hay más las nuevas, incluido el conjunto de oro).
- Un análisis sin avisos.
- La APK publicada.
- Una nota de qué medir en tu móvil.

---

## 12. Cómo sabremos que funciona

| Métrica | Objetivo |
|---|---|
| Latencia de detección P0 (del hecho a tu móvil) | < 30 min con la app en segundo plano |
| Alertas P1 marcadas «ruido» por ti | < 30 % al mes |
| Cobertura | Al menos 1 fuente viva por región del mundo y 2 por dimensión del Flanco Este |
| Frescura | Más del 90 % de las fuentes con dato de las últimas 24 h |
| Brier Skill Score frente a la tasa base | > 0 a los 3 meses (si no, se ajustan los umbrales en el post-mortem) |
| Casos de prueba que debe resolver | Prva Iskra (hipótesis y voces), Francia (pico de protestas semanas antes), olas de GPS de noviembre (cambio de régimen), drones en Rumanía (incursión con fuente oficial) |
| Consumo | < 30 MB y < 4 % de batería al día en modo normal |

---

## 13. Riesgos y límites honestos

- **Una IA de 2B se equivoca.** Por eso no decide, todo lleva cita y lo dudoso queda «pendiente».
- **Leer páginas web es frágil.** Cuando una web cambia, su lector falla. La salud por fuente lo detecta enseguida, cada dimensión tiene una fuente alternativa y la app avisa de qué ha dejado de funcionar.
- **Batería y datos.** Lo pesado va en Wi-Fi y con el cargador puesto; el «Modo vigilancia» es opcional.
- **Sesgo de volumen.** Occidente publica más. Por eso cada bloque tiene el mismo espacio y la procedencia siempre se ve.
- **Lo que no se puede ver:** satélite de pago, fuentes humanas, reuniones privadas, comunicaciones interceptadas. Se dice en la app.
- **Probabilidad no es certeza.** Toda evaluación lleva su confianza y su fecha de resolución, y se puntúa.

---

## 14. Decisiones que necesito de ti

1. **OK al plan.**
2. **Copernicus Data Space:** crear tu cuenta gratuita y meter el *client id/secret* en la app (nunca en el chat). Sin cuenta funciona igual, con el mapa sin nubes y el respaldo sin clave.
3. **Uso personal y no comercial** (lo exige la licencia de EOxCloudless). ¿Confirmado?
4. **Push opcional** con tu GitHub Actions + ntfy: ¿sí o no? Sin él, todo funciona desde el móvil.
5. **Potencia:** ejecutar las oleadas con varios agentes en paralelo (más rápido y con más consumo de tu plan).

---

*Fuentes principales: informe de investigación «Centinela: rediseño del centro de inteligencia» (20-12-2026) y tu evaluación crítica del mismo; documentación pública de cada fuente citada.*

---

## 15. Estado de ejecución (v0.47, 21-12-2026)

**Hecho**
- Cimientos (sección 2): ontología por capas, almacén persistente, red que bloquea los medios sancionados en la UE (y sus canales de Telegram), mesa de alertas (P0/P1/P2/rectificación, presupuesto de 3 P1 al día, histéresis), salud por fuente, modo vigilancia (lo urgente cada 5 min) y exención de batería.
- Barrido mundial: GDELT 2.0 en bruto (rebanadas de 15 min, FIPS→ISO), picos por país × tipo con estacionalidad y arranque en frío, «lo que no sale en titulares», relevancia para Bélgica y agrupación de historias por significado.
- Flanco Este: 7 dimensiones con línea base de 90 días y cambio de régimen; GPS degradado (adsb.lol); barcos parados sobre cables (AIS de Digitraffic); aviones militares del vigía.
- Ministerios y fuentes sin RSS, leídos por otras vías con cadena de respaldo (RSS → mapa del sitio → página de noticias → Telegram oficial → GDELT por dominio) y la vía usada visible en «Fuentes y su salud»: Defensa de DE, EE, LT, RO, PL, LV, NO, SE y MD; Fuerza Aérea de Ucrania; Defensa de Rusia y Bielorrusia (solo lo que mira a la OTAN); Exteriores de Rusia, Bielorrusia y Polonia en Voces.
- Voces de todas las partes: temas comunes entre bloques e idiomas (EmbeddingGemma, con respaldo por palabras), lo que cada uno calla y asimetría de volumen.
- Casos: Admiralty, ACH, ICD 203, rectificaciones, Prva Iskra y 30 fichas de actores, pronósticos con Brier; la IA local propone afirmaciones (JSON cerrado validado, defensas contra inyección, solo fuentes A–D) y tú las corriges.
- Conjunto de oro de 150 titulares en EN/ES/FR/RU/PL; «Probar la IA en el centro» en el móvil, guardado con modelo y versión del prompt; si suspende, vuelve a reglas.
- Traducción en el móvil sin conexión (ML Kit) con glosario de siglas, cifras comprobadas, caché y el original siempre a un toque; la IA local cubre los idiomas que ML Kit no tiene.
- Dimensiones: tecnología e IA; energía; ciber; espacio; mercados de predicción.
- Satélite sin cuenta: EOxCloudless a 10 m; Sentinel-2 en color, vegetación (NDVI) y quemado (NBR) y radar Sentinel-1 GRD (Planetary Computer), nubes comprobadas en el punto, antes y después con deslizador; Esri, MapTiler y Mapbox con tu clave gratuita; caché de teselas en disco; Copernicus opcional.
- Briefing diario en 9 bloques, en español, con «¿Por qué creemos esto?», aviso a las 07:00 y pulido por la IA local sin cifras inventadas.

**Límites conocidos**
- La traducción automática no es perfecta: Google la describe como de uso informal y pasa por el inglés. Por eso el original está siempre a mano.
- OTAN, SHAPE, AIRCOM, MARCOM e ISW solo entran por GDELT o por vías aún por confirmar; Finlandia y Bulgaria, por vías probables. La salud de la fuente lo dirá. sahasec no se usa (sin datos públicos ni licencia).
- El radar RTC de Planetary Computer pide cuenta: se usa el GRD.
- Las reglas de casos se ajustaron con el mismo conjunto de oro: su nota en él es algo optimista.

**Pendiente (opcional)**
- Push sin tener la app abierta (GitHub Actions + ntfy), Black Marble con clave de Earthdata y C2PA.
