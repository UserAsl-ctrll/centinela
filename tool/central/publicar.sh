#!/usr/bin/env bash
# Publica el paquete en la rama `datos`: una sola confirmación, sin historia, y
# las tres versiones anteriores de cada pieza (quien tenga la portada de hace
# unos minutos aún encuentra lo suyo).
#   REMOTO=url tool/central/publicar.sh carpeta
set -euo pipefail
from=$1
work=${CENTRAL_ANTES:-/tmp/central/datos}
branch=${CENTRAL_RAMA:-datos}
mkdir -p "$work"
[ -d "$work/.git" ] || git -C "$work" init -q -b "$branch"
cp "$from"/*.json.gz "$from"/indice.json "$from"/salud.json "$work"/
for kind in ahora memoria novedades; do
  { ls -t "$work"/$kind-*.json.gz 2>/dev/null || true; } | tail -n +5 | xargs -r rm -f
done
cat > "$work/README.md" <<'T'
# Datos de la central de Centinela

Los escribe sola la central (`tool/central` en la rama principal). Titulares, enlaces y análisis de fuentes públicas,
iguales para todos. `indice.json` dice qué paquete es el último; `salud.json`, qué fuentes contestan.
T
cd "$work"
git config user.name 'Central de Centinela'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
git checkout -q --orphan nueva
git add -A
git commit -qm "Paquete $(date -u +%FT%TZ)"
git branch -M nueva "$branch"
[ -n "${REMOTO:-}" ] || { echo 'sin remoto: solo en local'; exit 0; }
for i in 1 2 3; do
  git push -qf "$REMOTO" "HEAD:$branch" && { echo "publicado en $branch"; exit 0; }
  sleep $((i * 5))
done
exit 1
