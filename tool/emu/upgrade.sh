#!/bin/bash
# Versión vieja con datos -> v0.62, con ubicación en Bruselas.
set -x
mkdir -p out
P=com.centinela.app
adb install -r old.apk
for x in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION POST_NOTIFICATIONS; do adb shell pm grant $P android.permission.$x || true; done
adb emu geo fix 4.35 50.85
adb logcat -c; adb logcat -v time > out/log.txt &
adb shell monkey -p $P -c android.intent.category.LAUNCHER 1
sleep 150
adb exec-out screencap -p > out/old.png
adb shell am force-stop $P
echo ==== UPGRADE >> out/log.txt
adb install -r new.apk
adb emu geo fix 4.35 50.85
adb shell monkey -p $P -c android.intent.category.LAUNCHER 1
sleep 20
for i in $(seq 1 12); do
  adb exec-out screencap -p > "out/a$(printf %02d "$i")-antes.png"
  # pestaña Mundo (segunda de la barra)
  adb shell input tap 450 2224; sleep 3
  adb exec-out screencap -p > "out/a$(printf %02d "$i")-mundo.png"
  sleep 27
done
grep -E "I/flutter|E/flutter|AndroidRuntime|mlkit|==== UP|Plugin" out/log.txt | cut -c1-900 > out/short.txt
exit 0
