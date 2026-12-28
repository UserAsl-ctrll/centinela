#!/usr/bin/env python3
"""Traduce al español lo que oyó procesar.py, en inglés o en alemán. Uso: traducir.py CARPETA

Se corta por frases, no por subtítulo: traducidas a trozos no se entienden."""
import glob, json, os, re, subprocess, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'manuales'))
from construir import Translator, same_numbers
D = '/tmp/de-es'
if not os.path.exists(D + '/model.safetensors'):
    # El modelo viene en el formato antiguo de PyTorch: se pasa a safetensors solo con los pesos.
    from huggingface_hub import snapshot_download
    import torch
    src = snapshot_download('Helsinki-NLP/opus-mt-de-es', ignore_patterns=['*.h5', '*.ot', '*.msgpack'])
    subprocess.run(['cp', '-rL', src, D], check=True)
    w = {}
    try:
        w = torch.load(D + '/pytorch_model.bin', map_location='cpu', weights_only=False)
    finally:
        os.remove(D + '/pytorch_model.bin')
    torch.save(w, D + '/pytorch_model.bin')
TR = {'de': Translator('/tmp/mt-de', D), 'en': Translator()}
for f in sorted(glob.glob(sys.argv[1] + '/*.json')):
    d = json.load(open(f))
    if d['lang'] not in TR or not d['subs']: continue
    # Junta los trozos de una frase, traduce y vuelve a repartir por tiempo.
    G, cur = [], []
    for a, b, _, t, _ in d['subs']:
        cur.append((a, b, t))
        if re.search(r'[.!?]["»]?$', t) or sum(len(x[2]) for x in cur) > 320: G.append(cur); cur = []
    if cur: G.append(cur)
    src = [' '.join(x[2] for x in g) for g in G]
    out = []
    for g, de, es in zip(G, src, TR[d['lang']](src)):
        ok = int(same_numbers(de, es)); n = len(g); words = es.split(); tot = sum(len(x[2]) for x in g) or 1; i = 0; acc = 0
        for k, (a, b, t) in enumerate(g):
            acc += len(t); j = len(words) if k == n - 1 else round(len(words) * acc / tot)
            out.append([a, b, ' '.join(words[i:j]), t, ok]); i = j
    d['subs'] = out; json.dump(d, open(f, 'w'), ensure_ascii=False); print(d['key'], len(G))
