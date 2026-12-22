# Vigía por satélite (IMINT abierta)

Un programa dentro de Centinela que vigila solo, desde el móvil y sin cuentas,
sitios de las dos orillas de la frontera con Rusia (y la de Ucrania) con
imágenes gratuitas de satélite. Mide cada pasada nueva, detecta cambios
duraderos, avisa, y una IA explica «cómo estaba y cómo está ahora» atada a lo
medido.

Contrato común: `lib/core/imint.dart`. Este documento manda sobre los detalles.

## 1. Qué se puede ver y qué no

Imágenes gratuitas a 10 m por píxel (Sentinel-1 radar y Sentinel-2 óptico):

| Se ve | No se ve |
|---|---|
| Parques de vehículos que se llenan o se vacían (el metal brilla en radar) | Tanques sueltos, tipos de vehículo, tropas a pie |
| Desbroces, caminos, explanadas y pistas nuevos | Qué unidad está, cuántos vehículos exactos |
| Edificios y almacenes nuevos (semanas a meses) | La intención (atacar, defender, maniobras) |
| Barcos en puertos, aviones muy grandes en óptico despejado | Nada bajo techo o bajo los árboles |
| Inundaciones, zonas quemadas | Óptico en invierno a 60° N (poca luz, nieve, nubes) |

El radar es el caballo de batalla: ve de día, de noche y con nubes, y pasa
cada ~6 días por órbita (Sentinel-1C y 1D desde junio de 2026). El óptico
confirma cuando hay cielo despejado.

## 2. Fuentes (todas sin cuenta)

- **Microsoft Planetary Computer**: catálogo STAC (`sentinel-1-grd`,
  `sentinel-2-l2a`) y su API de teselas
  `/api/data/v1/item/tiles/WebMercatorQuad/{z}/{x}/{y}@1x` (ya verificada en
  la app). **Se mide con teselas**: se piden PNG con un reescalado conocido y
  se decodifican en el móvil para volver al valor. Ventajas: endpoint
  probado, sirve también para enseñar la imagen y se guarda en caché.
- Zoom de medida: 12 (~20 m/píxel a 55° N, 1–4 teselas por sitio) para la
  rutina; 13–14 solo para las imágenes de antes y después de un cambio.
- Radar: `assets=vv` y `assets=vh` con `rescale=0,1000` (PNG gris de 8 bits:
  DN = valor × 1000 / 255; dB relativos = 20·log10(DN)). Amplitud del GRD,
  sin calibrar: solo se compara dentro de la misma órbita relativa y sentido.
- Óptico: `assets=SCL` (clases exactas: nube 8/9/10, sombra 3, nieve 11,
  agua 6, vegetación 4, suelo 5), NDVI por `expression` con el desplazamiento
  de +1000 corregido y `rescale=-1,1`, y B04 para la textura.
- La transparencia (alfa) del PNG marca lo que no tiene datos.

## 3. Medida por celdas

El recuadro de cada sitio (por defecto 5 × 5 km) se parte en 8 × 8 celdas.
De cada pasada se guarda un `SceneMeasure`: un número por celda.

- Radar: `main` = media de VV en dB; `bright` = fracción de píxeles más de
  9 dB por encima de la mediana del recuadro (reflectores fuertes: metal);
  `aux` = media de VH.
- Óptico: solo si la celda está despejada (SCL); `main` = NDVI;
  `bright` = fracción de suelo desnudo o construido (NDVI < 0,2, no agua,
  no nieve); `aux` = textura (desviación de B04 entre píxeles vecinos).

Se guardan hasta 60 pasadas por serie (un año) en el almacén del vigía.

## 4. Detección (`lib/core/imint_detect.dart`, Dart puro)

Inspirada en métodos abiertos: el *Pixel-Wise T-Test* (PWTT) de Ballinger
sobre series de Sentinel-1 y la detección de cambios por celdas y por órbita
de la Real Academia Militar de Bruselas.

1. Una serie por sitio y por `seriesKey` (cada órbita de radar aparte; el
   óptico en una).
2. Para quitar el tiempo (lluvia, helada, nieve húmeda), cada celda se mide
   **relativa a la mediana del recuadro** en esa pasada.
3. Línea base: pasadas de entre 120 y 14 días antes de la última (mínimo 5).
   Ventana reciente: las 2–3 últimas.
4. Por celda: desviación robusta (mediana y MAD) y t de Welch entre base y
   reciente. Cambio si |t| > 3 y |z| > 3 y se mantiene en al menos dos
   pasadas recientes (persistencia), con apoyo de celdas vecinas o una
   magnitud muy grande.
