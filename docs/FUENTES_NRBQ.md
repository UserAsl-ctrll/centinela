# Fuentes de radiación, química, biológica y decisiones costosas

Esto es **detección y aviso oficial**, no predicción. Todas las fuentes en uso se vieron responder con datos el
**23 de diciembre de 2026** desde GitHub Actions (rama `probe-cbrn`, `tool/probe/`), con el nombre de cliente de la app y
sin saltarse ninguna verificación. Las licencias se anotan como se leyeron; «no leída» quiere decir que no pudimos abrir
las condiciones. Antes de cobrar por la app hay que revisar las originales.

## En uso

| Fuente | Dirección | Formato | Se pide | Última fecha vista | Licencia | ¿Vale para cobrar? |
|---|---|---|---|---|---|---|
| Telerad (FANC, Bélgica), 247 puntos (12 miden agua y no se usan) | `services2.arcgis.com/u7PyKqO7hEPx3GAs/…/Station_WebProj2_1_PROD/FeatureServer/0/query` | JSON | 1 h (dato por hora) | 23/12/2026 07:00 UTC | Sus condiciones: gratis, citando la fuente y **solo para uso personal** ([texto](https://afcn.fgov.be/fr/mentions-legales)). Es la capa de su mapa web, sin documentar | **No sin permiso** (dgcom@fanc.fgov.be); tampoco para distribuirla. Se apaga con `CbrnPart(telerad: false)` |
| Red ODL (BfS, Alemania), 1.678 estaciones | `www.imis.bfs.de/ogc/opendata/ows` · `odlinfo_odl_1h_latest` | GeoJSON (WFS) | 1 h (dato por hora) | 23/12/2026 06:00 UTC | Datos abiertos; sus condiciones citan dl-de/by-2-0 | Sí, citando |
| STUK (Finlandia), 244 estaciones | `opendata.fmi.fi/wfs` · `stuk::observations::external-radiation::latest` | XML (WFS) | 1 h (dato cada 10 min) | 23/12/2026 06:50 UTC | CC BY 4.0 | Sí, citando |
| Lluvia de las últimas 4 h (Open-Meteo) | `api.open-meteo.com/v1/forecast?past_hours=4` | JSON | Solo si un grupo de estaciones ha subido | 23/12/2026 | CC BY 4.0; servicio gratuito no comercial | **No sin plan de pago** |
| BE-Alert, MoWaS, KatWarn y LU-Alert (servidor de KDE) | `alerts.kde.org/alert/area`, `/alert/ID` | CAP 1.2 | 15 min | BE-Alert 22/12/2026; MoWaS 23/12/2026 | Depende de cada emisor; no leídas | Preguntar |
| NL-Alert | `api.public-warning.app/api/v1/providers/nl-alert/alerts` | JSON | 15 min | 11/12/2026 (último mensaje) | CC0 en la web de NL-Alert; la dirección no está documentada | Probable; confirmar |
| Emergency Alerts (Reino Unido) | `www.gov.uk/alerts/feed.atom` | Atom | 1 h | Canal renovado el 23/12/2026; última alerta 14/08/2026 | Open Government Licence | Sí, citando |
| OIEA, titulares | `www.iaea.org/feeds/topnews` | RSS | 1 h | 21/12/2026 | No leída (la página pide verificación) | Titular y enlace; preguntar |
| OPAQ, titulares | `www.opcw.org/rss.xml` | RSS | 1 h | 17/12/2026 | No leída | Titular y enlace; preguntar |
| OMS, brotes | `www.who.int/api/news/diseaseoutbreaknews` | JSON | 6 h | 20/12/2026 | CC BY-NC-SA 3.0 IGO | **No**; solo titular y enlace |
| ECDC, noticias, brotes y evaluaciones | `www.ecdc.europa.eu/en/taxonomy/term/{1307,1310,1295}/feed` | RSS | 1 h | 16/12, 4/12 y 30/11/2026 | Aviso legal con condiciones de reproducción; no leídas enteras | Titular y enlace; confirmar |
| Consejos de viaje, Reino Unido | `www.gov.uk/api/content/foreign-travel-advice[/país]` | JSON | 6 h, solo páginas cambiadas | 22/12/2026 | Open Government Licence | Sí, citando |
| Consejos de viaje, Países Bajos, 226 países | `opendata.nederlandwereldwijd.nl/v2/…/traveladvice` | JSON | 24 h (unos 200 kB) | 17/12/2026 | Portal de datos abiertos; condiciones no leídas | Confirmar |
| Consejos de viaje, EE. UU., 218 avisos | `cadataapi.state.gov/api/TravelAdvisories` | JSON | 6 h | 21/12/2026 | Condiciones no leídas (página bloqueada) | Confirmar |
| Avisos de viaje, Alemania, 200 países | `www.auswaertiges-amt.de/opendata/travelwarning` | JSON | 6 h | 23/12/2026 | Condiciones no leídas (la página pide verificación) | Confirmar |
| Consejos de viaje, Bélgica, 17 países | `diplomatie.belgium.be/nl/landen/…/laatste-update-…` | HTML | 6 h, 4 páginas por turno | 17/12/2026 | CC0 | Sí |
| Zonas de conflicto aéreo (EASA) | `www.easa.europa.eu/…/czibs/feed.xml` | RSS | 6 h | 30/09/2026 (último boletín; canal al día) | No leída | Titular y enlace; confirmar |
| Zonas de riesgo de guerra para barcos (Joint War Committee) | `lmalloyds.com/specialist-areas/underwriting/listed-areas/` | HTML | 24 h | JWLA-035, septiembre de 2026 | «Documento público»; el uso es cosa de quien lo usa | Solo número y enlace |

Gasto aproximado: 4 o 5 MB al día, casi la mitad la red alemana.

## Probadas y descartadas

| Fuente | Por qué no |
|---|---|
| EURDEP / REMon (Comisión Europea) | Todo el servicio cerrado hasta el 4 de enero («temporary unavailability»). Además, sus datos piden permiso de cada país |
| Téléray (ASNR, Francia) | Solo una aplicación web; sin datos abiertos ni condiciones publicadas |
| RIVM (Países Bajos) | Su servicio de mapas solo tiene una capa de radiación de 2011; no encontramos datos actuales abiertos |
| NADAM (Suiza) | No está en el catálogo federal de datos abiertos consultado |
| Safecast | Medidas de aficionados; la última cerca de Bruselas era de febrero |
| Página propia de BE-Alert (`publicalerts.be`) | No responde desde fuera; los avisos llegan por el servidor de KDE |
| RSS de la FANC y del Centro de Crisis belga | Páginas viejas o noticias generales (la última, del 30 de septiembre) |
| NEWS del OIEA (sucesos INES) | La página se lee, pero su RSS da error 500; los sucesos llegan con semanas de retraso |
| Informe semanal del ECDC por RSS | Parado desde el 16 de octubre |
| Consejos de viaje de Canadá y Francia | Canadá: fichero de hace dos semanas. Francia: el RSS ya no existe |
| NOTAM (NATS, Reino Unido) | Responde, pero solo cubre el Reino Unido y no vimos condiciones de uso. No hay fuente europea gratuita |
| Tsunamis (PTWC y NTWC, EE. UU.) | Responden, pero cubren el Pacífico y América. El centro del Mediterráneo (INGV) no tiene canal legible. GDACS ya los trae |
| Volcanes (Smithsonian, VAAC de Toulouse) | Smithsonian: parado desde el 2 de diciembre. Toulouse: página de 1 MB sin canal ligero. GDACS ya los trae |
| Crecidas y sequía (EFAS, GloFAS, EDO) | EFAS publica con 30 días de retraso; los otros son mapas sin datos sencillos |

## Reglas del detector de radiación

Son criterio propio y prudente: no hay un umbral oficial publicado para esto, y **no se han probado con una emergencia real**.

1. Cada estación se compara con su mediana de los últimos días (una muestra cada 6 h; hacen falta 8, unos dos días). Se sale
   de lo suyo si la supera en 40 nSv/h, en la mitad o en cinco veces su variación habitual, lo que sea mayor.
2. Mientras se aprende, solo cuenta una lectura de 600 nSv/h o más (lo natural va de 50 a 200, según el BfS).
3. Hacen falta tres estaciones a menos de 50 km unas de otras, con dos lecturas seguidas altas.
4. Si ha llovido en las últimas cuatro horas, o no se sabe, no se da por bueno. La excepción es una subida de cuatro veces lo
   normal y más de 300 nSv/h en tres estaciones.
5. Si sube más de media red a la vez, se trata como posible fallo o cambio de cálculo.
6. Sin una lectura de menos de cuatro horas a menos de 60 km se dice «sin datos».
7. Un grupo confirmado solo se cierra cuando sus estaciones responden y vuelven a lo suyo.

## Qué clase de prueba es cada cosa

- Medición: un grupo de estaciones confirmado.
- Oficial: solo una alerta que pide protegerse y a menos de 60 km de ti (o de tu país, si no trae zona).
- Declaraciones: los comunicados de OIEA, OPAQ, OMS y ECDC, y las alertas lejanas. Así un comunicado no hace sonar el
  teléfono por sí solo.
- Decisión costosa: consejos de viaje que suben de nivel, avisos nuevos de la EASA y cambios de la lista marítima.

Bélgica no publica un nivel numérico: se lee de su frase oficial («alle reizen… afgeraden»). Una subida de nivel no dice
hacia dónde va la situación; una revisión de la EASA o de la lista marítima puede ser a mejor.
