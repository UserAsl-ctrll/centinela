"""Descarga las teselas del IGN que pidieron las capturas (tiles/faltan.txt).

Las capturas de la pestaña Mapa usan teselas reales del topográfico (MTN) y de la
foto aérea (PNOA) del Instituto Geográfico Nacional (CC BY 4.0), guardadas aquí
para no depender de la red. Uso:

    flutter test tool/screenshots --plain-name "mapa" --update-goldens
    python3 tool/screenshots/get_tiles.py   # baja las que faltan
    flutter test tool/screenshots --plain-name "mapa" --update-goldens
"""
import os
import time
import urllib.request

here = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'tiles')
todo = os.path.join(here, 'faltan.txt')
if not os.path.exists(todo):
    raise SystemExit('No falta ninguna.')
seen = set()
for line in open(todo, encoding='utf-8'):
    name, url = line.split(' ', 1)
    url = url.strip()
    out = os.path.join(here, name + '.jpg')
    if name in seen or os.path.exists(out):
        continue
    seen.add(name)
    if not url.startswith('https://www.ign.es/'):
        continue
    req = urllib.request.Request(url, headers={'User-Agent': 'Centinela/1.0 (capturas)'})
    with urllib.request.urlopen(req, timeout=30) as r:
        data = r.read()
    if data[:2] == b'\xff\xd8' or data[:4] == b'\x89PNG':
        with open(out, 'wb') as f:
            f.write(data)
    time.sleep(0.1)
os.remove(todo)
print(f'{len(seen)} teselas nuevas')
