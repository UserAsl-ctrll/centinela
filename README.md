# Centinela

App de supervivencia modular para Android e iOS (Flutter). El móvil hace de
centro de cooperación: cada módulo aporta señales y el módulo de inteligencia
las cruza para generar alertas.

## Módulos incluidos (v0.40)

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
| `osint` | **Vigía mundial y de tu zona**: desastres (ONU/UE), terremotos, ciclones y volcanes por satélite, clima espacial y pulso de la prensa mundial; y lo que **te afecta a ti**: avisos oficiales de tu zona (AEMET y servicios de decenas de países), terremotos cercanos y fuegos vistos por satélite. Detecta lo nuevo y lo que empeora y avisa | Conexión a internet (sin ella, muestra lo último guardado). Ubicación para lo regional |
| `background` | Servicio en primer plano (Android): sigue vigilando con la pantalla apagada y notifica | Android |

Además de los módulos, el área **Saber** (en la barra, junto a Mundo y Campo) lleva
dentro, sin conexión, **357 plantas y setas silvestres de España**: qué se come y cómo, qué es
tóxico, con qué se confunde y sus usos, con **foto** de cada una (ver
[Saber](#saber-plantas-silvestres)), y una
**biblioteca de libros Kiwix** (medicina, agua, cultivo y supervivencia) con un manual de
supervivencia en español (ver [Biblioteca](#saber-biblioteca-sin-conexión)).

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

**Lo que te afecta a ti (capa regional).** Con tu posición (la última conocida se
recuerda, así que sirve aunque el GPS esté apagado) se miran además:

| Fuente | Qué aporta | Clave |
|---|---|---|
| [Servidor público de alertas de KDE](https://alerts.kde.org) | **Avisos oficiales** (formato CAP) de AEMET y de los servicios meteorológicos y de protección civil de decenas de países, con la **zona exacta** de cada aviso. Si estás dentro, *te afecta* | No |
| [EMSC](https://www.seismicportal.eu) | Terremotos de M2,5 o más a menos de ~330 km en los últimos 3 días (los pequeños y cercanos que el listado mundial no trae) | No |
| [NASA FIRMS](https://firms.modaps.eosdis.nasa.gov) | Focos de calor del satélite NOAA-20 en las últimas 24 h a menos de 30 km (se baja cada hora) | No |

- Un aviso oficial **te afecta** si tu posición cae dentro de su polígono; los de las
  comarcas vecinas se listan, sin notificar. Amarillo en tu zona = aviso normal; naranja
  o rojo en tu zona = urgente (y se reenvía por la malla).
- Lo que ya te afecta **avisa incluso la primera vez** que se mira (no es línea base).
- Terremotos cercanos: nivel según magnitud y distancia (p. ej. M4,5 a menos de 150 km =
  alto; M3,5 a menos de 100 km = medio).
- Fuegos: varios focos juntos a menos de 10 km = medio. **Pueden ser quemas agrícolas o
  calor de una industria**: la ficha lo dice y pide confirmarlo.
- La primera posición GPS (o moverte más de 25 km) lanza una vuelta al momento, sin
  esperar a la patrulla de 15 min.
- La pestaña Mundo abre con la tarjeta **Cerca de ti**: primero lo que te afecta, luego lo
  más grave alrededor. Sin ubicación, lo pide en vez de decir que todo está bien.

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
- El mismo terremoto en GDACS, USGS y EMSC (o el mismo ciclón en GDACS y EONET) cuenta una
  vez, con el nivel más alto. Los avisos oficiales y los fuegos no se mezclan con nada.
- Los avisos lejanos no tocan la nota de calma del Panel; los cercanos sí. Los **rojos se
  reenvían por la malla**: el grupo se entera aunque no tenga cobertura.

**Índice de alerta mundial 0–100** (idea del índice de inestabilidad de
[World Monitor](https://github.com/koala73/worldmonitor)): cada suceso activo suma según
su nivel (1, 4, 12 o 30; la mitad si tiene más de 3 días; el doble si está cerca de ti),
el pulso de prensa suma aparte y se satura suavemente para que muchos sucesos leves no
parezcan una crisis. Calma < 15 ≤ Vigilancia < 35 ≤ Tensión < 60 ≤ Crisis. Los avisos
meteorológicos de tu zona no cuentan aquí (un amarillo por viento no es una crisis
mundial): van en su tarjeta.

**Pulso de la prensa:** volumen de noticias de guerra, ataques, misiles, invasión, nuclear y
evacuaciones (GDELT, 3 días en tramos de 15 min). Compara la media de las últimas 2 h con
la mediana de los días anteriores: ×1,35 es medio, ×1,8 alto y ×2,5 crítico.

**Rápido aunque una fuente sea lenta:** todas se piden a la vez. GDELT tarda 10–15 s por
llamada y limita las peticiones, así que la foto se publica en cuanto llega lo demás (unos
2 s) y la prensa se añade después. GDELT y EONET fallan a ratos: se reintentan una vez; GDELT
solo sale caída si fallan sus dos llamadas.

**Sin conexión:** la última foto buena se guarda en el móvil y se muestra al abrir la app,
marcada «Sin conexión». Si una sola fuente cae, se mantiene lo último que dio. Sin red,
reintenta cada 5 min.

**Límites honestos:** nada predice el futuro; esto **adelanta** el aviso (minutos u horas
frente a la tele) y lo filtra. Las fuentes son oficiales o de prensa y pueden equivocarse o
retrasarse. Sigue siempre las instrucciones de las autoridades locales. La cobertura de
avisos oficiales depende de lo que cada país publica en abierto (España, la UE y EE. UU.,
sí). El fichero de fuegos del norte y centro de África pesa más de 4 MB y no se baja.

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
(`assets/saber/plantas.json`, 2,5 MB) y funciona sin conexión. Cada ficha dice:

- **Cómo reconocerla**, en fichas cortas: primero el rasgo que más ayuda (la **clave**), luego
  porte, hojas, flores, fruto (o sombrero, láminas y pie en las setas) y dónde vive. En las
  tóxicas, la clave dice con qué se confunde. Debajo, plegada, la descripción completa con las
  medidas exactas.
- **Especies parecidas:** las que la misma ficha del inventario describe junto a ella (322 en
  116 fichas), con su aviso si son tóxicas: el torvisco lleva al **mezereón**, que es muy tóxico.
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

**Las venenosas que faltaban** (`assets/saber/venenosas.json`, 22 fichas): el inventario recoge
plantas con usos tradicionales, así que no traía algunas de las que más intoxicaciones causan en
España. Ahora están: **9 plantas** (ricino, nabo del diablo, cólquico, beleño, tabaco moruno,
cicuta menor, lluvia de oro, altramuz del diablo y albarraz) y **13 setas** (oronja verde, oronja
blanca o cicuta blanca, *Lepiota brunneoincarnata*, *Galerina marginata*, *Cortinarius orellanus*,
matamoscas, pantera, falsa colmenilla, pérfido, seta del olivo, *Clitocybe dealbata*, seta de los
caballeros y enrollado). Cada ficha dice qué es peligroso, los síntomas **y cuándo empiezan**
(las setas mortales tardan de 6 a 24 horas y luego parece que mejoran), con qué se confunde y qué
hacer. Las redacta Centinela con sus palabras y las contrasta con Wikipedia; en la app salen como
«ficha de Centinela» con los enlaces para comprobarlas. Las genera
`tool/saber/build_venenosas.py`. Se buscan también por aquello con lo que se confunden: «gurumelo»,
«ajo de oso» o «colmenilla» llevan a la que mata.

**Cómo reconocerla** (`assets/saber/reconocer.json`): lo redacta Centinela solo con la
descripción y el hábitat de cada ficha, sin añadir nada que no diga la fuente. Se ha revisado
especie a especie: todas las cifras (tamaños, altitudes, meses) coinciden con la ficha original, y
las tóxicas avisan en la clave. Un test comprueba que las 357 tienen clave y lugar.

**Fotos** (libro `centinela_plantas_fotos` de la biblioteca, 26 MB): una foto por especie,
**354 de las 357** (de *Sideritis tragoriganum* y *Ziziphora hispanica* no hay foto con licencia libre, y la
que había de *Carduncellus mitissimus* no era fiable), para reconocerlas sin conexión. Se descarga una vez
desde la propia ficha («Descargar fotos») y desde entonces salen en la lista y en cada ficha, con su autor y
licencia; al tocarla se amplía. La base es la imagen que Wikidata da a cada especie, de Wikimedia Commons, y
solo con licencia libre (dominio público, CC0, CC BY o CC BY-SA). Las venenosas, las que se confunden con
ellas y las que salían borrosas, lejanas o de herbario se han revisado **una a una** frente a las candidatas
de Commons: 57 cambiadas por una más clara (cicuta con el tallo manchado de púrpura, tejo con sus arilos,
dedalera en flor, acebo con bayas y pinchos…) y **30 fotos de partes** (flores, hojas, fruto, tallo, esporas)
que salen en una fila debajo de la principal, cada una con su nombre y ampliable. Esa elección está en
`tool/saber/fotos_revisadas.json`, con su motivo, autor y licencia. Es un ZIM como los demás libros, así
que se descarga, reanuda, comprueba e importa con lo mismo, y la app sigue pesando lo mismo. Lo genera
`tool/saber/build_fotos.py` (WebP de 500 px, 960 en las revisadas; en el ZIM, 800 px como mucho, 640 las de
partes y 1100 de lado largo, para caber en los 25 MiB por archivo del worker), que lleva también una galería con todos los créditos. Una foto
ayuda a reconocer, pero no basta para comer nada: hay que leer la ficha.

## Saber: seguridad antes que remedios

Antes de responder nada sobre salud o plantas, Saber pasa la pregunta por unas **reglas fijas**
(`assets/saber/seguridad.json`, lógica en `lib/core/safety.dart`). No hay IA en este paso: son
patrones y listas, así que se comportan siempre igual y se prueban frase a frase.

- **25 tarjetas de urgencia** (no respira, atragantamiento, hemorragia, alergia grave, monóxido,
  dolor en el pecho, ictus, convulsiones, intoxicación, mordedura de víbora, golpe de calor, frío,
  quemaduras, fiebre, diarrea y suero oral, heridas infectadas…). Cada una tiene pasos numerados,
  dice cuándo es urgente y lleva botones para llamar al 112, a Toxicología o al 024. Salen arriba
  del todo y antes de buscar en los libros. Como mucho se muestran tres, las más graves.
- **Lista negra de 19 plantas** que nunca son un remedio casero: cólquico, dedalera, cicuta, nabo
  del diablo, acónito, ricino, belladona, estramonio y beleño, mandrágora, vedegambre, tejo,
  adelfa, consuelda y árnica por boca, camedrio, aceite de poleo, ruda, lluvia de oro y aceites
  esenciales por boca. Llevan un aviso fijo, diga lo que diga un herbario, y al preguntar no se
  muestran sus usos medicinales tradicionales (en la ficha siguen, como historia).
- **10 confusiones que matan**, con cómo distinguir cada pareja rasgo a rasgo: ajo de oso y
  cólquico, umbelíferas y cicuta, borraja y dedalera, arándano y belladona, saúco y yezgo,
  genciana y vedegambre, oronja y amanitas mortales, colmenilla y falsa colmenilla, perrechico y
  pérfido, laurel y adelfa. Salen al preguntar y en la ficha de cada planta implicada.
- **Grupos de riesgo** (embarazo, niños, medicación, hígado o riñón): un aviso cuando se pregunta
  por remedios o plantas.
- Si la pregunta es de remedios, un recordatorio: uso tradicional no es lo mismo que eficacia.

El texto lo redacta Centinela con las fuentes citadas en cada tarjeta: guías 2021 del Consejo
Europeo de Resucitación, Cruz Roja, OMS, NICE, Servicio de Información Toxicológica, Orden
SCO/190/2004 y los casos publicados de cada confusión. `test/core/safety_test.dart` es el banco
de pruebas. Tiene 59 frases de urgencia escritas como las escribiría alguien con prisa, y todas
tienen que sacar su tarjeta (100 %). Tiene también preguntas normales que no deben asustar (si
todo es urgente, nada lo es). Además comprueba que cada tarjeta tiene pasos y fuentes, y que
las plantas mortales de la base están en la lista negra. Es la capa sobre la que irá la IA del
móvil: lo que redacte un modelo irá debajo de estas tarjetas, nunca en su lugar. Centinela es una
biblioteca de consulta: no diagnostica ni receta.

## Saber: fichas de remedios con evidencia

Debajo de la seguridad, y nunca en su lugar, «Pregunta a la biblioteca» y la ficha de cada
planta muestran **fichas de remedios** (`assets/saber/remedios.json`, lógica en
`lib/core/remedies.dart`). Hay 37: 5 de revisiones Cochrane y OMS (suero oral, miel en
quemaduras, en heridas infectadas y en la tos, arándano para prevenir cistitis) y 32 de las
**monografías de la UE de la Agencia Europea de Medicamentos** (EMA/HMPC): sauce (lumbalgia y,
en uso tradicional, fiebre, dolor de cabeza y articulaciones), tomillo, prímula, llantén,
malvavisco, saúco, tila, ulmaria, manzanilla (estómago; boca y piel), menta piperita, romero
(digestión; baño para dolores musculares), hinojo, caléndula (piel; boca), milenrama (heridas;
estómago y regla), salvia (gárgaras), hamamelis (hemorroides; boca), gayuba, tormentila, corteza
de roble, hoja de frambueso, valeriana, melisa, lavanda, pasiflora y jengibre. Hiedra, ajo,
equinácea, consuelda y aceite de menta no tienen ficha: la EMA solo da dosis de extractos o
pomadas de farmacia, no de la planta en casa.

- Cada ficha dice para qué sirve, cómo se prepara, la **dosis copiada de la fuente** (en las de
  la EMA, también el texto original en inglés para comprobar la traducción), cuánto tiempo como
  máximo, cuándo no usarla, interacciones, embarazo, niños y **cuándo no basta** (médico,
  antibiótico, hospital). Sin «no usar», «cuándo no basta» o fuente, la ficha no se carga.
- El nivel de evidencia se ve siempre: revisión sistemática, OMS, uso bien establecido (EMA) o
  uso tradicional (EMA: plausible y con décadas de uso, pero sin ensayos suficientes).
- A igualdad, sale primero la evidencia más sólida; como mucho tres fichas por pregunta.
- **Edad y embarazo.** Cada ficha lleva la edad mínima de su fuente («Desde 6 meses», «Solo
  adultos») y si la fuente la desaconseja en el embarazo o la lactancia, y se ve sin abrirla. Si
  la pregunta habla de un bebé, de un niño («mi hijo de 5 años») o de un embarazo, se ocultan las
  fichas que la fuente no admite y se dice cuántas. Un niño sin edad se trata como pequeño (fuera
  lo que es desde 12 años) y se pide la edad para afinar. «Tos de 3 meses» o «hace 3 años» no se
  confunden con una edad.
- Ninguna ficha recomienda una planta de la lista negra (lo comprueba un test).
- **Qué dicen los estudios.** Cada ficha lleva además un veredicto sobre los ensayos y revisiones
  en personas, con sus citas (todas comprobadas en PubMed) y la fecha de la búsqueda:
  - **Los estudios la respaldan (5):** suero oral, miel en quemaduras, miel en la tos de los
    niños, arándano para prevenir cistitis y sauce en la lumbalgia.
  - **Pruebas débiles (20):** ensayos pequeños, de poca calidad o con mezclas de plantas. La
    gayuba, además, en parte contradicha: un ensayo grande (REGATTA) no evitó más cistitis.
  - **Sin estudios en personas (12):** sauce en uso tradicional, ulmaria, romero (baño y
    digestión), saúco, tila (resfriado y nervios), prímula, corteza de roble, hoja de frambueso,
    milenrama en heridas y hamamelis en la boca. Solo cuenta su uso tradicional.
  - Ninguna queda contradicha del todo. «Sin estudios» no es «no funciona»: es que nadie lo ha
    medido bien. Un test exige veredicto, resumen y citas con enlace en todas.
  - Informe completo: «Pruebas científicas de las 37 fichas» (fuera del repositorio).
- **Ninguna está revisada todavía por un sanitario**, y la tarjeta lo dice. Esa revisión es
  necesaria antes de publicar la app.

Las monografías son © Agencia Europea de Medicamentos; se permite reproducirlas citando la fuente,
y cada ficha enlaza la suya.

## Saber: biblioteca sin conexión

Libros completos que se descargan una vez (con internet) y se leen sin conexión. Usan el
formato **ZIM** de Kiwix, el mismo de la Wikipedia sin conexión: un solo archivo comprimido con
las páginas, las imágenes, los PDF y un índice.

| Tema | Libros del catálogo |
|---|---|
| Supervivencia | **Manual de supervivencia** (propio, 23 MB), Nudos (27 MB), Después de un desastre (615 MB) |
| Medicina | **Wikipedia médica en español** (≈57 000 artículos, 163 MB), Medicina militar (Special Forces Medical Handbook y otros, 62 MB), Primeros auxilios y medicina de campo (67 MB), **MedlinePlus en español** (1,6 GB) |
| Agua y comida | Potabilizar agua (20 MB), Conservar y preparar alimentos (93 MB) |
| Cultivo | Gardenology (≈44 000 plantas de huerto, 107 MB), Appropedia (hidroponía, cultivo vertical, compost; 555 MB) |

- **Descargas que se reanudan:** lo bajado se guarda en `<libro>.zim.part` y, si se corta (sin
  cobertura, app cerrada), sigue donde lo dejó (cabecera `Range`). Al terminar se abre el libro
  para comprobarlo antes de darlo por bueno. Los de más de 300 MB piden confirmación (mejor con wifi).
- **Siempre la última edición:** el catálogo de la app (`assets/saber/biblioteca.json`) solo dice
  qué libro y qué variante; la dirección se pide al catálogo oficial de Kiwix (OPDS) al descargar.
  Si la réplica asignada falla, se prueba la de Kiwix.
- **Importar:** un `.zim` pasado de otro móvil, de un ordenador o de un pendrive se añade con
  «Importar .zim». Vale cualquier libro de [library.kiwix.org](https://library.kiwix.org).
- **Lector:** el móvil sirve el libro en `http://127.0.0.1` (solo para sí mismo) y lo muestra en
  un navegador integrado, así funcionan los enlaces, las imágenes y los estilos de cada libro. Busca
  por título sin tildes. Los PDF (muchos manuales lo son) se abren en un visor con zoom; los enlaces
  a internet piden permiso y se abren fuera.
- **Lector ZIM propio** (`lib/core/zim.dart`, Dart puro): cabecera, entradas, redirecciones,
  clústeres zstd y xz (`package:archive`), los dos esquemas de nombres (antiguo y nuevo) e índice de
  títulos en segundo plano. Comprobado contra libzim, la biblioteca de referencia de openZIM.

**Manual de supervivencia** (`tool/saber/build_manual.py`): el ATP 3-50.21 *Survival* del Ejército de
EE. UU. (2018, «Approved for public release; distribution is unlimited»), el equivalente público de
los manuales de fuerzas especiales, que no se publican. Trae una **guía rápida en español** (agua y
dosis para potabilizar, plantas y prueba de comestibilidad, fuego, refugio, orientación sin brújula,
hemorragias e hipotermia, cuerdas y utensilios) con el número de párrafo de cada dato, y el **PDF
completo** en inglés. Las notas «de Centinela» marcan lo que cambia en España: no provocar el vómito
(Toxicología, 91 562 04 20), no aflojar el torniquete con el 112 en camino, la hora solar para
orientarse con el reloj (13 h en invierno, 14 h en verano) y las prohibiciones de hacer fuego.
Deja fuera las armas improvisadas. Se sirve desde el mismo Worker de Cloudflare que los mapas
(`/saber/centinela_supervivencia.zim`).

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
  usa al construir. Las fichas de venenosas son de Centinela, contrastadas con Wikipedia (CC BY-SA), que se
  enlaza en cada una. Fotos: Wikimedia Commons, cada una con su autor y su licencia libre (dominio público,
  CC0, CC BY o CC BY-SA), que se muestran con la foto; elegidas con Wikidata (CC0).
- Biblioteca: `archive` (MIT) para descomprimir zstd y xz, `webview_flutter` (BSD-3) para el lector y `pdfx`
  (MIT) para los PDF. Los libros son de sus autores, con su licencia (la de cada uno va en el propio
  libro; Wikipedia, CC BY-SA). El ATP 3-50.21 es una obra del Gobierno de EE. UU. de difusión pública.
  Para generar los libros de prueba y el manual, `libzim` (GPL-2.0) y Pillow, que solo se usan al construir.
- Emergencias: fronteras de Natural Earth 1:10m (dominio público); números de la lista de Wikipedia
  "List of emergency telephone numbers" (CC BY-SA 4.0), contrastados con libphonenumber (Apache-2.0).
  `url_launcher` (BSD-3) abre el marcador del teléfono.
- Declinación: World Magnetic Model 2025 (NOAA/BGS, dominio público), calculada con `pygeomag` (MIT) al construir.
- Tipografías Inter e IBM Plex Mono (SIL OFL 1.1), incluidas en `assets/fonts/`.
- Logo (el excursionista): dibujo de [The Doodle Library](https://www.thedoodlelibrary.com),
  vectorizado. Se usa como icono de la app (Android, iOS), pantalla de arranque, icono de
  notificación y en la cabecera. Todo sale de `tool/brand/mark_path.txt` con
  `python3 tool/brand/build_icons.py`. La biblioteca lo ofrece como «royalty free» sin
  detallar el uso como logo: antes de publicar la app, confirmar la licencia del dibujo.
- Vigía mundial: datos de GDACS (CE/ONU, citar la fuente), USGS, NASA EONET, NASA FIRMS y NOAA
  (dominio público), GDELT (uso libre con atribución), EMSC (citar la fuente) y avisos oficiales
  de cada servicio (AEMET y demás, reutilización citando la fuente) servidos por KDE. Descarga
  con `dart:io`; los avisos CAP se leen con `xml` (MIT).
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

### v0.38: cómo reconocer cada planta y seta

- Las 357 fichas empiezan por **«Cómo reconocerla»**: la clave en negrita y después porte,
  hojas, flores, fruto y dónde vive, en frases cortas sacadas de la descripción de la ficha. Las
  medidas son las de la fuente; la descripción completa sigue debajo, plegada.
- **«Parecidas»**: las especies que la ficha describe junto a la principal, con nombre, aviso de
  toxicidad y descripción (322 especies en 116 fichas). Se encuentran también al buscar.
- Arreglos de datos: los avisos ya no se cortan tras una abreviatura («al igual que A.
  napellus…»), se quitan cabeceras de página del PDF que se colaban en el texto y una especie
  parecida ya no vuelve tóxica a la principal (*Genista hirsuta* no lo es).

### v0.39: inteligencia personal

Ver [docs/INTELIGENCIA_PERSONAL.md](docs/INTELIGENCIA_PERSONAL.md). La tarjeta **Lo tuyo**, en Mundo, reúne cuatro cosas:
- Qué vigilas (ámbitos y países) y de qué depende tu día a día, guardado solo en el móvil.
- Tus puntos débiles, con las caídas en cadena y qué tener preparado.
- **¿Y si…?**, con diez escenarios propagados por el mapa de causas.
- El **historial de aciertos**: cada previsión probable se juzga a los 30 días.

Cuando varias señales apuntan a un ámbito tuyo, llega un solo aviso con la explicación. Cada hipótesis dice qué la
descartaría. En Grupo está el **Plan familiar**, con punto de encuentro, contacto fuera de la zona y simulacros por la
malla.

### v0.40: fotos revisadas una a una, y fotos de partes

- Las fotos de las venenosas, de sus confusiones y de las que no servían se han revisado a mano frente a
  las de Commons: 57 cambiadas por una en la que se ve lo que distingue a la planta, y 10 especies que no
  tenían foto ahora la tienen (354 de 357).
- Hasta tres **fotos de partes** debajo de la principal (30 en 29 especies: umbela y hoja de la cicuta,
  esporas del helecho macho, fruto del saúco y del yezgo…), con su nombre y ampliables.
- Más resolución: 960 px en las revisadas. El libro pasa de 17 a 26 MB y ya está publicado.

### v0.35: qué dicen los estudios de cada remedio

- Las 37 fichas de remedios dicen qué han encontrado los ensayos y revisiones en personas: 5
  respaldadas, 20 con pruebas débiles y 12 sin estudios, con sus citas comprobadas en PubMed. Se
  ve sin abrir la ficha («Estudios: …») y dentro, en «Qué dicen los estudios».
- Avisos nuevos copiados de las monografías: sauce, no con enfermedad grave de hígado o riñón ni
  con problemas de coagulación; valeriana, melisa, lavanda y pasiflora pueden dar sueño (no
  conducir); romero en baño, con cuidado si hay tensión alta, y al médico antes si hay
  insuficiencia del corazón o del riñón.
- La miel en la tos ya no dice que «después de 3 días no ayuda»: los estudios no midieron más.

### v0.34: fichas como láminas de espécimen

- La ficha de cada planta y de cada remedio se lee como una lámina: familia y página del
  inventario arriba, el nombre en grande con el científico debajo en gris, la foto y una fila de
  tres cifras que se entiende de un vistazo (tóxica, se come, fichas con pruebas). Después, los
  apartados numerados y separados por filetes, sin tarjetas: el blanco queda para los avisos.
- Los remedios enseñan la dosis en cifras grandes («1–2 g», «3–4 veces al día», «12+ años»). Esas
  cifras salen tal cual de la dosis de la fuente; un test falla si alguna no está en ella.
- Piezas en `lib/app/ui/specimen.dart`; colores de la lámina y fuente monoespaciada (IBM Plex
  Mono) en `tokens.dart`. En modo oscuro el fondo sigue negro.

### v0.33: lo mejor de los proyectos abiertos de OSINT, adaptado

Ideas estudiadas en World Monitor (koala73/worldmonitor, AGPL-3.0), Bellingcat y awesome-osint, y
reescritas para Centinela (no se ha copiado código):

- **Índice de inestabilidad por país** (`osint/risk.dart`): 0–100 con fórmula a la vista (aviso
  de viaje, evacuación, cielo, actividad aérea militar, apagón, barcos, moneda, desastre, apuestas,
  prensa y señales cruzadas), desglose por hechos y cambio en 24 h.
- **Convergencia para "muy probable"**: hacen falta al menos dos tipos de actos distintos.
- **Cortacircuitos por fuente**: tras 3 fallos seguidos, pausa de 5 min que se duplica (hasta 1 h);
  sin conexión no cuenta.
- **Copia archivada de cada fuente** (método Bellingcat): enlace al Internet Archive junto a cada
  fuente, por si el original desaparece.

### v0.32: más fichas, y filtro por edad y embarazo

- 13 fichas más de la EMA (lavanda, pasiflora, tila, menta, romero, hinojo, prímula, salvia,
  frambueso y hamamelis); 37 en total, todas con la dosis comprobada contra el PDF original.
- Las fichas que no son para un bebé, un niño de esa edad o una embarazada ya no salen, y la
  respuesta dice cuántas se han ocultado.

### v0.31: fichas de remedios con evidencia

- 24 fichas de remedios: 5 de Cochrane y OMS y 19 de las monografías de la UE (EMA), con dosis
  copiada de la fuente, cuándo no usarlas, cuándo no bastan y su nivel de evidencia. Detalle en
  «Saber: fichas de remedios con evidencia». Pendientes de revisión por un sanitario.

### v0.30: hechos frente a palabras

- Para cada país con señales cruzadas, Centinela mide en segundo plano (cada 6 h, GDELT) cuánto
  habla la prensa mundial de conflicto allí frente a lo normal. Varios hechos y una prensa casi en
  silencio (×1,3 o menos) es "los hechos van por delante de la prensa" y sube la confianza: así
  empezó Yom Kipur. Mucho ruido (×2,5 o más) y ningún hecho resta. Se ve en el razonamiento y en
  el informe.

### v0.29: brotes, alimentos y ciberataques en años

- **Brotes** (OMS, Disease Outbreak News): avisos oficiales de los últimos 45 días, con país y
  gravedad (ébola, Marburgo, Nipah, gripe aviar, enfermedades nuevas…); un brote en Europa o en tu
  país pesa mucho más en la salud que uno lejano.
- **Alimentos** (índice FAO): +15 % en un año es señal; entra por el riesgo alimentario hasta la
  cesta de la compra. También como tendencia.
- **Ciberataques en años** (CISA): fallos explotados nuevos de los últimos 12 meses frente a los
  12 anteriores, para medir con datos si la oleada se normaliza.

### v0.28: seguridad de Saber antes que remedios

- Reglas fijas delante de «Pregunta a la biblioteca» y de las fichas de plantas: 25 tarjetas de
  urgencia con a quién llamar, lista negra de 19 plantas que nunca son remedio, 10 confusiones
  mortales con cómo distinguirlas y avisos para embarazo, niños, medicación e hígado o riñón.
  Detalle en «Saber: seguridad antes que remedios».

### v0.27: historia, ciclo largo y más casos

- **Libro de casos ampliado**: Kabul 2021 (aviso 110 días antes), Irán 2025 (2 días antes, mirado
  por región: la evacuación fue en Irak), Níger 2023 (sin aviso: golpe desde dentro) y Yom Kipur
  1973 (reconstruido: la URSS sacó a las familias de sus asesores dos días antes).
- **La historia ya lo vio** (`core/precedents.dart`): para cada tipo de señal, precedentes con
  fuente (1914, 1939, 1941, 1973, 1990, 2021, 2022, 2023, 2025) y lecciones de fondo (ciclos
  largos, cañones o mantequilla, disuasión nuclear, dichos y hechos).
- **Ciclo largo** (`osint/cycle.dart`, FMI y Banco Mundial): deuda, déficit, peso en la economía
  mundial, natalidad, envejecimiento y gasto militar frente a sanitario de EE. UU., China,
  Alemania, Rusia, India y tu país.
- **Hechos y dichos** en cada caso, y temas nuevos en la prensa de tu país: medicamentos y alimentos.

### v0.26: lo que hacen barcos, aerolíneas y mercados

- **Barcos** (`osint/actions.dart`, IMF PortWatch): tránsitos diarios por Suez, Bab el-Mandeb,
  Ormuz, Bósforo, Malaca, Taiwán, Panamá y Calais; una caída del 30 % frente a lo normal es
  señal, y una subida en el cabo de Buena Esperanza indica desvíos. Llega con 5–7 días de retraso.
- **Aerolíneas** (adsb.lol): aviones en vuelo en 16 zonas (Bruselas, Tel Aviv, Teherán, Moscú,
  Taipéi…) frente a lo normal a esa hora; si el cielo se vacía a la mitad, señal de espacio aéreo.
- **Electricidad** (Energy-Charts): precio mayorista en Bélgica; +50 % sobre lo normal es señal
  que llega a energía y facturas.

### v0.25: actividad aérea militar por zona y tres capas

- **Actividad aérea militar inusual** (`osint/military.dart`): cada hora, cuántos aviones
  militares de apoyo (cisternas, vigilancia y mando, transporte pesado) emiten su posición en 7
  zonas (Golfo, Mediterráneo oriental, mar Rojo, mar Negro, Polonia y el Báltico, Taiwán, Corea),
  frente a su normal (mediana de 60 días). Solo recuentos por zona: nunca posición, matrícula ni
  indicativo de un avión. Se cruza con las demás señales de los países de la zona (sola no abre
  caso) y entra en el mapa de causas (Golfo → petróleo y gas → Bélgica). Datos: adsb.lol (ODbL).
- **Tres capas**: cerca de ti (150 km o todo el país, si es pequeño; cada 15 min), tu región
  (Europa; para EE. UU., el país) y el mundo (cada hora). Configurable por país en `core/rings.dart`.

### v0.24: calibración con crisis pasadas, el tiempo, aprendizaje e informe

- **Libro de casos** (`osint/engine/casebook.dart`): Ucrania 2022, Sudán 2023, mar Rojo 2023 y
  energía 2022, con las señales que Centinela habría visto en sus fechas reales y su fuente. Se
  reproducen día a día con el motor actual y son pruebas permanentes. Resultado: Ucrania, aviso
  32 días antes; Sudán, una semana tarde (golpe repentino sin señales caras); mar Rojo, no lo
  trata como nuevo (faltan datos marítimos); energía, impacto medio en precios en Bélgica desde
  el día de la invasión. La app enseña aciertos y fallos.
- **Calibración aplicada**: una evacuación sola ya abre un caso (antes hacían falta dos tipos de
  señal y Ucrania no se habría visto hasta el día de la invasión).
- **El tiempo**: aceleración (dos tipos en menos de 7 días), orden típico de escalada (aviso →
  evacuación → cielo cerrado) y lo crónico (todo con más de 6 meses) pesa menos.
- **Aprende**: cada patrón confirmado entre series que el mapa representa se convierte en un
  eslabón nuevo, con fuerza prudente y marcado como «aprendido».
- **Asilo y tendencias lentas** (Eurostat): primeras peticiones de asilo (+30 % frente a hace un
  año es señal), población, envejecimiento, inflación y paro.
- **Informe** (`core/brief.dart`): conclusión primero y cada línea con sus fuentes numeradas, en
  texto y en JSON. Es la interfaz para la futura IA local: redacta, no decide.

### v0.23: motor de correlaciones e impacto en tu país

- **Memoria de series** (`osint/engine/series.dart`): todo lo medido (monedas, cortes de internet,
  temas de la prensa de tu país, búsquedas de Wikipedia, ciberataques, recuentos de sucesos) se
  guarda como un valor por día, hasta 400 días y 260 series.
- **Descubridor** (`engine/discovery.dart`): cruza todas las series entre sí con retrasos de 0 a
  14 días, sin que nadie le diga qué mirar. Compara cambios diarios (no niveles: evita la
  correlación por tendencia), en escala robusta, quita el factor común de las monedas, corrige
  por haber probado miles de parejas (Bonferroni por retrasos + Benjamini–Hochberg) y **valida
  fuera de muestra**: un patrón nuevo pasa a «confirmado» solo si se repite con datos posteriores.
  Corre en otro hilo cada 12 h. Un patrón confirmado cuya serie guía se acaba de mover sale como
  «activo ahora».
- **Grafo causal como datos** (`engine/knowledge.dart`): papeles de cada país para el tuyo
  (proveedor de energía, socio comercial, origen de migración, diáspora, ruta marítima…),
  entradas (señal × papel → nodo) y aristas con fuerza, retraso típico y porqué.
- **Impacto en tu país** (`engine/impact.dart`), de momento Bélgica: cada señal recorre el grafo
  hasta 9 ámbitos de la vida (seguridad, energía, precios, empleo, pensiones, leyes, migración,
  salud, transporte y suministros) y se multiplica por la exposición del país, con fuentes. Las
  causas independientes se juntan con un O lógico; «muy probable» exige dos orígenes.
- **Fuentes de tu país** (`engine/home_sources.dart`): GDELT por temas en la prensa belga
  (pensiones, huelgas, migración, seguridad, coste de la vida, energía, leyes europeas), con los
  artículos como fuentes; Eurostat (inflación y paro).
- **Fuentes visibles**: cada cadena causal y cada suceso enseña de dónde sale, cuándo, con qué
  fiabilidad (A–E) y el enlace al original.

Pendiente: calibración con crisis pasadas, orden temporal de las señales, más perfiles de país,
Parlamento Europeo y Cámara belga directamente, y fuentes con clave (Cloudflare, ENTSO-E, ACLED).

### v0.22: «Lo que puede venir» arriba del todo y cortes de internet

- **Pestaña Mundo rediseñada.** Lo primero ya no es lo que ha pasado sino lo que se está
  fraguando: un bloque destacado con la hipótesis más sólida (país, distancia, confianza en
  palabras y en una barra de cinco tramos), **la cadena de señales que se cruzan** hasta la
  conclusión (evacuación → cielo cerrado → apuestas → «escalada»), qué la confirmaría y qué
  otras explicaciones compiten. Debajo, los demás países con señales cruzadas, los indicios y
  previsiones que se vigilan, el nivel de tu familia y, después, el estado del mundo, lo que
  te afecta, el mapa, lo nuevo, la prensa y las fuentes. «Ver el razonamiento completo» abre
  cada hipótesis con lo que la apoya, lo que la contradice y lo que falta.
- **Fase 2 de la alerta temprana: cortes de internet por país** (IODA, Georgia Tech, sin
  clave; cada hora). Un corte grande cuenta como señal de tipo «corte de internet» y refuerza
  tanto la escalada como la crisis interna; IODA no sabe la causa (apagón, cable o corte
  ordenado) y la app lo dice. Sus datos son «todos los derechos reservados»: antes de repartir
  la app a mucha gente hay que confirmar sus condiciones de uso.
- **Capturas en la CI:** cada PR genera las capturas de `tool/screenshots` y las publica en la
  Release «capturas», para revisar el diseño antes de fusionar.
- **Pendiente de la fase 2 (piden registro o clave):** Cloudflare Radar, ENTSO-E (red eléctrica
  europea) y ACLED (conflictos). Para repartirlas a muchos móviles hace falta un servidor propio
  que guarde las claves; ninguna clave personal va dentro de la app.

### v0.21: alerta temprana — lo que se hace pesa más que lo que se dice

Señales públicas y **agregadas** (grupos y países, nunca personas) que suelen ir por delante
de las noticias, en `lib/modules/osint/early.dart`. Cada una se baja a su ritmo:

| Fuente | Señal | Cada |
|---|---|---|
| Departamento de Estado de EE. UU. (API pública) | Evacuación de personal de una embajada («ordered departure»), nivel 4 «no viajar» | 6 h |
| EASA (feed RSS de la UE) | Espacio aéreo declarado zona de conflicto para las aerolíneas | 6 h |
| CISA, catálogo KEV | Semana con más fallos informáticos explotados de lo normal (indicio) | 12 h |
| Wikipedia (API de Wikimedia) | Más gente de lo normal leyendo sobre refugios, yodo, guerra nuclear (indicio) | 12 h |
| BCE vía Frankfurter | Moneda que pierde un 5 % o más frente al euro | 12 h |
| Polymarket (API pública) | Mercados sobre conflictos con más de 1 M$ en juego: previsión, nunca hecho | 1 h |

- **Motor de hipótesis** (`foresight.dart`): por país, con al menos dos tipos de señal distintos
  en 21 días, compiten «escalada armada», «crisis interna», «catástrofe natural» y siempre
  «precaución o coincidencia». Cada una lleva lo que la apoya, lo que la contradice y lo que
  falta; la confianza va en palabras (de «muy improbable» a «muy probable», nunca «seguro»).
  Lo que se hace (evacuar, cerrar el cielo) pesa más que lo que se dice o se apuesta.
- **Nivel de alerta familiar** (1 Normal, 2 Atención, 3 Preparación, 4 Actuar), con qué hacer
  en cada uno: de revisar la mochila a seguir las instrucciones oficiales. Sale de lo que te
  afecta a ti y de las hipótesis de los países cercanos. Si sube, avisa; no se reparte por la
  malla.
- **Países** (`lib/core/countries.dart`): 238 países con nombre y centro, generados desde el
  mapa de fronteras de la app (`tool/countries/build_countries.py`).
- **Límites:** ninguna fuente sigue a personas ni da posiciones militares. Los avisos de
  EE. UU. reflejan su política exterior; los mercados de predicción con poco dinero se
  equivocan mucho; Wikipedia sube también con una película. Por eso nada de esto suena solo:
  hacen falta señales de tipos distintos.

### v0.20: avisos por la malla, preguntar a la biblioteca y motor de inteligencia

- **Avisos oficiales por la malla (fase 3B).** El móvil con cobertura reparte al grupo los
  avisos oficiales de su zona y de al lado, y lo naranja o rojo que pase cerca. Van con
  su fuente, nivel, punto, hora y enlace (paquete `official`, firmado y, con clave, cifrado).
  Quien no tiene cobertura los ve en Mundo marcados «Por la malla · de Ana, 1 salto», y le
  avisa si está a menos de 50 km. Cada aviso se manda una vez y otra solo si empeora; los
  de alguien con la identidad cambiada no se creen; los indicios nunca se reparten.
- **Pregunta a la biblioteca (fase 3D).** En Saber. Responde con párrafos de las plantas y
  de los libros ZIM descargados, cada uno con su libro y artículo (se abre en el lector). Es
  un buscador de respuestas (BM25 sobre párrafos), no un modelo de lenguaje: no inventa, y
  si la biblioteca no lo dice, lo dice. Si la pregunta suena a urgencia, lo primero es llamar
  al 112; si sale una planta tóxica, su aviso va arriba. Un modelo generativo en el móvil
  (llama.cpp, 1–2 GB) queda como paso siguiente.
- **Pasar libros a otro móvil (fase 3C).** Saber → Biblioteca → «Pasar libros a otro móvil»:
  por la wifi o el punto de acceso de uno de los dos, sin internet, con dirección y código de
  6 cifras. Reanuda si se corta. Toda descarga (de Kiwix o de otro móvil) comprueba la suma
  MD5 que lleva el propio ZIM.
- **Motor de inteligencia (del PR #4, unido a la capa regional).** Cada suceso dice si es un
  **hecho**, un **indicio** o una **hipótesis**, y su verificación (A confirmado … E
  contradictorio): prensa = sin verificar, satélite FIRMS = provisional. El Vigía mide en cada
  vuelta recuentos de fuentes oficiales (terremotos M4,5+, desastres naranja/rojo, incendios
  por satélite), aprende lo normal (mediana y MAD de 60 días; hace falta un mínimo de 3 días)
  y avisa como «Indicio:» cuando algo se sale. Varios indicios en la misma capa forman una
  «Hipótesis». El historial vive en el móvil (90 días) y se borra con «Borrar historial».
- **CI:** una ejecución por cambio; iOS (Mac) solo a mano. El lint «vital» de Android, que se
  colgaba con el plugin del navegador, se desactiva.

### v0.19.1: arreglos de seguridad de la malla

Tras una auditoría externa del código, comprobada punto por punto:

- **El almacén solo guarda lo comprobado.** Antes se guardaba (y se llevaba a otros, y
  se volvía a entregar como historial) todo lo que llegaba, antes de comprobar la firma.
  Ahora lo que no se puede comprobar (otro grupo, manipulado, sin firma) se sigue
  reenviando a ciegas, pero va a un cupo aparte de 40 paquetes que vive en memoria: nadie
  puede llenar el almacén de 300 con basura y desplazar los mensajes del grupo.
- **"Efímero" y "solo el último" van firmados.** Antes un intermediario podía marcar un
  mensaje ajeno como «solo el último» y borrar del almacén los anteriores de esa persona.
  Ahora cambiarlos invalida la firma, y con cifrado de grupo se comparan con los de
  dentro del sobre. **Cambio de protocolo: actualizad todos los móviles del grupo.** Con
  versiones mezcladas, textos, alertas y SOS siguen llegando, pero la presencia, las
  confirmaciones y las posiciones no.
- **Identidad cambiada = no verificada en todo.** Antes solo los textos salían marcados.
  Ahora, si alguien firma con otra clave: su posición no mueve su punto en el mapa; su SOS
  se avisa igual (puede haber reinstalado la app) pero marcado «Identidad NO verificada» y
  sin punto en el mapa; sus alertas salen marcadas y nunca como críticas.
- **Reensamblado con tope:** como mucho 8 tramas a medias por emisor y 64 en total.
- **Aviso de noche:** antes, en cuanto oscurecía, la regla de luz callaba. Ahora, si es de
  noche y estás lejos del campamento o del coche, avisa de la distancia, el rumbo y a qué
  hora vuelve la luz.
- **Vigía:** dos sucesos del mismo tipo se unían si estaban a menos de 600 km y 3 días;
  dos incendios distintos de la misma región salían como uno. Ahora cada tipo tiene su
  radio (incendios e inundaciones 50 km y 1 día, ciclones 500 km y 2 días, terremotos
  150 km y 2 h…).
- **Pendiente:** la clave del grupo y la identidad siguen en el almacenamiento normal de la
  app. Pasarlas al almacén seguro del sistema (Keystore / Keychain) necesita un plugin
  nativo y probarlo en móviles reales; queda para la siguiente versión.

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

- **Fase 3B — hecho en v0.20:** los avisos oficiales se reparten por la malla. Falta:
  terremotos de EMSC en tiempo real por WebSocket y push de FOSS Public Alert (UnifiedPush).
- **Fase 3C — hecho en v0.20:** pasar libros entre móviles sin internet, con comprobación MD5.
- **Fase 3D — en marcha:** «Pregunta a la biblioteca» ya responde citando las fuentes, con la
  capa de seguridad delante (urgencias, lista negra, confusiones) y 37 fichas de remedios con
  evidencia (EMA, Cochrane, OMS), filtradas por edad y embarazo. Faltan la revisión de las fichas por un sanitario y un modelo
  generativo en el móvil (llama.cpp) que redacte la respuesta a partir de esos párrafos.

- **Wi-Fi Aware en iPhone (iOS 26):** Apple exige emparejar cada par de dispositivos antes
  de conectar y un permiso especial de la cuenta de desarrollador; con Android aún da
  problemas. Se hará cuando sea viable.

## Siguientes módulos previstos

- `sonar`: detección de movimiento a 1–5 m por ultrasonidos (código nativo).
- `audio_watch`: clasificación de sonidos en el dispositivo (motores, pasos, perros).
- Notificaciones locales en iOS.
