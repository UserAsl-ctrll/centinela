#!/usr/bin/env bash
# Baja una vez el motor (llama.cpp, MIT) y el modelo (Gemma 4 E2B, Apache-2.0) y
# lo deja contestando en el puerto 8080. Sin él, la central publica igual, con
# los análisis de reglas.
set -euo pipefail
dir=/tmp/ia
mkdir -p "$dir/bin"
if ! ls "$dir"/bin/llama-server >/dev/null 2>&1; then
  url=$(gh api 'repos/ggml-org/llama.cpp/releases?per_page=20' --jq '[.[].assets[]|select(.name|test("bin-ubuntu-x64\\.(tar\\.gz|zip)$"))|.browser_download_url][0]')
  echo "motor: $url"
  curl -fsSL --retry 3 -o /tmp/motor "$url"
  mkdir -p /tmp/motor.d
  tar xzf /tmp/motor -C /tmp/motor.d 2>/dev/null || unzip -qo /tmp/motor -d /tmp/motor.d
  cp -a "$(dirname "$(find /tmp/motor.d -name llama-server | head -1)")"/. "$dir/bin/"
fi
if [ ! -s "$dir/$MODELO" ]; then
  curl -fsSL --retry 5 -C - -o "$dir/$MODELO.part" "https://huggingface.co/unsloth/gemma-4-E2B-it-GGUF/resolve/main/$MODELO"
  mv "$dir/$MODELO.part" "$dir/$MODELO"
fi
ls -la "$dir" | head
LD_LIBRARY_PATH="$dir/bin" nohup "$dir/bin/llama-server" -m "$dir/$MODELO" --host 127.0.0.1 --port 8080 \
  -c 8192 -np 1 -t "$(nproc)" --jinja --no-webui > /tmp/ia.log 2>&1 &
echo "IA arrancando"
