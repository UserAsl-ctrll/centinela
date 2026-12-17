#!/usr/bin/env python3
"""Genera lib/core/countries.dart: nombre (es/en) y centro de cada país.

- Centros: del mapa de fronteras de la app (assets/emergency/paises.bin), centroide del
  trozo más grande (así Francia es la metrópoli y no la Guayana).
- Nombres: el español de assets/emergency/numeros.json (o el de Babel) y el inglés de Babel.
- FIPS → ISO: de state_titles.json, la lista (código FIPS, país) del Departamento de Estado
  (https://cadataapi.state.gov/api/TravelAdvisories, 17/12/2026).

Requiere: pip install babel
"""
import json, os
from babel import Locale

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
HERE = os.path.dirname(os.path.abspath(__file__))
en = Locale('en').territories
es = Locale('es').territories
norm = lambda s: s.lower().replace('the ', '').replace('’', "'").replace(' & ', ' and ').strip()
byname = {norm(v): k for k, v in en.items() if len(k) == 2 and k.isalpha()}
ALIAS = {'burma': 'MM', 'naoero': 'NR', 'kyrgyz republic': 'KG', 'mexico travel advisory': 'MX',
         'gaza': 'PS', 'west bank': 'PS', 'republic of congo': 'CG', 'democratic republic of congo': 'CD',
         'democratic republic of congo': 'CD', 'french saint martin': 'MF', 'saint barthelemy': 'BL',
         'bonaire': 'BQ', 'saba and sint eustatius': 'BQ', 'french west indies': 'GP', 'czechia': 'CZ',
         "côte d'ivoire": 'CI', 'cabo verde': 'CV', 'federated states of micronesia': 'FM',
         'north korea': 'KP', 'south korea': 'KR', 'macau': 'MO', 'hong kong': 'HK', 'eswatini': 'SZ',
         'timor-leste': 'TL', 'north macedonia': 'MK', 'turkey': 'TR', 'vietnam': 'VN', 'laos': 'LA',
         'russia': 'RU', 'syria': 'SY', 'iran': 'IR', 'bolivia': 'BO', 'venezuela': 'VE', 'tanzania': 'TZ',
         'moldova': 'MD', 'brunei': 'BN', 'taiwan': 'TW', 'bahamas': 'BS', 'gambia': 'GM', 'kosovo': 'XK',
         'são tomé and príncipe': 'ST', 'curaçao': 'CW', 'antarctica': 'AQ', 'united kingdom': 'GB',
         'united arab emirates': 'AE', 'democratic republic of the congo': 'CD',
         'turks and caicos islands': 'TC', 'british virgin islands': 'VG',
         'saint lucia': 'LC', 'saint vincent and grenadines': 'VC', 'saint kitts and nevis': 'KN'}

fips = {}
for f, name in json.load(open(os.path.join(HERE, 'state_titles.json'))):
    c = ALIAS.get(norm(name)) or byname.get(norm(name))
    if c:
        fips.setdefault(f, c)
    else:
        print('sin código:', name)

b = open(os.path.join(ROOT, 'assets/emergency/paises.bin'), 'rb').read()
pos = 4
def varint():
    global pos
    v = s = 0
    while True:
        x = b[pos]; pos += 1; v |= (x & 0x7f) << s; s += 7
        if x < 0x80:
            return v
def zz():
    v = varint(); return (v >> 1) ^ -(v & 1)

cent = {}
for _ in range(varint()):
    cc = b[pos:pos + 2].decode().upper(); pos += 2
    x = y = 0; best = None
    for _ in range(varint()):
        pts = []
        for _ in range(varint()):
            x += zz(); y += zz(); pts.append((x / 100, y / 100))
        A = cx = cy = 0
        for i in range(len(pts)):
            x0, y0 = pts[i]; x1, y1 = pts[(i + 1) % len(pts)]
            c = x0 * y1 - x1 * y0; A += c; cx += (x0 + x1) * c; cy += (y0 + y1) * c
        if A:
            if best is None or abs(A) > best[0]:
                best = (abs(A), cy / (3 * A), cx / (3 * A))
        elif best is None and pts:
            best = (0, pts[0][1], pts[0][0])
    if best:
        cent[cc] = (round(best[1], 2), round(best[2], 2))

num = json.load(open(os.path.join(ROOT, 'assets/emergency/numeros.json')))['paises']
q = lambda s: s.replace("'", "\\'")
data = '\n'.join(
    f"  '{c}': ('{q(num.get(c.lower(), {}).get('pais') or es.get(c) or c)}', "
    f"'{q((en.get(c) or c).replace(' & ', ' and '))}', {lat}, {lon}),"
    for c, (lat, lon) in sorted(cent.items()))
fl = '\n'.join(f"  '{k}': '{v}'," for k, v in sorted(fips.items()))
tpl = open(os.path.join(HERE, 'countries.dart.tpl')).read()
open(os.path.join(ROOT, 'lib/core/countries.dart'), 'w').write(tpl.replace('/*DATA*/', data).replace('/*FIPS*/', fl))
print(len(cent), 'países,', len(fips), 'códigos FIPS')