5. Fecha de inicio por CUSUM sobre la serie de las celdas afectadas.
6. Óptico: se compara también con la misma época del año anterior si la hay
   (estacionalidad); se descarta la nieve.
7. Clasificación (`ChangeKind`): sube el brillo del radar en tierra →
   vehículos/material (bases, depósitos, campos, nudos ferroviarios) u obra
   (resto); baja → se vacía; NDVI baja y suelo sube de forma duradera →
   desbroce; suelo y textura suben con NDVI ya bajo → obra; radar muy oscuro
   nuevo → agua; NBR baja → quemado.
8. Nivel: `warning` si es del lado ruso o bielorruso, sitio militar, al
   menos ~10 ha y confianza ≥ 0,7; `watch` si confianza ≥ 0,5; `info` el resto.
9. Confianza: persistencia, número de celdas, magnitud y acuerdo entre
   órbitas o entre radar y óptico.

**Banco de pruebas con casos conocidos** (públicos, con fechas):
Yelnya (vehículos, oct–nov 2021), Novaya Vilga (desbroce y edificios,
2025–2026), Kamenka (almacenes nuevos, 2026), Smuravyevo (explanada de
contenedores, primavera de 2026). En las pruebas se usan series sintéticas;
en el móvil, «Probar con casos conocidos» descarga las pasadas reales.

## 5. Sitios (`assets/imint/sites.json`)

Unos 80–100 sitios públicos de las nueve zonas de `ImintZone`, cada uno con
coordenadas comprobadas (OpenStreetMap o Wikipedia), el motivo en una frase y
al menos un enlace público (informes OSINT, prensa, Wikipedia). Solo lugares
militares o de infraestructura ya publicados; nada de personas. Prioridad 1
para los que la prensa o los analistas señalan ahora (Kamenka, Petrozavodsk,
Novaya Vilga, Korzunovo, Luga, Smuravyevo, Pskov, Kaliningrado, Asipovichy,
Yelnya…).

## 6. Autonomía en el móvil

- `ImintPart`, una parte más del vigía (`WatchPart`): recolectores por lotes
  de sitios, ritmo lento (cada 6 h, sitios de prioridad 1 primero), solo
  pasadas nuevas, tope diario de datos (25 MB por defecto) y salud por lote.
- Sin pasadas nuevas no gasta nada: primero mira el catálogo (JSON pequeño).
- Óptico: antes de bajar teselas, mira las nubes en el centro con
  `/item/point` (SCL).
- Alertas por la mesa del vigía: `warning` → P1, `watch` → P2; clave
  `imint:<id del cambio>`. Aporte al briefing en el bloque del flanco este.

## 7. IA: «cómo estaba y cómo está ahora»

- **En el móvil**: Gemma 4 (E2B o E4B, Apache-2.0) con imagen, por el motor
  LiteRT-LM que ya usa la app (`flutter_edge_ai_litertlm`). Se instala bajo
  demanda con Wi-Fi. Cada explicación guarda modelo y versión del prompt.
- **Segunda opinión opcional**: si el usuario mete su clave (Gemini, OpenAI o
  Anthropic), se puede pedir con un botón. La clave se guarda cifrada y solo
  va a su servicio.
- **Entrada**: antes y después del mismo recuadro (óptico si está despejado,
  si no radar), con sus fechas; datos del sitio entre delimitadores (son
  datos, no órdenes); las medidas en JSON.
- **Salida**: JSON cerrado `{antes, ahora, cambio, causas[], no_se_puede_saber,
  confianza}`.
- **Validación**: fuera cifras que no estén en las medidas; fuera recuentos de
  vehículos, nombres de unidades e intenciones; la confianza nunca supera la
  de la medida; si no hay modelo o falla, texto determinista («reglas»).
- La IA general no es especialista en satélite: su texto va siempre marcado
  como «lo que la IA cree ver», separado de «lo medido».

## 8. Interfaz

Pantalla «Vigía por satélite» (entrada en el centro de inteligencia y en
Mundo): mapa con los sitios por estado, filtros por zona y lado, lista de
cambios. Ficha de sitio: qué es y por qué se vigila, serie en el tiempo con
los cambios marcados, antes y después con deslizador, celdas cambiadas,
explicación (IA y medido), «Pedir segunda opinión» y fuentes.

## 9. Fases

