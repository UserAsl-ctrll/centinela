# Centinela

App de supervivencia modular para Android e iOS (Flutter). El móvil hace de
centro de cooperación: cada módulo aporta señales y el módulo de inteligencia
las cruza para generar alertas.

## Módulos incluidos (v0.17)

| Módulo | Qué hace | Hardware |
|---|---|---|
| `intel` | Reglas que convierten eventos en alertas (tormenta, batería, acercamientos, **que no te pille la noche**) | — |
| `energy` | Previsión de batería; el núcleo pasa a modo ahorro con < 20 % | Batería |
| `environment` | Tendencia de presión a 3 h → aviso de tormenta (≥3 hPa/3 h) | Barómetro (si lo hay) |
| `radar_ble` | Dispositivos Bluetooth cercanos, distancia aproximada y si se acercan | Bluetooth LE |
| `mesh` | Chat de grupo y privado, SOS con posición, ubicación del grupo, pase de lista, aviso si no respondo, confirmaciones y presencia entre móviles sin cobertura; cada móvil reenvía (hasta 7 saltos) y **lleva** los mensajes a quien aparece después. Puente LoRa opcional | Bluetooth LE + Wi-Fi Aware si lo hay (+ nodo Meshtastic opcional) |
| `navigation` | GPS sin cobertura: posición, puntos marcados (campamento, agua, coche…) y camino recorrido. Avisa si la batería no alcanza para volver | GPS |
| `emergency` | **Número de emergencia del país donde estás** (243 países, sin conexión) con botón de llamar, y el hospital, centro de salud, farmacia, policía y bomberos más cercanos del paquete de tu zona | GPS |
| `compass` | Brújula con norte real: la flecha de vuelta dice "gira 40° a la derecha" sin tener que andar. Solo se enciende con el mapa abierto | Magnetómetro |
| `osint` | **Vigía mundial**: desastres (ONU/UE), terremotos, ciclones y volcanes por satélite, clima espacial y pulso de la prensa mundial. Detecta lo nuevo y lo que empeora y avisa | Conexión a internet (sin ella, muestra lo último guardado) |
| `background` | Servicio en primer plano (Android): sigue vigilando con la pantalla apagada y notifica | Android |

