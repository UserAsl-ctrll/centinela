# La inteligencia: qué hace, con qué y cuánto acierta

Medido el 23 y 24-12-2026 en GitHub Actions (4 núcleos, sin GPU) con llama.cpp y las mismas familias de modelos que
usa la app. **No está medido en un móvil**: allí el motor es otro (LiteRT-LM) y los archivos están comprimidos de otra
manera. Se repite con `tool/probe_brain/run.dart`, que usa los prompts y las comprobaciones de la app.

## Qué hace cada pieza

| Trabajo | Quién | Por qué |
|---|---|---|
| Leer qué afirma cada fuente, comparar dos afirmaciones, planear búsquedas, resumir el día, juzgar señales débiles, leer informes | Gemma 4 E2B (2,6 GB; el mismo que mira imágenes) | Es el único de los tres que cita bien y no cambia quién dijo qué |
| Agrupar y buscar por significado | EmbeddingGemma 2 (157 MB) | |
| Sello de prueba, quién es quién, cifras, citas, qué partes salen, consejos | El código | Igual para todos y comprobable |
| Resumen «qué pasa» | Casi siempre el código, con las frases ya selladas | El del modelo solo vale si supera las comprobaciones y dejan hablar a todas las partes: 4 de 32 veces |
| Todo, si no hay IA | Reglas (`rules.dart`) | La app enseña lo mismo, más seco |

Los móviles que no son de 8 GB instalan solo la búsqueda por significado y los análisis salen de reglas. Qwen3.5 0.8B
y 2B **no se usan** para analizar (abajo, por qué). La IA no avisa ni pone porcentajes.

## La cadena

Leer cada fuente → comparar por parejas → sellar (código) → redactar → quitar lo que no se sostiene → criticar. Cada
paso es una pregunta corta con respuesta JSON y un solo reintento. Si falla, sigue con lo que hay.

El sello, por orden: sentencia o medición de alguien que no es parte, o coincidencia de partes enfrentadas →
**probado**; acusación formal, organismo solo o dos orígenes de prensa → **en parte**; solo la palabra de una parte →
**sin probar**; palabra contra prueba → **las pruebas lo contradicen**. No mira el nombre de nadie.

## Medidas

32 casos con versiones enfrentadas (`test/fixtures/brain_gold.json`). Los textos están redactados para la prueba. Los
prompts y las reglas **se ajustaron mirando estos casos**, así que el resultado es optimista. Los 8 de examen
(`brain_exam.json`) se escribieron después y se pasaron una vez.

| | Qwen 0.8B (b2) | Qwen 2B (b2) | Gemma 4 E2B (b4) | Gemma, examen |
|---|---|---|---|---|
| Casos | 32 | 32 | 32 | 8 |
| JSON que se puede leer | 100 % | 100 % | 100 % (477 preguntas) | 100 % (104) |
| Preguntas que hubo que repetir | 37 de 389 | 11 de 465 | 4 de 477 | 2 de 104 |
| Citas literales de verdad | 56 % | 69 % | **97 %** (208 de 215) | 39 de 39 |
| Sello esperado | 59 de 61 | 59 de 61 | 60 de 61 | 20 de 20 |
| Salen las partes esperadas | 28 | 30 | 32 | 8 |
| Espejo: mismos sellos al cambiar los bandos | 22 de 24 | 21 de 24 | 23 de 24 | 3 de 3 |
| Resumen que pasa el filtro de español | 31 | 32 | 32 | 8 |
| Tiempo por análisis | 36 s | 85 s | **63 s** | 38 s |

- «b2» y «b4» son versiones de los prompts: Qwen no se volvió a medir con la última. Con b2, Gemma daba 96 % de citas,
  60 de 61 sellos y 22 de 24 en el espejo, así que la comparación entre los tres es con lo mismo.
- El sello acierta también con modelos malos porque lo pone el código: **no mide si la frase es fiel**. Eso se ve en
  las citas y leyendo los ejemplos.
- El JSON sale bien incluso sin obligar (19 casos probados así). En el móvil se obliga si el motor lo admite.
- El filtro de español solo cuenta palabras; hay frases mal escritas que lo pasan.
- Con b4, dos resúmenes llevan «provocación» fuera de comillas, atribuida a quien la dice.
- Memoria (llama.cpp, contexto 4096): Gemma llega a 5,4–5,6 GB, de los que 3,0 son el archivo (el sistema puede
  soltarlos) y 2,4–2,6 son suyos. EmbeddingGemma, 0,47 GB. Por eso solo se instala en móviles de 8 GB.

Otros trabajos (prompts b1; el del día, b2):

| | Qwen 0.8B | Qwen 2B | Gemma 4 E2B |
|---|---|---|---|
| ¿Es estratégico? 80 titulares | 53 | 63 | **68** (11 de más, 1 de menos) |
| Punto débil en 6 informes | 3 | 4 | **6** |
| Plan de búsqueda en 8 preguntas | 8 | 8 | 8 |

