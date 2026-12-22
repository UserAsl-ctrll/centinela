# Centinela

App de supervivencia modular para Android e iOS (Flutter). El móvil hace de
centro de cooperación: cada módulo aporta señales y el módulo de inteligencia
las cruza para generar alertas.

## Módulos incluidos

> **En pausa hasta la siguiente fase:** `radar_ble` (radar Bluetooth) y `mesh` (Grupo:
> mensajes, SOS, pase de lista y plan familiar por Bluetooth y LoRa). Su código y sus
> tests siguen aquí, pero no salen en la app ni arrancan. Se encienden en
> `lib/app/features.dart` (`Features.radar`, `Features.group`).

| Módulo | Qué hace | Hardware |
|---|---|---|
| `channels` | **Centro de inteligencia** (pestaña de inicio, «Intel»): lee canales OSINT públicos de Telegram de todas las partes, sitúa cada mensaje en el mapa por sus coordenadas o los lugares que nombra, lo traduce en el móvil y señala los sitios de los que de pronto se habla mucho | Conexión a internet (sin ella, lo guardado de las últimas 72 h) |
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

Además de los módulos, la pestaña **Saber** lleva
dentro, sin conexión, **357 plantas y setas silvestres de España**: qué se come y cómo, qué es
tóxico, con qué se confunde y sus usos, con **foto** de cada una (ver
[Saber](#saber-plantas-silvestres)), y una
**biblioteca de libros Kiwix** (medicina, agua, cultivo y supervivencia) con un manual de
supervivencia en español (ver [Biblioteca](#saber-biblioteca-sin-conexión)).

Límites reales: el radar mide **distancia aproximada (±50 %), no dirección**, y
solo ve a quien lleve electrónica con Bluetooth. Un radar por ondas Wi-Fi no es
posible: Android e iOS no dan acceso a esos datos de radio.

## Centro de inteligencia (`channels`)

Es la pestaña de inicio (**Intel**): un mapa con lo que se está contando ahora y, debajo,
el flujo de mensajes con canal, lado, hora y traducción.

**De dónde sale.** De la vista pública de cada canal de Telegram (`t.me/s/canal`), la misma
página que ve cualquiera en el navegador: sin cuenta, sin clave y sin pasar por ningún
servidor nuestro. Vienen de serie 26 canales activos, comprobados uno a uno el 22-12-2026
(`lib/modules/channels/catalog.dart`), elegidos para tener **todas las partes**:

| Zona | Canales |
|---|---|
| Ucrania y Rusia | DeepState, Fuerza Aérea de Ucrania (oficial), Operativo ZSU, Tsaplienko, Ukraine NOW, The Kyiv Independent, Ukrinform (oficial), Ministerio de Defensa ruso (oficial), Rybar, Dva Mayora, WarGonzo, Meduza, BBC Rusa, Military Summary, WarTranslated, Liveuamap |
| Oriente Medio | IDF (oficial), Abu Ali Express, Quds News Network, Lebanon Update, Middle East Spectator |
| Mundo | Intel Slava, Clash Report, Bellum Acta, OSINTdefender, DD Geopolitics |

Cada canal lleva una etiqueta (Ucrania, Rusia, prorruso, ruso independiente, Israel,
Palestina, Líbano, multipolar, agregador) según **se presenta él mismo**; no es un sello de
fiabilidad. Se dejan fuera los medios con emisión prohibida en la UE y canales que viven de
anuncios de casinos o se hacen pasar por otros. Con **Canales → Añadir** se sigue
cualquier canal público (`@nombre` o enlace `t.me`); los de serie se pueden quitar.

**En el mapa.** Cada mensaje se sitúa:
1. por las **coordenadas** que escriba (decimales, grados o MGRS);
2. si no, por los **lugares que nombra**, con un diccionario de 98 000 ciudades y pueblos
   (`assets/intel/places.txt.gz`, 1,1 MB) en ucraniano, ruso, inglés, árabe, hebreo y
   español, sacado de Overture Maps (divisiones administrativas, ODbL) y Wikidata
   (Palestina, CC0). Entiende los nombres declinados del ucraniano y el ruso («у
   Кременчуці», «по Белгороду»). Los pueblos pequeños solo se cuentan en las zonas de
   guerra y detrás de «en», «cerca de», etc., para no confundir apellidos con aldeas.
   Un mensaje que nombra más de tres sitios es un resumen y no se pone en un punto.
   Lo genera `tool/gazetteer/build_gazetteer.py`.

En 609 mensajes reales de estos canales se situaron 143 (el resto no nombra ningún sitio
concreto: política, vídeos, anuncios). La ficha de cada mensaje dice si el sitio sale de
coordenadas o de un nombre: **un nombre no garantiza que pasara allí**.

**«Se habla más de lo normal de…».** Un sitio es foco cuando al menos 3 canales-hora lo
nombran en las últimas 6 h (cada canal cuenta una vez por hora, para que un canal que
repite no lo infle). Se compara con su media de las 48 h anteriores: «×8 lo normal».

**Traducción.** Con los modelos del traductor del móvil (ML Kit), los mismos del vigía:
nada sale del teléfono. «Ver original» muestra el texto tal cual.

**Gasto.** Cada minuto mira a qué canales les toca: 8 por vuelta, cada canal como mucho
cada 15 min (en ahorro, 3 por vuelta y cada hora). Pide solo lo nuevo (`?after=N`): unos
10-30 KB por canal. Los mensajes se guardan 72 h (máximo 1500) para verlos sin conexión.

**Tu cuenta de Telegram (grupos privados, v0.60).** En **Canales → Tu cuenta de
Telegram** se entra con la cuenta propia para leer también los grupos y canales privados
en los que ya se está (`lib/modules/telegram/`). Va con TDLib, la librería oficial de
Telegram para clientes:
1. **Clave de aplicación:** Telegram pide que cada app tenga la suya. Se saca gratis en
   [my.telegram.org](https://my.telegram.org/apps) → «API development tools» (api_id y
   api_hash). Se escribe en la app, que la guarda cifrada; no va en el código.
2. Número, código (llega a la app de Telegram o por SMS) y, si la hay, la contraseña de la
   verificación en dos pasos.
3. Se eligen los grupos y canales. Al elegir uno se traen sus últimos 40 mensajes; después,
   los nuevos llegan al momento.

**Solo lee:** nunca envía mensajes, no marca como leído (`viewMessages`) ni pone «en
línea»; los chats con personas y los secretos no se leen. La base de datos de TDLib va
cifrada con una clave aleatoria guardada en el almacén seguro, y el archivo de mensajes
del centro también se cifra (AES-256-GCM). «Cerrar sesión» cierra la sesión en Telegram,
TDLib borra su base de datos y el centro borra los mensajes de esos grupos.

Las fotos de los grupos privados se ven como la miniatura borrosa que manda Telegram
dentro del mensaje (unos 40 px); la foto entera, en Telegram. Los mensajes de un
supergrupo o canal enlazan a `t.me/c/…`; los de un grupo básico no tienen enlace.

Comprobado aquí: el módulo, con un TDLib simulado (inicio de sesión completo, errores,
historia, mensajes nuevos, cerrar sesión), y TDLib real arrancando y aceptando sus
parámetros hasta pedir el número. Lo que pasa después necesita los servidores de
Telegram y se prueba en el móvil.

![Cuenta: clave](tool/screenshots/goldens/00e_intel_cuenta_needsApi.png)
![Cuenta: código](tool/screenshots/goldens/00e_intel_cuenta_needsCode.png)
![Cuenta: grupos](tool/screenshots/goldens/00e_intel_cuenta_ready.png)

**Lo que no hace.** Las fotos y vídeos de los canales públicos se ven en miniatura; el
vídeo se abre en Telegram.

![Centro de inteligencia](tool/screenshots/goldens/00_intel.png)
![Foco](tool/screenshots/goldens/00b_intel_foco.png)
![Mensaje](tool/screenshots/goldens/00c_intel_mensaje.png)
![Canales](tool/screenshots/goldens/00d_intel_canales.png)

## Vigía mundial (`osint`)

Es la pestaña **Mundo**. Revisa fuentes abiertas de todo el mundo cada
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

> **Pestaña quitada (v0.58).** Esta sección describe la pestaña Mapa, que ya no sale en la
> app; su código y sus pruebas siguen aquí y vuelve con `Features.map = true`
> (`lib/app/features.dart`). El GPS sigue guardando posición y camino.

**Capas, como en Google Maps (v0.53–0.54):** botón de capas → **Tipo de mapa**:
- **Mapa** (todo el mundo, v0.54): OpenStreetMap en teselas vectoriales de
  [OpenFreeMap](https://openfreemap.org) (gratis, sin clave, se permite guardar zonas).
  Calles, caminos y senderos, pueblos, fuentes, refugios de montaña, hospitales, farmacias,
  policía, bomberos, cumbres con su altura y **zonas militares** (en rojo). Nombres en
  español cuando OSM los tiene. Encima van las curvas y el relieve de los paquetes de zona.
  Se pinta con el mismo motor que el resto del mapa (`lib/app/map/mvt.dart` lee el formato
  MVT a mano, `osm_tiles.dart` las carga al mirar): ni MapLibre ni código nativo, y en
  memoria solo las ~160 últimas teselas (unos 40 MB). Mientras llega una, se ve la de
  menos zoom ampliada.
- **Topográfico** (por defecto): el Mapa Topográfico Nacional del IGN. El 1:25.000 llega
  nítido hasta el zoom 15 (curvas cada 10 m, caminos, fuentes, cortijos, cotas); de lejos,
  los mapas provinciales y el del mundo del IGN, en español. Fuera de España, debajo
  aparece solo el mapa mundial.
- **Satélite**: la foto aérea del PNOA, hasta ~30 cm por píxel (solo España).
- **Cuadrícula militar (MGRS)** encima de cualquiera: líneas UTM cada 1 km de cerca (10 km
  y 100 km de lejos), con sus dos cifras en los bordes y el cuadrado de 100 km («30S WF»),
  como los mapas del Ejército y ATAK. Se lee la coordenada a ojo: 30S WF 81 73.
- **Descargar esta zona**: guarda lo que se ve en pantalla para usarlo sin cobertura: el
  mapa mundial (en cualquier país, hasta el zoom 14, con gzip) y, en España, el topográfico
  hasta el zoom 15 y el satélite a 1 m o a 50 cm. Antes de empezar dice cuánto ocupará:
  10×10 km son ~3 MB de topográfico y ~25 MB de satélite normal. Máximo 80.000 teselas por
  zona; del mapa mundial, lo que pide OpenFreeMap: 3.000 teselas (unos 80×80 km), 50 MB y 4
  descargas a la vez por zona. Se guardan aparte de la caché (que se recorta sola) y las zonas que
  se solapan comparten teselas; al borrar una, se quedan las que usa otra.
- **Con internet**, el mapa se ve solo y lo visto queda en la caché del móvil (200 MB).
  En España, sin nada guardado donde miras, la app ofrece «Descargar esta zona».
- Los mapas del IGN son **CC BY 4.0** (se pueden guardar y redistribuir citando la fuente)
  y solo cubren España; fuera, el mapa mundial de OpenStreetMap (**ODbL**).
- **Datos tácticos**: además de GPX y KML, se importan puntos de **GeoJSON** (`Point` y
  `MultiPoint`; nombre en `name` o `title`), el formato de MapLibre, QGIS y muchos SIG.
- Por qué no MapLibre ni agus_maps_flutter: MapLibre añade un motor nativo de varios MB y
  una vista de plataforma que no se puede probar con capturas; agus_maps_flutter (motor de
  CoMaps) está en la versión 0.1 y usa sus propios archivos `.mwm`. Con las teselas
  vectoriales leídas en Dart, el mapa mundial reutiliza el pintor, las zonas, la caché, la
  cuadrícula y las pruebas que ya había.
- Mientras llega una tesela se ve la del zoom anterior ampliada, y en pantallas densas se
  usa la del zoom siguiente a media escala: letras a su tamaño, como Google Maps.
- Código: `lib/core/imagery.dart` (fuentes `Ign`), `lib/app/map/raster_layer.dart` (pintar),
  `lib/app/map/offline_areas.dart` (zonas), `lib/app/map/mgrs_grid.dart` (cuadrícula),
  `lib/app/screens/map_layers.dart` (hojas de capas y de descarga).
- Al abrir sin GPS, el mapa empieza en España, no en el mundo entero, y las ciudades del
  mapa del mundo van en español (Moscú, El Cairo, Pekín: `NAME_ES` de Natural Earth).

**Avisos del vigía en el mapa (v0.55):** lo que vigila Centinela aparece en su sitio, con
el color de su gravedad (verde, ámbar, rojo) y el icono del peligro. Se quitan y se ponen en
Capas → «Avisos del vigía».
- **Con sitio de la fuente** (círculo relleno): terremotos (USGS, EMSC), fuegos (NASA
  FIRMS), avisos oficiales CAP (AEMET y los de cada país), GDACS, NASA EONET…
- **Con sitio escrito en el texto** (círculo hueco): avisos sin punto y mensajes de los
  canales públicos que escucha el vigía (Telegram y demás) que citan unas coordenadas.
  `lib/core/geoparse.dart` las busca en el texto: grados decimales con al menos tres
  decimales, grados-minutos-segundos con hemisferio y MGRS completo en mayúsculas. No se
  adivinan sitios por nombres de pueblos (sin diccionario de lugares serían puntos falsos)
  y la ficha avisa: «Sitio sacado del texto, sin comprobar: puede ser un error o un engaño».
- **Ficha del aviso:** fuente, hace cuánto, nivel, distancia y rumbo desde ti, coordenadas
  (también MGRS), «Ver la fuente», «Marcar» (queda como punto de peligro, sin conexión) y
  **«¿Ha cambiado aquí?»**: antes y después por satélite Sentinel-2 desde el día del aviso.
- «¿Ha cambiado aquí?» también al mantener pulsado cualquier sitio del mapa y en cada punto
  guardado (lo último frente a unos meses antes).
- Solo lo de la última semana y, en pantalla, los 80 más graves. Código:
  `lib/app/map/signals.dart` (juntar), `lib/core/geoparse.dart` (leer coordenadas).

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
  embalses, cortados, cumbres con altitud, fuentes, refugios y cuevas. Desde la v0.51,
  además, como un mapa topográfico:
  - **Curvas de nivel** cada 10 m (cada 20 m en zonas de más de 1.200 m de desnivel), con
    las maestras más marcadas y su cota escrita encima.
  - **Vegetación:** bosque, matorral, pasto, cultivo, roca o arena, humedal y casco urbano.
  - **Edificios** uno a uno (desde zoom 14) y **pueblos y barrios** con su nombre.
- **De dónde sale:**
  - Caminos, agua, puntos y edificios: OpenStreetMap, vía la copia pública de Overture
    Maps en Amazon S3.
  - Relieve: modelo digital de elevaciones Copernicus GLO-30 (30 m, ESA), también en S3.
    Se suaviza un poco antes de trazar las curvas: es un modelo de superficie y tiene el
    ruido de árboles y tejados.
  - Vegetación: ESA WorldCover (10 m), vía Overture `land_cover`.
- **Formato:** el mismo del mapa del mundo, con tres niveles:
  - Desde zoom 10: lo principal y las curvas maestras.
  - Desde zoom 13: todo, con precisión de ~1 m.
  - Desde zoom 14: los edificios.

| Zona de prueba | Superficie | Contenido | Tamaño |
|---|---|---|---|
| Cabo de Gata (Almería), v0.52 | ~1.000 km² | lo de v0.51 + rejilla de alturas de 90 m (480×300) | 1,8 MB |
| Cabo de Gata (Almería), v0.51 | ~1.000 km² | 10.600 tramos, 23.600 edificios, 1.700 curvas, 988 cotas | 1,8 MB |
| Cabo de Gata (Almería), antes | ~1.000 km² | 10.600 tramos | 418 KB |

**Equipado para moverse sin red (v0.51):**
- **Marcar cualquier sitio:** mantén el dedo sobre el mapa. Sale el sitio exacto con su
  distancia y rumbo desde ti, y sus coordenadas en grados, en grados-minutos-segundos y
  en UTM (la que usan los mapas topográficos y los equipos de rescate), cada una con su
  botón de copiar. **Marcar e ir** lo guarda y empieza a guiar hacia él.
- **Sin GPS** también se marca: el botón de marcar usa el centro del mapa.
- **Ir a unas coordenadas:** en **Mis puntos** se escriben como te las den
  («36.81, -2.12», «36°48'44"N 2°07'24"W», «N 36 48.7 O 2 07.4» o UTM «30S 578189 4074409»).
  El lector está en `lib/core/coords.dart` y la conversión UTM se comprobó con PROJ, al metro.
- **Ir aquí** con cualquier punto, no solo el campamento: la tarjeta de arriba dice
  «Hacia Fuente», el mapa pinta una línea discontinua de ti al punto y la **brújula**
  (botón con la aguja roja, o tocando la tarjeta) abre una esfera grande: la flecha
  apunta al destino según hacia dónde miras, con la distancia, el rumbo en grados, el
  tiempo andando y «Gira 35° a la izquierda» o «De frente: sigue recto». Avisa cuando
  has llegado (a menos del error del GPS, mínimo 15 m). Sin destino es una brújula.
- **Mis puntos:** todos, del más cercano al más lejano, con «Ir aquí» en cada uno.

**Lo que se tomó de ATAK, OsmAnd, Organic Maps y CoMaps (v0.52):** sus funciones, no su
código (ATAK y OsmAnd son GPL-3.0; Centinela es privada y no copia código GPL ni AGPL).
Todo está escrito aquí y usa datos abiertos.
- **Relieve sombreado** (como OsmAnd): los paquetes llevan al final una sección `DEM1`
  con las alturas cada 3″ (~90 m, media de 3×3 celdas de Copernicus de 30 m), en enteros
  comprimidos: unos 70 KB por paquete. La app la sombrea con luz del noroeste en un hilo
  aparte (`lib/app/map/relief.dart`) y la pinta bajo las curvas desde zoom 8. Las apps
  antiguas ignoran esa sección y los paquetes antiguos se siguen leyendo.
- **Altitud, perfil y línea de visión** (como ATAK): al marcar un sitio o ir hacia él se
  ve la altitud de los dos extremos, cuánto se sube y se baja, el perfil del terreno y si
  el punto **se ve desde aquí** o qué lo tapa («No se ve: lo tapa el terreno a 90 m (52 m)»),
  con ojos a 1,7 m, curvatura terrestre y refracción. El tiempo andando usa la regla de
  Tobler con las cuestas reales; la tarjeta de arriba añade «↑112 m». Está en
  `lib/core/terrain.dart`; las alturas se contrastaron con las cotas de los vértices del
  paquete (más del 85 % a menos de 40 m, la rejilla promedia las cimas).
- **MGRS** (la cuadrícula de ATAK y la OTAN) junto a grados, GMS y UTM, y también se
  puede escribir para ir a ella («30S WF 78188 74408»). Comprobado con la librería `mgrs`.
- **GPX y KML** (lo que leen OsmAnd, Organic Maps, CoMaps, ATAK y Google Earth): en
  **Mis puntos**, **Exportar GPX** o **Exportar KML** guarda todos los puntos y tu camino;
  **Importar GPX o KML** (o KMZ) añade los puntos de otra app, hasta 500, adivinando si es
  agua, refugio, peligro o vehículo por el nombre o el símbolo. Las rutas no se importan.
- No se integró: los mapas soviéticos de RMaps (licencia poco clara y en imagen, no
  vector) ni World Monitor (AGPL, y la app ya tiene su vigía y no quiere mapas del mundo).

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

## Datos cifrados en el móvil

Desde la v0.56, lo que dice quién eres, dónde estás y con quién hablas se guarda cifrado
(**AES-256-GCM**). Quien coja el móvil desbloqueado con un explorador de archivos, saque una
copia de sus datos o lo analice con herramientas forenses sobre una copia, ve texto cifrado.

- **Qué va cifrado:** el camino recorrido y los puntos marcados (el campamento incluido); de la
  malla, la semilla de identidad (la clave privada que firma tus mensajes), la clave del grupo,
  los contactos, los mensajes guardados y el aviso de «sigo bien»; del vigía, la última foto del
  mundo (lleva los avisos de cerca de ti y a cuántos km) y tu perfil personal; y el plan
  familiar (nombres, teléfonos y puntos de encuentro).
- **La clave:** 32 bytes al azar, una por móvil, en el almacén seguro del sistema (Android
  Keystore; en iPhone, el Keychain «solo este dispositivo, tras el primer desbloqueo»). No sale
  del móvil ni va a la nube. Cada valor lleva su nonce al azar y su etiqueta GCM: un cambio en
  el texto cifrado se detecta.
- **Sin pasos para el usuario:** lo que estaba en claro de versiones anteriores se cifra solo
  la primera vez que se lee.
- **Sin perder datos:** si el almacén seguro no responde, lo ya cifrado no se pisa y lo nuevo
  se guarda en claro hasta que vuelva (mejor eso que perder un punto).
- **Copia en la nube de Android, desactivada** (`allowBackup="false"`): el camino y los
  puntos no se suben a Google Drive, y sin la clave del móvil esa copia no se podría leer.
  Para pasar los puntos a otro móvil: Mis puntos → exportar GPX.
- **Qué no va cifrado, y por qué:** los mapas, los libros y el histórico de sucesos del vigía
  (datos públicos, de muchos MB; cifrarlos gastaría batería sin proteger nada tuyo), y los
  ajustes (tema, capa del mapa).
- **Límite real:** protege el móvil robado o copiado, no uno desbloqueado en manos de otro
  con la app abierta. Para eso, el bloqueo de pantalla del sistema.
- Código: `lib/core/vault.dart` (cifrar), `lib/core/sealed_prefs.dart` (clave del móvil y
  preferencias cifradas). Pruebas en `test/core/vault_test.dart`.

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

Minimalista: fondo gris claro y tarjetas blancas planas, sin sombra. Cada tarjeta lleva
una cabecera corta en gris y sin mayúsculas: a la izquierda, qué es (Luz, Emergencia…);
a la derecha, el dato que importa ahora (Puesta 16:53), en gris salvo que avise de algo.
El color solo significa algo: rojo, ámbar y verde son estados, nunca adorno, y los iconos
de las cabeceras van en gris salvo los rojos. Lo principal va en una cifra grande de trazo
fino («4,1 sobre 10», «73 %») y el estado en dos tonos: negro lo que es, gris el porqué
(«Atento. La presión cae rápido»). Abajo, una barra flotante de cuatro pestañas con la
activa en negro. Tema claro u oscuro. Capturas en `tool/screenshots/goldens/` (las `6_*`
son del tema oscuro).

La cabecera es `CardHeader` y la etiqueta `TagPill` (en `lib/app/ui/components.dart`);
los tamaños y colores, en `lib/app/ui/tokens.dart`.

La barra tiene cuatro pestañas, siempre a la vista, y el buscador al lado (Grupo vuelve
como quinta cuando acabe su pausa). Cada una responde a una pregunta y cada dato sale
una sola vez:

- **Mundo** (¿qué pasa?): el estado del mundo en una cifra y si te afecta, el briefing del
  día, lo que puede venir y por qué, lo que te afecta cerca y una sola lista «Lo que
  pasa» (lo nuevo primero). Debajo, el acceso al **Centro de inteligencia**, con todo el
  porqué (satélite, Flanco Este, casos, voces, el impacto en tu país, patrones, ciclos,
  tendencias, pulso de la prensa y las fuentes). Tu familia solo sale cuando hay algo que
  hacer (nivel 2 o más). Sin mapas: el mapa es uno, el de la pestaña Mapa.
- **Panel** (¿cómo estoy aquí?): el bloque **Ahora** dice el estado en dos tonos
  («Atento. La presión cae rápido»), su detalle, la presión, los demás avisos y la
  presión de las últimas 3 h. Debajo, batería, luz y emergencia. En la cabecera,
  Patrulla/Ahorro y **Ajustes** (tema y módulos). Con el radar encendido, al lado de la
  batería va **Cerca**, que abre el radar.
- **Mapa** (¿dónde estoy?): mapa mundial de OpenStreetMap, topográfico del IGN o satélite,
  zonas militares, cuadrícula militar,
  zonas descargadas para usar sin conexión, marcar cualquier sitio con el dedo, coordenadas
  (grados, UTM y MGRS), perfil y línea de visión, ir a cualquier punto con la brújula,
  camino de vuelta y GPX/KML/GeoJSON para otras apps.
- **Grupo** (¿y los míos?, en pausa): chat de la malla con mensajes rápidos ("Estoy
  bien", "Necesito ayuda"…), privados, ✓✓, personas del grupo y botón SOS.
- **Saber** (¿cómo se hace?): plantas, remedios, primeros auxilios y los libros.

La **nota de calma** parte de 10 y resta por cada alerta distinta de la última
hora: aviso −2,5, crítica −6, informativa −0,5; las que llegan del grupo restan
la mitad. De 8 a 10 es *Tranquilo*, de 5 a 8 *Atento* y por debajo de 5 *Peligro*.
Está en `lib/app/screens/dashboard_model.dart`, con sus tests.

**Tema oscuro (Panel → Ajustes → Tema: Auto · Claro · Oscuro):**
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
- `cryptography` (Apache-2.0) para el cifrado del grupo y de los datos del móvil.
- `flutter_secure_storage` (BSD-3) para guardar la clave del móvil en Keystore/Keychain.
- `geolocator` (MIT) para el GPS.
- Mapa: Natural Earth (dominio público). Generador con `shapely` (BSD-3), que solo se usa al construir.
- Topográfico (MTN) y foto aérea (PNOA): © Instituto Geográfico Nacional de España, CC BY 4.0. Las
  teselas `.jpg` de `tool/screenshots/tiles/` (para las capturas) son del IGN, con la misma licencia.
- Mapa mundial: datos © colaboradores de OpenStreetMap (ODbL), teselas de OpenFreeMap con el esquema
  OpenMapTiles. Las `.pbf` de `tool/screenshots/tiles/` y `test/fixtures/osm_*.pbf.gz` son de ahí.
- Relieve de los paquetes de zona: Copernicus GLO-30, © DLR e.V. 2010-2014 y © Airbus Defence and
  Space GmbH 2014-2018, distribuido por la ESA (uso libre con atribución). Vegetación: ESA WorldCover
  (CC BY 4.0). Curvas con `contourpy` (BSD-3) y lectura del GeoTIFF con `tifffile` (BSD-3) e `imagecodecs`
  (BSD-3), solo al construir. Formatos GPX (dominio público, Topografix) y KML (OGC), sin librerías nuevas.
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
- Centro de inteligencia: los mensajes son de cada canal público de Telegram, que se enlaza en cada uno;
  la app los lee como un navegador y no los redistribuye. Lugares: Overture Maps, tema `divisions`
  (datos de OpenStreetMap, ODbL) y Wikidata (CC0) para Palestina. Lectura de la página con `html` (BSD-3).
  La prueba usa una copia de la página pública de t.me/s/kpszsu (`test/fixtures/telegram_kpszsu.html.gz`) y
  las capturas, el texto de mensajes reales del 22-12-2026 (`tool/screenshots/intel_fixture.dart`).
- Cuenta de Telegram: TDLib (Boost Software License 1.0) por el paquete `tdlib` (BSD-3). Su script de
  compilación descarga `libtdjson.so` ya compilado (Android: FaiBah/TDLibAndroidPrebuilt, v1.8.71) y
  comprueba su SHA-256 antes de meterlo en el APK (~17 MB en arm64). No es un binario de Telegram ni
  lo hemos compilado nosotros: para no depender de él, se puede compilar TDLib desde su código y
  ponerlo con `hooks: user_defines: tdlib: library_path:` en `pubspec.yaml`. `tdlib` pide
  `hooks`/`code_assets` 1.x y `flutter_edge_ai` 2.x: se fuerza la 2.x (`dependency_overrides`),
  comprobado al compilar.

## Historial de versiones

En [CHANGELOG.md](CHANGELOG.md). El centro de inteligencia (v0.46) se describe en
[docs/PLAN_MAESTRO.md](docs/PLAN_MAESTRO.md).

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
