"""Genera todos los iconos de Centinela desde el trazo del logo (mark_path.txt).

Uso: python3 tool/brand/build_icons.py   (necesita rsvg-convert y Pillow)
"""
import json, os, subprocess, io
from PIL import Image

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
HERE = os.path.dirname(os.path.abspath(__file__))
PATH = open(os.path.join(HERE, 'mark_path.txt')).read()
VW, VH = 162.0, 243.0          # caja del muñeco
BG = '#F2F2F2'                 # el gris claro de la imagen original
INK = '#111111'

def svg(size, height_frac, bg, ink=INK, dy=0.0):
    """Muñeco centrado en un cuadrado de `size`, con altura = height_frac del lado."""
    s = size * height_frac / VH
    w, h = VW * s, VH * s
    x, y = (size - w) / 2, (size - h) / 2 + dy * size
    rect = f'<rect width="{size}" height="{size}" fill="{bg}"/>' if bg else ''
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {size} {size}">'
            f'{rect}<g transform="translate({x:.3f} {y:.3f}) scale({s:.5f})">'
            f'<path fill="{ink}" fill-rule="evenodd" d="{PATH}"/></g></svg>')

def render(svg_text, out, rgb=False):
    png = subprocess.run(['rsvg-convert', '-f', 'png'], input=svg_text.encode(), capture_output=True, check=True).stdout
    im = Image.open(io.BytesIO(png))
    if rgb:
        im = im.convert('RGB')  # iOS: sin transparencia
    os.makedirs(os.path.dirname(out), exist_ok=True)
    im.save(out)

res = f'{REPO}/android/app/src/main/res'
dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
for d, k in dens.items():
    # Icono clásico (Android < 8): cuadrado de 48 dp, muñeco al 66 % de alto.
    render(svg(round(48 * k), 0.66, BG), f'{res}/mipmap-{d}/ic_launcher.png')
    # Icono adaptativo: capa delantera de 108 dp; el muñeco cabe en el círculo
    # seguro de 66 dp (alto 52 dp ≈ 48 %).
    render(svg(round(108 * k), 0.48, None), f'{res}/mipmap-{d}/ic_launcher_foreground.png')

os.makedirs(f'{res}/mipmap-anydpi-v26', exist_ok=True)
open(f'{res}/mipmap-anydpi-v26/ic_launcher.xml', 'w').write('''<?xml version="1.0" encoding="utf-8"?>
<!-- Icono adaptativo (Android 8+). La capa monocroma sirve a los iconos temáticos de Android 13. -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
    <monochrome android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
''')
open(f'{res}/values/colors.xml', 'w').write(f'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- Fondo del icono de la app (el gris claro del dibujo original). -->
    <color name="ic_launcher_background">{BG}</color>
</resources>
''')

# Arranque (Android < 12): muñeco centrado sobre blanco. Android 12+ usa el icono.
splash = '''<?xml version="1.0" encoding="utf-8"?>
<!-- Pantalla de arranque: el logo de Centinela centrado. -->
<layer-list xmlns:android="http://schemas.android.com/apk/res/android">
    <item android:drawable="@android:color/white" />
    <item>
        <bitmap
            android:gravity="center"
            android:src="@mipmap/ic_launcher_foreground" />
    </item>
</layer-list>
'''
for d in ['drawable', 'drawable-v21']:
    open(f'{res}/{d}/launch_background.xml', 'w').write(splash)

# Icono de notificación (barra de estado): vector blanco con el mismo trazo.
sx = 20.0 / VH                       # 20 de alto dentro de 24
ox, oy = (24 - VW * sx) / 2, 2.0
import re
def tx(m):
    x, y = float(m.group(1)), float(m.group(2))
    return f'{ox + x * sx:.2f},{oy + y * sx:.2f}'
pd = re.sub(r'(-?[\d.]+) (-?[\d.]+)', tx, PATH).replace(' L', 'L').replace(' Z', 'Z').replace('Z M', 'ZM')
open(f'{res}/drawable/ic_stat_centinela.xml', 'w').write(f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Icono monocromo de notificación: el excursionista del logo. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24">
    <path android:fillColor="#FFFFFFFF" android:fillType="evenOdd"
        android:pathData="{pd}" />
</vector>
''')

# iOS: todos los tamaños del juego de iconos, sin transparencia.
ios = f'{REPO}/ios/Runner/Assets.xcassets/AppIcon.appiconset'
for i in json.load(open(f'{ios}/Contents.json'))['images']:
    px = round(float(i['size'].split('x')[0]) * float(i['scale'].rstrip('x')))
    render(svg(px, 0.62, BG), f'{ios}/{i["filename"]}', rgb=True)
# iOS: pantalla de arranque (168 pt de lado, el muñeco al 60 %).
li = f'{REPO}/ios/Runner/Assets.xcassets/LaunchImage.imageset'
for name, k in [('LaunchImage.png', 1), ('LaunchImage@2x.png', 2), ('LaunchImage@3x.png', 3)]:
    render(svg(168 * k, 0.6, None), f'{li}/{name}')

# Dentro de la app: el muñeco solo (negro sobre transparente) para teñirlo
# con el color del tema; a 1x, 2x y 3x para una cabecera de 24 px.
brand = f'{REPO}/assets/brand'
for sub, k in [('', 1), ('2.0x/', 2), ('3.0x/', 3)]:
    h = 24 * k
    s = h / VH
    w = round(VW * s)
    t = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {VW} {VH}">'
         f'<path fill="#000000" fill-rule="evenodd" d="{PATH}"/></svg>')
    render(t, f'{brand}/{sub}logo.png')
# Fuente vectorial, para futuros usos (web, imprenta).
open(f'{brand}/logo.svg', 'w').write(
    f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {VW:.0f} {VH:.0f}"><path fill="{INK}" fill-rule="evenodd" d="{PATH}"/></svg>\n')
print('ok')
