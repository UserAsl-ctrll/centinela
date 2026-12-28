#!/usr/bin/env python3
"""assets/saber/dolencias.json: las 25 dolencias, con sus plantas y sus fuentes."""
import json, os, re, sys, importlib
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + '/../remedios']
from comun import L
from estudios import CITAS
for m in sorted(x[:-3] for x in os.listdir(H) if re.match(r'[a-z]_.*\.py$', x)): importlib.import_module(m)
A = H + '/../../../assets/saber/'
rem = {f['id'] for f in json.load(open(A + 'remedios.json'))['fichas']}
gui = {g['id'] for g in json.load(open(A + 'guias.json'))['guias']}
ORDEN = ['resfriado', 'gripe', 'fiebre', 'tos', 'garganta', 'sinusitis', 'diarrea', 'nauseas', 'estrenimiento', 'gases', 'ardor', 'cabeza', 'espalda', 'articulaciones', 'golpes', 'muelas', 'oido', 'herida', 'piel_infectada', 'quemadura', 'picor', 'hongos', 'orina', 'regla', 'dormir']
GRUPOS = [('respirar', 'Nariz, garganta y pecho'), ('digestion', 'Tripa'), ('dolor', 'Dolor'), ('piel', 'Piel'), ('cuerpo', 'Orina, regla y sueño')]
by = {d['id']: d for d in L}; assert sorted(by) == sorted(ORDEN), set(by) ^ set(ORDEN)
from nhs import NHS
out = []; usadas = set()
for i in ORDEN:
    d = dict(by[i])
    for r, _ in d['plantas']: assert r in rem, (i, r); usadas.add(r)
    for g in d['guias']: assert g in gui, (i, g)
    n = d.pop('nhs'); e = d.pop('estudios')
    d['fuentes'] = [['Guía del NHS: ' + NHS[x][0], NHS[x][1]] for x in n] + [list(CITAS[x]) for x in e]
    d['plantas'] = [[r, t] if t else [r] for r, t in d['plantas']]
    d['distinguir'] = [list(x) for x in d['distinguir']]
    if d['contagio'] is None: del d['contagio']
    out.append(d)
sobran = rem - usadas
print(len(out), 'dolencias;', len(usadas), 'fichas usadas; sin usar:', sorted(sobran))
AVISO = ('Hecho por Centinela con guías de la sanidad pública británica (NHS, licencia Open Government v3.0), monografías de la Agencia Europea de Medicamentos '
         'y revisiones de estudios. Ningún sanitario lo ha revisado aún. No sustituye a un médico: si hay uno a mano, ve.')
json.dump(dict(revisado='2026-12-28', aviso=AVISO, grupos=[dict(id=a, titulo=b) for a, b in GRUPOS], dolencias=out), open(A + 'dolencias.json', 'w'), ensure_ascii=False, indent=1)
