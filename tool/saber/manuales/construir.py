#!/usr/bin/env python3
"""Convierte un manual libre (Archive.org) en pasajes en español, con su página.

Entrada: tool/saber/manuales/fuentes.json. Salida: <id>.json con
{"id","titulo","ref","tema","pdf","paginas","pasajes":[[página,título,es,en],…]}.

Pasos: texto por páginas del PDF (pdftotext) → párrafos limpios (fuera cabeceras,
pies y restos de lectura óptica) → pasajes de 250 a 900 letras → traducción sin
conexión con opus-mt-tc-big-en-es (CC-BY 4.0) → control de cifras: si una cifra
del original no sale en la traducción, o sale otra nueva, el pasaje se queda en
inglés y la app lo dice. Nada se resume ni se añade.
"""
import json, os, re, subprocess, sys, time, urllib.parse, urllib.request

UA = {'User-Agent': 'CentinelaSaber/1.0 (https://github.com/UserAsl-ctrll/centinela)'}


def get(u, t=900):
    for k in range(4):
        try:
            return urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=t).read()
        except Exception as e:
            err = e
            time.sleep(6 * (k + 1))
    raise SystemExit(f'{u}: {err}')


def ocr(pdf, n):
    """Relee las páginas con Tesseract, que respeta las columnas (los PDF viejos
    traen un texto con las columnas mezcladas)."""
    from concurrent.futures import ThreadPoolExecutor

    def one(i):
        subprocess.run(['pdftoppm', '-r', '300', '-gray', '-f', str(i), '-l', str(i), '-singlefile', '-png', pdf, f'/tmp/p{i}'], check=False)
        r = subprocess.run(['tesseract', f'/tmp/p{i}.png', '-', '--psm', '1', '-l', 'eng'], capture_output=True, text=True, env={**os.environ, 'OMP_THREAD_LIMIT': '1'})
        if os.path.exists(f'/tmp/p{i}.png'):
            os.remove(f'/tmp/p{i}.png')
        return r.stdout.replace('\f', '')

    with ThreadPoolExecutor(os.cpu_count() or 4) as ex:
        return list(ex.map(one, range(1, n + 1)))


def pages(ia, todos=False, releer=False):
    """[(pdf, página, texto)] con la página del PDF, empezando en 1."""
    files = json.loads(get(f'https://archive.org/metadata/{ia}'))['files']
    pdfs = [f for f in files if f['name'].lower().endswith('.pdf')]
    base = sorted([f for f in pdfs if not f['name'].lower().endswith('_text.pdf')], key=lambda f: -int(f.get('size', 0)))
    if todos:
        base.sort(key=lambda f: [int(x) for x in re.findall(r'\d+', f['name'])])
        base = [f for f in base if f.get('source') == 'original']
    else:
        base = base[:1]
    out = []
    for f in base or pdfs[:1]:
        best = None
        if releer:
            open('/tmp/a.pdf', 'wb').write(get(f'https://archive.org/download/{ia}/' + urllib.parse.quote(f['name'])))
            info = subprocess.run(['pdfinfo', '/tmp/a.pdf'], capture_output=True, text=True).stdout
            out += [(f['name'], i + 1, p) for i, p in enumerate(ocr('/tmp/a.pdf', int(re.search(r'Pages:\s+(\d+)', info)[1])))]
            continue
        for name in [f['name'], f['name'][:-4] + '_text.pdf']:
            if not any(p['name'] == name for p in pdfs):
                continue
            open('/tmp/a.pdf', 'wb').write(get(f'https://archive.org/download/{ia}/' + urllib.parse.quote(name)))
            subprocess.run(['pdftotext', '/tmp/a.pdf', '/tmp/a.txt'], check=False)
            t = open('/tmp/a.txt', errors='replace').read()
            if best is None or len(t) > len(best) * 1.5:
                best = t
            if len(t) > 300 * max(1, t.count('\f')):
                break
        out += [(f['name'], i + 1, p) for i, p in enumerate((best or '').split('\f'))]
    return out


