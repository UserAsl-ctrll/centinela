#!/usr/bin/env bash
# Crea la clave de firma fija de Centinela y la guarda como secreto del repo.
# Se ejecuta UNA vez, en tu ordenador. Necesita Java (keytool) y GitHub CLI
# (gh, con la sesión iniciada: gh auth login).
#
# Sin esta clave, cada APK sale firmado con una distinta y Android no deja
# instalar una versión encima de otra.
set -euo pipefail
repo="UserAsl-ctrll/centinela"
file="$HOME/centinela.p12"

if [ -e "$file" ]; then
  echo "Ya existe $file: se usa esa clave (no se crea otra)."
  read -rsp "Contraseña de la clave: " pass; echo
else
  read -rsp "Inventa una contraseña para la clave (8 o más caracteres): " pass; echo
  [ "${#pass}" -ge 8 ] || { echo "Muy corta."; exit 1; }
  P="$pass" keytool -genkeypair -storetype PKCS12 -keystore "$file" -alias centinela \
    -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Centinela" -storepass:env P -keypass:env P
fi

base64 < "$file" | tr -d '\n' | gh secret set CENTINELA_KEYSTORE -R "$repo"
printf '%s' "$pass" | gh secret set CENTINELA_KEY_PASSWORD -R "$repo"
echo
echo "Listo. Guarda una copia de $file y su contraseña en un sitio seguro:"
echo "si se pierden, no se podrá actualizar la app sin desinstalarla."
