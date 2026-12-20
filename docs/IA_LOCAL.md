# IA local: un modelo pequeño para cada tarea

Centinela lleva **varios modelos pequeños, cada uno especialista en una tarea**, en lugar de un modelo grande para
todo. Todos funcionan dentro del móvil: no envían nada y van sin conexión. Ninguno va dentro de la APK; se descargan
como los mapas y los libros, y solo se carga en memoria el que se está usando.

**Regla de oro: los modelos no son la fuente de verdad.** Los motores de Centinela miden (fuentes, cruces, impacto,
tensión). Los modelos leen esas medidas, las explican y las cuestionan. Cualquier cifra que digan y no esté en los
datos se marca como «sin verificar».

## Arquitectura

```mermaid
flowchart LR
  OSINT[Vigía: mundo, impacto, tensión] -- WorldSnapshot · TensionReport --> BOARD[(Pizarra)]
  PERFIL[Tu perfil] -- PersonalState --> BOARD
  BOARD --> AI[Módulo IA]
  UI[Tarjeta IA · Modelos] -- AiInstallRequest · AiRemoveRequest · AiBriefRequest --> AI
  AI -- AiState · AiBrief --> UI
  AI --> RT{{AiRuntime}}
  RT --> EDGE[LiteRT-LM en el móvil]
  RT -.-> TEST[Motor falso en los tests]
```

| Pieza | Qué hace | Dónde |
|---|---|---|
| Catálogo | Modelos por tarea: tamaño, licencia, memoria, si ya se pueden instalar | `core/ai.dart` (`AiCatalog`) |
| Contrato | Tareas, estado de cada modelo, peticiones y la explicación | `core/ai.dart` |
| Motor | Interfaz para ejecutar modelos; cambiar de motor (ONNX, llama.cpp) no toca nada más | `modules/ai/runtime.dart` |
| Adaptador real | LiteRT-LM vía `flutter_edge_ai`, con el fichero, la versión y la suma de comprobación fijados por su catálogo | `modules/ai/edge_runtime.dart` |
| Inteligencia | Evidencia numerada (E1, E2…), instrucciones, separación en secciones y comprobación de cifras | `modules/ai/intel_prompt.dart` |
| Orquestador | Descargar, quitar, elegir un modelo por tarea, explicar solo cuando cambia algo, liberar memoria | `modules/ai/ai_module.dart` |
| Pantalla | Tarjeta en Mundo y hoja con la explicación, su evidencia y los modelos | `app/screens/ai_sheet.dart` |

## Cuándo trabaja el modelo de inteligencia

- **A petición:** botón «Explicar ahora».
- **Solo:** cuando el vigía termina una vuelta nueva, si ha cambiado algo importante (hipótesis, impactos medios o
  altos, tensión social), han pasado al menos 3 horas desde la última explicación y el móvil no está en ahorro.
- Al terminar, descarga el modelo de la memoria.

## Modelos

| Tarea | Modelo | Tamaño | Licencia | Estado |
|---|---|---|---|---|
| Inteligencia | Qwen3.5 2B (int8), recomendado | 2,0 GB | Apache-2.0 | Disponible |
| Inteligencia | Qwen3.5 0.8B, ligero | 464 MB | Apache-2.0 | Disponible |
| Visión general | Qwen3.5 2B con visión | 2,9 GB | Apache-2.0 | Siguiente fase |
| Plantas | Iris 9, 1.569 especies (top-1 ~69 %, top-3 ~82 %) | 9 MB | CC BY 4.0 | Siguiente fase |
| Alimentos | Lectura de fechas y etiquetas, con preguntas guiadas | — | — | Siguiente fase |
| Peligros | Detector de fuego, humo y animales | — | Apache-2.0 (por elegir) | Siguiente fase |

Descartados: los pesos de Pl@ntNet (no son públicos) y los YOLO de Ultralytics (AGPL-3.0).

## El buscador (v0.42)

Una sola caja para todo lo que hay en el móvil: plantas, remedios y libros de Saber; avisos y titulares del vigía;
la tensión social; los precedentes históricos. Se abre con la lupa junto a la barra (en Mundo y Saber) y desde la
tarjeta de búsqueda de Saber.

- **Por palabras, siempre.** BM25 (como Lucene o Kiwix), sin tildes ni plurales; el título pesa doble. Sin modelo y al instante.
- **Por significado, con EmbeddingGemma 2 (270M, 157 MB, Apache-2.0).** Cada ficha, aviso y párrafo se convierte en un
  vector; la pregunta también, y se compara por coseno. Encuentra lo que dice lo mismo con otras palabras
  («me arde la garganta» → la tos). La primera vez prepara la biblioteca por tandas, con su progreso; los vectores se
  guardan en el móvil (`ai/vectores-*.json`, float32) y solo se calculan los de textos nuevos o cambiados.
