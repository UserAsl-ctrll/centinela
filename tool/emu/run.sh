#!/bin/bash
# Instala el APK de verdad, lo abre y guarda pantallas y registro.
set -x
mkdir -p out
adb logcat -c
adb install -r app.apk
adb shell pm grant com.centinela.app android.permission.POST_NOTIFICATIONS || true
adb logcat -v time > out/log.txt &
adb shell monkey -p com.centinela.app -c android.intent.category.LAUNCHER 1
for i in $(seq 1 14); do
  sleep 30
  adb exec-out screencap -p > "out/s$(printf %02d "$i").png"
  adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb pull /sdcard/u.xml "out/u$i.xml" >/dev/null 2>&1
done
adb shell dumpsys activity services com.centinela.app > out/services.txt
adb shell run-as com.centinela.app ls -R . > out/files.txt 2>&1 || true
grep -E "DIAG|flutter|AndroidRuntime|mlkit|MlKit|centinela" out/log.txt | cut -c1-900 > out/short.txt
exit 0
