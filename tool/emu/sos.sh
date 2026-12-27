#!/bin/bash
# Comprueba el botón de emergencia en el Android virtual de la CI. Los SMS no
# salen de aquí: el número es el de un segundo emulador (puerto 5556).
set -x
mkdir -p out
P=com.centinela.app
N=com.centinela.centinela.sos
export ANDROID_SERIAL=emulator-5554
ME=+15555215556 # otro Android virtual de esta misma máquina
R=out/resultado.txt
: > $R
sh_() { adb shell "$@" 2>/dev/null | tr -d '\r'; }
snap() { adb exec-out screencap -p > "out/$1.png"; }
ok() { echo "BIEN  $1" >> $R; }
bad() { echo "FALLO $1" >> $R; }
# check "texto" orden...   (la orden dice si va bien)
check() { local t="$1"; shift; if "$@"; then ok "$t"; else bad "$t"; snap "fallo-$(grep -c FALLO $R)"; fi; }
# Espera hasta $1 segundos a que la orden sea cierta.
until_() { local s=$1; shift; for _ in $(seq "$s"); do "$@" && return 0; sleep 1; done; return 1; }
run_() { sh_ cat /data/data/$P/files/sos/run.json; }
phase() { [ "$(run_ | python3 -c 'import json,sys; print(json.load(sys.stdin).get("phase"))' 2>/dev/null)" = "$1" ]; }
# Valor de una expresión de Python sobre la alarma (r) y su primer contacto (l).
val() { run_ | python3 -c "
import json,sys
r=json.load(sys.stdin); l=(r.get('lines') or [{}])[0]
print($1)" 2>/dev/null; }
is() { [ "$(val "$1")" = "$2" ]; }
sent() { sh_ content query --uri content://sms/sent --projection address:body | grep -c Row; }
inbox() { adb -s emulator-5556 shell content query --uri content://sms/inbox --projection address:body | grep -c Row; }
more() { [ "$($1)" -gt "$2" ]; }
ui() { adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb shell cat /sdcard/u.xml; }
sees() { ui | grep -q "$1"; }
tap() {
  ui > /tmp/u.xml
  xy=$(python3 - "$1" <<'PY'
import re,sys
for n in re.findall(r'<node [^>]*>',open('/tmp/u.xml').read()):
    if re.search(r'(content-desc|text)="[^"]*'+re.escape(sys.argv[1]),n):
        a=list(map(int,re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',n).groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break
PY
)
  [ -n "$xy" ] && adb shell input tap $xy
  [ -n "$xy" ]
}
# Toca justo lo que se llama así, no lo que lo contiene.
tap_exact() {
  ui > /tmp/u.xml
  xy=$(python3 - "$1" <<'PY'
import re,sys
for n in re.findall(r'<node [^>]*>',open('/tmp/u.xml').read()):
    if re.search(r' (content-desc|text)="'+re.escape(sys.argv[1])+'"',n):
        a=list(map(int,re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',n).groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break
PY
)
  [ -n "$xy" ] && adb shell input tap $xy
  [ -n "$xy" ]
}
sos_button() { adb shell input tap 967 2255; } # abajo a la derecha, en todas las pestañas
screen() { adb shell am start -n $P/$N.SosActivity -a $N.screen.$1 >/dev/null; }
fg() { sh_ dumpsys activity services $P/$N.SosService | grep -q "isForeground=true"; }
calls() { sh_ dumpsys telephony.registry | grep -m1 -o 'mCallState=[0-9]*'; }
config() { # cuenta atrás, extra
  echo "{\"name\":\"Prueba\",\"lang\":\"es\",\"countdown\":$1,\"cap\":60,\"contacts\":$2$3}" > /tmp/config.json
  adb push /tmp/config.json /data/local/tmp/c.json >/dev/null
  local u; u=$(sh_ stat -c %u /data/data/$P/files)
  adb shell "mkdir -p /data/data/$P/files/sos && cp /data/local/tmp/c.json /data/data/$P/files/sos/config.json && chown -R $u:$u /data/data/$P/files/sos && restorecon -R /data/data/$P/files/sos"
}
cancel_() { adb shell input tap 540 1160; } # uiautomator no llega: la pantalla cambia cada segundo
PEOPLE="[{\"name\":\"Ana\",\"phone\":\"$ME\"}]"
stop_all() { adb shell am start-foreground-service -n $P/$N.SosService -a $N.STOP >/dev/null 2>&1; sleep 3; }

T=$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager; [ -x "$T" ] || T=$(command -v avdmanager || ls -d $ANDROID_HOME/cmdline-tools/*/bin/avdmanager | tail -1)
echo no | $T create avd -n dos -k "system-images;android-34;google_apis;x86_64" --force
$ANDROID_HOME/emulator/emulator -avd dos -port 5556 -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -memory 2048 > /tmp/dos.txt 2>&1 &
until_ 240 bash -c '[ "$(adb -s emulator-5556 shell getprop sys.boot_completed 2>/dev/null | tr -d "\r")" = 1 ]' && ok "segundo móvil encendido" || bad "segundo móvil"
adb root; sleep 3; adb wait-for-device
adb install -r app.apk
for x in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION POST_NOTIFICATIONS; do adb shell pm grant $P android.permission.$x; done
adb shell settings put global hide_error_dialogs 1; adb shell settings put secure show_first_crash_dialog 0; sleep 40
adb emu geo fix 4.35171 50.85034
adb logcat -c; adb logcat -v time > out/log.txt &
sleep 20

echo "== Pantalla de la app" >> $R
adb shell am start -n $P/com.centinela.centinela.MainActivity >/dev/null; sleep 25
# El Android virtual va tan justo que su propia pantalla de inicio se cuelga, y
# el cartel tapa los toques.
for i in 1 2 3 4 5 6; do sees "isn.t responding" && { tap "Wait" || tap "Close app"; sleep 6; }; done
check "primer arranque" until_ 30 sees "Paso 1 de 3"
tap "Ahora no"; sleep 2; tap "Saltar"; sleep 2
check "paso 3, a quién avisar" sees "Paso 3 de 3"
# El campo lleva su nombre en «hint»: se toca por su sitio.
field() { ui > /tmp/u.xml; python3 - "$1" <<'PY'
import re,sys
f=[n for n in re.findall(r'<node [^>]*>',open('/tmp/u.xml').read()) if 'EditText' in n]
a=list(map(int,re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',f[int(sys.argv[1])]).groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2)
PY
}
adb shell input tap $(field 0); sleep 2; adb shell input text Ana; sleep 1
adb shell input tap $(field 1); sleep 2; adb shell input text "$ME"; sleep 1; snap 01-primer-arranque
tap "Terminar"; sleep 5; snap 01b-permiso-sms
check "pide el permiso de SMS al configurarlo" sees "SMS"
tap_exact "Allow"; sleep 3
sh_ cat /data/data/$P/files/sos/config.json > out/config.json
check "el contacto del paso 3 queda guardado" grep -q '"phone":"+15555215556"' out/config.json
check "permiso de SMS concedido" bash -c "adb shell dumpsys package $P | grep -q 'SEND_SMS: granted=true'"
snap 02-portada
app() { adb shell am start -n $P/com.centinela.centinela.MainActivity >/dev/null; sleep 5; sees "Mantén pulsado" || { sos_button; sleep 4; }; }
app; snap 02b-emergencia
check "SOS de la portada abre el botón de emergencia con el contacto" sees "Ana"
sees "Permisos\|Dar permiso" && ui | grep -oE 'content-desc="[^"]*"' > out/faltan.txt

echo "== Accesos" >> $R
check "los dos widgets están disponibles" test "$(sh_ dumpsys appwidget | grep -c "$N.SosWidget")" -ge 2
check "acceso directo del icono" bash -c "adb shell dumpsys shortcut | grep -q 'id=sos'"
adb shell cmd statusbar add-tile $P/$N.SosTile; sleep 2
adb shell cmd statusbar expand-settings; sleep 2; snap 03-panel; adb shell cmd statusbar collapse; sleep 1

echo "== Cuenta atrás y cancelar (desde el panel rápido)" >> $R
S0=$(sent)
adb shell input keyevent 3; sleep 1
adb shell cmd statusbar click-tile $P/$N.SosTile
check "el panel rápido abre la cuenta atrás" until_ 4 phase countdown
snap 04-cuenta-atras; cancel_
check "cancelada" until_ 4 phase idle
sleep 11
check "cancelar no manda nada" test "$(sent)" = "$S0"

echo "== Simulacro" >> $R
adb shell am start -n $P/$N.SosActivity -a $N.screen.BEGIN --ez drill true >/dev/null
check "simulacro en marcha" until_ 16 phase active
sleep 4; snap 05-simulacro
check "el simulacro no abre el teléfono" sees "Simulacro en marcha"
check "el simulacro no manda SMS" test "$(sent)" = "$S0"
tap "Terminar el simulacro"
check "simulacro terminado" until_ 5 phase ended
sleep 5

echo "== Alarma de verdad" >> $R
config 5 "$PEOPLE" ",\"emergency\":\"112\",\"emergencyAt\":$(date +%s)000"
adb shell input keyevent 3; sleep 1
screen BEGIN
check "en marcha" until_ 16 phase active
check "el sistema confirma el SMS" until_ 30 is "l.get('sentAt',0)>0" True
check "el SMS está en enviados" until_ 10 more sent "$S0"
if until_ 30 more inbox 0; then ok "el SMS llega al otro móvil"; else
  # ¿Es cosa nuestra o del emulador? Control sin Centinela: el propio sistema manda
  # un SMS al mismo número, y la consola mete otro directamente en el segundo móvil.
  adb shell service call isms 5 i32 1 s16 com.android.shell s16 null s16 $ME s16 null s16 control-1 i32 0 i32 0 i32 1 i64 0 > out/control.txt
  adb shell service call isms 5 i32 1 s16 com.android.shell s16 null s16 5556 s16 null s16 control-2 i32 0 i32 0 i32 1 i64 0 >> out/control.txt
  sleep 15; C=$(inbox)
  adb -s emulator-5556 emu sms send 5554 control-3 >> out/control.txt; sleep 5
  adb -s emulator-5556 shell content query --uri content://sms --projection address:body:type >> out/control.txt
  sh_ content query --uri content://sms/sent --projection address:body >> out/control.txt
  if [ "$C" -gt 0 ]; then bad "el SMS no llega al otro móvil, y uno del sistema sí"; else echo "SIN COMPROBAR el emulador no pasa SMS de uno a otro: tampoco llega uno mandado por el propio Android" >> $R; fi
fi
sleep 3; snap 06-marcador
sh_ content query --uri content://sms/sent --projection address:body > out/sms.txt
adb -s emulator-5556 shell content query --uri content://sms/inbox --projection address:body > out/recibido.txt
check "el mensaje lleva enlace, coordenadas y batería" grep -Eq "SOS Prueba: necesito ayuda.*maps.google.com/\?q=[0-9.]+,[0-9.]+ .*Bateria" out/sms.txt
sh_ dumpsys activity activities | grep -m3 -E "topResumedActivity|ResumedActivity" > out/encima.txt
check "se abre el teléfono" grep -qi dialer out/encima.txt
ui > out/marcador.xml
check "con el 112 puesto (país visto por GPS, aunque la red virtual sea de Estados Unidos)" grep -q 'text="112"' out/marcador.xml
echo "      número: $(grep -oE 'text="(112|911)"' out/marcador.xml | head -1), $(calls)" >> $R
check "sin llamar" test "$(calls)" = "mCallState=0"
check "servicio en primer plano" fg
check "se abre una sola vez" is "r['dialed']" True
adb shell input keyevent 4; adb shell input keyevent 4; sleep 2
screen SHOW; sleep 3; snap 07-alarma
adb shell cmd statusbar expand-notifications; sleep 2; snap 08-notificacion; check "la notificación enseña «Estoy bien, parar»" sees "Estoy bien, parar"; adb shell cmd statusbar collapse; sleep 1

echo "== Cerrar la app y matar procesos" >> $R
adb shell input keyevent 3
# Como lo haría una persona: recientes y deslizar hacia arriba.
tasks() { sh_ dumpsys activity recents | grep -E "Recent #" | grep -c "MainActivity}" ; }
adb shell am start -n $P/com.centinela.centinela.MainActivity >/dev/null; sleep 4
check "la app está en recientes" test "$(tasks)" -ge 1
adb shell input keyevent 187; sleep 3; snap 08b-recientes
adb shell input tap 540 2350; sleep 1 # quita la burbuja de ayuda
adb shell input keyevent 3; sleep 1; adb shell input keyevent 187; sleep 3
adb shell "input motionevent DOWN 540 1200; for y in 1100 1000 900 800 700 600 500 400 300 200 100; do input motionevent MOVE 540 \$y; done; input motionevent UP 540 60"; sleep 3
if [ "$(tasks)" != 0 ]; then
  # El otro modo de siempre: ir al final de la lista y «Clear all».
  adb shell input keyevent 3; sleep 1; adb shell input keyevent 187; sleep 3
  for _ in 1 2 3 4 5 6; do tap_exact "Clear all" && break; adb shell input swipe 200 1100 950 1100 200; sleep 2; done
  sleep 3
fi
snap 08c-recientes-despues
sh_ dumpsys activity recents | grep "Recent #" > out/tareas.txt
check "la app ya no está en recientes" test "$(tasks)" = 0
check "sobrevive a quitar la app de recientes" fg
adb shell kill -9 $(sh_ pidof $P); sleep 3
check "sobrevive a que muera la app" fg
OLD=$(sh_ pidof $P:sos); adb shell kill -9 $OLD
back() { local n; n=$(sh_ pidof $P:sos); [ -n "$n" ] && [ "$n" != "$OLD" ] && fg; }
check "si muere su propio proceso, vuelve solo" until_ 90 back
check "y sigue en marcha" phase active
S1=$(sent); sleep 15
check "al volver no repite el aviso" test "$(sent)" = "$S1"

echo "== Moverse" >> $R
screen SHOW; sleep 2; adb shell input keyevent 3
adb emu geo fix 4.37171 50.86034
moved() { adb emu geo fix 4.37171 50.86034 >/dev/null; more sent "$S1"; }
check "tras moverse un kilómetro sale otra posición" until_ 170 moved
sh_ content query --uri content://sms/sent --projection address:body > out/sms.txt

echo "== Batería" >> $R
S2=$(sent); adb emu power ac off; adb emu power capacity 14
check "aviso al bajar del 15 %" until_ 40 more sent "$S2"
S2=$(sent); adb emu power capacity 4
check "último aviso al 5 %" until_ 60 more sent "$S2"
adb emu power capacity 80; adb emu power ac on

echo "== Reiniciar el móvil" >> $R
adb reboot; sleep 5; adb wait-for-device; until_ 120 bash -c '[ "$(adb shell getprop sys.boot_completed | tr -d "\r")" = 1 ]'; sleep 5
adb root; sleep 3; adb wait-for-device; adb logcat -v time >> out/log.txt &
check "tras reiniciar, la alarma sigue" until_ 120 fg
check "fase activa" phase active
sleep 8; adb shell input keyevent 82; adb shell cmd statusbar expand-notifications; sleep 2; snap 09-tras-reiniciar; adb shell cmd statusbar collapse
sh_ dumpsys activity services $P/$N.SosService | grep -iE "types|isForeground" > out/tipo.txt

adb shell pm grant $P android.permission.ACCESS_BACKGROUND_LOCATION; sleep 15 # Android tarda en guardar el permiso en disco
adb reboot; sleep 5; adb wait-for-device; until_ 120 bash -c '[ "$(adb shell getprop sys.boot_completed | tr -d "\r")" = 1 ]'; sleep 5
adb root; sleep 3; adb wait-for-device; adb logcat -v time >> out/log.txt &
until_ 120 fg; B=$(date +%s)000
fresh() { adb emu geo fix 4.37171 50.86034 >/dev/null; is "(r.get('fix') or {}).get('at',0)>$B" True; }
check "con «Permitir siempre», tras reiniciar vuelve a leer la ubicación sin tocar nada" until_ 60 fresh
sh_ dumpsys package $P | grep -m2 -E "ACCESS_BACKGROUND_LOCATION: granted" >> out/tipo.txt
sh_ logcat -d -s centinela.sos >> out/tipo.txt
sh_ dumpsys activity services $P/$N.SosService | grep -iE "types=" >> out/tipo.txt

echo "== Parar" >> $R
S3=$(sent); screen STOP; sleep 4; snap 10-confirmar
check "pide confirmar" sees "Estás bien de verdad"
tap "PARAR Y AVISAR" || tap "Parar y avisar"
check "parada" until_ 6 phase ended
check "sale «Estoy bien»" until_ 20 more sent "$S3"
gone() { ! fg; }
check "el servicio se apaga" until_ 15 gone

echo "== Sin cobertura" >> $R
config 0 "$PEOPLE"
adb shell cmd connectivity airplane-mode enable; sleep 6
S4=$(sent); screen BEGIN
check "sin contar, empieza al momento" until_ 5 phase active
check "dice que no ha salido y por qué" until_ 100 is "len(l.get('error',''))>0" True
echo "      motivo: $(val "l.get('error')")" >> $R
sleep 3; adb shell input keyevent 4; adb shell input keyevent 4; sleep 1; screen SHOW; sleep 3; snap 11-sin-cobertura
adb shell cmd connectivity airplane-mode disable
check "sale sola al volver la cobertura" until_ 200 is "l.get('sentAt',0)>0" True
stop_all

echo "== Sin contactos y modo discreto" >> $R
config 0 "[]"
screen BEGIN; sleep 6
sh_ dumpsys activity activities | grep -m3 ResumedActivity > out/encima2.txt
check "sin contactos también abre el teléfono" grep -qi dialer out/encima2.txt
stop_all; adb shell input keyevent 3; sleep 4
config 3 "$PEOPLE" ',"discreet":true'
S5=$(sent); screen BEGIN; sleep 1; snap 12-discreto
check "discreto: manda el SMS" until_ 30 more sent "$S5"
sleep 3
sh_ dumpsys activity activities | grep -m3 ResumedActivity > out/encima3.txt
check "discreto: ni teléfono ni pantalla" bash -c "! grep -qiE 'dialer|SosActivity' out/encima3.txt"
adb shell cmd statusbar expand-notifications; sleep 2; snap 13-discreto-notificacion; adb shell cmd statusbar collapse
stop_all

echo "== Móvil bloqueado con PIN" >> $R
config 3 "$PEOPLE"
adb shell locksettings set-pin 1234; adb shell input keyevent 26; sleep 3; adb shell input keyevent 26; sleep 2
S6=$(sent); screen BEGIN; sleep 2; snap 14-bloqueado
check "bloqueado: manda el SMS" until_ 30 more sent "$S6"
sleep 3; snap 15-bloqueado-despues
adb shell input text 1234; adb shell input keyevent 66; sleep 4; snap 15b-desbloqueado
sh_ dumpsys activity activities | grep -m3 ResumedActivity > out/encima4.txt
check "al desbloquear se abre el teléfono" grep -qi dialer out/encima4.txt
stop_all; adb shell locksettings clear --old 1234; config 10 "$PEOPLE"

echo "== Widget en el inicio" >> $R
adb shell input keyevent 82; app
for _ in 1 2 3 4 5 6; do sees "Poner el widget" && break; adb shell input swipe 540 1900 540 700 300; sleep 1; done
tap "Poner el widget"; sleep 4; snap 16-poner-widget
tap "Add to home screen" || tap "Add automatically" || tap "Add"
sleep 4; adb shell input keyevent 3; sleep 3; snap 17-widget
check "el widget se instala" bash -c "adb shell dumpsys appwidget | sed -n '/^Widgets:/,\$p' | grep -q SosWidget"
tap "Emergencia"
check "tocar el widget abre la cuenta atrás" until_ 6 phase countdown
snap 18-widget-tocado; cancel_; sleep 2
check "y se cancela" phase idle

check "nunca ha habido una llamada" test "$(calls)" = "mCallState=0"
check "sin fallos de la app" bash -c "! grep -A1 'FATAL EXCEPTION' out/log.txt | grep -q 'Process: $P'"
grep -A25 "FATAL EXCEPTION" out/log.txt | head -80 > out/caidas.txt
grep -iE "centinela" out/log.txt | tail -400 | cut -c1-400 > out/corto.txt; rm -f out/log.txt
adb -s emulator-5556 emu kill; tail -5 /tmp/dos.txt > out/dos.txt
echo FIN >> $R
exit 0
