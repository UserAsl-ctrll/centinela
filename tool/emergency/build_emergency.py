#!/usr/bin/env python3
"""Genera los datos de emergencia que la app lleva dentro (funcionan sin conexión):

  assets/emergency/paises.bin    fronteras simplificadas para saber en qué país estás (~250 KB)
  assets/emergency/numeros.json  número de emergencia de cada país, y los de policía, ambulancia y bomberos

Fuentes:
  - Fronteras: Natural Earth v5.1.2, admin 0 a 1:10m (dominio público), de GitHub. La de 1:50m no trae
    Ceuta, Melilla, Gibraltar, Mónaco ni el Vaticano.
  - Números por servicio: tool/emergency/services.tsv, sacado de la lista de números de emergencia de
    Wikipedia ("List of emergency telephone numbers", CC BY-SA 4.0). Se corrige a mano en ese archivo.
  - Contraste: los números de emergencia de libphonenumber (Google, Apache-2.0). Como número principal se
    prefiere uno que confirmen las dos fuentes (o 112/911, que los móviles GSM aceptan en casi todo el
    mundo); el script lista lo que solo trae una de ellas, para revisarlo y corregirlo en OVERRIDES.

Requisitos: Python 3.10+ y shapely.  Uso: python3 tool/emergency/build_emergency.py [--cache DIR]

Formato CPA1 (varint LEB128, zigzag para los incrementos):
  'CPA1' varint nPaíses
  país: 2 bytes ASCII (código ISO, minúsculas), varint nPartes
    parte: varint nPuntos, (zigzag dlon, zigzag dlat) * nPuntos   en centésimas de grado,
           cursor continuo dentro de cada país; cada parte es un anillo (par-impar).
"""
import argparse
import json
import os
import re
import sys
import urllib.request

from shapely.geometry import shape, Polygon, MultiPolygon

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
BORDERS = 'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/ne_10m_admin_0_countries.geojson'
SHORT = 'https://raw.githubusercontent.com/google/libphonenumber/master/resources/ShortNumberMetadata.xml'
SCALE = 100  # centésimas de grado (~1 km): de sobra para saber el país
SIMPLIFY = 0.02  # grados (~2 km): sobra para saber el país, y cabe en ~250 KB

# Zonas sin código ISO propio en Natural Earth: se marcan con el país cuyo servicio responde.
NO_ISO = {
    'Somaliland': 'so', 'N. Cyprus': 'cy', 'Siachen Glacier': 'in', 'Dhekelia': 'cy', 'Akrotiri': 'cy',
    'Cyprus U.N. Buffer Zone': 'cy', 'USNB Guantanamo Bay': 'cu',
}

# Donde el 112 llega a todos los servicios aunque cada uno tenga además su número.
SINGLE_112 = set(
    'at be bg hr cy cz dk ee fi fr de gr hu ie it lv lt lu mt nl pl pt ro sk si es se '  # UE
    'is li no ch mc sm ad va gi fo gl ax gp mq gf re yt bl mf pm'.split()  # EEE, vecinos y territorios franceses
)
# Revisados a mano donde las dos fuentes no coinciden: (número principal, para qué, {servicio: número}).
OVERRIDES = {
    'co': ('123', 'todo', {}),  # Línea 123, la línea nacional
    'pk': ('1122', 'ambulancia', {}),  # Rescue 1122
    'hn': ('911', 'todo', {}),  # Sistema Nacional de Emergencias 911
    'cw': ('911', 'todo', {}),
    'rw': ('112', 'todo', {}),
    'za': ('112', 'todo', {}),  # desde un móvil; 10111 policía y 10177 ambulancia desde fijo
    'nu': ('999', 'todo', {'policia': '999', 'ambulancia': '999', 'bomberos': '999'}),
    'tt': ('811', 'ambulancia', {}),  # 999 policía, 990 bomberos
    'uz': ('103', 'ambulancia', {}),  # numeración de 3 cifras actual (101/102/103)
    'gt': ('122', 'ambulancia', {}),  # Bomberos Voluntarios, también ambulancias
    'eh': ('15', 'ambulancia', {'policia': '19', 'ambulancia': '15', 'bomberos': '15'}),  # los de Marruecos
    'mm': ('199', 'policia', {'policia': '199', 'ambulancia': '192', 'bomberos': '191'}),
}
GSM = {'112', '911'}
PREFER = ('ambulancia', 'bomberos', 'policia')


def fetch(url, cache):
    path = os.path.join(cache, os.path.basename(url))
    if not os.path.exists(path):
        print('  descargando', os.path.basename(url), file=sys.stderr)
        urllib.request.urlretrieve(url, path)
    with open(path, encoding='utf-8') as f:
        return f.read()


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


def zigzag(n):
    return varint((n << 1) ^ (n >> 63))