- **Las dos listas se funden por puestos** (Reciprocal Rank Fusion, k = 60): sin pesos inventados. Lo que solo
  encontró el modelo se marca «por significado».
- **Respuesta con la IA**, si está el modelo de inteligencia: lee los 6 mejores fragmentos numerados, cita [E1]…, y
  las cifras que no estén en ellos salen como «sin verificar». Nunca dice que una planta o alimento es comestible;
  ante una urgencia, primero el 112. La capa de seguridad de Saber (urgencias, lista negra) va siempre encima.
- **Relacionado con lo que vigila Centinela.** Sin pregunta, el buscador cruza los riesgos que te tocan (en tu zona,
  tu país o graves) y la tensión social con qué leer: inundación → agua potable; disturbios → gas lacrimógeno;
  gripe en aumento → fiebre y deshidratación.
- Los libros ZIM no se indexan enteros (son enormes): se buscan por palabras al preguntar y sus párrafos entran en la
  ordenación por significado.

## Arquitectura de trabajo (v0.43)

**Un planificador, cuatro prioridades.** Todo lo que usa la IA pasa por una cola con prioridad
(`modules/ai/scheduler.dart`): 1) el vector de la pregunta que alguien está escribiendo, 2) una respuesta pedida,
3) el resumen del vigía, 4) preparar la biblioteca por detrás. Nada se rechaza por "ocupado": se espera turno y la
pantalla lo dice. Una búsqueda nueva sustituye a la que aún no había empezado.

**La biblioteca se prepara sola** (`modules/ai/library_index.dart`). Al arrancar, la app publica plantas y remedios
(`SearchCorpus`); el vigía, cada vuelta (avisos, titulares, tensión); la historia va incluida. En cuanto hay modelo de
búsqueda, la IA vectoriza lo que falte en tandas de 8, con la prioridad más baja: una pregunta espera como mucho una
tanda (~0,3 s). Espera 20 s tras arrancar, se para en modo ahorro y guarda cada 64 fichas. Al volver a abrir la app
no recalcula nada: solo lo nuevo (titulares del día).

**Búsqueda exacta, no aproximada.** Vectores normalizados en float32 y producto escalar contra todos: con unos miles
de fichas son menos de 5 ms. Un índice aproximado (HNSW, como en Qdrant o sqlite-vec) solo compensa pasadas las
~50 000 fichas y pierde resultados. Se guarda en binario (`ai/vectores-*.bin`), que se lee en milisegundos.

**Que no se note la carga.** Abrir el buscador carga el modelo de búsqueda; la primera pregunta carga ya el de texto
(quien busca suele acabar preguntando). Los dos pueden estar cargados a la vez y se liberan solos a los 3 minutos sin
uso. Los vectores de las últimas 64 preguntas se recuerdan.

**Respuestas más rápidas.** En la CPU del móvil lo lento es leer el contexto (prefill), no escribir. A la IA ya no van
6 fichas de 900 letras sino 5 trozos de ~380, elegidos por las frases que nombran la pregunta: un tercio de tokens,
la primera palabra llega antes.

### CPU, GPU y NPU: qué se puede y qué no

- **Modelo de búsqueda (EmbeddingGemma 2):** el modelo genérico corre en la **CPU** en Android. LiteRT-LM no ofrece
  GPU para él en móviles (solo en ordenadores). La **NPU** sí, pero con un modelo compilado para cada chip
  (Snapdragon 8 Gen 2/3/Elite y Elite Gen 5, Tensor G5/G6, Dimensity 9400/9500): hay que saber el chip del móvil,
  descargar su versión (≈300–400 MB) e incluir el runtime del fabricante en la APK (el de Qualcomm es propietario).
  Sus vectores no valen para la CPU y viceversa: cambiar obliga a rehacer la biblioteca. Queda preparado para
  añadirlo por chip; la pantalla enseña dónde corre y cuánto tarda cada ficha.
- **Modelo de texto (Qwen3.5):** el catálogo de LiteRT-LM retira su GPU (da resultados erróneos); corre en CPU.

## Requisitos

- Android 11 o más (`minSdk 30`) y procesador de 64 bits: lo pide LiteRT-LM.
- Unos 3 GB de memoria libre para el modelo de 2B; el de 0.8B se conforma con algo más de 1 GB.
- La primera descarga, mejor con wifi.
