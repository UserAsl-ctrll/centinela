#!/usr/bin/env python3
"""Baja de Wikidata, Wikipedia y Commons lo que hace falta de las especies más
vistas en Bélgica (especies.json, sacadas de GBIF por número de citas).

  python3 bajar.py SALIDA     → SALIDA/plantas.json y SALIDA/fotos/<clave>.webp
"""
import io, json, os, re, sys, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from PIL import Image
OUT = sys.argv[1]; os.makedirs(OUT + '/fotos', exist_ok=True)
H = os.path.dirname(os.path.abspath(__file__))
UA = {'User-Agent': 'CentinelaBuild/0.66 (https://github.com/UserAsl-ctrll/centinela; offline survival app) python-urllib'}
SP = json.load(open(H + '/especies.json'))


def get(url, data=None, raw=False, tries=6):
    for i in range(tries):
        try:
            b = urllib.request.urlopen(urllib.request.Request(url, data=data, headers=UA), timeout=60).read()
            return b if raw else json.loads(b)
        except Exception as e:
            w = 5 * (i + 1)
            if getattr(e, 'code', 0) == 404: return None
            if getattr(e, 'code', 0) == 429: w = 30
            time.sleep(w)
    return None


R = {}
for i in range(0, len(SP), 60):
    vals = ' '.join('"%s"' % x[1] for x in SP[i:i + 60])
    q = '''SELECT ?n ?t ?img ?es ?fr ?nl ?wes ?wfr WHERE { VALUES ?n { %s } ?t wdt:P225 ?n .
 OPTIONAL { ?t wdt:P18 ?img } OPTIONAL { ?t rdfs:label ?es FILTER(lang(?es)="es") } OPTIONAL { ?t rdfs:label ?fr FILTER(lang(?fr)="fr") } OPTIONAL { ?t rdfs:label ?nl FILTER(lang(?nl)="nl") }
 OPTIONAL { ?a schema:about ?t ; schema:isPartOf <https://es.wikipedia.org/> ; schema:name ?wes } OPTIONAL { ?b schema:about ?t ; schema:isPartOf <https://fr.wikipedia.org/> ; schema:name ?wfr } }''' % vals
    d = get('https://query.wikidata.org/sparql?format=json', urllib.parse.urlencode({'query': q}).encode())
    for b in (d or {'results': {'bindings': []}})['results']['bindings']:
        v = {k: x['value'] for k, x in b.items()}
        o = R.setdefault(v['n'], {})
        for k in v: o.setdefault(k, v[k])
        if 'img' in v and v['img'] not in o.setdefault('imgs', []): o['imgs'].append(v['img'])
    print('wikidata', i, len(R), flush=True); time.sleep(2)


def names(qids):
    d = get('https://www.wikidata.org/w/api.php?action=wbgetentities&format=json&props=claims|aliases&languages=es&ids=' + '|'.join(qids))
    out = {}
    for q, e in (d or {}).get('entities', {}).items():
        c = {}
        for s in e.get('claims', {}).get('P1843', []):
            v = s['mainsnak'].get('datavalue', {}).get('value', {})
            if v.get('language') in ('es', 'fr', 'nl'): c.setdefault(v['language'], []).append(v['text'])
        c['alias'] = [a['value'] for a in e.get('aliases', {}).get('es', [])]
        out[q] = c
    return out


qs = {o['t'].rsplit('/', 1)[1]: n for n, o in R.items()}
ks = list(qs)
for i in range(0, len(ks), 50):
    for q, c in names(ks[i:i + 50]).items(): R[qs[q]]['nombres'] = c
    time.sleep(1)


def text(lang, title):
    d = get(f'https://{lang}.wikipedia.org/w/api.php?action=query&format=json&prop=extracts&explaintext=1&redirects=1&titles=' + urllib.parse.quote(title))
    for p in (d or {}).get('query', {}).get('pages', {}).values(): return p.get('extract', '')
    return ''


def photo(n, o):
    for u in o.get('imgs', [])[:3]:
        f = urllib.parse.unquote(u.rsplit('/', 1)[1])
        if not f.lower().endswith(('.jpg', '.jpeg', '.png', '.webp')): continue
        d = get('https://commons.wikimedia.org/w/api.php?action=query&format=json&prop=imageinfo&iiprop=url|extmetadata&iiurlwidth=500&titles=File:' + urllib.parse.quote(f))
        for p in (d or {}).get('query', {}).get('pages', {}).values():
            ii = (p.get('imageinfo') or [None])[0]
            if not ii: continue
            m = ii.get('extmetadata', {}); lic = m.get('LicenseShortName', {}).get('value', '')
            if not re.match(r'(CC0|CC BY|Public domain|CC-BY)', lic, re.I) or 'NC' in lic or 'ND' in lic: continue
            b = get(ii.get('thumburl') or ii['url'], raw=True)
            if not b: continue
            im = Image.open(io.BytesIO(b)).convert('RGB'); im.thumbnail((360, 360))
            k = n.lower().replace(' ', '_'); im.save(f'{OUT}/fotos/{k}.webp', quality=52, method=6)
            by = re.sub(r'<[^>]+>', '', m.get('Artist', {}).get('value', '')).strip()[:80] or 'Autor en Commons'
            o['foto'] = dict(clave=k, autor=re.sub(r'\s+', ' ', by), licencia=lic, url=ii['descriptionurl'])
            return


def one(x):
    n = x[1]; o = R.setdefault(n, {})
    try:
        if o.get('wes'): o['tes'] = text('es', o['wes'])
        if o.get('wfr'): o['tfr'] = text('fr', o['wfr'])
        photo(n, o)
    except Exception as e: o['error'] = str(e)
    time.sleep(.3)


with ThreadPoolExecutor(3) as ex:
    for i, _ in enumerate(ex.map(one, SP)):
        if i % 50 == 0: print(i, flush=True)
json.dump([dict(cientifico=x[2], corto=x[1], familia=x[3], **R.get(x[1], {})) for x in SP], open(OUT + '/plantas.json', 'w'), ensure_ascii=False)
print(sum('tes' in o for o in R.values()), 'textos es', sum('foto' in o for o in R.values()), 'fotos')
