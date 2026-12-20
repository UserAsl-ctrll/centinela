# Señales previas a una guerra (v0.44)

Un tablero de **indicadores y avisos** por país, como los de los centros de alerta temprana. No adivina: mide la
**convergencia** de diez dimensiones y su **sincronía** (cuántas se encienden en el mismo mes).

| Dimensión | Cómo se mide en Centinela | ¿Hecho? |
|---|---|---|
| Diplomacia | Evacuaciones de embajadas y «no viajar» (Departamento de Estado); prensa: ultimátums, embajadores expulsados o llamados, negociaciones rotas | sí |
| Economía | Caída de la moneda (BCE); desgaste largo ≥3 indicadores (FMI, Banco Mundial) | no |
| Militar | Aviones militares de apoyo por zona (adsb.lol, recuentos); espacio aéreo en conflicto (EASA, aerolíneas que dejan de volar); prensa: reservistas, movilización, maniobras | sí |
| Sociedad | Prensa: acaparamiento, colas de combustible, retiradas de bancos | no |
| Propaganda | Prensa: provocaciones, «false flag», propaganda; hechos que van por delante de la prensa (preparación de sorpresas) | no |
| Leyes de excepción | Prensa: ley marcial, estado de emergencia, toques de queda, apagón informativo | sí |
| Logística | Barcos que evitan estrechos (FMI PortWatch); prensa: munición, hospitales de campaña, reservas de combustible | sí |
| Alianzas | Prensa: pactos de defensa, garantías de seguridad, ventas de armas | no |
| Crisis interna | Cortes de internet (IODA); prensa: represión, detenciones masivas, golpes | no |
| Estructura | Pronóstico VIEWS (Uppsala/PRIO) ≥50 % de conflicto armado el próximo mes | no |

**Prensa frente a lo normal.** Para cada dimensión se busca en GDELT (una consulta por dimensión, una semana, en
inglés) y se cuentan los titulares que nombran a cada país (por nombre o gentilicio, una vez por titular). Cuenta solo si
hay ≥4 y el doble de lo normal de ese país en las 4 semanas anteriores (sin historia aún, ≥8). Así EE. UU. o Rusia, que
siempre salen, no se encienden por salir.

**Niveles.** 1 dimensión: vigilar. 2: atención. 3 o más con algún hecho: convergencia. 5 o más con dos hechos:
alerta. Solo palabras, por muchas que sean, no pasan de atención.

**Segunda opinión medida.** VIEWS publica cada mes la probabilidad de conflicto armado estatal (≥25 muertes) por país,
con su historial de aciertos. Centinela lo enseña al lado y marca los desacuerdos: VIEWS ve riesgo y aquí no hay
señales (punto ciego), o las señales convergen y VIEWS aún no lo recoge (su modelo es mensual y pesa la historia).
Datos de VIEWS: CC BY-SA 4.0.

**Lo que no se puede ver** (y se dice): satélite de pago, fuentes humanas y reuniones de élites, comunicaciones
interceptadas, flujos de capital en tiempo real y el engaño deliberado. No se sigue a ninguna persona.

El tablero entra en el buscador y en el resumen de la IA local.

## Desde el satélite (v0.45)

Imágenes abiertas de la NASA, sin clave y de dominio público:

- **«Ver desde el satélite»** en cada suceso con lugar y en cada país del tablero (su capital): antes y después en color
  real a 30 m (HLS: Sentinel-2 y Landsat armonizados). El catálogo CMR de la NASA dice qué días hubo pasada y con
  cuántas nubes; se elige la más limpia antes del suceso y la más reciente limpia después. Sin pasadas limpias, la
  imagen diaria a 250 m (MODIS). Y las luces de noche (VIIRS, 500 m) de hace dos semanas frente a las de anoche.
- **Luces de noche medidas.** Cada 12 h se miden las luces de las capitales de los países con «atención» o más (y la de
  casa). Si una ciudad cae por debajo de la mitad de lo normal (mediana de dos semanas) dos noches seguidas, se
  enciende la dimensión «crisis interna» con la imagen para comprobarlo: puede ser un apagón o nubes.

A 30 m se ven incendios, humo, inundaciones, zonas quemadas, campamentos grandes o ciudades a oscuras; **no** tanques ni
tropas: eso es imagen comercial de pago (submétrica).
