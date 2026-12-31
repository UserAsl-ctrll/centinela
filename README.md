# Centinela

App de supervivencia modular para Android e iOS (Flutter). El móvil hace de
centro de cooperación: cada módulo aporta señales y el módulo de inteligencia
las cruza para generar alertas.

## Trabaja sola

Un servidor lleva el mismo motor de la app y, cada 20 minutos, lee 479 fuentes, las traduce y
las analiza con IA abierta. El móvil recoge el resultado al abrir y en segundo plano; si el
servidor falla, lee las fuentes él solo. No hacen falta cuentas ni claves, y nada tuyo sale del
móvil. Cómo funciona, sus límites y cómo moverlo: [docs/CENTRAL.md](docs/CENTRAL.md).

## Módulos incluidos

> **En pausa hasta la siguiente fase:** `radar_ble` (radar Bluetooth) y `mesh` (Grupo:
> mensajes, SOS, pase de lista y plan familiar por Bluetooth y LoRa). Su código y sus
> tests siguen aquí, pero no salen en la app ni arrancan. Se encienden en
> `lib/app/features.dart` (`Features.radar`, `Features.group`).

| Módulo | Qué hace | Hardware |
|---|---|---|
| `channels` | **Canales en directo** (en «Más»): lee canales OSINT públicos de Telegram de todas las partes, dice de qué sitio habla cada mensaje por sus coordenadas o los lugares que nombra, lo traduce en el móvil y señala los sitios de los que de pronto se habla mucho | Conexión a internet (sin ella, lo guardado de las últimas 72 h) |
| `central` | Recoge lo que la central ha leído, traducido y analizado, y lo reparte a los demás módulos | Conexión a internet (sin ella, lo último guardado) |
| `intel` | Reglas que convierten eventos en alertas (tormenta, batería, acercamientos, **que no te pille la noche**) | — |
| `energy` | Previsión de batería; el núcleo pasa a modo ahorro con < 20 % | Batería |
| `environment` | Tendencia de presión a 3 h → aviso de tormenta (≥3 hPa/3 h) | Barómetro (si lo hay) |
| `radar_ble` | Dispositivos Bluetooth cercanos, distancia aproximada y si se acercan | Bluetooth LE |
| `mesh` | Chat de grupo y privado, SOS con posición, ubicación del grupo, pase de lista, aviso si no respondo, confirmaciones y presencia entre móviles sin cobertura; cada móvil reenvía (hasta 7 saltos) y **lleva** los mensajes a quien aparece después. Puente LoRa opcional | Bluetooth LE + Wi-Fi Aware si lo hay (+ nodo Meshtastic opcional) |
| `navigation` | GPS sin cobertura: posición, puntos marcados (campamento, agua, coche…) y camino recorrido. Avisa si la batería no alcanza para volver | GPS |
| `emergency` | **Número de emergencia del país donde estás** (243 países, sin conexión) con botón de llamar | GPS |
| `compass` | Brújula con norte real: la flecha de vuelta dice "gira 40° a la derecha" sin tener que andar. Solo se enciende mientras se mira | Magnetómetro |
| `osint` | **Vigía mundial y de tu zona**: desastres (ONU/UE), terremotos, ciclones y volcanes por satélite, clima espacial y pulso de la prensa mundial; y lo que **te afecta a ti**: avisos oficiales de tu zona (AEMET y servicios de decenas de países), terremotos cercanos y fuegos vistos por satélite. Detecta lo nuevo y lo que empeora y avisa | Conexión a internet (sin ella, muestra lo último guardado). Ubicación para lo regional |
| `background` | Servicio en primer plano (Android): sigue vigilando con la pantalla apagada y notifica | Android |

