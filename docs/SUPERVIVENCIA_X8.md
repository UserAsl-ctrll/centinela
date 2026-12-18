# Proyecto «Supervivencia X8» dentro de Centinela

Rama: `supervivencia-x8`. Documento vivo: se actualiza con cada pieza construida y cada prueba
de campo.

La idea del documento original se mantiene: el móvil es el cerebro; el hardware externo
(ESP32, LoRa) aporta lo que el móvil no tiene; todo funciona sin internet; se documentan los
límites. Lo que cambia es **dónde vive cada cosa**:

- **Centinela** (esta app): lo que tiene sentido integrar y podemos probar con tests.
- **Apps externas**: lo que ya existe y funciona bien solo (mapas mundiales, Kali, módulos root).
  Se recomiendan, no se reescriben.
- **Fuera**: lo que no se hace, con el porqué.

Muchos proyectos del documento original no los he podido comprobar (nombres, cifras de
precisión, licencias). Se marcan **por verificar** hasta probarlos: la regla de la app es la
misma que para el mundo, hechos con fuente.

## Estado por capa

| Capa | Ya en Centinela | Se construye en Centinela | App externa recomendada | Fuera (y por qué) |
|---|---|---|---|---|
| 1 Energía | Previsión de batería y modo ahorro (`energy`), servicio en segundo plano | Ciclos de escucha (Bluetooth/Wi-Fi a intervalos) ligados al modo ahorro | ACC para la carga; módulos root (por verificar) | Tocar el kernel desde la app: requiere root y puede dejar el móvil inservible |
| 2 Mapas y navegación | Mapas sin conexión por paquetes, puntos, camino de vuelta, brújula con norte real, aviso de noche | **Hecho en esta rama:** camino sin GPS a pasos y brújula (PDR) y brújula solar. Después: vuelta atrás por el camino grabado y aviso de deriva | Organic Maps (mundo entero), Trail Sense | Odometría visual con cámara (VIO): coste de batería y complejidad altos para lo que aporta frente a PDR |
| 3 Detección | Radar Bluetooth (distancia aproximada, si se acerca) | Detección de rastreadores que te siguen (AirTag/Tile/SmartTag) a nivel de "este aparato aparece en todos tus sitios"; receptor de sensores ESP32 de **tu** perímetro (movimiento, radar mmWave, PIR); clasificación de sonidos en el móvil; detección de personas/animales/vehículos con la cámara | Firmware ESP32 de detección (ESPHome, esp-csi de Espressif) | Captar tramas Wi-Fi o "probe requests" de los móviles de otros, o ver a través de paredes ajenas: es vigilar a personas, no proteger tu refugio |
| 4 Comunicaciones | Malla Bluetooth + Wi-Fi Aware, SOS con posición, pase de lista, aviso si no respondo, puente LoRa (Meshtastic) | SOS multisensorial (vibración, sonido fuerte, destello), compartir puntos por QR | Comunicador satelital (Garmin inReach, Zoleo) | Satélite bidireccional desde el móvil: no hay hardware |
| 5 Salud | Saber: urgencias con a quién llamar, plantas peligrosas, fichas con evidencia, biblioteca | Triaje START guiado (es un algoritmo fijo, no hace falta IA); pulso por cámara (dedo + flash) marcado como orientativo; IA local que redacte respuestas citando la biblioteca | Pulsioxímetro de verdad (10–20 €) | SpO₂ y diagnóstico por cámara presentados como fiables: no lo son |
| 6 Auditoría | — | Revisar **tu propia** red (qué hay conectado a tu router, puertos abiertos en tus equipos) | Termux; Kali NetHunter para quien sepa usarlo | Herramientas de ataque dentro de la app |
| 7 Hardware externo | Puente LoRa con nodos Meshtastic | Protocolo abierto para que un ESP32 mande eventos a Centinela por Bluetooth | Nodos Meshtastic/MeshCore, ESP32-S3, radar HLK-LD2410 | — |

## Hecho en esta rama

- **Camino sin GPS** (`lib/modules/pdr/`): cuando el GPS calla más de 30 s y la brújula está
  encendida (mapa abierto), Centinela cuenta pasos con el acelerómetro y avanza en el rumbo de
  la brújula desde la última posición buena. La longitud del paso se calibra sola con el GPS.
  La precisión publicada crece con lo andado (~8 % de la distancia): sirve para cientos de
  metros o pocos kilómetros, no para un día. En el mapa pone «Sin GPS: a pasos y brújula».
- **Brújula solar** (`SunPosition` en `lib/core/sun.dart`, algoritmo de la NOAA): sin brújula y
  de día, el mapa dice dónde está el sol («el sol está al SO, 225°») para orientarse con él.
- **Triaje START guiado** (`lib/core/triage.dart`, en la tarjeta de Emergencia): cinco preguntas
  con cómo comprobar cada cosa, resultado por color con qué hacer, recuento de heridos y
  "corregir la última respuesta". Recuerda que con pocos heridos no se hace triaje y que
  "negro" con ayuda disponible significa reanimar.

## Orden propuesto

1. **Rama actual:** camino sin GPS, brújula solar y triaje START (hecho); SOS multisensorial.
2. Detección de rastreadores que te siguen; ciclos de escucha para ahorrar batería.
3. Receptor de sensores ESP32 (protocolo + firmware de ejemplo) y prueba con un radar mmWave.
4. Sonidos en el móvil (modelo pequeño TFLite) y cámara (personas, animales, vehículos).
5. Pulso por cámara, con comparación contra un pulsioxímetro antes de enseñarlo.
6. IA local que redacte con la biblioteca (llama.cpp), cuando el resto esté probado.

## Límites honestos (se mantienen)

- Sin satélite bidireccional, sin barómetro ni termómetro en este móvil.
- La navegación a estima deriva: siempre que haya GPS, manda el GPS.
- Nada de esto es un dispositivo médico; el humano decide.
