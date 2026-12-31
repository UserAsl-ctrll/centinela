#!/usr/bin/env bash
# Baja una vez lo que piensa (llama.cpp, MIT, con Gemma 4 E2B, Apache-2.0) y lo
# que traduce (MADLAD-400 3B, Apache-2.0) y los deja contestando en los puertos
# 8080 y 8081. Sin ellos la central publica igual: sin traducir y con los
# análisis de reglas.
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
(
  python3 -m venv /tmp/venv && /tmp/venv/bin/pip install -q ctranslate2 sentencepiece
  mkdir -p "$dir/traductor"
  for f in config.json shared_vocabulary.json spiece.model model.bin; do
    [ -s "$dir/traductor/$f" ] && continue
    curl -fsSL --retry 5 -C - -o "$dir/traductor/$f.part" "https://huggingface.co/$TRADUCTOR/resolve/main/$f"
    mv "$dir/traductor/$f.part" "$dir/traductor/$f"
  done
  nohup /tmp/venv/bin/python -I tool/central/traductor.py "$dir/traductor" 8081 > /tmp/traductor.log 2>&1 &
) || echo 'sin traductor'
LD_LIBRARY_PATH="$dir/bin" nohup "$dir/bin/llama-server" -m "$dir/$MODELO" --host 127.0.0.1 --port 8080 \
  -c 8192 -np 1 -t "$(nproc)" --jinja --no-webui > /tmp/ia.log 2>&1 &
echo "IA arrancando"