def emergency_patterns(xml):
    """{cc: regex} con los números de emergencia de cada territorio según libphonenumber."""
    out = {}
    for m in re.finditer(r'<territory id="(\w+)".*?</territory>', xml, re.S):
        e = re.search(r'<emergency>.*?<nationalNumberPattern>(.*?)</nationalNumberPattern>', m.group(0), re.S)
        if e:
            out[m.group(1).lower()] = re.compile(re.sub(r'\s+', '', e.group(1)))
    return out


def numbers(patterns):
    """Elige el número principal: el que llega a todo si lo hay; si no, el primero que confirman las dos
    fuentes (ambulancia, bomberos, policía); si ninguno, el de la lista. Devuelve también lo dudoso."""
    rows = {}
    with open(os.path.join(HERE, 'services.tsv'), encoding='utf-8') as f:
        for line in f:
            if line.startswith('#') or not line.strip():
                continue
            cc, police, amb, fire = (x.strip() for x in line.split('\t'))
            rows[cc] = {k: v for k, v in (('policia', police), ('ambulancia', amb), ('bomberos', fire)) if v != '-'}
    out, doubtful = {}, []
    for cc, s in sorted(rows.items()):
        rx = patterns.get(cc)

        def ok(n):
            return n in GSM or rx is None or bool(rx.fullmatch(n))

        if cc in OVERRIDES:
            main, kind, fix = OVERRIDES[cc]
            s = {**s, **fix}
        elif len(s) == 3 and len(set(s.values())) == 1:
            main, kind = next(iter(s.values())), 'todo'
        elif cc in SINGLE_112:
            main, kind = '112', 'todo'
        else:
            kind = next((k for k in PREFER if k in s and ok(s[k])), None) or next((k for k in PREFER if k in s), None)
            main = s[kind] if kind else '112'
            kind = kind or 'gsm'
        bad = [f'{k} {v}' for k, v in s.items() if not ok(v)]
        if cc not in OVERRIDES and not ok(main):
            bad.append(f'PRINCIPAL {main}')
        if bad:
            doubtful.append(f'{cc}: {", ".join(bad)} no está en libphonenumber')
        out[cc] = {'n': main, 'para': kind, **s}
    return out, doubtful


def borders(geojson):
    countries, names = [], {}
    for feat in json.loads(geojson)['features']:
        p = feat['properties']
        cc = NO_ISO.get(p['NAME'], p['ISO_A2_EH']).lower()
        if cc == '-99':
            continue
        if p['NAME'] not in NO_ISO:
            names[cc] = p.get('NAME_ES') or p['NAME']
        g = shape(feat['geometry'])
        polys = list(g.geoms) if isinstance(g, MultiPolygon) else [g] if isinstance(g, Polygon) else []
        rings = []
        for poly in polys:
            # Un territorio pequeño (Gibraltar, Mónaco) se simplifica en proporción a su tamaño.
            poly = poly.simplify(min(SIMPLIFY, poly.area ** 0.5 / 8), preserve_topology=True)
            for ring in [poly.exterior, *poly.interiors]:
                pts = []
                for x, y in ring.coords[:-1]:
                    q = (round(x * SCALE), round(y * SCALE))
                    if not pts or pts[-1] != q:
                        pts.append(q)
                if len(pts) >= 3:
                    rings.append(pts)
        if rings:
            countries.append((cc, rings))
    out = bytearray(b'CPA1') + varint(len(countries))
    for cc, rings in sorted(countries):
        out += cc.encode('ascii') + varint(len(rings))
        cx = cy = 0
        for pts in rings:
            out += varint(len(pts))
            for x, y in pts:
                out += zigzag(x - cx) + zigzag(y - cy)
                cx, cy = x, y
    return bytes(out), names


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(HERE, '.cache'))
    args = ap.parse_args()
    os.makedirs(args.cache, exist_ok=True)
    nums, problems = numbers(emergency_patterns(fetch(SHORT, args.cache)))
    blob, names = borders(fetch(BORDERS, args.cache))
    ccs = set(names) | {cc for cc in NO_ISO.values()}
    for cc, n in nums.items():
        if cc in names:
            n['pais'] = names[cc]
    missing = sorted(ccs - set(nums))
    dest = os.path.join(ROOT, 'assets', 'emergency')
    os.makedirs(dest, exist_ok=True)
    with open(os.path.join(dest, 'paises.bin'), 'wb') as f:
        f.write(blob)
    doc = {
        'fuente': 'Wikipedia, List of emergency telephone numbers (CC BY-SA 4.0); validado con libphonenumber (Apache-2.0)',
        'paises': nums,
    }
    with open(os.path.join(dest, 'numeros.json'), 'w', encoding='utf-8') as f:
        json.dump(doc, f, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
    print(f'paises.bin: {len(ccs)} países, {len(blob) / 1024:.0f} KB; numeros.json: {len(nums)} países', file=sys.stderr)
    if missing:
        print('Fronteras sin número (la app ofrecerá el 112):', ' '.join(missing), file=sys.stderr)
    for p in problems:
        print('  dudoso', p, file=sys.stderr)


if __name__ == '__main__':
    main()
