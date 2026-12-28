#!/usr/bin/env python3
"""Traduce al español lo que oyó procesar.py. Uso: traducir.py CARPETA [CLAVE…]

Se traduce por frases, no por subtítulo: traducidas a trozos no se entienden.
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
            r = self.t.translate_batch([self.sp.encode('<2es> ' + s, out_type=str) + ['</s>'] for s in sents[i:i + 8]], beam_size=3, batch_type='tokens', max_batch_size=1024, max_decoding_length=400)
            out += [self.sp.decode(x.hypotheses[0]).strip() for x in r]
        return out


TR = {}
def tr(lang):
    if lang not in TR: TR[lang] = Madlad() if lang == 'de' else Translator()
    return TR[lang]


for f in sorted(glob.glob(sys.argv[1] + '/*.json')):
    d = json.load(open(f))
    if d['lang'] not in ('en', 'de') or not d['subs'] or sys.argv[2:] and d['key'] not in sys.argv[2:]: continue
    # El texto seguido, partido en frases; luego cada subtítulo recoge las palabras
    # que le tocan por su sitio en la frase.
    text = ''; at = []
    for a, b, _, t, _ in d['subs']:
        text += (' ' if text else '') + t; at.append(len(text))
    cut = [0] + [m.end() for m in re.finditer(r'(?<=[a-zäöüß]{3}[.!?]) (?=[A-ZÄÖÜ"„])|(?<=\d{4}[.!?]) (?=[A-ZÄÖÜ])', text)] + [len(text)]
    src = [text[i:j].strip() for i, j in zip(cut, cut[1:])]
    ES = tr(d['lang'])(src)
    words = []  # (posición en el original, palabra, ¿cuadran las cifras?)
    for i, j, de, es in zip(cut, cut[1:], src, ES):
        w = es.split(); ok = int(same_numbers(de, es))
        words += [(i + (j - i) * (k + 1) / len(w) - .5, x, ok) for k, x in enumerate(w)]
    out = []; k = 0
    for (a, b, _, t, _), end in zip(d['subs'], at):
        mine = []
        while k < len(words) and words[k][0] <= end: mine.append(words[k]); k += 1
        out.append([a, b, ' '.join(x[1] for x in mine), t, int(all(x[2] for x in mine))])
    d['subs'] = out; d['frases'] = list(zip(src, ES)); json.dump(d, open(f, 'w'), ensure_ascii=False); print(d['key'], len(src), flush=True)
