"""Una miniatura por vídeo: el fotograma con más detalle de la hoja de contactos."""
import json, os, sys
import numpy as np
from PIL import Image, ImageFilter
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', '..', 'assets', 'saber')
for v in json.load(open(A + '/videos.json'))['videos']:
    im = Image.open(f"{sys.argv[1]}/{v['id']}.jpg").convert('RGB'); w, h = im.width // 5, im.height // 4
    best = None
    for i in range(3, 18):
        f = im.crop((i % 5 * w + 2, i // 5 * h + 2, i % 5 * w + w - 2, i // 5 * h + h - 2))
        g = np.asarray(f.convert('L').filter(ImageFilter.FIND_EDGES)).astype(float).mean() * min(1, np.asarray(f).mean() / 60) * (0.5 + np.asarray(f.convert('HSV'))[..., 1].mean() / 255)
        if best is None or g > best[0]: best = (g, f)
    f = best[1]; f.thumbnail((300, 300)); f.save(f"{A}/miniaturas/{v['id']}.webp", quality=62, method=6)
