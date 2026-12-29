#!/bin/bash
mkdir -p out; P=com.centinela.app
adb install -r app.apk
for x in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION POST_NOTIFICATIONS; do adb shell pm grant $P android.permission.$x || true; done
adb shell cmd uimode night yes; adb emu geo fix 4.35 50.85
adb shell settings put global hide_error_dialogs 1; sleep 50
# La pantalla de inicio del Android virtual se cuelga y su cartel tapa la app.
( while true; do adb shell dumpsys window 2>/dev/null | grep -q "Application Not Responding" && { adb shell am force-stop com.google.android.apps.nexuslauncher; adb shell input keyevent 111; }; sleep 8; done ) > /dev/null 2>&1 &
OJO=$!
adb logcat -c; adb logcat -v time > out/log.txt &
adb shell monkey -p $P -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
end=$((SECONDS+1500)); done_=""
while [ $SECONDS -lt $end ]; do
  for f in $(grep -oE "DIAG FOTO [a-z0-9-]+" out/log.txt | awk '{print $3}'); do
    case " $done_ " in *" $f "*) ;; *) adb exec-out screencap -p > out/$f.png; done_="$done_ $f";; esac
  done
  grep -q "DIAG FIN" out/log.txt && break
  sleep 1
done
adb shell dumpsys notification --noredact > out/notif.txt 2>&1
adb shell cmd statusbar expand-notifications; sleep 4; adb exec-out screencap -p > out/avisos.png; adb shell cmd statusbar collapse
kill $OJO 2>/dev/null
echo "==== REINICIO" >> out/log.txt
adb reboot; sleep 20; adb wait-for-device
for i in $(seq 1 60); do [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ] && break; sleep 3; done
adb logcat -v time > out/log2.txt &
sleep 100
{ echo "== proceso"; adb shell pidof $P; echo "== servicio"; adb shell dumpsys activity services $P | head -60; echo "== alarma"; adb shell dumpsys alarm | grep -A4 -i VIGIL_CHECK | head -20; } > out/reinicio.txt 2>&1
adb exec-out screencap -p > out/tras-reinicio.png
adb shell dumpsys notification --noredact > out/notif2.txt 2>&1
G="Watchdog|WATCHDOG|lowmemorykiller|LowMemory|lmkd|died|I/flutter|E/flutter|AndroidRuntime|F/libc|F/DEBUG|centinela"
grep -E "$G" out/log.txt | cut -c1-1800 > out/short.txt
grep -E "$G" out/log2.txt | cut -c1-1200 > out/short2.txt; rm -f out/log2.txt
exit 0
