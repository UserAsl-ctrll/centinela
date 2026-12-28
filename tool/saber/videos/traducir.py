#!/usr/bin/env python3
"""Traduce al español lo que oyó procesar.py. Uso: traducir.py CARPETA [CLAVE…]

Se corta por frases, no por subtítulo: traducidas a trozos no se entienden.
El inglés, con opus-mt; el alemán, con MADLAD-400 (Google, Apache 2.0), que
entiende bastante mejor los oficios."""
import glob, json, os, re, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'manuales'))
from construir import Translator, same_numbers


class Madlad:
    def __init__(self):
        import ctranslate2, sentencepiece
        from huggingface_hub import snapshot_download
        d = snapshot_download('santhosh/madlad400-3b-ct2')
        self.sp = sentencepiece.SentencePieceProcessor(); self.sp.load(next(iter(glob.glob(d + '/*.model'))))
        self.t = ctranslate2.Translator(d, compute_type='int8', inter_threads=1, intra_threads=os.cpu_count() or 4)

    def __call__(self, sents):
        out = []
        for i in range(0, len(sents), 8):
            r = self.t.translate_batch([self.sp.encode('<2es> ' + s, out_type=str) for s in sents[i:i + 8]], beam_size=3, batch_type='tokens', max_batch_size=1024, no_repeat_ngram_size=5, max_decoding_length=400)
            out += [self.sp.decode(x.hypotheses[0]).strip() for x in r]
        return out


TR = {}
def tr(lang):
    if lang not in TR: TR[lang] = Madlad() if lang == 'de' else Translator()
    return TR[lang]


for f in sorted(glob.glob(sys.argv[1] + '/*.json')):
    d = json.load(open(f))
    if d['lang'] not in ('en', 'de') or not d['subs'] or sys.argv[2:] and d['key'] not in sys.argv[2:]: continue
    # Junta los trozos de una frase, traduce y vuelve a repartir por tiempo.
    G, cur = [], []
    for a, b, _, t, _ in d['subs']:
        cur.append((a, b, t))
        if re.search(r'[.!?]["»]?$', t) or sum(len(x[2]) for x in cur) > 320: G.append(cur); cur = []
    if cur: G.append(cur)
    src = [' '.join(x[2] for x in g) for g in G]
    out = []
    for g, de, es in zip(G, src, tr(d['lang'])(src)):
        ok = int(same_numbers(de, es)); n = len(g); words = es.split(); tot = sum(len(x[2]) for x in g) or 1; i = 0; acc = 0
        for k, (a, b, t) in enumerate(g):
            acc += len(t); j = len(words) if k == n - 1 else round(len(words) * acc / tot)
            out.append([a, b, ' '.join(words[i:j]), t, ok]); i = j
    d['subs'] = out; json.dump(d, open(f, 'w'), ensure_ascii=False); print(d['key'], len(G), flush=True)
