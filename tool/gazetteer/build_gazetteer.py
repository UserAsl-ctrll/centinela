"""Nomenclátor para situar en el mapa los mensajes de los canales del vigía.

Entrada: localidades de Overture Maps (divisions, subtipo locality) con sus nombres
en varios idiomas, extraídas con `pull_overture.py`, más los lugares de Palestina de
Wikidata (Overture no los trae). Salida: `assets/intel/places.txt.gz`, una línea por
nombre: `nombre normalizado<TAB>lat<TAB>lon<TAB>rango` (3 ciudad, 2 pueblo, 1 aldea).

Solo entran nombres que señalan un sitio sin dudas:
- aldeas solo en zonas de guerra (Ucrania, frontera rusa, Israel, Palestina,
  Líbano, Siria); en el resto, pueblos y ciudades;
- fuera los nombres cortos (< 4 letras) y las palabras corrientes («Перемога», «Мир»);
- un nombre repetido en sitios a más de 25 km solo vale si uno es claramente mayor
  (ciudad frente a aldeas); si no, se descarta.

Uso: python3 build_gazetteer.py places.json ps_wd.json salida.txt.gz
"""
import gzip, json, math, re, sys
from collections import defaultdict

WAR = {'UA', 'RU', 'IL', 'PS', 'LB', 'SY'}
LANGS = ['uk', 'ru', 'en', 'ar', 'he', 'es']
RANK = {'city': 3, 'town': 2, 'village': 1}

# Palabras corrientes que también son nombre de aldea: sin contexto no señalan un sitio.
STOP = set('''
мир слава перемога победа дружба свобода надія надежда зоря заря прогрес прогресс радуга веселка
майське майское новое нове нова новая степове степное зелене зеленое лісове лесное мирне мирное
привільне привольное садове садовое широке широкое ясне ясное весела веселое веселе комунар
центр центральне центральное роща гай поле луг лиман калина вишневе вишневое
peace victory glory hope freedom center centre north south east west new old green
paz sol mar luz monte rio río villa nueva nuevo puerto playa santa santo norte sur este oeste
атаки атака головне главное удар дума duma yalda balad iran iraq israel syria lebanon ukraine russia
крым крим crimea europe nato hamas hezbollah gaza донбас донбасс donbas
hanna анна иванов ivanov zhukov жуков police issa afu зсу всу idf цахал
рождество різдво пасха великдень christmas
'''.split())

# La misma tabla que `lib/core/gazetteer.dart` (Dart no trae normalización Unicode):
# si cambia aquí, cambia allí.
FOLD = {
    'a': 'àáâãäåāăą', 'c': 'çćčĉċ', 'd': 'ďđ', 'e': 'èéêëēĕėęě', 'g': 'ğĝġģ', 'h': 'ĥħ',
    'i': 'ìíîïĩīĭįı', 'j': 'ĵ', 'k': 'ķ', 'l': 'ĺļľŀł', 'n': 'ñńņňŉ', 'o': 'òóôõöøōŏő',
    'r': 'ŕŗř', 's': 'śŝşšș', 't': 'ţťŧț', 'u': 'ùúûüũūŭůűų', 'w': 'ŵ', 'y': 'ýÿŷ', 'z': 'źżž',
    'ss': 'ß', 'и': 'й', 'е': 'ё', 'і': 'ї', 'у': 'ў', 'ا': 'أإآ', 'ه': 'ة', 'ي': 'ى',
}
FOLD_MAP = {c: k for k, cs in FOLD.items() for c in cs}

def _mark(c):
    o = ord(c)
    return 0x0300 <= o <= 0x036F or 0x064B <= o <= 0x065F or o == 0x0670 or 0x0591 <= o <= 0x05C7

def norm(s):
    s = ''.join(FOLD_MAP.get(c, c) for c in s.lower() if not _mark(c))
    s = re.sub(r"[’ʼ'`ʹ]", '', s)
    s = re.sub(r'[-‐–—]', ' ', s)
    return re.sub(r'\s+', ' ', s).strip()

def letters(s):
    return sum(1 for c in s if c.isalpha())

def km(a, b):
    dlat = math.radians(b[0] - a[0]); dlon = math.radians(b[1] - a[1])
    x = math.sin(dlat / 2) ** 2 + math.cos(math.radians(a[0])) * math.cos(math.radians(b[0])) * math.sin(dlon / 2) ** 2
    return 12742 * math.asin(math.sqrt(x))

def places(overture, wikidata):
    for r in json.load(open(overture)):
        rank = RANK.get(r['k'])
        if rank is None or (rank == 1 and r['c'] not in WAR):
            continue
        names = {r['p']} | {v for k, v in r['n'].items() if k in LANGS}
        yield r['lat'], r['lon'], rank, r.get('pop') or 0, names
    for b in json.load(open(wikidata))['results']['bindings']:
        lon, lat = map(float, re.findall(r'[-\d.]+', b['coord']['value'])[:2])
        pop = int(float(b.get('pop', {}).get('value', 0) or 0))
        rank = 3 if pop >= 100000 else 2 if pop >= 10000 else 1
        names = {b[k]['value'] for k in ('en', 'ar', 'he') if k in b}
        # «Saffa, Ramallah» → «Saffa»
        names |= {n.split(',')[0] for n in names}
        yield round(lat, 4), round(lon, 4), rank, pop, names

def build(overture, wikidata):
    by = defaultdict(list)
    for lat, lon, rank, pop, names in places(overture, wikidata):
        for n in names:
            if not n:
                continue
            k = norm(n)
            if letters(k) < 4 or k in STOP:
                continue
            by[k].append((rank, pop, lat, lon))
    out = {}
    for k, cands in by.items():
        cands.sort(key=lambda c: (-c[0], -c[1]))
        best = cands[0]
        rivals = [c for c in cands[1:] if km((best[2], best[3]), (c[2], c[3])) > 25]
        if rivals and rivals[0][0] >= best[0]:
            continue  # el mismo nombre en dos sitios de igual importancia: no se sabe cuál
        out[k] = best
    return out

if __name__ == '__main__':
    ov, wd, dst = sys.argv[1:4]
    g = build(ov, wd)
    with gzip.open(dst, 'wt', encoding='utf-8', compresslevel=9) as f:
        for k in sorted(g):
            r, _, lat, lon = g[k]
            f.write(f'{k}\t{lat}\t{lon}\t{r}\n')
    print(len(g), 'nombres')
