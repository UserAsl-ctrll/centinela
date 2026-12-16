# Centinela

App de supervivencia modular para Android e iOS (Flutter). El móvil hace de
centro de cooperación: cada módulo aporta señales y el módulo de inteligencia
las cruza para generar alertas.

## Módulos incluidos (v0.2)

| Módulo | Qué hace | Hardware |
|---|---|---|
| `intel` | Reglas que convierten eventos en alertas (tormenta, batería, acercamientos) | — |
| `energy` | Previsión de batería; el núcleo pasa a modo ahorro con < 20 % | Batería |
| `environment` | Tendencia de presión a 3 h → aviso de tormenta (≥3 hPa/3 h) | Barómetro (si lo hay) |
| `radar_ble` | Dispositivos Bluetooth cercanos, distancia aproximada y si se acercan | Bluetooth LE |
| `mesh` | Chat y alertas entre móviles sin cobertura; cada móvil reenvía (hasta 7 saltos) | Bluetooth LE (central + periférico) |
| `background` | Servicio en primer plano (Android): sigue vigilando con la pantalla apagada y notifica | Android |

Límites reales: el radar mide **distancia aproximada (±50 %), no dirección**, y
solo ve a quien lleve electrónica con Bluetooth. Un radar por ondas Wi-Fi no es
posible: Android e iOS no dan acceso a esos datos de radio.

## Malla (`mesh`)

- **Protocolo:** paquete binario versionado (20 bytes de cabecera + JSON), inundación
  controlada: cada móvil entrega y reenvía cada paquete una sola vez, con TTL 7.
- **Transporte Bluetooth:** cada móvil anuncia un servicio propio y expone una
  característica de escritura. Para enviar se conecta al vecino, escribe la trama
  troceada al MTU y se desconecta. El transporte es una interfaz: LoRa encaja después
  sin tocar el router.
- **Cooperación:** las alertas warning/critical de un móvil llegan al resto como
  "Nombre: alerta (vía grupo, N saltos)".
- **Alcance realista:** ~10–100 m por salto según obstáculos. 7 saltos ≈ 0,1–0,7 km.

## Segundo plano

- **Android:** servicio en primer plano tipo `connectedDevice` + motor de Flutter en
  caché (el código Dart sigue vivo aunque se cierre la pantalla de la app).
  Con la pantalla apagada Android **pausa los escaneos sin filtro**: el radar se
  detiene, la malla (escaneo filtrado) sigue.
- **iOS:** modos de fondo `bluetooth-central` y `bluetooth-peripheral`. iOS limita mucho
  el fondo: un iPhone con la app en segundo plano solo es visible para otros iPhone
  que busquen ese servicio. Sin notificaciones locales todavía.

## Arquitectura

```
lib/
  core/            contrato de módulo, eventos, bus, pizarra, host, modos de energía
  modules/<id>/    un módulo = una carpeta. Solo importa core/
  app/             interfaz + registry.dart (único sitio donde se enchufan los módulos)
```

Reglas (las hace cumplir `test/architecture_test.dart`):

1. Un módulo **nunca** importa otro módulo. Cooperan con eventos de `core/events.dart`.
2. `core/` no importa módulos ni interfaz.
3. La lógica es pura y testeable (analizadores, reglas); el acceso al hardware
   va detrás de una interfaz pequeña (`BleScanner`, `BatteryReader`, `PressureStream`).

## Añadir un módulo

1. Crea `lib/modules/<id>/<id>_module.dart` implementando `SurvivalModule`.
2. Si publica algo que otros usarán, añade el evento a `lib/core/events.dart`.
3. Si debe generar alertas, añade una `Rule` en `lib/modules/intel/rules.dart`.
4. Regístralo en `lib/app/registry.dart`.
5. `flutter test`.

Si el móvil no tiene el hardware, el módulo aparece como "no disponible" y el
resto sigue funcionando.

## Compilar

```bash
flutter test
flutter build apk --release --split-per-abi   # Android
flutter build ios --release                   # iOS: requiere macOS + Xcode
```

Sin Mac: `.github/workflows/build.yml` compila Android e iOS (sin firmar) en
GitHub Actions. Para instalar en un iPhone real hay que firmar con una cuenta de
Apple Developer (99 €/año) desde un Mac o un servicio como Codemagic.

## Dependencias y licencias

- `universal_ble` (BSD-3) para Bluetooth, en modo central y periférico. Se evita `flutter_blue_plus` porque
  exige licencia de pago para uso comercial.
- `sensors_plus`, `battery_plus`, `shared_preferences`, `crypto` (BSD-3).

## Siguientes módulos previstos

- Puente LoRa/Meshtastic para la malla (kilómetros por salto).
- `sonar`: detección de movimiento a 1–5 m por ultrasonidos (código nativo).
- `audio_watch`: clasificación de sonidos en el dispositivo (motores, pasos, perros).
- `navigation`: mapas offline y camino de vuelta.
- Notificaciones locales en iOS.