Además de los módulos, la pestaña **Supervivencia** lleva
dentro, sin conexión, **138 guías paso a paso**, **36 manuales enteros** en español, las **25 dolencias más
comunes con 89 remedios de plantas**, un **huerto**
con calendario belga, **77 vídeos** que se descargan y una **conversación que solo contesta con
lo que está escrito** (ver [Supervivencia](#supervivencia)). También **1.355 plantas y setas** de
España y Bélgica para reconocerlas, con foto (ver [Saber](#saber-plantas-silvestres)), y una
**biblioteca de libros Kiwix** (medicina, agua, cultivo y supervivencia) con un manual de
supervivencia en español (ver [Biblioteca](#saber-biblioteca-sin-conexión)).

Límites reales: el radar mide **distancia aproximada (±50 %), no dirección**, y
solo ve a quien lleve electrónica con Bluetooth. Un radar por ondas Wi-Fi no es
posible: Android e iOS no dan acceso a esos datos de radio.

## Canales en directo (`channels`)

Se abre desde **Más**: el flujo de mensajes con canal, lado, hora y traducción, y arriba los
sitios de los que de pronto se habla mucho.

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

**El sitio.** Cada mensaje se sitúa:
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

**Lo que no hace.** Los **grupos y canales privados** necesitan una cuenta de Telegram:
la vista pública no los enseña. Leerlos exigiría iniciar sesión con tu cuenta (TDLib), un
paso aparte. Las fotos y vídeos se ven en miniatura; el vídeo se abre en Telegram.

![Canales](tool/screenshots/goldens/00_canales.png)
![Un sitio](tool/screenshots/goldens/00b_canales_sitio.png)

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

## Mapa de tu zona

Desde **Supervivencia → Mapa de tu zona** (`lib/app/map/`, cuentas en `lib/core/atlas.dart`):

- **Foto aérea oficial y abierta**, según dónde se mire: Flandes y Bruselas (15 cm por píxel), Valonia
  (25 cm), Países Bajos, Luxemburgo, Francia, España, Portugal, Austria, Suiza, Chequia, casi toda
  Alemania y Estados Unidos. Fuentes, licencias y fronteras en `assets/mapa/fuentes.json`
  (`tool/mapa/construir.py`). Donde no hay, Sentinel-2 de 2016 (EOX, CC BY 4.0), 10 m por píxel.
  Google y Esri no se usan: sus condiciones no dejan guardar las fotos.
- **Calles, nombres y sitios** de OpenStreetMap, servidos por OpenFreeMap, dentro de lo que permiten sus
  condiciones (3.000 teselas y 50 MB por descarga, cuatro a la vez).
- **Descargar un cuadrado** de 1 a 20 km. Cada zona es una carpeta con un archivo de teselas y su índice:
  si se corta, sigue sola donde iba.
- **Servidor de reserva:** si el de Flandes o el de Valonia no contesta, la foto sale del Instituto Geográfico
  Nacional belga (CC BY 4.0). Valonia no envía su certificado intermedio y Android corta la conexión: la app lo
  lleva en `lib/core/ca_extra.dart` (vale hasta junio de 2029), sin aflojar la comprobación.
- **Marcas y zonas** con nota, cifradas en el móvil; van en la copia de seguridad y se envían en GeoJSON.
  Al entrar en una zona de peligro, aviso (`DangerZoneRule`).
- **Lo más cerca:** agua potable, comida, salud, policía, bomberos, gasolina, refugio, sin internet.

Luxemburgo y Renania del Norte-Westfalia no contestan a servidores en la nube: están sin comprobar.

## Brújula y camino de vuelta, sin mapa

Una flecha grande y la distancia: gasta menos que el mapa y se lee al sol.

Desde **Supervivencia → Brújula y camino de vuelta** (`lib/app/screens/guide_screen.dart`):
- **Guardar un sitio:** donde estás o unas coordenadas que te den («36.81, -2.12»,
  «36°48'44"N 2°07'24"W», UTM «30S 578189 4074409» o MGRS). El lector está en
  `lib/core/coords.dart` y la conversión UTM se comprobó con PROJ, al metro.
- **Ir aquí:** una flecha grande apunta al sitio según hacia dónde miras, con la distancia,
  el rumbo, el tiempo andando y «Gira 35° a la izquierda» o «De frente: sigue recto». Avisa
  al llegar (a menos del error del GPS, mínimo 15 m). Sin destino es una brújula.
- **Volver por donde vine:** la flecha deshace el camino grabado, apuntando siempre unos
  40 m por delante; si te sales más de 60 m, primero te devuelve a él
  (`lib/core/way_back.dart`).
- **Para otra app de mapas:** importa GPX, KML, KMZ y GeoJSON y exporta GPX y KML.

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
- **Ahorro de batería:** el sensor solo se enciende mientras su pantalla está abierta y la
  app delante.
- **Calibración:** si el sistema estima más de 25° de error, la flecha se apaga y la app
  pide mover el móvil en un 8.
- **Límite:** el metal o los imanes cercanos (coche, funda con imán) desvían cualquier
  brújula. En ese caso, fíate del rumbo del GPS caminando.

La tabla de declinación se regenera con `pip install pygeomag` y
`python3 tool/declination/build_declination.py`.

## Supervivencia

**Conversación.** Se pregunta con palabras de andar por casa. Un buscador propio (BM25 con raíces y
sinónimos, `lib/core/saber/`) mira en las guías, los manuales y las fichas de plantas. Si una guía
contesta, sale entera; si no, los pasajes de los manuales tal cual, con su página; y si no está
escrito, dice «No está en la documentación». Si suena a urgencia, primero va el 112.
La IA del móvil solo entra en preguntas concretas («¿cuántas gotas?») o cuando no hay guía, y cada
frase suya se comprueba antes de enseñarla (`grounding.dart`): tiene que citar un fragmento, el
fragmento tiene que decirlo, las cifras tienen que coincidir (también escritas con letras), no puede
decir lo contrario ni que algo se come. Lo que no pasa se quita. Las pruebas hacen 116 preguntas
reales y 7 fuera de tema.

**Curar con plantas** (`tool/saber/dolencias/`, `assets/saber/dolencias.json`). 25 dolencias: cuándo
llamar al 112, cuándo ir al médico, cómo reconocerla, con qué se confunde, qué hacer, qué plantas
ayudan según la edad o el embarazo, y qué no puede hacer ninguna planta. Sale de guías del NHS
(Open Government v3.0), monografías de la EMA y revisiones de estudios. **Ningún sanitario la ha
revisado**, y se dice en cada pantalla.

**Tus vídeos** (`lib/app/library/own_videos.dart`). La persona mete los vídeos que ya tiene en el
móvil; se copian dentro de la app y no salen de ella.

**Guías** (`tool/saber/guias/`). Cada una cita la página del manual o la web oficial de donde sale.
`construir.py` falla si una página, un vídeo o un enlace entre guías no existe, y lista las cifras
que no salen en lo citado para repasarlas a mano.

**Manuales** (`tool/saber/manuales/`). Obras libres (Ejército de EE. UU., USDA, EPA, Cuerpo de Paz, libros
sin derechos), traducidas por máquina. Si al traducir no cuadra una cifra, el pasaje se queda en
inglés y se dice. El original va al lado y el PDF se puede descargar. Lo que hoy se sabe que hace
daño lleva su corrección encima y no se usa para contestar. Se han quitado armas, combate y
venenos.

**Huerto** (`tool/saber/huerto/`). Qué toca cada quincena en Bélgica, distancias, cuánto da y para
cuántos días alcanza, contando con lo que saca un principiante.

**Vídeos** (`tool/saber/videos/`). De dominio público o con licencia libre. Se descargan con la
cola común y su huella, y llevan subtítulos en español. Si enseñan algo que ha cambiado, se avisa.
Muchos son películas del LVR-Institut für Landeskunde (Renania) sobre oficios de antes, CC BY 3.0.
`procesar.py` los oye con Whisper; `traducir.py` traduce por frases (inglés con opus-mt, alemán con
MADLAD-400). De YouTube no se baja nada: sus condiciones no lo permiten.

## Descargas

Todo lo grande (IA, libros, vídeos, manuales) baja por una sola cola, `lib/core/depot.dart`; el mapa lleva la
suya, con las mismas reglas:

- Cada descarga va en su propio hilo, escribe en un archivo a medias y sigue por donde iba (`Range`) tras un
  corte de red, un cierre de la app o un reinicio. Reintenta sin límite, cada vez más espaciado (de 2 s a 5 min).
- Comprueba el tamaño y, si se conoce, la huella SHA-256. No da por buena una página de «acepta las condiciones»
  de un wifi público.
- Lo de más de 30 MB espera al wifi, salvo que la persona diga que use datos. Deja siempre 300 MB libres.
- En Android sigue con la app cerrada (`Downloads.kt`), con su progreso en las notificaciones.

**«Deja el móvil listo»** (`lib/app/offline_kit.dart`) pone en cola lo imprescindible: la IA, tres libros, nueve
vídeos y el mapa de 6 km alrededor.

## Enséñamelo: preguntar con una foto

Desde **Supervivencia** (`lib/app/screens/photo_screen.dart`). Las fotos no salen del móvil.

- **Planta** (`lib/core/saber/plant_eye.dart`): modelo Iris, 9 MB, dentro de la app. En 145 fotos de 25 especies
  acertó 2 de cada 3 a la primera, y 65 de 71 cuando lo dio por claro. No conoce las setas, la cicuta, el nabo
  del diablo ni la mandrágora, y lo dice. Nunca dice que algo se pueda comer.
- **Etiqueta** (`label.dart`): lee fechas y alérgenos de la UE con ML Kit, sin conexión.
- **Lo que hay** (`look.dart`): Gemma 4 describe la foto. Pide 8 GB de memoria. Los avisos de seguridad son
  fijos, no los escribe el modelo. Se le escapan cosas: en las pruebas no vio una víbora camuflada.

## Saber: plantas silvestres

Además de las de abajo, **997 especies de las más vistas en Bélgica** (GBIF), con descripción de
Wikipedia (CC BY-SA) y foto de Commons, solo para reconocerlas: nunca dicen si se comen
(`tool/saber/plantas_belgica/`).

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
alguien se intoxica: botones para llamar al 112 y al Centro Antivenenos belga (070 245 245, 24 h).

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

Debajo de la seguridad, y nunca en su lugar, la conversación y la ficha de cada
planta muestran **fichas de remedios** (`assets/saber/remedios.json`, lógica en
`lib/core/remedies.dart`). Hay 89: 5 de revisiones Cochrane y OMS
(suero oral, miel en quemaduras, en heridas infectadas y en la tos, arándano para prevenir
cistitis) y el resto de las **monografías de la UE de la Agencia Europea de Medicamentos**
(EMA/HMPC), con plantas de Europa y del mundo: de la manzanilla y el sauce al andrografis, el
jengibre o la cúrcuma. Cada una dice de dónde es la planta y cómo conseguirla en Bélgica.
`tool/saber/remedios/construir.py` falla si una cifra de la dosis no está en el texto de la EMA.
Árnica y consuelda, solo por fuera: por boca son tóxicas.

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
- Una planta de la lista negra solo puede tener ficha si es de uso externo y la ficha prohíbe
  tomarla (lo comprueba un test).
- **Qué dicen los estudios.** Cada ficha lleva además un veredicto sobre los ensayos y revisiones
  en personas, con sus citas (todas comprobadas en PubMed) y la fecha de la búsqueda:
  - **Los estudios la respaldan (9):** suero oral, miel en quemaduras y en la tos de los niños,
    arándano para prevenir cistitis, sauce y cayena en la espalda, psyllium y sen en el
    estreñimiento, y consuelda en golpes.
  - **Pruebas débiles (41)** y **sin estudios en personas (38):** solo cuenta su uso tradicional.
  - **Contradicha (1):** equinácea para el resfriado. Se deja para que se sepa.
  - «Sin estudios» no es «no funciona»: es que nadie lo ha medido bien. Un test exige veredicto,
    resumen y citas con enlace en todas.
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

- **Descargas que no se pierden:** van por la cola común (ver [Descargas](#descargas)). Al terminar se abre el libro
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
Deja fuera las armas improvisadas. Se sirve desde un Worker de Cloudflare, igual que las
fotos de plantas (`/saber/…`). Se llama `centinela-mapas` por historia: ya no sirve mapas a la app, pero
**no hay que borrarlo** ni volver a publicarlo sin la carpeta `saber/`.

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
- **Qué no va cifrado, y por qué:** los libros y el histórico de sucesos del vigía
  (datos públicos, de muchos MB; cifrarlos gastaría batería sin proteger nada tuyo), y los
  ajustes (tema).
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
(«Atento. La presión cae rápido»). Tema claro u oscuro. Capturas en
`tool/screenshots/goldens/`.

La cabecera es `CardHeader` y la etiqueta `TagPill` (en `lib/app/ui/components.dart`);
los tamaños y colores, en `lib/app/ui/tokens.dart`.

La barra tiene cuatro pestañas con su nombre siempre a la vista y, al final, el botón rojo
**SOS** (abre la pantalla de emergencia; no llama ni avisa solo). Cada cosa está en un solo
sitio:

- **Hoy** (¿cómo está el día?): cabe en la primera pantalla de un móvil de 360×800, y hay una
  prueba que lo mide. Una frase, tres cosas que han pasado con su efecto para ti, hasta tres
  amenazas (gravedad, etapa y probabilidad si hay cifra) y hasta tres consejos con «Hecho».
  La cuenta está en `Glance` (`lib/core/today.dart`): usa el resumen de la inteligencia y, si
  no lo hay, las situaciones abiertas. A ciegas o sin datos se dice. El resto, en «Ver más».
- **Amenazas** (¿qué puede ir a peor?): por etapas, cada una con su ficha (punto débil, por
  qué, probabilidad, consejos), y los **Pronósticos** abiertos, acertados y fallados.
- **Supervivencia** (¿cómo se sale de esta?): preguntar, qué preparar, cómo estás aquí y
  ahora, brújula, biblioteca y plantas.
- **Más**: buscar, ajustes, mundo, centro de inteligencia, satélite, canales, prensa,
  aciertos y salud.

**La inteligencia** se activa con un botón en Hoy, en los primeros pasos o en Ajustes. Los
nombres de los modelos solo salen en Ajustes → Avanzado.

**Primeros pasos:** tres, y se pueden saltar (inteligencia, permisos con su motivo y a quién
avisar). En una instalación nueva los módulos no arrancan hasta terminarlos, para que los
permisos se pidan con su explicación.

**Huecos para otras partes:** `HomeSlots` (`lib/app/home_slots.dart`) recibe la pantalla de
emergencia, dónde se guardan los contactos y la copia de los pronósticos.

La **nota de calma** parte de 10 y resta por cada alerta distinta de la última
hora: aviso −2,5, crítica −6, informativa −0,5; las que llegan del grupo restan
la mitad. De 8 a 10 es *Tranquilo*, de 5 a 8 *Atento* y por debajo de 5 *Peligro*.
Está en `lib/app/screens/dashboard_model.dart`, con sus tests.

**Tema oscuro (Más → Ajustes → Tema: Auto · Claro · Oscuro):**
- **Auto** sigue al sistema, y muchos móviles ya pasan a oscuro al anochecer.
- **Fondo negro puro:** en pantallas OLED los píxeles negros no gastan batería, y de noche
  la pantalla no deslumbra ni delata tu posición.
- **Sin sombras:** separan los bordes.
- **Persistencia:** la elección se guarda en el móvil.
- **Sin perder estado:** el cambio es en caliente; se reconstruye toda la interfaz sin
  cerrar la pestaña ni perder lo escrito.

Para cambiar el aspecto, toca solo `lib/app/ui/tokens.dart`: allí están las dos paletas
(`Palette.light` y `Palette.dark`). Lo que va encima de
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
- Puntos y caminos: formatos GPX (dominio público, Topografix) y KML (OGC), leídos con `xml` (MIT) y
  `archive` (MIT). `file_picker` (MIT) y `path_provider` (BSD-3).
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

## Historial de versiones

En [CHANGELOG.md](CHANGELOG.md). El centro de inteligencia (v0.46) se describe en
[docs/PLAN_MAESTRO.md](docs/PLAN_MAESTRO.md).

## Siguientes fases previstas

- **Fase 3B — hecho en v0.20:** los avisos oficiales se reparten por la malla. Falta:
  terremotos de EMSC en tiempo real por WebSocket y push de FOSS Public Alert (UnifiedPush).
- **Fase 3C — hecho en v0.20:** pasar libros entre móviles sin internet, con comprobación MD5.
- **Fase 3D — en marcha:** «Pregunta a la biblioteca» ya responde citando las fuentes, con la
  capa de seguridad delante (urgencias, lista negra, confusiones) y 89 fichas de remedios con
  evidencia (EMA, Cochrane, OMS), filtradas por edad y embarazo. Faltan la revisión de las fichas por un sanitario y un modelo
  generativo en el móvil (llama.cpp) que redacte la respuesta a partir de esos párrafos.

- **Wi-Fi Aware en iPhone (iOS 26):** Apple exige emparejar cada par de dispositivos antes
  de conectar y un permiso especial de la cuenta de desarrollador; con Android aún da
  problemas. Se hará cuando sea viable.

## Siguientes módulos previstos

- `sonar`: detección de movimiento a 1–5 m por ultrasonidos (código nativo).
- `audio_watch`: clasificación de sonidos en el dispositivo (motores, pasos, perros).
- Notificaciones locales en iOS.
