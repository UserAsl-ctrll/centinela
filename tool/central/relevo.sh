#!/usr/bin/env bash
# El relevo: cada vuelta deja lanzada la siguiente. El horario de GitHub se
# retrasa o se salta vueltas, y la central no puede depender de eso; queda de
# respaldo, por si un relevo se pierde.
set -uo pipefail
repo=${GITHUB_REPOSITORY}
every=${CADA_SEGUNDOS:-1200}
runs="repos/$repo/actions/workflows/central.yml/runs?branch=$GITHUB_REF_NAME&per_page=10"
started=$(gh api "repos/$repo/actions/runs/$GITHUB_RUN_ID" --jq '.run_started_at|fromdateiso8601' 2>/dev/null || date +%s)
left=$((started + every - $(date +%s)))
[ "$left" -gt 0 ] && sleep "$left"
# Si el horario ya ha puesto otra a la cola, no hace falta.
other=$(gh api "$runs" --jq "[.workflow_runs[]|select(.id!=$GITHUB_RUN_ID and .status!=\"completed\")]|length" 2>/dev/null || echo 0)
if [ "${other:-0}" -gt 0 ]; then echo "ya hay otra vuelta en cola"; exit 0; fi
for n in 1 2 3; do
  gh api -X POST "repos/$repo/actions/workflows/central.yml/dispatches" -f ref="$GITHUB_REF_NAME" && { echo "siguiente vuelta lanzada"; exit 0; }
  sleep $((n * 20))
done
echo "no se pudo lanzar la siguiente: queda el horario"
