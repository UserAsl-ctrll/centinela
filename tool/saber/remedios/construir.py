#!/usr/bin/env python3
"""Añade las fichas de nuevas.py a assets/saber/remedios.json y las comprueba.

  python3 construir.py [CARPETA_CON_ema.json]
Con la carpeta, compara la dosis original con el texto de la monografía de la EMA.
"""
import json, os, re, sys
H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H)
from nuevas import F
from estudios import CITAS
A = H + '/../../../assets/saber/remedios.json'
d = json.load(open(A)); ids = {f['id'] for f in F}
viejas = [f for f in d['fichas'] if f['id'] not in ids]
ORIGEN = json.load(open(H + '/origen.json'))
mal = []
num = lambda s: {x.replace(',', '.') for x in re.findall(r'\d+(?:[.,]\d+)?', s or '')}
PAL = {'una': '1', 'one': '1', 'two': '2', 'three': '3', 'four': '4', 'once': '1'}
ema = json.load(open(sys.argv[1] + '/ema.json')) if len(sys.argv) > 1 else None
out = []
for f in F:
    f = dict(f); i = f['id']; slug, latin, edad, pr = f.pop('slug'), f.pop('latin'), f.pop('edad'), f.pop('pruebas')
    f['cifras'] = [dict(valor=a, pie=b) for a, b in f['cifras']]
    f['ninos'], f['edad_min'] = edad
    o = f['dosis_fuente'] or ''
    have = num(o) | {v for k, v in PAL.items() if re.search(rf'\b{k}\b', o, re.I)}
    falta = num(f['dosis']) - have
    if falta: mal.append((i, 'cifras de la dosis que no están en el original', falta))
    if slug:
        f['fuentes'] = [dict(obra=f'EMA/HMPC, monografía de la UE: {latin} (versión final vigente). © Agencia Europea de Medicamentos; reproducción autorizada citando la fuente.',
                             url='https://www.ema.europa.eu/en/medicines/herbal/' + slug)]
        if ema:
            t = re.sub(r'[^a-z0-9.]+', ' ', ' '.join(x for _, x in ema[slug]['docs']).lower())
            w = [x for x in re.sub(r'[^a-z0-9.]+', ' ', o.lower()).split()]
            g = [' '.join(w[k:k+3]) for k in range(len(w)-2)]
            ok = sum(x in t for x in g) / max(1, len(g))
            if ok < .7: mal.append((i, f'original poco parecido a la monografía: {ok:.0%}'))
    else:
        f['fuentes'] = [dict(obra=CITAS[p][0], url=CITAS[p][1]) for p in pr[2]]
    est = [dict(cita=CITAS[p][0], url=CITAS[p][1]) for p in pr[2]]
    f['pruebas'] = dict(veredicto=pr[0], resumen=pr[1], estudios=est, revisado='diciembre de 2026')
    f['revisado_por'] = None
    out.append(f)
for f in viejas:
    f['origen'], f['conseguir'] = ORIGEN[f['id']]
d['fichas'] = viejas + out; d['revisado'] = '2026-12-28'
for x in mal: print('✗', *x)
if mal: sys.exit(1)
json.dump(d, open(A, 'w'), ensure_ascii=False, indent=1); print(len(d['fichas']), 'fichas')