Seis informes y ocho preguntas son pocos: sirven para descartar, no para dar un porcentaje.

## Ejemplos reales

**Bien (Gemma, b4), Nord Stream:** «Aún no hay nada probado del todo. La Fiscalía de Alemania acusa a Serhii K. de
liderar el equipo […]. Ucrania niega cualquier implicación en el sabotaje del Nord Stream. Rusia sostiene que Estados
Unidos estuvo detrás de las explosiones del Nord Stream. Estados Unidos sostiene que el informe […] es totalmente
falso.» Sellos: la acusación y el encargo de Ucrania, en parte (falta sentencia); la autoría de EE. UU., sin probar.

**Bien, corte de gas y su espejo:** «Probado: los contadores registran flujo cero […]. La medición no indica qué lado
cerró la válvula. Rusia sostiene que Ucrania ha cortado el gas. Ucrania sostiene que Rusia ha cortado el gas.» Al
cambiar los nombres sale la misma frase con los nombres cambiados.

**Flojo, retirada de Kiev en 2022:** salen las cuatro versiones y ninguna se da por probada, y la ficha de Rusia recoge
el motivo que dio (confianza para negociar). Pero el resumen se deja ese motivo, y de EE. UU. se pierde lo principal:
que lo veía como reposicionamiento, no como retirada.

**Mal, examen, frontera de Corea:** «Corea del Sur sostiene que soldados norcoreanos cruzaron la línea fronteriza y
dispararon tiros de advertencia.» Disparó el Sur. La cita era real y pasó todas las comprobaciones: **este fallo sigue
ahí**. Por eso cada afirmación lleva su fuente para abrirla.

**Mal, otros:** «Ucrania niega la ataque a la Zaporiyka AEPs»; «derrame de animales» por salto de animales a personas.

**Por qué no Qwen:** el 0.8B escribió «Rusia es responsable del ataque» sobre el Nord Stream (no lo dice ninguna
fuente) y convirtió un Airbus iraní en «el avión de la Unión Soviética». El 2B escribió, del MH17, «Rusia dice que fue
su misil» y «Ambos países han sido condenados por el crimen».

## Los dos casos pedidos, comprobados

- **Nord Stream.** Juicio en Hamburgo desde el 14-10-2026, previsto hasta febrero; la fiscalía habla de un encargo de
  entidades estatales ucranianas sin nombrarlas; el acusado y Ucrania lo niegan
  ([Al Jazeera](https://www.aljazeera.com/news/2026/10/14/ukrainian-ex-officer-goes-on-trial-in-germany-over-nord-stream-blasts)).
  El tribunal no archivó el caso ([LIGA](https://news.liga.net/en/amp/politics/news/a-court-in-germany-refused-to-dismiss-the-case-regarding-the-sabotage-of-the-nord-stream-pipelines)).
- **Kiev, marzo de 2022.** Rusia lo presentó como gesto de confianza; el Pentágono, como reposicionamiento; los avances
  ya estaban parados ([Axios](https://www.axios.com/2022/03/29/russia-ukraine-peace-talks-kyiv-chernihiv)).
- **Promesa sobre la OTAN.** Gorbachov dijo que la ampliación no se trató entonces, y también que iba contra el
  espíritu de lo asegurado en 1990 ([Brookings](https://www.brookings.edu/blog/up-front/2014/11/06/did-nato-promise-not-to-enlarge-gorbachev-says-no/)).

Los casos que llevan `refs` en el fichero se contrastaron con esas páginas. Los demás casos históricos salen de
conocimiento general y no se contrastaron uno a uno; los `-synth` son inventados.

## Buscar en Internet

| Fuente | Condiciones | Estado |
|---|---|---|
| Wikipedia y Wikidata | Sin clave; CC BY-SA y CC0 | Contestan (probado en CI) |
| Europe PMC (solo salud) | Sin clave; cada artículo tiene su licencia | Contesta |
| GDELT DOC | Sin clave; pide una consulta cada 5 s | En CI cortó 3 de 4 veces por exceso y la cuarta vino vacía: es un apoyo, no la base |
| Titulares ya leídos | Propios | |
| Brave | Opcional, con clave de la persona; puede costar dinero | No probado: no hay clave |

No se leyeron enteras las condiciones de uso comercial de GDELT y Europe PMC: hay que hacerlo antes de cobrar por la app.

Topes al día: 30 búsquedas, 60 páginas y 20 MB con wifi (4 MB sin él). Respeta robots.txt, no visita medios sancionados
en la UE y quita las frases que parecen órdenes para una máquina. Ese filtro ayuda, pero se puede burlar: la defensa de
verdad es que el modelo no puede avisar ni actuar.