WORDS = set()


def load_words():
    from wordfreq import top_n_list
    WORDS.update(top_n_list('en', 80000))


def ok(p):
    w = re.findall(r"[A-Za-z']+", p)
    if len(w) < 12:
        return False
    if sum(x.lower().strip("'") in WORDS for x in w) / len(w) < 0.95 or sum(len(x) for x in w) / max(1, len(p)) < 0.66:
        return False
    # Columnas mezcladas: frases que empiezan en minúscula tras un punto, signos sueltos.
    bad = len(re.findall(r'[.!?] [a-z]', p)) + len(re.findall(r'(^|\s)[^\w\s(\"“•*-](\s|$)', p)) + len(re.findall(r'\b[b-hj-zB-HJ-Z]\b(?!\.)', p))
    return bad <= max(1, len(w) // 60)


def good_head(s):
    w = re.findall(r"[A-Za-z']+", s)
    return bool(w) and all(x.lower() in WORDS for x in w) and max(len(x) for x in w) > 3


HEAD = re.compile(r'^(chapter|section|appendix|part)\b|^\d+[-–]\d+\.? [A-Z]', re.I)


def passages(text_pages):
    """Pasajes (pdf, página, título, texto)."""
    count = {}
    for _, _, t in text_pages:
        for l in {x.strip() for x in t.split('\n') if x.strip()}:
            k = re.sub(r'\d+', '#', l)
            count[k] = count.get(k, 0) + 1
    n = len(text_pages)
    out, title = [], ''
    for pdf, no, t in text_pages:
        t = re.sub(r'(\w)[-\u00ad]\n(\w)', r'\1\2', t.replace('\u00a0', ' '))
        paras, cur = [], []
        for l in t.split('\n') + ['']:
            s = re.sub(r'\s+', ' ', l).strip()
            k = re.sub(r'\d+', '#', s)
            if s and (count.get(k, 0) > max(4, n * 0.04) and len(s) < 90 or re.fullmatch(r'[\divxlc#. -]+', s, re.I)):
                continue
            head = s and len(s) < 70 and not s.endswith(('.', ',', ';', ':')) and (s.isupper() or HEAD.match(s)) and good_head(s)
            if not s or head:
                if cur:
                    paras.append(('p', ' '.join(cur)))
                cur = []
                if head:
                    paras.append(('h', s))
                continue
            if cur and re.match(r'^(•|\*|-|–|\(?\d{1,2}[.)]|\(?[a-z][.)]) ', s) or cur and s[0].isupper() and cur[-1].endswith(('.', ':')) and len(cur[-1]) < 45:
                paras.append(('p', ' '.join(cur)))
                cur = []
            cur.append(s)
        buf = ''
        for kind, p in paras + [('end', '')]:
            if kind == 'p':
                if buf and len(buf) + len(p) > 850:
                    out.append((pdf, no, title, buf)); buf = ''
                buf = (buf + ' ' + p).strip()
                while len(buf) > 1000:
                    c = buf.rfind('. ', 300, 900)
                    if c < 0: c = 899
                    out.append((pdf, no, title, buf[:c + 1])); buf = buf[c + 1:].strip()
            else:
                if len(buf) >= 120: out.append((pdf, no, title, buf)); buf = ''
                elif kind == 'h': buf = ''
                elif buf: out.append((pdf, no, title, buf))
                if kind == 'h':
                    title = p.title() if p.isupper() else p
    return [x for x in out if len(x[3]) >= 90 and ok(x[3])]


class Translator:
    def __init__(self, d='/tmp/mt'):
        import ctranslate2
        from transformers import AutoTokenizer
        m = 'Helsinki-NLP/opus-mt-tc-big-en-es'
        if not os.path.exists(d + '/model.bin'):
            subprocess.run(['ct2-transformers-converter', '--model', m, '--output_dir', d, '--quantization', 'int8', '--force'], check=True)
        self.t = ctranslate2.Translator(d, inter_threads=1, intra_threads=os.cpu_count() or 4)
        self.k = AutoTokenizer.from_pretrained(m)

    def __call__(self, sents):
        out = []
        for i in range(0, len(sents), 256):
            src = [self.k.convert_ids_to_tokens(self.k.encode(s, truncation=True, max_length=400)) for s in sents[i:i + 256]]
            r = self.t.translate_batch(src, beam_size=4, max_batch_size=2048, batch_type='tokens', max_decoding_length=512, repetition_penalty=1.05)
            out += [self.k.decode(self.k.convert_tokens_to_ids(x.hypotheses[0]), skip_special_tokens=True).strip() for x in r]
        return out


ABB = re.compile(r'\b(Mr|Dr|Fig|No|vs|etc|e\.g|i\.e|approx|St|U\.S|in|ft|lb|oz)\.$')


def split(t):
    out = []
    for p in re.split(r'(?<=[.!?:;])\s+(?=[A-Z0-9(•"“])', t):
        if out and (ABB.search(out[-1]) or len(out[-1]) < 12):
            out[-1] += ' ' + p
        else:
            out.append(p)
    return out


NUMW = {'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5', 'six': '6', 'seven': '7', 'eight': '8', 'nine': '9', 'ten': '10', 'uno': '1', 'una': '1', 'un': '1', 'dos': '2', 'tres': '3', 'cuatro': '4', 'cinco': '5', 'seis': '6', 'siete': '7', 'ocho': '8', 'nueve': '9', 'diez': '10'}


def nums(s, digits=True):
    s = s.lower()
    a = {re.sub(r'[.,]', '', x) for x in re.findall(r'\d+(?:[.,]\d+)*', s)}
    if not digits:
        a |= {NUMW[w] for w in re.findall(r'[a-záéíóú]+', s) if w in NUMW}
    return a


def same_numbers(en, es):
    return nums(en) <= nums(es, False) and nums(es) <= nums(en, False)


FIX = [(r'\bcasualt(y|ies)\b', None)]


def build(src, tr, limit=None):
    ps = passages(pages(src['ia'], src.get('todos', False), src.get('releer', False)))
    if limit: ps = ps[:limit]
    flat, idx = [], []
    for k, p in enumerate(ps):
        for s in split(p[3]):
            flat.append(s); idx.append(k)
    es = tr(flat)
    body = [[] for _ in ps]
    good = [True] * len(ps)
    for s, e, k in zip(flat, es, idx):
        if not same_numbers(s, e) or len(e) > 3 * len(s) + 40 or len(e) < len(s) * 0.4 - 5:
            good[k] = False
        body[k].append(e)
    heads = sorted({p[2] for p in ps if p[2]})
    ht = dict(zip(heads, tr(heads)))
    names = sorted({p[0] for p in ps}, key=lambda x: [int(y) for y in re.findall(r'\d+', x)])
    out = dict(id=src['id'], titulo=src['titulo'], ref=src['ref'], tema=src['tema'], ia=src['ia'], pdf=names,
               pasajes=[[p[1], ht.get(p[2], ''), ' '.join(body[k]) if good[k] else '', p[3]] + ([names.index(p[0])] if len(names) > 1 else []) for k, p in enumerate(ps)])
    print(src['id'], 'páginas con texto', len({(p[0], p[1]) for p in ps}), 'pasajes', len(ps), 'sin traducir', good.count(False), 'letras', sum(len(p[3]) for p in ps))
    return out


if __name__ == '__main__':
    here = os.path.dirname(os.path.abspath(__file__))
    want, dest = sys.argv[1].split(','), sys.argv[2]
    load_words()
    tr = Translator()
    for s in json.load(open(f'{here}/fuentes.json')):
        if s['id'] in want:
            json.dump(build(s, tr), open(f'{dest}/{s["id"]}.json', 'w'), ensure_ascii=False)
