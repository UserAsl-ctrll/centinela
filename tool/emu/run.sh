#!/bin/bash
mkdir -p out; P=com.centinela.app; L=out/log.txt
adb install -r app.apk; adb root; sleep 4
permisos() { for x in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION POST_NOTIFICATIONS; do adb shell pm grant $P android.permission.$x || true; done; }
permisos
adb emu geo fix 4.35 50.85
adb shell settings put global hide_error_dialogs 1; sleep 50
( while true; do adb shell dumpsys window 2>/dev/null | grep -q "Application Not Responding" && { adb shell am force-stop com.google.android.apps.nexuslauncher; adb shell input keyevent 111; }; sleep 8; done ) > /dev/null 2>&1 &
OJO=$!
adb logcat -c; : > $L; adb logcat -v time >> $L &
abrir() { adb shell monkey -p $P -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
hasta() { # marca, segundos
  local end=$((SECONDS+$2))
  while [ $SECONDS -lt $end ]; do
    for f in $(grep -oE "DIAG FOTO [a-z0-9-]+" $L | awk '{print $3}'); do
      case " $done_ " in *" $f "*) ;; *) adb exec-out screencap -p > out/$f.png; done_="$done_ $f";; esac
    done
    grep -q "$1" $L && return; sleep 1
  done; echo "==== no llegó $1" >> $L; }
matar() { adb shell "kill -9 \$(pidof $P)"; echo "==== matada $(date +%T)" >> $L; sleep 3; }
# 1) Recién instalada, con la central.
# En frío el emulador tarda en calentar: una pasada previa y se borra todo.
abrir; sleep 45; adb shell am force-stop $P; adb shell pm clear $P; permisos; sleep 5; : > $L
abrir; hasta "DIAG FIN-primera" 420
kill $OJO 2>/dev/null
G="Watchdog|WATCHDOG|lowmemorykiller|LowMemory|lmkd|died|I/flutter|E/flutter|AndroidRuntime|F/libc|F/DEBUG|centinela|===="
grep -E "$G" $L | cut -c1-1500 > out/short.txt
exit 0
