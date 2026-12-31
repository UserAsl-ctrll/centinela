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
abrir; hasta "DIAG FIN-primera" 420
# 2) En segundo plano: pantalla apagada y Android dormido.
adb shell input keyevent 3; adb shell dumpsys battery unplug; adb shell input keyevent 26; adb shell dumpsys deviceidle force-idle >> $L 2>&1
echo "==== dormido $(date +%T)" >> $L; sleep 420
adb shell dumpsys deviceidle unforce >> $L 2>&1; adb shell dumpsys battery reset
# 3) La mata el sistema: ¿la despierta el trabajo programado?
adb shell dumpsys jobscheduler $P | grep -A25 "JOB.*$P" | head -60 > out/trabajo.txt
adb shell am force-stop com.none.x; matar; adb shell am stopservice $P >/dev/null 2>&1; sleep 5
echo "==== vivo antes: $(adb shell pidof $P)" >> $L
adb shell cmd jobscheduler run -f $P 7001 >> $L 2>&1; sleep 45
echo "==== vivo después: $(adb shell pidof $P)" >> $L
# 4) Sin red.
adb shell input keyevent 224; adb shell input keyevent 82
adb shell svc wifi disable; adb shell svc data disable; matar; adb shell setprop debug.centinela sinred; sleep 2
echo "==== sin red" >> $L; abrir; hasta "DIAG FIN-sinred" 240
# 5) La central no existe y el móvil está vacío.
adb shell svc wifi enable; adb shell svc data enable; matar; adb shell pm clear $P; permisos; adb shell setprop debug.centinela muerta; sleep 12
echo "==== central muerta" >> $L; abrir; hasta "DIAG FIN-muerta" 900
kill $OJO 2>/dev/null
G="Watchdog|WATCHDOG|lowmemorykiller|LowMemory|lmkd|died|I/flutter|E/flutter|AndroidRuntime|F/libc|F/DEBUG|centinela|===="
grep -E "$G" $L | cut -c1-1500 > out/short.txt
exit 0
