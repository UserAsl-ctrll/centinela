# Cuánto acierta el filtro geoestratégico

El filtro decide, solo con el titular, si algo es asunto de Centinela. Son reglas fijas sobre palabras (`lib/core/strategic_filter.dart` y `strategic_lexicon.dart`), sin IA. Aquí está lo que acierta con titulares reales, sin maquillar.

## Resultado

| | Precisión: de lo que deja entrar, cuánto importa | Cobertura: de lo que importa, cuánto entra | Entra o queda como señal débil |
|---|---:|---:|---:|
| Filtro anterior, primera muestra (200) | 73 % (59–83) | 58 % (46–70) | no se midió |
| Filtro anterior, tercera muestra (200) | 79 % (64–89) | 50 % (38–62) | no se midió |
| **Filtro nuevo, tercera muestra (200), nunca vista** | **80 % (65–89)** | **56 % (44–68)** | 84 % (73–91) |

Entre paréntesis, el margen al 95 %: con 62 titulares importantes en la muestra, los números bailan. **La precisión no ha cambiado de forma apreciable y la cobertura ha subido unos 6 puntos, dentro del margen de error.**

Después de medir se hicieron dos cambios. Se quitó del léxico la palabra «shape» (en inglés es «dar forma», y se tomaba por el mando de la OTAN): corrige un titular de la tercera muestra, y por eso la prueba automática da 81 %. Y lo que nombra dos países o una guerra abierta sin una palabra conocida ahora queda como señal débil en vez de tirarse; esa última columna ya incluye el cambio, así que es optimista.

En las dos muestras que se usaron para mejorarlo, el filtro nuevo saca 87–89 % y 92 %. **Ese número no vale**: es el de quien se examina con las preguntas que ya vio. Lo mismo pasaba con el 98,8 % de la prueba antigua, hecha con 80 titulares redactados en su mayoría por quien escribió el filtro.

## Qué significa en la app

- De cada diez cosas que entran, unas dos no deberían.
- De cada diez que importan, entran cinco o seis; dos o tres más quedan como señal débil, y una o dos se pierden.
- Un suceso grave lo cuentan muchos medios con palabras distintas, y basta con que pase un tercio de sus titulares para que entre entero. Eso debería dar más cobertura por suceso que por titular, pero **no está medido**.
- Por eso el filtro no avisa de nada: solo elige qué mira el motor de situaciones, que pide orígenes independientes.

## Cómo se midió

1. De los titulares que bajó la sonda (`tool/feeds/sonda.py`, 21 a 23 de diciembre de 2026) se barajaron los 5.597 de las últimas 48 horas y se cortaron tres muestras de 200, sin repetir y sin ninguno de la prueba antigua.
2. Cada muestra se etiquetó entera **antes** de pasarle el filtro, con esta regla: entra si cruza fronteras, cambia lo que puede hacer un Estado o una alianza, daña un sistema del que dependen muchos o mueve un indicador que ya se vigila.
3. La primera midió el filtro que había. La segunda, los fallos de la primera y otros 280 titulares sin etiquetar sirvieron para mejorarlo. La tercera midió el nuevo, congelado antes de mirarla.

## Lo que conviene saber

- **Las etiquetas las puso una sola persona, la misma que ajustó el filtro (una IA).** Hay casos dudosos: una deportación de EE. UU. a Somalia, un contrato de guardacostas o un artículo de opinión sobre Irán podrían ir a cualquiera de los dos lados. Otra persona cambiaría algunos.
- Las tres muestras son de los mismos días: comparten sucesos, y eso favorece un poco al filtro nuevo.
- Fueron días con guerra abierta en varios sitios: casi un tercio de los titulares importaba. En semanas tranquilas habrá menos.
- Falla más en italiano, checo, portugués, lenguas nórdicas y árabe. El léxico no los sabe: la app los traduce primero y juzga la traducción, pero aquí se midió el titular original.
- Lo que más se escapa: visitas y conversaciones contadas sin verbo diplomático, avances militares dichos con jerga («encirclement»), y noticias que solo se entienden sabiendo el contexto.

## Repetirlo

Los 600 titulares, con enlace y etiqueta, están en `test/fixtures/strategic_real.json`, y `flutter test test/situation/filter_test.dart` imprime el resultado. La tercera muestra ya está gastada: para volver a medir hacen falta titulares nuevos.
