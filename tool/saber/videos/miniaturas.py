"""Una miniatura por vídeo: el fotograma con más detalle de la hoja de contactos."""
import json, os, sys
import numpy as np
from PIL import Image, ImageFilter
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'assets', 'saber')
# Los que se eligen a mano: el de más detalle no siempre enseña de qué va.
MANO = {'mosela-anguilas': 2, 'mosela-redes': 7, 'nanuk': 17, 'inuit-iglu': 11, 'cesto-mimbre': 15, 'cesto-roble': 13, 'escobas': 10, 'corteza-roble': 12, 'sirope-fruta': 8, 'cuero-2': 4, 'suelo-barro': 13, 'barro-1': 9, 'patata-arado': 18, 'trillar': 3, 'nudos-ejercito': 1, 'grass-nomadas': 11}
for v in json.load(open(A + '/videos.json'))['videos']:
    im = Image.open(f"{sys.argv[1]}/{v['id']}.jpg").convert('RGB'); w, h = im.width // 5, im.height // 4
    best = None
    for i in [MANO[v['id']]] if v['id'] in MANO else range(3, 18):
        f = im.crop((i % 5 * w + 2, i // 5 * h + 2, i % 5 * w + w - 2, i // 5 * h + h - 2))
        g = np.asarray(f.convert('L').filter(ImageFilter.FIND_EDGES)).astype(float).mean() * min(1, np.asarray(f).mean() / 60) * (0.5 + np.asarray(f.convert('HSV'))[..., 1].mean() / 255)
        if best is None or g > best[0]: best = (g, f)
    f = best[1]; cols = np.where(np.asarray(f.convert('L')).mean(0) > 26)[0]  # fuera las bandas negras
    if len(cols) > f.width // 2: f = f.crop((cols[0], 0, cols[-1] + 1, f.height))
    f.thumbnail((300, 300)); f.save(f"{A}/miniaturas/{v['id']}.webp", quality=62, method=6)
