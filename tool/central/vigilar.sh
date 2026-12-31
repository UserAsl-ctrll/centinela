#!/usr/bin/env bash
# Si la central falla varias veces seguidas, abre un aviso en GitHub (llega por
# correo al dueño) y lo cierra solo cuando vuelve a ir. También mantiene vivo el
# horario: GitHub lo apaga a los 60 días sin cambios en el repositorio.
set -uo pipefail
repo=${GITHUB_REPOSITORY}
# Si la has parado tú, se queda parada.
state=$(gh api "repos/$repo/actions/workflows/central.yml" --jq .state 2>/dev/null)
[ "$state" = disabled_manually ] || gh api -X PUT "repos/$repo/actions/workflows/central.yml/enable" >/dev/null 2>&1 || true
title='La central lleva tres vueltas fallando'
open=$(gh api "repos/$repo/issues?state=open&per_page=100" --jq ".[]|select(.title==\"$title\")|.number" | head -1)
if [ "$BIEN" = true ]; then
  [ -z "$open" ] && exit 0
  gh api "repos/$repo/issues/$open/comments" -f body='Arreglado: la última vuelta ha ido bien.' >/dev/null
  gh api -X PATCH "repos/$repo/issues/$open" -f state=closed >/dev/null
  exit 0
fi
bad=$(gh api "repos/$repo/actions/workflows/central.yml/runs?status=completed&per_page=2" --jq '[.workflow_runs[]|select(.conclusion=="failure")]|length')
if [ -z "$open" ] && [ "${bad:-0}" -ge 2 ]; then
  gh api "repos/$repo/issues" -f title="$title" -f body="Mientras tanto la app lee las fuentes por su cuenta, así que no te quedas a oscuras. Registro: https://github.com/$repo/actions/runs/$GITHUB_RUN_ID" >/dev/null
fi