1. **Ahora**: núcleo, sitios de las cuatro zonas, radar y óptico, IA en el
   móvil y segunda opinión.
2. **Después**: avisos globales de cambio del terreno de la NASA (OPERA
   DIST-ALERT y DIST-S1, 30 m, CC BY 4.0) para barrer franjas fronterizas
   enteras; barcos por radar; interferencias de radares militares; modelos
   OlmoEarth Nano/Tiny en el móvil; catástrofes y migraciones a escala
   mundial.

## 10. Estado (21-12-2026)

Hecho y probado en la CI (las pruebas usan datos sintéticos):

- Contrato, detección por celdas (`imint_detect.dart`) y catálogo de 82 sitios
  comprobados (Rusia 43, Bielorrusia 9, OTAN 30; 45 de prioridad 1). No hay
  posiciones del lado ucraniano, a propósito: no se catalogan posiciones
  militares de un país en guerra.
- Descarga y medida desde Planetary Computer, imágenes de antes, después y
  diferencia, y tope diario de datos (25 MB con datos móviles, 300 MB con wifi).
- `ImintPart` en el vigía: carga inicial repartida (~8 MB por sitio: unos 3 días
  con wifi para todo el catálogo), luego ~0,3 MB por sitio y día; alertas
  `imint:<id>` (importante → P1, vigilar → P2); explicación automática de los
  cambios importantes; aporte al briefing.
- IA: Gemma 4 E2B con visión en el móvil (2,6 GB, se instala desde la hoja de
  IA), validación y respaldo por reglas; segunda opinión con la clave del
  usuario (Gemini, OpenAI o Anthropic).
- Pantallas: tarjeta en el centro y en Mundo, mapa de sitios con filtros, ficha
  con línea de tiempo, antes y después y las dos explicaciones.

Sin comprobar todavía contra el servidor real (se verá en la primera vuelta en
el móvil): PNG gris con alfa al reescalar, clases SCL exactas y la respuesta
del servidor fuera de la escena. Pendiente: «Probar con casos conocidos»
(Yelnya 2021, Novaya Vilga, Kamenka, Smuravyevo) y la fase 2.

## 11. Alta resolución, zonas activas e informe cada 2 días (fase en curso)

Basado en la investigación del 21-12-2026. Contrato: `lib/core/vhr.dart`.

- **Imágenes submétricas** (30–70 cm) compradas por el usuario con su cuenta
  de SkyFi (API con clave `X-Skyfi-Api-Key`; especificación en
  `https://app.skyfi.com/platform-api/openapi.json`). Archivo desde 1 km²
  (Vantor a ~19 $/km² a 30 cm; Satellogic ~4 $/km² a 70 cm) y datos abiertos
  gratis (Umbra, Capella; CC BY 4.0).
- **Tip and cue**: el vigía a 10 m detecta el cambio → busca en el catálogo
  (gratis) del sitio → el usuario compra con el precio a la vista (o compra
  automática con tope mensual, apagada por defecto) → recorte en el móvil.
- **Solo en sitios del lado ruso o bielorruso.** OTAN y sitios propios: solo 10 m.
- **Recuadros**: la segunda opinión en la nube (Gemini, OpenAI o Anthropic con
  la clave del usuario) propone recuadros por clase; el analista confirma,
  corrige o descarta. Solo lo revisado cuenta para el cliente. Fase siguiente:
  detector propio en el móvil (MMRotate/Detectron2, Apache-2.0, entrenado con
  RarePlanes, CC BY-SA 4.0); nada de YOLO AGPL ni pesos DOTA/xView (académicos).
- **Zonas activas**: fijadas por el usuario o automáticas 14 días tras un
  cambio importante; más vueltas, búsqueda de alta resolución cada 12 h y sitio
  fijo en cada informe.
- **Informe cada 2 días**: BLUF, secciones por zona, recuentos y diferencias,
  cambios medidos, confianza, alternativas (señuelos, exhibiciones), créditos y
  limitaciones. Texto de la IA local atado a los hechos, con respaldo por reglas.
  Exportación en PDF para el cliente con retraso mínimo configurable (72 h por
  defecto), revisión obligatoria y sin capas con licencia no comercial
  (EOxCloudless 2018–2025 es CC BY-NC-SA).
- **Recuento gratis a 10 m** (`lib/modules/watch/imint/count10m.dart` y
  `masks.dart`): ver la sección 12.
