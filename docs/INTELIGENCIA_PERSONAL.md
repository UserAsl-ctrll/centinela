# Inteligencia personal

Este documento recoge la decisión de producto y lo que hay hecho. No se vende una app con muchas herramientas: se
vende que Centinela trabaja por ti mientras haces tu vida, y que cuanto más la usas, más te conoce, sin que tus datos
salgan del móvil.

| Paso | Qué consigue |
|---|---|
| Funcionalidad | Que alguien descargue la app |
| Experiencia | Que vuelva |
| Servicio continuo | Que pague cada mes |
| Ventaja acumulativa | Que no quiera irse |

## Reglas

1. **Lo personal no sale del móvil.** Las vigilancias, las dependencias y el historial se guardan solo en el
   teléfono. Ni las fuentes ni la malla los ven. Un servidor, si llega, reparte señales públicas iguales para todos.
2. **Nunca de pago:** el SOS, el número de emergencia, la malla, el triaje y los avisos oficiales de tu zona.
3. **Los agentes no son la fuente de verdad.** Un modelo de lenguaje puede investigar, resumir y cuestionar. Lo que
   cuenta es el motor determinista, las fuentes y las pruebas.
4. **Cada hipótesis dice qué la descartaría**, y cada previsión se juzga después, con un criterio público.

## Hecho (v0.39)

| Fase | Qué es | Dónde |
|---|---|---|
| 1. Vigilancias propias | Eliges ámbitos y países. Lo de tus países, si es nuevo y al menos medio, pasa a aviso. Con «solo lo mío», lo de fuera que no es crítico ni cercano no notifica. | `core/personal.dart`, `OsintModule.personalTier` |
| 1b. Aviso combinado | Si dos o más señales distintas empujan un ámbito que te importa a nivel medio o alto, llega un solo aviso con el camino y por qué te toca a ti. | `OsintModule._personalAlert` |
| 2. Gemelo de tu día a día | Marcas de qué dependes (calefacción, transporte, trabajo por internet, medicación, niños, mayores…). El impacto de cada ámbito se multiplica por tu exposición (como mucho ×2), y la app calcula tus puntos débiles con las caídas en cadena y qué tener preparado. | `PersonalProfile.factor`, `weakPoints` |
| 3. Historial de aciertos | Cada previsión «probable» o «muy probable» se apunta y se juzga a los 30 días: pasó si apareció en ese país un acto nuevo. Muestra aciertos por grado de confianza y la puntuación de Brier. | `core/track_record.dart` |
| 4. ¿Y si…? | Diez escenarios (apagón, gas, Ormuz, mar Rojo, guerra en la frontera este, ciberataques, epidemia, luz, crisis financiera, Taiwán) en tres intensidades, propagados por el mapa de causas con tu perfil. | `Impact.simulate`, `whatIfScenarios` |
| 4b. Lo descartaría | Cada hipótesis lleva qué tendría que pasar para dejar de creerla. | `WorldHypothesis.refutedBy` |
| 5. Plan familiar y simulacros | Punto de encuentro, sitio de reserva, contacto fuera de la zona y cuándo ir. Se comparte por la malla y se ensaya con un pase de lista marcado como simulacro, que mide quién contesta y cuánto tarda. Pasados 90 días, toca repetirlo. | `core/family_plan.dart`, `FamilyPlanSheet` |

## Lo que necesita servidor (siguiente etapa)

| Idea | Por qué no va en el móvil | Condición para hacerlo |
|---|---|---|
| Investigador (expedientes) | Necesita un modelo de lenguaje y horas de trabajo | Coste por usuario medido por debajo del precio, y fuentes con licencia comercial |
| Vigilancia 24 h con el móvil apagado | Android limita el trabajo en segundo plano | Un servidor de señales públicas y notificaciones push sin datos personales |
| Escáner de exposición | Las filtraciones de datos requieren servicios con clave | Acotado a tus servicios y aparatos, con su consentimiento |
| Inteligencia comunitaria | Moderación, manipulación y responsabilidad legal | Verificación con fuentes independientes y anonimato fuerte |

**Descartado: el radar de oportunidades.** Está demasiado cerca del consejo de inversión, que en la UE está regulado
(MiFID II).

## Antes de cobrar

- Revisar la licencia de cada fuente para uso comercial (ACLED, por ejemplo, exige licencia).
- Elegir la licencia del repositorio. Las ideas de World Monitor (AGPL-3.0) se han reimplementado sin copiar su código.
- Medir si la gente vuelve cada semana con las vigilancias y el gemelo gratis. Si no vuelve, ninguna función de pago
  lo arreglará.
