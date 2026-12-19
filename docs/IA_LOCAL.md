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

## Requisitos

- Android 11 o más (`minSdk 30`) y procesador de 64 bits: lo pide LiteRT-LM.
- Unos 3 GB de memoria libre para el modelo de 2B; el de 0.8B se conforma con algo más de 1 GB.
- La primera descarga, mejor con wifi.
