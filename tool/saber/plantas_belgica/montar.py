#!/usr/bin/env python3
"""Fichas y fotos de plantas y setas de Bélgica que el inventario español no trae.

  python3 montar.py SALIDA_DE_bajar.py

Texto: Wikipedia en español (CC BY-SA 4.0), solo descripción, hábitat y toxicidad.
Nunca se guarda si algo se come: esas frases se quitan. Si Wikipedia en español o en
francés habla de toxicidad, la ficha avisa. Fotos: Commons, con su autor y licencia.
Escribe assets/saber/belgica.json.gz y assets/saber/belgica_fotos.bin (índice y fotos).
"""
import collections, gzip, json, os, re, struct, sys
SRC = sys.argv[1]; H = os.path.dirname(os.path.abspath(__file__)); A = H + '/../../../assets/saber'
I = re.I
EAT = re.compile(r'comestib|comer|culinari|cocina|ensalad|gastronom|infusi|aliment|condiment|sabor|consum|medicin|remedio|tisana|propiedades|homeop|digest|diur[ée]|usos?\b|utiliza|emplea|flores de Bach|farmac', I)
TOX = re.compile(r'\b(t[óo]xic|venenos|envenena|intoxica|mortal|letal|irrita|dermatitis|fotosensib|al[ée]rgic|urticante)', I)
NOTOX = re.compile(r'(no (es|son|se considera|resulta)|sin ser|no conten\w+|atóxic|no t[óo]xic|metal|suelo|fitot|antit[óo]x|ant[íi]doto)', I)
KILL = re.compile(r'\b(mortal|letal|muerte|muy t[óo]xic|altamente t[óo]xic|extremadamente|sumamente venen)', I)
FTOX = re.compile(r"\b(toxique|v[ée]n[ée]neu|mortel|empoisonn|intoxication|irritant|dermatite|photosensib)", I)
FNO = re.compile(r"(n'est pas|non toxique|atoxique|sans être|métaux|phytotox|antidote|contrepoison)", I)
FKILL = re.compile(r'\b(mortel|tr[èe]s toxique|tr[èe]s v[ée]n[ée]neu)', I)
FUNGI_WORD = re.compile(r'(aceae|ales)$')
SP = {tuple(x[1:2]): x for x in json.load(open(H + '/especies.json'))}


def sents(t):
    t = re.sub(r'\[\d+\]|\u200b', '', t); t = re.sub(r'\s+', ' ', t)
    return [s.strip() for s in re.split(r'(?<=[a-záéíóúñ)»0-9][.;])\s+(?=[A-ZÁÉÍÓÚÑ«])', t) if len(s.strip()) > 12]


def sections(t):
    out = collections.OrderedDict(); cur = ''
    for l in t.split('\n'):
        m = re.match(r'^=+\s*(.*?)\s*=+$', l)
        if m: cur = m[1].lower(); continue
        out[cur] = out.get(cur, '') + ' ' + l
    return out


def cut(ss, n):
    o = []; k = 0
    for s in ss:
        if k + len(s) > n and o: break
        o.append(s); k += len(s)
    return ' '.join(o)


