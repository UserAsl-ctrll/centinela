#!/usr/bin/env bash
# Una petición por fuente, sin insistir ni saltarse verificaciones.
mkdir -p out
UA='Centinela/1.0 (app de preparacion ante crisis)'
while IFS='|' read -r id url; do
  [ -z "$id" ] && continue
  m=$(curl -sL --compressed -m 40 --max-filesize 40000000 -A "$UA" -o "out/$id" -D "out/$id.h" -w '%{http_code} %{content_type} %{size_download}B %{time_total}s %{url_effective}' "$url")
  echo "=== $id :: $m"
  head -c 350 "out/$id" 2>/dev/null | tr '\n\r' '  '; echo
done < tool/probe/cbrn.txt | tee out/_resumen.txt