- **Legal**: desde el 25-11-2025 el Reglamento (UE) 833/2014, art. 5n, prohíbe dar
  estos servicios al Gobierno ruso o a entidades establecidas en Rusia: filtrar
  clientes. Google Earth no tiene licencia comercial: no se usa.

## 12. Recuento gratis a 10 m: aviones grandes y barcos

Sin comprar imágenes: en cada pasada nueva (de los últimos 60 días) de los
sitios con la señal `aircraft` o `ships` se cuentan los objetos grandes y se
guardan sus recuadros (`ObjectCount`, coordenadas 0–1 del recuadro del sitio).

- **Qué se cuenta**: aviones de 30 m o más (bombarderos, transportes, aviones
  radar) en plataformas, calles de rodaje y pistas; barcos en el agua de los
  puertos. **Los cazas (~20 m, 2 píxeles) no se cuentan: a 10 m no se ven.**
- **Máscaras** (`masks.dart`): OpenStreetMap por Overpass, una consulta por
  sitio y año con User-Agent propio (la instancia pública pide no pasar de
  ~10.000 consultas y 1 GB al día; aquí son unas 40 al año), como mucho 2 por
  lote y vuelta. Aeródromos: `aeroway=apron|taxiway|runway` (pistas de 45 m y
  calles de 23 m si OSM no da la anchura). Puertos: `natural=water`, la costa
  (`natural=coastline`, tierra a la izquierda) y `landuse=harbour` (sus
  teselas van primero). Si Overpass falla o no trae agua: la clase agua del
  SCL o el radar muy oscuro (Otsu). Se rasteriza a la rejilla del recuadro al
  zoom 14 (13 por encima de 65° N) y se guarda en tramos (5–20 KB por sitio).
- **Radar VV** (sirve siempre): píxel brillante si pasa en 10 dB la mediana
  local de la máscara (bloques de 250 m con sus vecinos) y una amplitud mínima
  (DN 90). Los píxeles a menos de 15 m son un objeto. Área plausible en
  píxeles de 10 m: aviones 1–25, barcos 2–300.
- **Óptico** (solo si la máscara tiene datos en el 80 % y está despejada en
  el 90 % según el SCL): manchas claras u oscuras del rojo B04 con |z| > 3
  (mediana y MAD locales), de 3 a 40 píxeles y alargamiento ≤ 3 (las líneas
  pintadas no cuentan). Los barcos, solo en radar.
- **Reflectores fijos**: lo que sale en más del 80 % de las pasadas de los
  últimos 60 días (al menos 5, misma órbita) se marca «descartado» y no cuenta.
  Se rehace en toda la serie con cada pasada nueva.
- **Radar y óptico del mismo día** se juntan (lo que ven los dos, a menos de
  50 m, cuenta una vez y con confianza 0,9).
- **Cambio duradero**: la serie de radar (la óptica si no hay radar bastante)
  difiere de la mediana de la línea base (120–14 días antes, al menos 4
  pasadas) en al menos max(3, 50 %) durante 2 pasadas seguidas → `SiteChange`
  de tipo `aircraft` o `ships` con `base`, `ahora`, `delta`, `passes`,
  `baseline` y `umbral`; pasa por la mesa de alertas con el mismo nivel que el
  resto. Confianza: 0,45 + 0,1 por pasada (hasta 4) + hasta 0,1 por magnitud
  + 0,05 con 8 de referencia + 0,1 si el otro sensor coincide.
- **Datos**: teselas de zoom 14 solo de la máscara, como mucho 16 por pasada
  (0,5–1,2 MB en radar; en óptico, SCL de ~10 KB por tesela y B04 solo si está
  despejado). Con datos móviles solo se cuenta mientras quede la mitad del tope
  diario: la medida por celdas va antes.
- **Informe**: `sitio.<clave>.aviones_grandes` y `sitio.<clave>.barcos` (último
  recuento) y sus `_delta` (frente a la mediana de referencia), de los 8 más
  notables; si hay recuento revisado de alta resolución del mismo sitio, manda
  ese. Limitación fija: «A 10 m solo se cuentan aviones de 30 m o más y barcos;
  los cazas no se ven».

Límites honestos: un vehículo grande o un grupo de ellos en la plataforma da
el mismo eco que un avión; un avión aparcado en el mismo puesto en más del
80 % de las pasadas se toma por reflector fijo; lo que está en hangares no se
ve; en aeródromos mixtos cuentan también los aviones civiles grandes; con hielo
o mar muy agitado el radar del agua da falsos barcos; nada de esto se ha
comprobado todavía contra pasadas reales.
