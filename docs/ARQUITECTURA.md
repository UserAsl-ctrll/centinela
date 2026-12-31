# Centinela debe medir, no adivinar guerras

**Lo que haría increíble a Centinela no es tener más mapas ni más capas, sino una sola columna vertebral que convierta cada señal en una valoración medida, explicada y accionable.** Ningún sistema puede prometer que avisará de una guerra. El mejor modelo publicado que encontramos, aplicado a países con más de cinco años de paz y mirando a 12 meses, acierta una de cada cinco alarmas y detecta uno de cada cinco conflictos nuevos ([Cambridge/Janeway](https://www.janeway.econ.cam.ac.uk/working-paper-pdfs/jiwp2402.pdf)). La certidumbre que sí puedes ofrecer es saber cómo de probable es algo, cómo de segura es esa estimación, qué no se está viendo, qué la cambiaría y qué hacer ahora. En los productos que pudimos comprobar, ninguno combina pocos avisos, probabilidades bien ajustadas, impacto en tu hogar y un historial público de aciertos y fallos. Centinela ya tiene muchas piezas buenas, pero están repartidas en dos motores paralelos, y el tablero que vigila señales de guerra no puede avisar. El orden correcto es arreglar los avisos que se pierden, unificar, empezar a puntuar los pronósticos y solo después añadir capas. La decisión principal es tuya: aceptar o no un servidor pequeño y opcional.

*Cómo leer este informe: los hechos externos llevan enlace. Lo marcado como «propuesta» es criterio de diseño nuestro, no un resultado demostrado. Lo que se dice del código de Centinela viene de leerlo (versión 0.63.1), no de ejecutarlo.*

## Qué se puede anticipar de verdad, y qué no

Centinela debería ofrecer tres productos separados, con nombre y aspecto diferentes, porque mezclarlos en una misma «alerta» engaña.

| Producto | Para qué sirve | Antelación realista |
|---|---|---|
| **Pronóstico** | Peligros naturales con aviso previo real | Crecidas de ríos: días. Temporales de invierno: 2-4 días con confianza. Olas de calor: de unos días a 2 semanas. Lluvias torrenciales: de menos de 1 a unas 6 horas ([Merz et al.](https://oceanrep.geomar.de/id/eprint/50379/1/Merz%20et%20al..pdf)) |
| **Detección rápida** | Ciberataques, explosiones, apagones, radiación | Ninguna: avisa cuando ya ha empezado. En radiación, la mayoría de lecturas europeas llega en unas dos horas ([ESSD](https://essd.copernicus.org/articles/12/109/2020/essd-12-109-2020.html)) |
| **Perspectiva de riesgo** | Guerra, sabotaje, presión híbrida (hostilidad sin guerra declarada) | Semanas o meses, como «más riesgo de lo normal». Nunca una fecha |

La invasión de Ucrania muestra el límite. Las señales existían: tropas que no volvieron a sus bases tras unas maniobras, logística y suministros de sangre acercándose a la frontera. **La capacidad se leyó bien; el momento, no**: se señalaron el 20 de enero y el 16 de febrero, y el ataque llegó el 24. Además, en la primavera de 2021 hubo una concentración de tropas parecida sin invasión ese año ([Brunel](https://bura.brunel.ac.uk/bitstream/2438/28506/5/FullText.pdf)). Por eso Centinela debe mostrar por separado «los medios están» y «la decisión se desconoce».

También hay un límite aritmético. Supongamos un detector excelente que revisa cada día un suceso que ocurre una vez cada diez años, lo detecta el 90 % de las veces y se equivoca solo el 1 % de los días. **Aun así, solo un 2,4 % de sus alarmas serían reales: unas 40 falsas por cada verdadera** (cálculo propio, con cifras ilustrativas). Le pasa a cualquier sistema con sucesos raros; por eso hacen falta niveles graduados, confirmación independiente e historial público.

Bélgica es, por definición, un caso difícil: lleva mucho más de cinco años en paz. No encontramos ninguna fuente que respalde una probabilidad fiable de guerra allí calculada por un modelo. En ese caso lo honesto es decir «no podemos estimarla» y enseñar qué indicadores se han salido de lo normal.

## Las mejores plataformas ven mucho y demuestran poco

| Plataforma | Lo que hace bien | Precio visto | Dónde se queda corta |
|---|---|---|---|
| Dataminr First Alert | Detecta sucesos en tiempo real cruzando redes, cámaras y sensores ([Media Copilot](https://mediacopilot.ai/can-you-trust-dataminr-with-your-breaking-news-workflow/)) | 30.000 $ por usuario y año ([AWS](https://aws.amazon.com/marketplace/pp/prodview-7eav2xsxvnupy)) | Sus usuarios se quejan de exceso de avisos |
| Recorded Future | Inteligencia de ciberamenazas para grandes empresas | Desde 275.000 $ al año en el tramo listado ([AWS](https://aws.amazon.com/marketplace/pp/prodview-tvuivwlo5bgz6)) | La geopolítica se paga aparte |
| Seerist | Estabilidad de más de 190 países y sucesos confirmados por personas | 75.000 $ al año, mínimo 5 usuarios ([AWS](https://aws.amazon.com/marketplace/pp/prodview-rwny7yfqed4ey)) | Pensada para empresas, no para hogares |
| World Monitor | Muchas capas en un mapa y código abierto ([README](https://raw.githubusercontent.com/koala73/worldmonitor/main/README.md)) | Código gratis; plan de pago no verificado | Publica pronósticos, pero retiró sus puntuaciones |
| Steadbeam (iOS) | Hogar, nacionalidades y lugares, guardados en el móvil | 6,99 $ al mes ([App Store](https://apps.apple.com/app/id6818275667)) | Niveles 1-7 sin probabilidad; avisos oficiales de EE. UU. y Canadá |
| War Forecast (iOS) | Probabilidad de conflicto con avisos | 1,99 $ al mes ([App Store](https://apps.apple.com/sb/app/war-forecast/id6479538872)) | No explica su método ni su acierto |
| ACLED CAST | Pronóstico de violencia comparado con lo ocurrido ([informe](https://acleddata.com/wp-content/data-viz/cast-report/may-2025/report_may25.html)) | No comprobado | Buen total mundial, fallos grandes en países clave |

El caso más instructivo es World Monitor. En julio de 2026 publicó la nota de sus pronósticos ([blog](https://www.worldmonitor.app/blog/posts/ai-forecast-accuracy-brier-scorecard-worldmonitor/)). **En octubre la retiró**, tras encontrar tres errores: daba por «no ocurrido» lo que no pudo comprobar, contaba pronósticos dos veces y puntuaba una probabilidad distinta de la publicada ([página de precisión](https://www.worldmonitor.app/accuracy/)). Llevar un historial es difícil; reconocer el error en público es una práctica que conviene copiar.

En velocidad, cobertura o acceso a fuentes restringidas no vas a ganar a quien cobra 30.000 $ por usuario. **Puedes ganar en criterio, honestidad medida, relevancia para un hogar europeo y privacidad.** El hueco es estrecho: Steadbeam podría cerrar parte de él. No comprobamos Crisis24, Stratfor/RANE, Janes, Palantir, CrisisWatch ni el historial de Metaculus. Lo que dice la tabla procede sobre todo de los propios fabricantes; no encontramos evaluaciones independientes de los productos comerciales. No conviene, por tanto, anunciar que «nadie lo hace».

## La regla que sustituye a las noticias por países

En una prueba de dos semanas sobre alertas sanitarias, una lista de 56 fuentes captó 15 de 20 señales relevantes; otra de más de 1.000 fuentes captó 16. **La lista enorme exigió revisar 35.546 artículos en vez de 1.138** ([Instituto Robert Koch](https://pmc.ncbi.nlm.nih.gov/articles/PMC12881845/)).

**Propuesta de diseño: la noticia deja de ser un producto y pasa a ser una prueba.** El país deja de ser una sección y pasa a ser un actor o un lugar. Un contenido entra solo si cumple al menos una de estas cuatro condiciones: cruza fronteras; cambia la capacidad de un Estado o una alianza para actuar; daña un sistema del que dependen muchos (energía, redes, puertos, salud, pagos); o modifica un indicador de una situación que ya se vigila.

| Entra | Se queda fuera |
|---|---|
| Despliegues, maniobras que no terminan, movilización, cambios de postura nuclear | Desfiles y declaraciones sin ningún hecho detrás |
| Sanciones, ruptura de tratados, controles a la exportación de chips o minerales | Política interna, encuestas y escándalos sin efecto exterior ni sistémico |
| Elecciones, si cambian alianzas, sanciones o despliegues | La campaña diaria y el resto de elecciones |
| Huelga que paraliza puertos, trenes o energía | Protesta local sin efecto en cadena |
| Ciberataque a un proveedor compartido o a un servicio esencial | Estafa o filtración aislada |
| Atentado o asesinato atribuido a un Estado o con riesgo de escalada | Sucesos, crimen común, juicios de famosos, deportes |

Lo dudoso no se borra: va a un cajón de «señales débiles», porque a veces lo raro es lo importante. La portada muestra **situaciones abiertas** («presión sobre el flanco báltico», «campaña contra proveedores informáticos»), no titulares.

## La arquitectura: una columna y capas que se enchufan

**Propuesta de diseño.** Todas las capas recorren el mismo camino. Añadir la química no crea otro tablero ni otra puntuación: enchufa nuevas señales a la misma columna.

```
Señal → Origen → Suceso → Pruebas → Explicaciones → Pronóstico → UNA decisión → Explicación
bruta   único                      rivales         puntuado     de aviso       y acción
                 ↑ en cada paso: ¿qué fuentes faltan? → «vigilando a ciegas»
```

| Paso | Qué hace, en claro |
|---|---|
| Señal bruta | Guarda dato, hora, fuente y licencia, para poder revisarlo todo |
| Origen único | Diez medios que copian una agencia cuentan como **uno** |
| Suceso | Reúne lo que habla del mismo hecho en un solo hilo |
| Pruebas | Separa lo físico o costoso (evacuar, cancelar vuelos) de las palabras, que solas no pasan de «Vigilar» |
| Explicaciones rivales | Ataque, maniobra, accidente, error y siempre «otra cosa» |
| Pronóstico puntuado | Congela pregunta, plazo, probabilidad y regla para saber después si acertó |
| Una decisión | Un solo mostrador decide si suena |
| Explicación y acción | Dice qué pasa, por qué, qué falta y qué hacer |

La probabilidad la calcula una regla fija y revisable, no la IA: parte de la frecuencia normal del suceso y se mueve con cada origen independiente. Por eso contar bien los orígenes lo cambia todo. Si partes de un 2 % y llega una señal diez veces más propia de una amenaza real que de un día normal, subes al 17 %. Si tres medios repiten esa señal y los cuentas como tres, saltas al 95 % (cálculo propio). A la IA le ocurre lo mismo: en un experimento, enseñar tres copias idénticas en lugar de una elevó la aceptación de datos falsos **del 6 % al 71 %** en un modelo pequeño ([arXiv 2611.09203](https://arxiv.org/pdf/2611.09203)).

Las explicaciones rivales sirven para pensar, no para calcular. En una prueba con 50 analistas británicos, la técnica más conocida para comparar hipótesis no mejoró el acierto. Promediar juicios y obligar a que las probabilidades sumaran 100 % sí lo hizo, con un 61 % menos de error ([Mandel et al.](https://www.cambridge.org/core/product/1530E9DAE8F42B2E8FC2B5FE374DB50F/core-reader)).

### Cuando no ve, lo dice

Cada fuente tendría un ritmo esperado, y cada valoración diría cuántas fuentes respondieron. Por debajo de un mínimo, la app no muestra «riesgo bajo», sino **«vigilando a ciegas desde las 06:10»**. El riesgo es real: en el estudio alemán, solo 35 de las 56 fuentes elegidas seguían activas meses después ([Instituto Robert Koch](https://pmc.ncbi.nlm.nih.gov/articles/PMC12881845/)).

### Un solo mostrador, cuatro niveles

Propuesta: **Vigilar** (solo en el resumen), **Preparar** (agrupado), **Actuar** (suena) y **Emergencia oficial** (suena siempre). «Actuar» exige una fuente oficial o dos orígenes independientes de tipo distinto. Lo que excede el cupo diario pasa a una cola; nunca se borra. Todo aviso puede actualizarse, corregirse o cancelarse por el mismo canal. Cancelar importa: en la falsa alarma de misiles de Hawái, el desmentido tardó 38 minutos y la ansiedad expresada en Twitter creció hasta que llegó ([APA](https://www.apa.org/news/press/releases/2019/07/missile-alarm-stressful-hawaiians)).

### La IA ayuda, pero no manda

| La IA puede | La IA nunca |
|---|---|
| Traducir y extraer quién, qué y dónde, citando el texto literal | Fijar o modificar una probabilidad |
| Redactar el resumen a partir de datos ya comprobados | Decidir o disparar un aviso |
| Hacer de abogado del diablo: qué falta, qué otra explicación cabe | Decidir si dos fuentes son independientes |
| Señalar algo para que se revise | Dar consejos médicos o de evacuación propios |

El motivo es práctico. Unos investigadores esquivaron doce defensas publicadas contra textos que manipulan a la IA, la mayoría con más del 90 % de éxito ([arXiv 2510.09023](https://arxiv.org/html/2510.09023v1)). Si la IA no tiene poder para avisar, engañarla hace mucho menos daño. Centinela ya sigue esta regla y debe conservarla.

### Solo móvil o servidor pequeño

> **Hecho (31-12-2026):** ya hay servidor opcional, gratis y sin claves. Ver [CENTRAL.md](CENTRAL.md). Caduca a los 50 minutos y rechaza paquetes dañados o viejos; no lleva firma propia y no despierta el móvil: es el móvil el que pregunta.

Con un servidor opcional, un único punto recoge las fuentes, quita copias y publica un paquete igual para todos. El paquete va **firmado** (un sello digital que delata cualquier cambio) y **caduca**, porque un atacante también puede reenviar la calma de ayer; las guías de seguridad describen precisamente ese ataque ([TUF](https://theupdateframework.io/security/)). Tu hogar, tu lugar y tus dependencias no salen del teléfono.

| | Solo móvil | Servidor opcional + móvil |
|---|---|---|
| Rapidez | Limitada: Android corta la red en reposo profundo ([Android](https://developer.android.com/training/monitoring-device-state/doze-standby)) | Mejor: un aviso prioritario puede despertar el móvil ([Firebase](https://firebase.google.com/docs/cloud-messaging/android-message-priority.md)) |
| Carga sobre las fuentes | Cada móvil consulta todo: con 10.000 usuarios, unos 18 millones de peticiones al día solo en noticias (cálculo propio) | Una sola recogida para todos |
| Coste | Cero | Gratis o 5 $ al mes para empezar ([Workers](https://developers.cloudflare.com/workers/platform/pricing/index.md)). El reparto añade unos 7 $ con 10.000 usuarios y unos 1.030 $ con un millón, consultando cada 15 minutos (cálculo propio con [tarifas R2](https://developers.cloudflare.com/r2/pricing)) |
| Privacidad | Máxima | Alta si el paquete es idéntico para todos |
| Si falla | Falla solo tu móvil | Vuelve a las fuentes directas y lo dice |
| Dependencia | Ninguna | Un proveedor, claves que custodiar y mantenimiento |

Los costes no incluyen IA en la nube, licencias ni tu trabajo. **Recomendamos el servidor opcional**: si desaparece, la app sigue funcionando, solo que más lenta.

### Así se vería una valoración

> **EJEMPLO INVENTADO. Ningún dato es real.**
>
> **PREPARAR · Posibles cortes en webs de servicios públicos belgas**\
> *Detectado por Centinela. No es un aviso oficial.*
>
> **Qué pasa:** varias administraciones de países vecinos sufren ataques que saturan sus webs. Dos proveedores también trabajan en Bélgica.\
> **Probabilidad:** 30 % (entre 20 y 40 %) de un corte de más de 4 horas en los próximos 7 días. Lo normal es un 10 %.\
> **Confianza:** media. 14 noticias leídas, **3 orígenes independientes**: un organismo oficial, una medición de red y un proveedor.\
> **Explicaciones posibles:** campaña coordinada (la más apoyada); delincuentes oportunistas; ruido habitual; otra cosa.\
> **Lo que no vemos:** quién está detrás. Una de las 9 fuentes no responde desde las 06:10.\
> **Qué lo cambiaría:** sube si el centro belga de ciberseguridad lo confirma; baja si pasan 72 horas sin nuevos casos.\
> **Para ti:** usas dos de esos servicios. No hay peligro físico.\
> **Qué hacer:** si tienes un trámite esta semana, adelántalo. Nada más.\
> **Válido hasta:** jueves, 18:00 · Versión 2 · Ver pruebas · Ver nuestro historial

El formato sigue la evidencia disponible: en cinco experimentos con 5.780 personas, mostrar una cifra con su margen apenas redujo la confianza, mientras que las expresiones vagas sí lo hicieron ([PNAS](https://pmc.ncbi.nlm.nih.gov/articles/PMC7149229)). Eran datos del presente, no pronósticos de guerra, así que habrá que probarlo. Y añadir una acción recomendada mejora la respuesta que la gente dice que daría ([PreventionWeb](https://www.preventionweb.net/quick/103793)). Una ficha de guerra para Bélgica sería distinta: en lugar de porcentaje pondría «no podemos estimarla; 2 de 10 indicadores fuera de lo normal».

## Las capas: qué indicador vale y cuánto adelanta

Solidez: **alta** = un estudio mide o revisa la antelación; **media** = hay al menos un caso o dato documentado; **baja** = criterio nuestro, por probar. Las antelaciones sin enlace son estimaciones nuestras.

| Capa | Mejores indicadores | Antelación realista | Solidez | Límite principal |
|---|---|---|---|---|
| Militar | Unidades que no regresan tras maniobras; logística médica ([Brunel](https://bura.brunel.ac.uk/bitstream/2438/28506/5/FullText.pdf)) | Semanas a meses | Media | No revela decisión ni fecha |
| Diplomática y comercial | Embajadas, aerolíneas y aseguradoras que se retiran a la vez ([Al Jazeera](https://www.aljazeera.com/news/2022/2/13/airlines-review-services-to-ukraine-amid-growing-tensions)) | 11-12 días en Ucrania | Media | Un solo caso; pueden compartir información |
| Riesgo de conflicto | Texto de noticias más historial ([Janeway](https://www.janeway.econ.cam.ac.uk/working-paper-pdfs/jiwp2402.pdf)) | 3-12 meses | Alta | Unas 4 de 5 alarmas falsas en países en paz |
| Política y legal | Movilización, leyes de excepción, salida de tratados | Semanas a meses | Baja | Puede ser consumo interno |
| Social | Huelgas y protestas convocadas ([EMBERS](https://arxiv.org/pdf/1604.00033)) | Unos 10 días | Alta | Medido en Latinoamérica; lo espontáneo se escapa |
| Ciberseguridad | Picos de rastreo contra equipos de acceso a redes ([GreyNoise](https://www.greynoise.io/blog/greynoise-uncovers-early-warning-signals-emerging-vulnerabilities)) | Hasta 6 semanas | Alta, pero de un vendedor | Anticipa un fallo nuevo, no un ataque a alguien |
| Redes e infraestructura | Corte visto por dos mediciones independientes | Ninguna a horas | Baja | Mantenimiento o avería |
| Energía | Reservas de gas anómalas concentradas en un dueño ([Atlantic Council](https://www.atlanticcouncil.org/blogs/energysource/gazprom-set-the-russian-invasion-of-ukraine-in-motion/)) | Meses | Media | Había otras explicaciones; lectura a posteriori |
| Economía y suministro | Divisas, bonos, pasos marítimos | Días, si acaso | Media, como señal débil | Los mercados solo anticiparon la guerra en parte ([Fed de St. Louis](https://www.stlouisfed.org/publications/review/2022/10/21/financial-market-reactions-to-the-russian-invasion-of-ukraine)) |
| Radiológica y nuclear | Varias estaciones vecinas suben sin lluvia ([ESSD](https://essd.copernicus.org/articles/12/109/2020/essd-12-109-2020.html)) | Ninguna: detecta después | Media | Lluvia y averías; las fugas débiles no se ven |
| Química | Mensaje oficial de emergencia | **Ninguna** | Baja | No hallamos ninguna fuente pública en tiempo real |
| Biológica | Avisos sanitarios; aguas residuales | Días a semanas, tras aparecer | Baja | Retrasos y cambios en las pruebas |
| Natural | Avisos meteorológicos ([Merz et al.](https://oceanrep.geomar.de/id/eprint/50379/1/Merz%20et%20al..pdf)) | Horas a 2 semanas | Alta | El pronóstico europeo de inundaciones se publica con 30 días de retraso ([Copernicus](https://ewds.climate.copernicus.eu/datasets/efas-forecast)) |
| Espacial | Avisos geomagnéticos | Horas a días | Baja | Muchas veces sin efecto local |

**Química y biológica son detección y protección, no predicción.** Un nivel normal de contaminación nunca debe leerse como «sin peligro químico». Ante una lectura radiactiva rara, la app diría «lectura inusual, causa desconocida». El yodo solo se menciona como lo hace el Centro de Crisis belga: se toma cuando lo indican las autoridades ([Centro de Crisis](https://crisiscentrum.be/en/newsroom/iodine-tablets-not-necessary-context-current-situation)).

Lo más prometedor es **combinar** señales de actores que se juegan cosas distintas: anomalía militar sostenida, retirada comercial y varios gobiernos cambiando sus consejos de viaje. No encontramos ningún estudio que valide esa regla concreta, así que nace como hipótesis por probar. Por privacidad y seguridad quedan fuera el seguimiento de personas con nombre, de aviones o barcos privados y las posiciones precisas de tropas. Barcos y aviones solo aparecen como recuentos por zona o como riesgo para una infraestructura.

## Centinela tiene las piezas, no la columna

Lo que ya existe es valioso: vigilancia del flanco ruso, detección de picos de noticias por país, cambios por satélite, ciberavisos, un motor de casos con hipótesis rivales, notas de fiabilidad por fuente, IA en el teléfono con examen de calidad, plan familiar y un grafo de impacto personal. **El motor de casos es la mejor pieza** y debería extenderse a todas las situaciones abiertas. La capa química, biológica y radiológica no existe.

Estos cuatro fallos se verificaron directamente en el código:

| Fallo | Consecuencia | Arreglo |
|---|---|---|
| Superados tres avisos importantes al día (prioridad 1), los siguientes se guardan como ya avisados (`lib/modules/watch/alerts.dart`) | El cuarto queda en la lista, pero no suena ni ese día ni después, salvo que suba de nivel | Cola que vuelve a competir al día siguiente |
| El tablero de señales de guerra (`WarningBoard`) alimenta pantallas, buscador e IA, pero ningún aviso | Lo más cercano a tu objetivo es lo que no puede avisarte | Conectarlo al mostrador único |
| `RegisterForecast` tiene quien lo reciba, pero nadie que lo envíe | Ningún pronóstico de guerra, ciber o social se puntúa nunca | Que cada valoración registre su pronóstico |
| El manifiesto propio de la app no declara arranque tras reinicio ni permiso para mantener el móvil despierto | Probablemente deja de vigilar tras reiniciar hasta que la abres (deducción, no probada en un móvil) | Declararlo y probarlo en tu teléfono |

Una segunda tanda de hallazgos la leyó un investigador en el código, sin reproducirla. Hay cuatro caminos distintos hacia una notificación y solo uno pasa por el mostrador, así que un mismo hecho puede sonar varias veces. Conviven al menos diez puntuaciones sin significado común. El «suceso» está declarado, pero nunca se crea. Se cuentan medios en lugar de orígenes. Un fallo de fuente puede parecer calma. Las pruebas históricas usan ocho crisis reales y ningún periodo tranquilo, por lo que no pueden decir cuántas falsas alarmas daría. Y la interfaz promete que tus valoraciones ajustan los umbrales, pero ningún umbral las lee.

Por eso conviene **fusionar antes de añadir**: un almacén, un estado por situación, un registro de pronósticos, un resumen y un mostrador. El índice mundial de 0 a 100 debería desaparecer: no significa nada comprobable.

## Cobrar cambia las licencias y las responsabilidades

Con una suscripción de pago, varias fuentes dejan de ser libres. Los datos de Cloudflare Radar, que la app ya usa, son para uso no comercial ([Radar](https://radar.cloudflare.com/about)). ACLED pide licencia corporativa a las empresas ([condiciones](https://acleddata.com/eula)) y RIPEstat exige permiso escrito ([condiciones](https://www.ripe.net/about-us/legal/ripestat-service-terms-and-conditions/)). Propuesta: etiquetar la licencia de cada fuente y bloquear en la versión de pago las no autorizadas.

Cuatro asuntos necesitan un abogado antes de cobrar. El primero es el etiquetado de textos de IA sobre asuntos públicos, ya exigible salvo revisión humana real ([DLA Piper](https://www.dlapiper.com/en-gl/insights/publications/2026/08/the-eus-new-guidelines-on-ai-transparency)). El segundo es la responsabilidad por software defectuoso, que no se puede excluir por contrato; la ley belga seguía pendiente de votación el 17 de diciembre ([Lexgo](https://www.lexgo.be/en/news-and-articles/15314-as-of-today-ai-is-a-product-and-eu-product-liability-law-treats-it-that-way)). El tercero es la prohibición de difundir medios rusos sancionados, que alcanza también a servicios gratuitos ([FAQ de la Comisión](https://celnisprava.gov.cz/cz/Documents/2026-07-17--FAQs-sanctions-Russia-media_en.pdf)); el código contiene tass.com y no pudimos confirmar su situación. El cuarto es la protección de datos, que no investigamos. Por ética y por confianza, los avisos urgentes, las cancelaciones y el historial deberían ser siempre gratis.

## El plan: primero fiable, después amplio

Las cifras de «hecho cuando» son metas propuestas, ajustables.

| Fase | Qué se construye | Hecho cuando… |
|---|---|---|
| **1. Que nada se pierda ni se calle** | Mostrador único, cola, arranque tras reinicio, estado «vigilando a ciegas»; el tablero de guerra entra en nivel «Vigilar» | Con cinco avisos de prioridad 1 simulados en un día, los cinco llegan o quedan en cola. Un mismo hecho por cuatro vías genera un solo hilo. Al cortar las fuentes aparece «a ciegas». Tras reiniciar tu móvil, vigila sin abrir la app |
| **2. Filtro geoestratégico y suceso único** | Almacén único, origen único, regla de entrada, portada de situaciones | Diez copias de una agencia cuentan como un origen. En 200 titulares clasificados por ti, el filtro coincide en al menos 180. No quedan noticias generales por país en portada |
| **3. Pronósticos que se puntúan** | Un registro con pregunta, plazo, regla y probabilidad congelada; pruebas con periodos tranquilos | Toda valoración de guerra, ciber o social queda registrada. Cada nota se compara con «lo de siempre». Lo que no la supera no se muestra como probabilidad. Se publica cuántos pronósticos quedaron sin resolver |
| **4. Ficha completa y personal** | La ficha del ejemplo, impacto en el hogar, correcciones y cancelaciones | Toda notificación abre con sus pruebas, lo que falta y una acción o «nada que hacer». Una cancelación llega a quien recibió el aviso |
| **5. Paquete firmado (si lo aceptas)** | Servidor pequeño, firma, caducidad, aviso para despertar el móvil | El móvil rechaza un paquete alterado, antiguo o caducado. Con el servidor apagado, sigue con fuentes directas y lo indica |
| **6. Capas nuevas** | Radiación, avisos químicos y biológicos oficiales, consejos de viaje, aerolíneas y aseguradoras | Cada capa tiene fuente probada en vivo, licencia clara, ritmo esperado, un caso histórico, un periodo tranquilo y un texto de acción oficial |
| **7. Investigador de IA en la nube (opcional)** | Busca pruebas y contraargumentos por situación abierta | Al apagarlo no cambia ninguna probabilidad ni ningún aviso. Todo lo que afirma lleva cita comprobable |

El tablero de guerra no debería pasar de «Vigilar» hasta superar la fase 3. Antes de eso no sabemos cuántas falsas alarmas daría.

Hay cuatro decisiones que solo puedes tomar tú. **La primera y más importante: ¿aceptas un servidor pequeño y opcional?** Sin él conservas independencia total, pero renuncias a rapidez fiable y a crecer sin saturar las fuentes. La segunda es si vas a cobrar, porque decide qué fuentes puedes usar. La tercera es cuántas falsas alarmas al mes toleras a cambio de perderte menos cosas; ninguna fórmula lo resuelve por ti. La cuarta es el foco inicial; recomendamos Bélgica y el flanco Europa-Rusia antes que el mundo entero.

## Conclusión

La ventaja que buscas no está en saber antes que los servicios secretos; varios europeos, con mejor acceso, tampoco creyeron inminente el ataque a Ucrania ([Brunel](https://bura.brunel.ac.uk/bitstream/2438/28506/5/FullText.pdf)). Está en ser la herramienta que dice «esto ha cambiado, por esto, con esta seguridad, y esto no lo veo», y que un año después enseña cuántas veces acertó. Al principio ese historial dirá «aún no hay datos suficientes», y con guerras o catástrofes quizá lo diga siempre. Por eso conviene ganarse la confianza con sucesos frecuentes, como cortes, huelgas o ciberincidentes, y decir con claridad que esa nota no demuestra acierto en los raros.

**Lo que queda sin saber:** no medimos batería, datos ni retraso en tu móvil. No probamos en vivo ninguna fuente. No pudimos comprobar la red belga de radiación Telerad ni la licencia de muchas fuentes ya usadas, entre ellas GDELT (base mundial de noticias), adsb.lol (aviones) e IODA (cortes de red). No hallamos evidencia sobre cuántos avisos por semana tolera la gente. Muchas páginas se leyeron resumidas: revisa el original antes de citar cifras en público o firmar licencias.