def build(x):
    es, fr = x.get('tes') or '', x.get('tfr') or ''
    sec = sections(es)
    des = ' '.join(v for k, v in sec.items() if re.search(r'descripci|caracter|morfolog|identific|reconoc', k))
    hab = ' '.join(v for k, v in sec.items() if re.search(r'h[áa]bitat|distribuci|ecolog|localiza', k))
    intro = sec.get('', '')
    clean = lambda t: [s for s in sents(t) if not EAT.search(s) and not re.search(r'fue descrit|publicad|sin[óo]nim|etimolog|epíteto|IUCN|\bISBN|Linneo', s)]
    D = clean(des) or clean(intro)[1:] ; D = D or clean(intro)
    B = clean(hab)
    warn = None; danger = 0
    for s in sents(es):
        if TOX.search(s) and not NOTOX.search(s) and len(s) < 420:
            k = 2 if KILL.search(s) else 1
            if k > danger: warn, danger = s, k
    if not danger:
        for s in sents(fr):
            if FTOX.search(s) and not FNO.search(s) and len(s) < 420:
                danger = max(danger, 2 if FKILL.search(s) else 1)
        if danger: warn = 'Wikipedia en francés la da por ' + ('muy tóxica o mortal.' if danger == 2 else 'tóxica o irritante.')
    n = x.get('nombres', {})
    sci = x['corto']; seen = set(); names = []
    for a in [x.get('es', '')] + n.get('es', []) + n.get('alias', []):
        a = a.strip().strip('.'); f = a.lower()
        if not a or f in seen or f.split()[0] == sci.split()[0].lower() or not re.match(r'^[a-záéíóúñü]', f) or len(a) > 40 or sci.lower() in f: continue
        if re.search(r'\b(L|Mill|subsp|var)\.', a): continue
        seen.add(f); names.append(a[0].lower() + a[1:])
    com = []
    for k, tag in (('fr', 'francés'), ('nl', 'neerlandés')):
        l = [q for q in [x.get(k, '')] + n.get(k, []) if q and q.lower() != sci.lower() and sci.split()[0].lower() != q.lower().split()[0]]
        l = list(dict.fromkeys(z[0].lower() + z[1:] for z in l))[:3]
        com += l
    fungus = x['familia'] in FUN
    p = dict(cientifico=x['cientifico'], familia=x['familia'], nombres=names[:6] or ([com[0]] if com else []), grupo='hongo' if fungus else 'planta')
    if com: p['comunes'] = com
    d = cut(D, 900); h = cut(B, 420)
    if d: p['descripcion'] = d
    if h: p['habitat'] = h
    if danger: p.update(toxica=True, peligro=danger, aviso=warn)
    conf = [s for s in sents(es) if re.search(r'confund|confusi', s, I) and not EAT.search(s) and len(s) < 350][:2]
    if conf: p['confusiones'] = conf
    p['fuente'] = dict(obra='Wikipedia en español (CC BY-SA 4.0)' if es else 'Wikidata (CC0)', pagina=0, autores='')
    link = [f"https://{l}.wikipedia.org/wiki/{t.replace(' ', '_')}" for l, t in (('es', x.get('wes')), ('fr', x.get('wfr'))) if t]
    if link: p['enlaces'] = link
    return p


raw = json.load(open(SRC + '/plantas.json'))
FUN = json.load(open(H + '/familias_hongos.json'))
out = []; idx = {}; blob = bytearray(); stat = collections.Counter()
for x in raw:
    p = build(x); f = x.get('foto'); has = f and os.path.exists(f"{SRC}/fotos/{f['clave']}.webp")
    if not p['nombres'] or not (p.get('descripcion') or has):
        stat['fuera'] += 1; continue
    out.append(p); stat[p['grupo']] += 1; stat['tóxicas'] += bool(p.get('toxica')); stat['con texto'] += 'descripcion' in p
    if has:
        b = open(f"{SRC}/fotos/{f['clave']}.webp", 'rb').read()
        idx[f['clave']] = [len(blob), len(b), f['autor'], f['licencia'], f['url']]; blob += b; stat['fotos'] += 1
open(A + '/belgica.json.gz', 'wb').write(gzip.compress(json.dumps(dict(fuente='Plantas y setas más vistas en Bélgica (GBIF). Texto de Wikipedia en español (CC BY-SA 4.0), nombres de Wikidata (CC0).', especies=out), ensure_ascii=False, separators=(',', ':')).encode(), 9, mtime=0))
j = json.dumps(idx, ensure_ascii=False, separators=(',', ':')).encode()
open(A + '/belgica_fotos.bin', 'wb').write(struct.pack('<I', len(j)) + j + blob)
print(dict(stat), 'KB', os.path.getsize(A + '/belgica.json.gz') // 1024, 'fotos MB', round(len(blob) / 2**20, 1))