Además de los módulos, el área **Saber** (en la barra, junto a Mundo y Campo) lleva
dentro, sin conexión, **335 plantas silvestres de España**: qué se come y cómo, qué es
tóxico, con qué se confunde y sus usos (ver [Saber](#saber-plantas-silvestres)).

Límites reales: el radar mide **distancia aproximada (±50 %), no dirección**, y
solo ve a quien lleve electrónica con Bluetooth. Un radar por ondas Wi-Fi no es
posible: Android e iOS no dan acceso a esos datos de radio.

## Vigía mundial (`osint`)

Es la pestaña principal (**Mundo**). Revisa fuentes abiertas de todo el mundo cada
15 min (cada hora en modo Ahorro) y responde a la pregunta *¿está pasando algo que
deba saber?* antes de que llegue a las noticias.

| Fuente | Qué aporta | Clave |
|---|---|---|
| [GDACS](https://www.gdacs.org) (ONU + Comisión Europea) | Terremotos, ciclones, inundaciones, volcanes, sequías e incendios con alerta **naranja o roja**: miden si hace falta ayuda internacional | No |
| [USGS](https://earthquake.usgs.gov) | Terremotos de M4,5 o más del último día, en minutos, con su alerta PAGER y marca de tsunami | No |
| [NASA EONET](https://eonet.gsfc.nasa.gov) | Tormentas severas, volcanes e inundaciones vistos por satélite; viento de ciclones | No |
| [NOAA SWPC](https://www.swpc.noaa.gov) | Clima espacial: tormentas geomagnéticas (actuales y **previstas a 3 días**), apagones de radio y radiación solar. Afectan al GPS, la radio y la red eléctrica | No |
| [GDELT](https://www.gdeltproject.org) | Prensa mundial en 65 idiomas cada 15 min: titulares en español y **pico de noticias de conflicto** frente a lo normal | No |

**Cómo decide qué avisar** (motor de cambios adaptado de
[Crucix](https://github.com/calesthio/Crucix)):
- Cada suceso tiene un id estable (`gdacs:EQ:1503321`) y un nivel común: bajo, medio,
  alto o crítico (verde, amarillo, naranja y rojo de cada fuente).
- La primera vuelta es la **línea base**: no avisa de lo que ya estaba.
- Avisa una sola vez cuando algo **aparece** o **supera su peor nivel visto**. Si baja y
  vuelve a subir al mismo nivel, no repite. Se recuerda lo visto 14 días.
- **FLASH** (notificación urgente): rojo en cualquier parte, o naranja a menos de 300 km
  de ti. **PRIORITY** (aviso normal): naranja en el mundo, o amarillo cerca de ti.
  **ROUTINE**: solo en la pestaña. Como mucho 3 avisos por vuelta; el resto, resumidos.
- El mismo terremoto en GDACS y USGS (o el mismo ciclón en GDACS y EONET) cuenta una vez,
  con el nivel más alto.
- Los avisos lejanos no tocan la nota de calma del Panel; los cercanos sí. Los **rojos se
  reenvían por la malla**: el grupo se entera aunque no tenga cobertura.

**Índice de alerta mundial 0–100** (idea del índice de inestabilidad de
[World Monitor](https://github.com/koala73/worldmonitor)): cada suceso activo suma según
su nivel (1, 4, 12 o 30; la mitad si tiene más de 3 días; el doble si está cerca de ti),
el pulso de prensa suma aparte y se satura suavemente para que muchos sucesos leves no
parezcan una crisis. Calma < 15 ≤ Vigilancia < 35 ≤ Tensión < 60 ≤ Crisis.

**Pulso de la prensa:** volumen de noticias de guerra, ataques, misiles, invasión, nuclear y
evacuaciones (GDELT, 3 días en tramos de 15 min). Compara la media de las últimas 2 h con
la mediana de los días anteriores: ×1,35 es medio, ×1,8 alto y ×2,5 crítico.

**Sin conexión:** la última foto buena se guarda en el móvil y se muestra al abrir la app,
marcada «Sin conexión». Si una sola fuente cae, se mantiene lo último que dio. Sin red,
reintenta cada 5 min.

### Motor de inteligencia: cimientos (v0.17)

Primer incremento del *Centinela Intelligence Engine* (ver la auditoría de la Fase 1). No
añade fuentes: prepara las piezas de las que dependen los motores siguientes.

- **Modelo común** (`lib/core/intel.dart`): capas A–I, verificación A–E (confirmado,
  corroborado, provisional, sin verificar, contradictorio), tipo de afirmación (hecho,
  indicio, hipótesis, previsión) e indicadores con su serie de valores. Cada suceso lleva
  además cuándo ocurrió (`at`) y cuándo se recogió (`collectedAt`).
- **Registro de fuentes** (`osint/sources.dart`): cada fuente es una clase con capa, tipo,
  licencia, atribución, límites, ritmo propio e indicadores. Añadir una fuente = una clase y
  una línea en `defaultSources()`; el módulo no las conoce por su nombre.
- **Ritmo por fuente:** USGS, GDACS y GDELT cada 15 min, NOAA cada 30, EONET cada hora; en
  Ahorro, cuatro veces menos. **Actualizar** consulta todas.
- **Historia** (`osint/store.dart`): en el móvil, en archivos JSON Lines por mes. Cada suceso
  se guarda al aparecer o cambiar de nivel, y cada valor de cada indicador (terremotos M4,5+
  en 24 h, desastres naranja/rojo activos, escala G, pulso de prensa). Se guardan 400 días
  para poder comparar con el mismo mes del año anterior. Una línea dañada se salta.
- **Borrar historial:** botón en la tarjeta de fuentes, con confirmación. Borra la historia
  y la memoria; el vigía vuelve a empezar con una línea base nueva, sin avisar de lo que ya
  estaba.
- **En pantalla:** la ficha de cada suceso dice si es hecho, indicio o previsión, su capa y
  su verificación; los avisos de una previsión o un indicio lo llevan delante («Previsión:
  …»). El anillo muestra el índice tal cual (0–100) y el resumen ya no se corta.

| Indicador | Fuente | Unidad |
|---|---|---|
| `gdacs.alerts_active` | GDACS | desastres naranja o rojo activos |
| `usgs.quakes_m45_24h` | USGS | terremotos M4,5+ en 24 h |
| `swpc.g_scale` | NOAA | escala G (0–5) |
| `gdelt.conflict_pulse` | GDELT | × sobre lo normal (no se vigila: GDELT ya lo compara) |
| `meteoalarm.yellow.<país>` | MeteoAlarm | avisos amarillos en tu país |
| `meteoalarm.severe.<país>` | MeteoAlarm | avisos naranja o rojo en tu país |
| `emsc.quakes_near_72h` | EMSC | sismos M2,5+ a menos de 670 km en 3 días |

### Capa regional: tu país y alrededores (v0.17)

Se activa sola: el país lo da el módulo de emergencias (fronteras dentro de la app) y la
posición, el GPS. Sin ellos, estas fuentes no preguntan.

| Fuente | Qué aporta | Ritmo | Licencia |
|---|---|---|---|
| [MeteoAlarm](https://www.meteoalarm.org) | Avisos oficiales del servicio meteorológico de tu país (AEMET en España): los **naranjas y rojos** salen como sucesos; los amarillos se cuentan | 1 h | Citar la fuente |
| [EMSC](https://www.emsc-csem.org) | Sismos M2,5+ a menos de 670 km, en minutos. Un M4 a menos de 100 km sube a nivel medio | 15 min | CC-BY 4.0 |

- **MeteoAlarm cubre todo el país**, no solo tu zona (para eso hace falta asociar la posición a
  la zona del aviso, que viene en la siguiente fase). Por eso un **naranja** del país sale en
  la lista sin notificar; un **rojo** sí notifica. Un aviso que empieza más tarde sale como
  «Previsión».
- El mismo aviso actualizado (nueva versión) no cuenta como nuevo: su id es país, zona, tipo y
  día. Si sube de nivel, avisa «Empeora».
- El feed de España pesa unos 2 MB sin comprimir; se pide comprimido y una vez por hora (cada
  4 en Ahorro).
- Países con MeteoAlarm configurados: España, Portugal, Francia, Bélgica, Países Bajos,
  Luxemburgo, Alemania, Austria, Suiza, Italia, Irlanda, Dinamarca, Suecia, Noruega,
  Finlandia, Polonia y Grecia (comprobado el de España; el resto sigue el mismo patrón).

### Anomalías y señales débiles (v0.17)

Cada indicador vigilado se compara con sus últimos 60 días (`osint/anomaly.dart`):

- **Línea base robusta:** mediana y desviación absoluta mediana (MAD), sin las últimas 6 h para
  que un pico no se esconda a sí mismo. Hacen falta 48 medidas y 3 días.
- **Puntuación z modificada** (Iglewicz y Hoaglin): (valor − mediana) / (1,4826 · MAD). Desde
  3,5 es atípico (bajo), desde 5 medio, desde 8 alto. Solo cuenta la dirección en que el
  indicador empeora. Un indicador casi fijo no salta por una unidad: la escala no baja de la
  mitad de su cambio mínimo.
- El resultado es un **indicio**, nunca un hecho: sale en la lista con su explicación y solo
  notificaría si fuera crítico (un indicio solo no pasa de alto).
- **Convergencia:** dos indicios de nivel medio, o tres de cualquier nivel, en la misma capa a la
  vez forman una **hipótesis** («varias señales a la vez»), un nivel por encima del mayor.
- Tarjeta **Lo normal**: cada indicador, aprendiendo (medidas que lleva) o su valor frente a su
  franja habitual.

**Límites honestos:** nada predice el futuro; esto **adelanta** el aviso (minutos u horas
frente a la tele) y lo filtra. Las fuentes son oficiales o de prensa y pueden equivocarse o
retrasarse. Sigue siempre las instrucciones de las autoridades locales. La capa regional
(alertas oficiales de tu país vía MeteoAlarm y el servidor FOSS Public Alert de KDE) llega
en la siguiente fase.

## Malla (`mesh`)

Reúne lo mejor de los proyectos de referencia de comunicación sin red:

| Idea | Tomada de | Qué aporta |
|---|---|---|
| Guardar y llevar + sincronización al encontrarse (filtro Bloom) | bitchat, Knit, Briar, LXMF | Si alguien camina de un grupo a otro, lleva los mensajes: llegan aunque no haya cadena de móviles |
| Identidad personal firmada (Ed25519), código para comprobar en persona, aviso si cambia | bitchat, Knit, Signal | Nadie, ni siquiera alguien con la clave del grupo, puede hacerse pasar por otro |
| Mensajes privados (X25519 + HKDF + ChaCha20-Poly1305, clave efímera por mensaje) con reintentos | bitchat, Knit | Hablar 1 a 1; los demás reenvían sin poder leer |
| Confirmaciones ✓ enviado / ✓✓ recibido por N | Knit, Meshtastic | Saber que tu gente lo ha recibido |
| Inundación gestionada: espera aleatoria y silencio si ya lo reenviaron otros; TTL máximo 7 | Meshtastic, Knit | Menos batería y menos atasco en zonas con mucha gente |
| Presencia: quién está, hace cuánto y a cuántos saltos | bitchat, Reticulum | Ver a tu gente |
| SOS repetido cada 2 min hasta cancelarlo | — | Alerta crítica en todos los móviles del grupo |
| Historial de 24 h que sobrevive a reiniciar la app | bitchat | No se pierde la conversación |
| Bluetooth por lotes: una conexión por vecino para todo lo pendiente | bitchat | Más rápido y gasta menos |

- **Protocolo v2:** paquete binario (21 bytes de cabecera, destinatario opcional, clave
  pública y firma Ed25519, carga). La firma cubre todo salvo TTL y saltos, que cambian al
  reenviar. Inundación gestionada: cada móvil entrega y reenvía cada paquete una sola vez,
  con TTL 7 (un TTL mayor se recorta). **No es compatible con la v0.5**: actualizad todos.
- **Guardar y llevar:** cada móvil guarda los últimos 300 paquetes (24 h). Cuando ve a un
  vecino nuevo le manda un filtro Bloom de lo que tiene (516 bytes) y el otro le pasa lo
  que falta, con el TTL renovado para que se difunda en el grupo al que llega.
- **Tipos:** texto, privado, alerta, SOS, confirmación, presencia y sincronización.
- **Transporte Bluetooth:** cada móvil anuncia un servicio propio y expone una
  característica de escritura. Para enviar se conecta al vecino, escribe la trama
  troceada al MTU y se desconecta. El transporte es una interfaz: LoRa encaja después
  sin tocar el router.
- **Cooperación:** las alertas warning/critical de un móvil llegan al resto como
  "Nombre: alerta (vía grupo, N saltos)".
- **Alcance realista:** ~10–100 m por salto según obstáculos. 7 saltos ≈ 0,1–0,7 km.
- **Identidad personal:** cada móvil tiene su par de claves (se crean solas la primera vez).
  Su código (p. ej. `A1B2-C3D4-E5F6`) está en Grupo → Personas y en ⚙. Si alguien firma
  con otra clave, su mensaje sale en rojo y su ficha avisa: puede haber reinstalado la app
  o ser un impostor; comprobad el código en persona antes de aceptarlo.
- **Límites honestos:** los privados no tienen secreto hacia delante (si roban el móvil del
  destinatario y su clave, podrían leer privados guardados de las últimas 24 h); la
  presencia y las confirmaciones dejan ver quién habla con quién a quien tenga la clave del
  grupo (sin clave del grupo, nada).
- **Cifrado del grupo** (opcional, recomendado). Ahora envuelve el paquete completo: sin la
  clave no se ve ni el tipo, ni el autor, ni el destinatario. Se activa en Grupo → ⚙ con una clave
  compartida, y «Generar» propone una de 12 caracteres.
  - **Primitivas:** PBKDF2-HMAC-SHA256 con 100 000 rondas y ChaCha20-Poly1305, de la
    librería `cryptography`. No hay criptografía propia.
  - **Qué protege:** nadie sin la clave puede leer los mensajes. Tampoco puede inyectar
    mensajes o alertas falsas, ni alterar el autor o la hora. Se descartan los paquetes
    de hace más de 24 h.
  - **Con la clave puesta**, se ignora todo lo que llegue sin cifrar o con otra clave.
    Los móviles sin clave siguen reenviando los paquetes cifrados, pero no los leen.
  - **Comprobación:** todos deben ver el mismo código (p. ej. `7F3A-C21E`). Dictad la
    clave en persona, nunca por la malla.
  - **Límites:** la clave es del grupo, no de cada persona. Quien la tenga puede leer
    y escribir como cualquier otro miembro. Si alguien sale del grupo, cambiad la clave.
    Se guarda la clave derivada (no la frase) en el almacenamiento de la app; quien
    acceda al móvil desbloqueado puede usarla.

## Puente LoRa (Meshtastic)

Un móvil con un nodo Meshtastic emparejado (Heltec V3, T-Beam, RAK, ThinkNode…;
~20–75 €, 868 MHz en Europa) une islas de la malla Bluetooth separadas por kilómetros:

```
[A] --BLE-- [B + nodo] ~~~~ LoRa, km ~~~~ [nodo + C] --BLE-- [D]
```

- **Cómo:** la app habla con el nodo por Bluetooth (API oficial de Meshtastic:
  ToRadio/FromRadio/FromNum) y envía las tramas de la malla como paquetes
  `PRIVATE_APP` (puerto 256) en difusión, troceadas a 233 bytes.
- **Sin ecos:** lo que llega por LoRa se reenvía por Bluetooth, nunca otra vez por LoRa
  (Meshtastic ya hace su propia malla por radio).
- **Opcional:** sin nodo, la malla funciona igual por Bluetooth; la app reintenta
  encontrar uno cada ~40 s y recuerda el último usado.
- **Codificación:** protobuf mínimo escrito a mano (sin protoc), verificado byte a byte
  contra la librería oficial con vectores de `meshtastic/protobufs`.

Puesta en marcha:
1. Configura el nodo con la app oficial de Meshtastic (región **EU_868**) y ciérrala:
   el nodo solo admite un cliente Bluetooth a la vez.
2. Abre Centinela con el nodo encendido cerca. Acepta el emparejamiento (PIN en la
   pantalla del nodo, o `123456` si no tiene pantalla).
3. En la pestaña Grupo verás "Puente LoRa activo".

**Privacidad:** los paquetes van por el canal principal del nodo. Con el canal por
defecto de Meshtastic, cualquier nodo puede recibirlos. Con la clave de grupo de
Centinela, solo ven contenido cifrado. Además, un canal de Meshtastic con clave propia
evita que nodos ajenos reenvíen o cuenten vuestros paquetes.

## Mapa sin conexión y camino de vuelta

**Mapa del mundo cuantizado:** `assets/map/world.cwm`, de **1,3 MB** (1,0 MB comprimido
en el APK). Lo genera `tool/worldmap/build_world_map.py` a partir de Natural Earth v5.1.2,
de dominio público.

| Nivel | Se usa desde el zoom | Contenido | Tamaño |
|---|---|---|---|
| 1:110M, 1 tesela | 0 | tierra, lagos, ríos, fronteras | 18 KB |
| 1:50M, 64 teselas | 3 | ídem, con más detalle | 239 KB |
| 1:10M, 4096 teselas | 6 | tierra con costa de detalle (~150 m) | 954 KB |
| Ciudades, 64 teselas | 0 | 7.342 lugares con nombre, por importancia | 99 KB |

**Cómo se reduce el tamaño:**
- Proyección Web Mercator y recorte en teselas.
- Coordenadas cuantizadas a 4096 por tesela y simplificadas a esa resolución.
- Deltas en varint zigzag, como en las teselas vectoriales MVT.
- No se guarda la costa como línea aparte: la dibuja el contraste entre tierra y mar.
  Eso ahorra un 40 %.

**Cómo se mantiene fluido:**
- Solo se decodifican las teselas que se miran.
- Cada tesela se convierte en un `Path` una sola vez, guardado en una caché LRU.
- Cada tipo de capa elige el nivel de detalle más fino válido para el zoom.

**Paquetes de zona (`.cwp`):** el mapa base no tiene senderos. Para eso se instala el
paquete de la zona a la que se va.

- **Qué lleva:** carreteras, calles, pistas de tierra, senderos (discontinuos), arroyos,
  embalses, cortados, cumbres con altitud, fuentes, refugios y cuevas.
- **De dónde sale:** OpenStreetMap, vía la copia pública de Overture Maps en Amazon S3.
- **Formato:** el mismo del mapa del mundo, con dos niveles:
  - Desde zoom 10: lo principal.
  - Desde zoom 13: todo, con precisión de ~1 m.

| Zona de prueba | Superficie | Tramos de camino | Tamaño |
|---|---|---|---|
| Cabo de Gata (Almería) | ~1.000 km² | 10.600 | 418 KB |
| Sierra de Guadarrama (con pueblos) | ~2.300 km² | 60.000 | 1,8 MB |

**Cómo se instala:**
- En la app: Mapa → botón de capas → **Mapas disponibles para descargar** (catálogo
  publicado en Cloudflare, con la zona donde estás primero), **Importar archivo** (de
  Descargas, WhatsApp, Drive…) o **Con un enlace** (HTTPS).
- Solo hace falta internet en ese momento: después todo funciona sin conexión.
- Cada paquete se comprueba entero antes de guardarse, y se escribe de forma atómica:
  un archivo dañado nunca rompe el mapa.

**Cómo se genera** (≈30 s, descarga solo los bloques de la zona, ~0,5 GB de lectura):

```
pip install shapely pyarrow requests numpy
python3 tool/trailpack/build_trail_pack.py --name "Sierra Nevada" --bbox=-3.6,36.9,-2.9,37.2
```

Máximo 4 grados² por paquete (p. ej. 2°×2°); una zona mayor se divide en varios.

**Catálogo en Cloudflare** (`https://centinela-mapas.omkdevelopers.workers.dev`):
- Un Worker con archivos estáticos sirve `catalogo.json` y `packs/*.cwp`. No usa base de
  datos ni R2: gratis, en caché por todo el mundo, hasta 25 MB por paquete.
- Para añadir zonas: generar los `.cwp`, montar el sitio y volver a publicarlo:

```
python3 tool/trailpack/build_catalog.py carpeta_con_cwp/ sitio/
npx wrangler deploy --name centinela-mapas --assets sitio/ --compatibility-date 2026-12-01
```

- La app lee `catalogo.json` y descarta las entradas incompletas o que no sean https, así
  que publicar un catálogo nuevo nunca rompe versiones viejas de la app (que ignoran los
  tipos de punto que no conocen).
- La portada de la web está en `tool/trailpack/site/index.html`. El Worker corre antes que
  los archivos (`run_worker_first`) para poner la caché: catálogo 5 min, paquetes 1 día.

**Licencia de los datos:** los paquetes son una base de datos derivada de OpenStreetMap
(ODbL) y de los lugares de Overture Maps (CDLA-Permissive-2.0). Hay que citar
"© OpenStreetMap" (la app lo muestra con un paquete instalado), y si se distribuyen,
ofrecerlos bajo la misma licencia.

El GPS, los puntos y el camino tienen precisión de metros con o sin paquete.

**Navegación (módulo `navigation`, sin internet):**
- **Camino recorrido:**
  - Se graba un punto cada 10 m o más; se ignoran las lecturas con error mayor de 30 m.
  - Tope de 5000 puntos: al llegar, se quita uno de cada dos y se conserva la distancia andada.
  - Se guarda en el móvil cada 30 s.
- **Puntos marcados:** campamento (uno solo, el punto de vuelta), agua, vehículo,
  refugio, peligro y otros. Cada uno muestra distancia, rumbo y tiempo a pie
  (4 km/h, con el camino real un 30 % más largo que la línea recta).
- **Regla de vuelta en `intel`:** cruza GPS, campamento y batería. Avisa si volver
  andando costaría más del 50 % de lo que dura la batería, y es crítica a partir del 80 %.
- **Con la pantalla apagada:**
  - **Android:** el servicio en primer plano añade el tipo `location` si hay permiso,
    y el camino sigue grabándose.
  - **iOS:** usa el modo de fondo `location` y muestra el indicador azul del sistema.

**Brújula (módulo `compass`):**
- **Sensor del sistema, ya calibrado:**
  - Android: vector de rotación, que fusiona magnetómetro, acelerómetro y giroscopio.
    Si el móvil no lo tiene, usa acelerómetro + magnetómetro.
  - iOS: `CLHeading`.
  - Código nativo en `Compass.kt` y `AppDelegate.swift`.
- **Funciona en cualquier postura:** con el móvil plano o de pie, porque combina el eje
  "arriba" de la pantalla con el eje que sale por detrás.
- **Norte real, no magnético:** se suma la declinación del punto donde estás. Sale de una
  tabla del World Magnetic Model 2025 (dominio público, válido hasta 2030) con rejilla
  de 5°. Ocupa 14 KB de código y su error frente al modelo es de 0,03° de mediana y 0,2°
  en el p95. Sin posición GPS usa el norte magnético y lo indica. En España la diferencia
  es de ~1°; en Canadá o Australia, de más de 10°.
- **Ahorro de batería:** el sensor solo se enciende mientras el mapa está en pantalla y la
  app delante.
- **Calibración:** si el sistema estima más de 25° de error, la flecha se apaga y la app
  pide mover el móvil en un 8.
- **Límite:** el metal o los imanes cercanos (coche, funda con imán) desvían cualquier
  brújula. En ese caso, fíate del rumbo del GPS caminando.

Para regenerar el mapa: `pip install shapely` y luego
`python3 tool/worldmap/build_world_map.py`. Con `--no-10m` sale un mapa de 360 KB sin
el nivel de detalle. La tabla de declinación se regenera con `pip install pygeomag` y
`python3 tool/declination/build_declination.py`.

## Saber: plantas silvestres

Una base de **335 especies** (332 plantas, 2 hongos y 1 liquen) que va dentro de la app
(`assets/saber/plantas.json`, 2,4 MB) y funciona sin conexión. Cada ficha dice:

- **Cómo reconocerla** y **dónde y cuándo** sale.
- **Qué se come y cómo:** verdura, fruto, condimento, bebida… 164 especies.
- **Si es tóxica:** 159 especies, 29 de ellas descritas como muy tóxicas o mortales. Se cita
  la frase exacta de la ficha, para que se vea si el peligro es para las personas o para el
  ganado, y con qué se confunde (la berra con el berro, por ejemplo).
- **Medicina popular**, plegada y marcada como tal: es lo que la gente usaba, no un tratamiento
  comprobado. Una planta muy tóxica nunca sale como medicinal.
- **Otros usos:** fibras y cuerdas, cestos, útiles, leña y encendido.
- **Fuente:** obra, página y autores.

Se busca sin tildes, por nombre ("sauco", "cicuta", "Taxus") o por lo que dice la ficha
("mermelada", "cuerdas"). Hay filtros (se comen, tóxicas, medicinales) y, arriba, qué hacer si
alguien se intoxica: botones para llamar al 112 y al Servicio de Información Toxicológica
(91 562 04 20, 24 h).

**De dónde sale:** del *Inventario Español de los Conocimientos Tradicionales relativos a la
Biodiversidad* (MITECO y CSIC), fases I (2014) y II (2018). La obra permite reutilizar su
contenido citando la fuente. El texto de cada ficha se guarda tal cual; solo se quitan las
llamadas a la bibliografía y las abreviaturas de comunidad. Lo genera
`tool/saber/build_plantas.py`, que descarga los PDF y separa los apartados por su posición en la
página (`pdftotext -bbox-layout`).

**Lo que falta:** el inventario recoge plantas con usos tradicionales; no trae el ricino, el nabo
del diablo (*Oenanthe crocata*), el cólquico ni setas venenosas como la *Amanita phalloides*.
Tampoco trae fotos.

## Segundo plano

- **Android:** servicio en primer plano tipo `connectedDevice` + motor de Flutter en
  caché (el código Dart sigue vivo aunque se cierre la pantalla de la app).
  Con la pantalla apagada Android **pausa los escaneos sin filtro**: el radar se
  detiene, la malla (escaneo filtrado) sigue.
- **iOS:** modos de fondo `bluetooth-central` y `bluetooth-peripheral`. iOS limita mucho
  el fondo: un iPhone con la app en segundo plano solo es visible para otros iPhone
  que busquen ese servicio. Sin notificaciones locales todavía.

## Arquitectura

```
lib/
  core/            contrato de módulo, eventos, bus, pizarra, host, modos de energía
  modules/<id>/    un módulo = una carpeta. Solo importa core/
  app/             interfaz + registry.dart (único sitio donde se enchufan los módulos)
    ui/            sistema visual: tokens.dart (colores, radios, tipos) + components.dart
    screens/       una pantalla por archivo; la lógica de cada una en un *_model.dart puro
```

Reglas (las hace cumplir `test/architecture_test.dart`):

1. Un módulo **nunca** importa otro módulo. Cooperan con eventos de `core/events.dart`.
2. `core/` no importa módulos ni interfaz.
3. La lógica es pura y testeable (analizadores, reglas); el acceso al hardware
   va detrás de una interfaz pequeña (`BleScanner`, `BatteryReader`, `PressureStream`).

## Interfaz

Fondo gris claro y tarjetas blancas muy redondeadas. Cada tarjeta lleva una cabecera
corta en mayúsculas: a la izquierda, qué es (LUZ, EMERGENCIA…); a la derecha, en naranja,
el dato que importa ahora (PUESTA 16:53, 4,2 KM AL NE). Las cifras grandes van en trazo
fino. Abajo, una barra de navegación flotante con el elemento activo en negro. Tema claro
u oscuro. Capturas en `tool/screenshots/goldens/` (las `6_*` son del tema oscuro).

La cabecera es `CardHeader` (en `lib/app/ui/components.dart`), y el color de acento,
`Ui.accent`.

La barra tiene dos niveles: **Mundo** (vigía mundial, la pestaña principal) y **Campo**,
que agrupa todo lo de supervivencia sobre el terreno. En Mundo, Campo es una píldora; al
pulsarla se despliegan sus secciones (Panel, Mapa, Radar, Grupo y Módulos) y vuelve a la
última que abriste.

- **Mundo:** índice de alerta mundial, mapa con cada suceso, lo nuevo de las últimas 12 h,
  lo activo, pulso de la prensa con titulares y estado de cada fuente. Cada suceso abre su
  ficha con el enlace a la fuente original para comprobarlo.
- **Panel:** el resumen en una frase, batería, dispositivos más cercanos, nota de
  calma de 0 a 10 y tendencia de presión en las últimas 3 h.
- **Radar:** distancia por Bluetooth y aviso de lo que se acerca.
- **Grupo:** chat de la malla con mensajes rápidos ("Estoy bien", "Necesito ayuda"…),
  privados, ✓✓, personas del grupo y botón SOS.
- **Módulos:** lienzo con cada módulo, su estado y las líneas de señales entre ellos.

La **nota de calma** parte de 10 y resta por cada alerta distinta de la última
hora: aviso −2,5, crítica −6, informativa −0,5; las que llegan del grupo restan
la mitad. De 8 a 10 es *Tranquilo*, de 5 a 8 *Atento* y por debajo de 5 *Peligro*.
Está en `lib/app/screens/dashboard_model.dart`, con sus tests.

**Tema oscuro (Módulos → Tema: Auto · Claro · Oscuro):**
- **Auto** sigue al sistema, y muchos móviles ya pasan a oscuro al anochecer.
- **Fondo negro puro:** en pantallas OLED los píxeles negros no gastan batería, y de noche
  la pantalla no deslumbra ni delata tu posición.
- **Sin sombras:** separan los bordes.
- **Mapa propio:** mar azul oscuro, caminos de tierra en ocre. Tu camino de vuelta lleva un
  borde claro para que no se confunda con los senderos.
- **Persistencia:** la elección se guarda en el móvil.
- **Sin perder estado:** el cambio es en caliente; se reconstruye toda la interfaz sin
  cerrar la pestaña, perder lo escrito ni mover el mapa.

Para cambiar el aspecto, toca solo `lib/app/ui/tokens.dart`: allí están las dos paletas
(`Palette.light` y `Palette.dark`), incluidos los colores del mapa. Lo que va encima de
un relleno `Ui.ink` usa `Ui.onInk`, y lo que va encima de un acento (lima, naranja),
`Ui.onAccent`; así se lee bien en los dos temas. Para regenerar las capturas:
`flutter test tool/screenshots --update-goldens`.

## Añadir un módulo

1. Crea `lib/modules/<id>/<id>_module.dart` implementando `SurvivalModule`.
2. Si publica algo que otros usarán, añade el evento a `lib/core/events.dart`.
3. Si debe generar alertas, añade una `Rule` en `lib/modules/intel/rules.dart`.
4. Regístralo en `lib/app/registry.dart`.
5. `flutter test`.

Si el móvil no tiene el hardware, el módulo aparece como "no disponible" y el
resto sigue funcionando.

## Compilar

```bash
flutter test
flutter build apk --release --split-per-abi   # Android
flutter build ios --release                   # iOS: requiere macOS + Xcode
```

Sin Mac: `.github/workflows/build.yml` compila Android e iOS (sin firmar) en
GitHub Actions. Para instalar en un iPhone real hay que firmar con una cuenta de
Apple Developer (99 €/año) desde un Mac o un servicio como Codemagic.

## Dependencias y licencias

- `universal_ble` (BSD-3) para Bluetooth, en modo central y periférico. Se evita `flutter_blue_plus` porque
  exige licencia de pago para uso comercial.
- `sensors_plus`, `battery_plus`, `shared_preferences`, `crypto` (BSD-3).
- `cryptography` (Apache-2.0) para el cifrado del grupo.
- `geolocator` (MIT) para el GPS.
- Mapa: Natural Earth (dominio público). Generador con `shapely` (BSD-3), que solo se usa al construir.
- Paquetes de zona: datos © OpenStreetMap (ODbL) vía Overture Maps. Generador con `pyarrow` (Apache-2.0),
  `requests` (Apache-2.0) y `numpy` (BSD-3), que solo se usan al construir. En la app, `file_picker` (MIT) y
  `path_provider` (BSD-3).
- Plantas: Inventario Español de los Conocimientos Tradicionales relativos a la Biodiversidad (MITECO/CSIC,
  2014 y 2018); reutilización permitida citando la fuente. Se extrae con `pdftotext` (poppler, GPL), que solo se
  usa al construir.
- Emergencias: fronteras de Natural Earth 1:10m (dominio público); números de la lista de Wikipedia
  "List of emergency telephone numbers" (CC BY-SA 4.0), contrastados con libphonenumber (Apache-2.0).
  `url_launcher` (BSD-3) abre el marcador del teléfono.
- Declinación: World Magnetic Model 2025 (NOAA/BGS, dominio público), calculada con `pygeomag` (MIT) al construir.
- Tipografía Inter (SIL OFL 1.1), incluida en `assets/fonts/`.
- Vigía mundial: datos de GDACS (CE/ONU, citar la fuente), USGS, NASA EONET y NOAA (dominio
  público) y GDELT (uso libre con atribución). Sin dependencias nuevas: descarga con `dart:io`.
  Ideas (no código) de Crucix y World Monitor (AGPL-3.0), reescritas en Dart.

### Fase 1B: ubicación del grupo y Wi-Fi Aware

- **¿Dónde está mi gente?** Con «Compartir mi ubicación» (⚙ del grupo; desactivado por
  defecto) el móvil envía su posición GPS por la malla al moverse 25 m o cada 10 min. Se
  ve en el **mapa** (un círculo con la inicial de cada uno) y en **Personas** («a 850 m al
  NE de ti, hace 5 min»). Las posiciones también viajan con «guardar y llevar»: la última
  posición de alguien perdido llega aunque ya no tenga batería.
- **SOS con posición:** el SOS lleva siempre la última posición GPS (si tiene menos de 15
  min), aunque no compartas ubicación. Quien lo recibe ve «Está a 1,2 km al N de ti» y un
  marcador rojo en el mapa.
- **Wi-Fi Aware (Android 8+ con hardware compatible), como Knit:** los móviles se
  descubren y se escriben directamente por Wi-Fi, sin router ni internet y con más alcance
  que el Bluetooth. Funciona a la vez que el Bluetooth y el LoRa: lo que entra por uno sale
  por todos. Hace falta tener el Wi-Fi encendido (no conectado a ninguna red). En iOS no
  está disponible. Código nativo en `WifiAwareMesh.kt`.

### Fase 1C: seguridad activa del grupo

- **Rutas directas** (como Meshtastic 2.6): cada móvil aprende por qué vecino le llega
  cada persona (10 min de validez). Los privados, las confirmaciones y las respuestas al
  pase de lista van solo por ese camino; si no hay ruta, o al reintentar, se inunda como
  siempre. Para poder enrutar sin abrir el sobre, el id de nodo del destinatario va a la
  vista (como el del remitente); nombres y contenido siguen cifrados.
- **Pase de lista:** «Pasar lista» pregunta a todo el grupo «¿estás bien?». Cada uno
  contesta «Estoy bien» o «Ayuda» y quien preguntó ve el recuento y quién falta por
  responder.
- **Aviso si no respondo** (como los comunicadores por satélite de montaña): eliges un
  plazo (30 min a 8 h). Avisa 10 minutos antes y, si no confirmas «Estoy bien», envía
  solo un SOS con tu última posición. Funciona aunque la app se cierre: al abrirla, si el
  plazo venció, el SOS sale enseguida.

### Fase 2: inteligencia preventiva — que no te pille la noche

Quedarse sin luz lejos del campamento es una de las causas más habituales de rescate en
montaña. Centinela calcula en el móvil, sin internet, a qué hora sale y se pone el sol y
**hasta qué hora se ve sin linterna** (fin del crepúsculo civil, sol a −6°). Usa el
algoritmo de la NOAA (`lib/core/sun.dart`): error de 1–2 minutos, comprobado con `astral`.
Sirve en cualquier latitud, incluidos el sol de medianoche y la noche polar.

Con el GPS y el campamento (o el coche) marcado, cruza la distancia, el tiempo andando y
la hora de oscuridad (`lib/core/daylight.dart`):

| Cuándo | Aviso |
|---|---|
| 45 min antes de la hora límite | ⚠ «Sal antes de las 17:30 hacia Campamento» (con km y rumbo) |
| Pasada la hora límite | 🔴 «No llegas con luz a Campamento: llegarías hacia las 19:05, de noche. Saca el frontal…» |
| Sin nada marcado, 1 h antes de la puesta | ℹ «Anochece a las 18:12», con cuánta luz queda |

- **Panel:** tarjeta **Luz** con la luz que queda, la hora a la que se pone el sol y la
  hora límite para salir.
- **Notificación y grupo:** los avisos y críticos salen como notificación y llegan al
  grupo por la malla, como el resto de alertas.
- **Límites honestos:** el tiempo andando es una estimación en línea recta con un factor
  de rodeo (4 km/h). No conoce el desnivel ni el camino real. Bajo un bosque cerrado o en
  un valle profundo oscurece antes de lo calculado.

**Ubicación del grupo en «guardar y llevar»:** de cada persona se guarda solo su última
posición (bandera «solo el último» en la cabecera), así que no llena el almacén y sigue
llegando la última posición de quien se ha perdido.

### Fase 3A: emergencias sin conexión

**¿A quién llamo aquí?** El Panel muestra el número de emergencia del país donde estás y un
botón «Llamar al 112» que abre el marcador con el número puesto (Centinela no llama por su
cuenta ni pide permiso de llamadas). Si el país tiene números por servicio, salen aparte
(Japón: 119 ambulancia y bomberos, 110 policía). Con peligro en el Panel, esta tarjeta sube
arriba del todo.

- **Sin internet:** las fronteras de 239 países y territorios (~250 KB) y los números
  (~25 KB) van dentro de la app. El módulo `emergency` mira el país con el GPS como mucho
  cada 10 min o cada 3 km y recuerda el último, así que al arrancar sin GPS ya muestra el
  de ayer («última posición»). En el mar, hasta 30 km de la costa vale el país más cercano;
  sin país conocido, el 112, que los móviles GSM aceptan en casi todo el mundo.
- **Datos:** `python3 tool/emergency/build_emergency.py`. Los números por servicio están
  en `tool/emergency/services.tsv` (de Wikipedia, se corrige a mano). El script los
  contrasta con libphonenumber, prefiere como principal un número que confirmen las dos
  fuentes y lista los dudosos; los revisados a mano van en `OVERRIDES`. Ceuta, Melilla,
  Gibraltar y Mónaco se reconocen bien (la frontera de un territorio pequeño se simplifica
  en proporción a su tamaño, y si dos se solapan gana el menor).

**¿Dónde está el hospital?** Los paquetes de zona llevan ahora hospitales, centros de salud,
farmacias, policía y bomberos. El Panel muestra el más cercano de cada tipo en línea recta
(«15,5 km al N») y el mapa los marca: cruz blanca sobre rojo (sanidad) o verde (farmacia),
círculo azul (policía) y ámbar (bomberos).

- **Fiabilidad antes que cantidad:** hospitales y centros de salud salen de los recintos
  de OpenStreetMap. Los lugares de Overture traen errores (su «hospital» incluye clínicas
  dentales y de fisioterapia, y había fichas de un hospital de Madrid en la sierra), así
  que se filtran por nombre y solo entran con confianza alta si no hay uno de OSM cerca.
  Mejor que falte uno a mandar a alguien con una urgencia a un sitio que no existe.
- **Para tenerlo:** volver a descargar el paquete de la zona (Mapa → Mapas de zona). Los
  del catálogo ya están regenerados (Cabo de Gata: 2 hospitales, 14 farmacias; Sierra de
  Guadarrama: 5 hospitales, 10 centros de salud, 103 farmacias, 12 de policía).
- **Límites:** distancia en línea recta, no por carretera. No sabe horarios ni guardias de
  farmacia. Bomberos: OSM y Overture tienen pocos parques fuera de las ciudades. Para
  llamar hace falta red de voz (de cualquier operador): sin ninguna, usa el SOS de la malla.

## Siguientes fases previstas

- **Fase 3B — vigía regional y alertas por la malla:** alertas oficiales CAP de MeteoAlarm y del servidor
  FOSS Public Alert (KDE, más de 100 países, con push por UnifiedPush) filtradas por tu zona,
  y terremotos de EMSC en tiempo real por WebSocket. El móvil con cobertura las reparte al
  grupo por Bluetooth, Wi-Fi Aware o LoRa.
- **Fase 3C — biblioteca sin conexión (en marcha):** hecho, las plantas silvestres. Falta el
  lector de archivos Kiwix (ZIM): Wikipedia médica, primeros auxilios, cultivo hidropónico y
  vertical, agua y manuales de supervivencia del ejército de EE. UU. (dominio público). Se podrán
  compartir entre móviles del grupo.
- **Fase 3D — IA en el móvil** que responde con la biblioteca.

- **Wi-Fi Aware en iPhone (iOS 26):** Apple exige emparejar cada par de dispositivos antes
  de conectar y un permiso especial de la cuenta de desarrollador; con Android aún da
  problemas. Se hará cuando sea viable.

## Siguientes módulos previstos

- `sonar`: detección de movimiento a 1–5 m por ultrasonidos (código nativo).
- `audio_watch`: clasificación de sonidos en el dispositivo (motores, pasos, perros).
- Notificaciones locales en iOS.
