# La central

Centinela lee, traduce y analiza las 24 horas en un servidor, y el móvil recoge el resultado. Nadie tiene que mandar nada: ni tú, ni quien programa la app.

## Cómo funciona

1. **Una vuelta cada 20 minutos** (`.github/workflows/central.yml`). Arranca el mismo motor que lleva la app (`tool/central/central_test.dart`): las mismas fuentes, los mismos filtros y las mismas reglas.
2. **Lee y publica ya.** Las noticias no esperan a la IA.
3. **Traduce** lo que falta con MADLAD-400 3B y vuelve a publicar.
4. **Analiza** con Gemma 4 E2B y publica otra vez. Mientras piensa, se sigue sirviendo lo que ya había pensado.
5. **Repara fuentes.** Si una falla cinco veces seguidas, busca su dirección nueva en la web del medio.

Todo se publica en la rama `datos` como archivos sueltos: `indice.json` (qué hay y su huella), `ahora` (todo lo reciente, 1 MB), `novedades` (lo de las últimas 3 horas) y `memoria` (los históricos). No hacen falta cuentas ni claves: la IA y el traductor son modelos abiertos que corren en la propia máquina.

## El móvil

- Pregunta al abrir la app y cada 5 minutos (cada 20 con datos móviles). Baja solo las novedades.
- Lo que la central ha leído bien no se vuelve a pedir. Lo que allí falla, lo lee el móvil.
- Si lo último tiene **más de 50 minutos**, el móvil lee las fuentes él solo, como antes. La central es una ayuda, no un requisito.
- Comprueba la huella de cada paquete y rechaza uno dañado o más viejo que el que tiene.
- Decide él qué suena: los avisos de la central pasan por el mismo mostrador que los suyos.

## Qué no pasa por la central

- **Nada tuyo.** Ubicación, perfil, familia, marcas del mapa y avisos se calculan en el móvil.
- Los avisos de tu zona, los canales de Telegram, los satélites y las fuentes que piden tu clave: los lee el móvil.
- Los medios rusos vetados en la UE: no se redistribuyen.

## Límites

- **El horario de GitHub no es fiable:** el primer día estuvo una hora sin arrancar. Por eso cada vuelta lanza la siguiente (`relevo.sh`) y el horario queda de respaldo. Para parar la central: *Actions → central → Disable workflow*.
- Si aun así se corta, el móvil lee solo.
- GitHub apaga los horarios a los 60 días sin cambios en el repositorio; cada vuelta lo vuelve a encender (`vigilar.sh`). Si falla tres veces seguidas, abre un aviso en el repositorio, que te llega por correo.
- El servicio es gratis para repositorios públicos y GitHub puede limitar un uso intenso. Si pasa, hay que llevar la central a otro sitio (abajo).
- El paquete no va firmado aparte: su garantía es la conexión cifrada con GitHub y quién puede escribir en el repositorio.
- La IA y el traductor se equivocan. Los titulares llevan su original y los análisis, sus fuentes. La IA no pone probabilidades ni lanza avisos.

## Llevarla a otro servidor

Vale cualquier Linux con 4 núcleos, 16 GB de memoria y 15 GB de disco:

```bash
git clone https://github.com/UserAsl-ctrll/centinela && cd centinela && flutter pub get
MODELO=gemma-4-E2B-it-Q4_K_M.gguf TRADUCTOR=Nextcloud-AI/madlad400-3b-mt-ct2-int8_float32 bash tool/central/ia.sh
CENTRAL_ESTADO=/var/centinela/estado CENTRAL_SALIDA=/var/centinela/salida flutter test tool/central/central_test.dart
```

Se repite cada 20 minutos con `cron`, se sirve `CENTRAL_SALIDA` por HTTPS y se cambia la dirección en `lib/modules/central/net.dart`. `ia.sh` usa `gh` para encontrar el motor de IA.

## Mirar cómo va

- En la app: **Más → Central**.
- En GitHub: pestaña *Actions* → *central*. Cada vuelta escribe líneas `CENTRAL` con lo leído, traducido y analizado.
- `salud.json`, en la rama `datos`: qué fuentes fallan y por qué.
- Para probar cambios sin tocar lo publicado: rama `central-prueba`, que publica en `datos-prueba`.
