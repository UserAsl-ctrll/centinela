#!/usr/bin/env python3
"""Genera el libro ZIM «Fotos de plantas y setas» de Saber.

Una foto por especie de assets/saber/plantas.json y assets/saber/venenosas.json:

  1. La imagen de la especie en Wikidata (P18, buscada por su nombre científico, P225): la que
     eligen sus editores para representarla.
  2. Autor y licencia, de los datos legibles por máquina de su página en Wikimedia Commons
     (las API de Wikimedia limitan mucho a las IP compartidas; las páginas, no tanto). Solo
     licencias libres: dominio público, CC0, CC BY o CC BY-SA. Van en `fotos.json` y en la
     página de créditos.
  3. Miniatura de 500 px de Commons → WebP de calidad 60 sin metadatos (≈30 KB); 960 px en las
     revisadas a mano. En el ZIM entran a 800 px como mucho (640 las de partes) y con 1100 px de
     lado largo como mucho, para caber en los 25 MiB por archivo del worker.

Dentro del ZIM:
  fotos/<clave>.webp   la foto (clave: género y especie en minúsculas con «_», p. ej.
                       «sambucus_nigra»; solo el género si la ficha es de un género)
  fotos/<clave>-<n>.webp  fotos de una parte (flores, fruto, hojas…) de las especies revisadas
  fotos.json           {"<clave>": {"autor", "licencia", "url", "archivo",
                                    "extra": [{"parte", "ruta", "autor", "licencia", "url", "archivo"}]}}
  index.html           galería con los créditos (se puede abrir en el lector)

La app lo busca como libro instalado `centinela_plantas_fotos` (lib/app/library/plant_photos.dart).

Uso:
  python3 tool/saber/build_fotos.py SALIDA.zim
  python3 tool/saber/build_fotos.py --solo clave,clave… SALIDA.zim   (solo esas especies, de la
      caché: así se hace test/fixtures/fotos_capturas.zim para las capturas del README)

Fotos revisadas a mano (tool/saber/fotos_revisadas.json): cuando la de Wikidata es un dibujo, un
pliego de herbario, una mata lejana o no se ve lo que distingue a la especie, se elige otra de
Commons mirándolas una a una. Esas se bajan a 960 px; las demás, a 500.

Descargas en tool/saber/.cache/fotos (se reutilizan). Requiere python-libzim y Pillow.
El .zim se publica en el worker de Cloudflare (saber/centinela_plantas_fotos.zim). Los assets
de un worker no pueden pasar de 25 MiB por archivo: si el ZIM crece más, el script avisa.
"""
import hashlib
import html
import io
import json
import os
import re
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

from libzim.writer import Creator, Hint, Item, StringProvider
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CACHE = os.path.join(ROOT, 'tool', 'saber', '.cache', 'fotos')
SOURCES = [os.path.join(ROOT, 'assets', 'saber', f) for f in ('plantas.json', 'venenosas.json')]
# La política de robots de Wikimedia pide un User-Agent con una forma de contacto.
UA = {'User-Agent': 'CentinelaBuild/0.19 (https://centinela-mapas.omkdevelopers.workers.dev/; '
                    'offline survival app photo pack, run once) python-urllib'}
WIDTH = 500  # tamaño estándar de miniatura de Commons
WIDE = 960   # el de las revisadas a mano (también estándar); así se guardan en la caché
# Al empaquetar: los assets del worker no pasan de 25 MiB por archivo, así que las fotos entran
# a 800 px de ancho como mucho, las de partes a 640 y ninguna con más de 1100 px de lado largo.
MAIN, PART, LONG = 800, 640, 1100
REVIEWED = os.path.join(ROOT, 'tool', 'saber', 'fotos_revisadas.json')
FREE = re.compile(r'^(cc0|public domain|pd|cc by(-sa)? [0-9.]+|cc by(-sa)?)', re.I)

_ctx = None
if os.path.exists('/root/.ccr/ca-bundle.crt'):
    _ctx = ssl.create_default_context(cafile='/root/.ccr/ca-bundle.crt')


def fetch(url, binary=False, text=False, tries=8, wait=30):
    for i in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=60, context=_ctx) as r:
                data = r.read()
            return data if binary else data.decode('utf-8') if text else json.loads(data)
        except urllib.error.HTTPError as e:
            if e.code in (429, 503):  # Wikimedia limita mucho a las IP compartidas: paciencia
                time.sleep(wait * (i + 1) if wait >= 30 else wait)
                continue
            raise
    raise RuntimeError(f'Demasiadas peticiones: {url}')


def key_of(scientific):
    """Igual que Plant.photoKey en lib/core/plants.dart."""
    w = scientific.split(' ')
    if len(w) >= 2 and w[1] and w[1][0] == w[1][0].lower() and not w[1].endswith('.'):
        return f'{w[0]}_{w[1]}'.lower()
    return w[0].lower()


def species():
    out = {}
    for path in SOURCES:
        if not os.path.exists(path):
            continue
        for p in json.load(open(path, encoding='utf-8'))['especies']:
            k = key_of(p['cientifico'])
            out.setdefault(k, (k.replace('_', ' ').capitalize(), p['nombres'][0] if p['nombres'] else k))
    return out


def chunks(xs, n=40):
    for i in range(0, len(xs), n):
        yield xs[i:i + n]


# Nombres que Wikidata escribe de otra forma.
WIKIDATA_NAMES = {'Atropa belladonna': 'Atropa bella-donna'}


def wikidata_images(names):
    """{nombre científico: [archivos de Commons]}: las imágenes (P18) del taxón en Wikidata y, si el
    nombre es un sinónimo, las del taxón aceptado (P1420)."""
    found = {}
    for part in chunks(names, 60):
        values = ' '.join(json.dumps(WIKIDATA_NAMES.get(n, n)) for n in part)
        q = (f'SELECT ?n ?img WHERE {{ VALUES ?n {{ {values} }} ?t wdt:P225 ?n. '
             f'{{ ?t wdt:P18 ?img }} UNION {{ ?a wdt:P1420 ?t; wdt:P18 ?img }} }}')
        r = fetch('https://query.wikidata.org/sparql?' + urllib.parse.urlencode({'query': q, 'format': 'json'}))
        back = {WIKIDATA_NAMES.get(n, n): n for n in part}
        for b in r['results']['bindings']:
            files = found.setdefault(back[b['n']['value']], [])
            f = urllib.parse.unquote(b['img']['value'].rsplit('/', 1)[1])
            if f not in files:
                files.append(f)
        time.sleep(3)
    return found


def _plain(fragment):
    fragment = re.sub(r'<style[^>]*>.*?</style>', ' ', fragment, flags=re.S)  # plantilla Creator: CSS
    return re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>', ' ', fragment))).strip()


# Autores que la página no da de forma legible (comprobados a mano en su descripción).
AUTHORS = {
    'Sideritis scoridioides0.jpg': 'Kurt Stueber (biolib.de)',
    '2002-03-13 Terfezia arenaria 18613.jpg': 'Daniel B. Wheeler (Mushroom Observer)',
}


def clean_author(a):
    """Deja solo el nombre: sin el texto de la licencia ni las coletillas de Commons."""
    a = a.split(' You are free')[0]
    m = re.match(r'No machine-readable author provided\. (.+?) assumed', a)
    if m:
        a = m.group(1)
    if 'Thomé' in a and 'Flora von Deutschland' in a:
        a = 'Otto Wilhelm Thomé (1885)'
    a = re.sub(r'^(I, |© ?)', '', a.strip())
    a = re.sub(r'\s*/\s*Wikimedia Commons.*$', '', a)
    a = a.replace('~commonswiki', '')  # cuentas renombradas al unificar los wikis
    return a.strip(' .,;:')[:80]


def credited(a):
    """¿El autor parece un nombre de verdad (y no vacío o un trozo de plantilla)?"""
    return bool(a) and a != 'Autor desconocido' and not a.startswith('.mw-') and len(a) <= 80


BY = re.compile(r'(?:taken by|photo(?:graph)?(?:ed)? by|picture by|image by|made by|realizada por|fotograf[íi]a de|'
                r'autor(?:a)?:|author:|by:)\s*([^\n*;{}|()]+)', re.I)


def commons_info(name):
    """{autor, licencia, url} de un archivo de Commons, o None si su licencia no es libre.
    Lee los datos legibles por máquina de la página del archivo (Commons:Machine-readable data);
    si no dicen el autor, lo busca en la descripción y, si tampoco, cita a quien subió la foto."""
    url = 'https://commons.wikimedia.org/wiki/File:' + urllib.parse.quote(name.replace(' ', '_'))
    page = html.unescape(fetch(url, text=True))  # «licensetpl&#95;short» → «licensetpl_short»
    lics = [_plain(x) for x in re.findall(r'class="licensetpl_short"[^>]*>(.*?)</span>', page)]
    free = [x for x in lics if FREE.match(x)]
    if not free:
        return None
    cands = []
    attr = re.search(r'class="licensetpl_attr"[^>]*>(.*?)</span>', page, re.S)
    if attr:
        cands.append(_plain(attr.group(1)))
    aut = re.search(r'id="fileinfotpl_aut"[^>]*>.*?</td>\s*<td[^>]*>(.*?)</td>', page, re.S)
    if aut:
        cands.append(_plain(aut.group(1)))
    body = re.search(r'id="mw-imagepage-content"(.*?)class="wikitable filehistory', page, re.S)
    if body:
        lines = [_plain(x) for x in re.split(r'<(?:li|p|br|tr|div|dd|dt)\b[^>]*>|\n', body.group(1))]
        if any('Thomé' in x for x in lines) and any('Flora von Deutschland' in x for x in lines):
            cands.append('Otto Wilhelm Thomé (1885)')
        for line in lines:
            cands += [re.split(r'\s(?:Date|Fecha|Source|Fuente|on|el|en)\b', m.group(1))[0] for m in BY.finditer(line)]
    hist = page[page.find('class="wikitable filehistory'):]
    users = re.findall(r'class="mw-userlink"[^>]*><bdi>([^<]+)</bdi>', hist[:hist.find('</table>')])
    if users:
        cands.append(f'{users[-1]} (Wikimedia Commons)')  # quien la subió por primera vez
    author = AUTHORS.get(name) or next((a for a in map(clean_author, cands) if credited(a)), 'Autor desconocido')
    return {'autor': author, 'licencia': free[0], 'url': url}


def thumb_urls(name, width=WIDTH):
    """Miniatura estándar del ancho pedido y, si la foto es más pequeña (no hay miniatura), el original."""
    n = name.replace(' ', '_')
    h = hashlib.md5(n.encode('utf-8')).hexdigest()
    q = urllib.parse.quote(n)
    base = 'https://upload.wikimedia.org/wikipedia/commons'
    return [f'{base}/thumb/{h[0]}/{h[:2]}/{q}/{width}px-{q}', f'{base}/{h[0]}/{h[:2]}/{q}']


def reviewed():
    """{clave: {archivo, motivo, autor, licencia, extra}}: la foto elegida a mano para cada especie
    revisada («archivo» null: ninguna es fiable y la especie se queda sin foto)."""
    if not os.path.exists(REVIEWED):
        return {}
    return json.load(open(REVIEWED, encoding='utf-8'))['especies']


def commons_url(name):
    return 'https://commons.wikimedia.org/wiki/File:' + urllib.parse.quote(name.replace(' ', '_'))


def resolve(spp):
    """{clave: {archivo, autor, licencia, url}}; se guarda en la caché (también las que no tienen foto
    libre, como null) y solo se pregunta lo que falta."""
    meta_path = os.path.join(CACHE, 'elegidas.json')
    chosen = json.load(open(meta_path)) if os.path.exists(meta_path) else {}
    for v in chosen.values():
        if v:
            v['autor'] = AUTHORS.get(v['archivo']) or clean_author(v['autor'])
    # Las revisadas a mano mandan: si cambió el archivo, se olvida la foto anterior.
    for k, r in reviewed().items():
        if k not in spp or (chosen.get(k) and chosen[k]['archivo'] == r['archivo']):
            continue
        if os.path.exists(os.path.join(CACHE, k + '.webp')):
            os.remove(os.path.join(CACHE, k + '.webp'))
        chosen[k] = r['archivo'] and {'archivo': r['archivo'], 'autor': r.get('autor') or '',
                                      'licencia': r.get('licencia') or '', 'url': commons_url(r['archivo'])}
    # Las que se guardaron sin un autor claro se vuelven a leer (con las reglas de commons_info).
    todo = [k for k in spp if k not in chosen or (chosen[k] and not credited(chosen[k]['autor']))]
    if not todo:
        json.dump(chosen, open(meta_path, 'w'), ensure_ascii=False, indent=1)
        return {k: v for k, v in chosen.items() if v}
    names = {k: spp[k][0] for k in todo}
    picked = reviewed()
    new = [k for k in todo if not chosen.get(k) and k not in picked]
    got = wikidata_images(sorted({names[k] for k in new})) if new else {}
    got.update({names[k]: [chosen[k]['archivo']] for k in todo if chosen.get(k)})
    got.update({names[k]: [picked[k]['archivo']] for k in todo if k in picked})
    os.makedirs(CACHE, exist_ok=True)
    for i, k in enumerate(todo):
        chosen[k] = None
        # La primera imagen con licencia libre (algunas son GFDL solo, o no son fotos).
        for f in got.get(names[k], [])[:4]:
            if not f.lower().endswith(('.jpg', '.jpeg', '.png', '.webp')):
                continue
            info = commons_info(f)
            time.sleep(2)
            if info:
                chosen[k] = {'archivo': f, **info}
                break
        if i % 10 == 9:
            json.dump(chosen, open(meta_path, 'w'), ensure_ascii=False, indent=1)
            print(f'  {i + 1}/{len(todo)}', file=sys.stderr)
    json.dump(chosen, open(meta_path, 'w'), ensure_ascii=False, indent=1)
    return {k: v for k, v in chosen.items() if v}


def extras(chosen):
    """{clave: [{parte, archivo, autor, licencia, url, ruta}]}: las fotos de partes (flores, fruto…)
    de las especies revisadas. Van en fotos/<clave>-<n>.webp."""
    out = {}
    for k, r in reviewed().items():
        if k in chosen and r.get('extra'):
            out[k] = [{'parte': x['parte'], 'archivo': x['archivo'], 'autor': x.get('autor') or 'Autor desconocido',
                       'licencia': x['licencia'], 'url': commons_url(x['archivo']), 'ruta': f'fotos/{k}-{i + 1}.webp'}
                      for i, x in enumerate(r['extra'])]
    return out


def fetch_webp(name, dst, width):
    """Baja la miniatura de Commons y la guarda como WebP; False si no hay ninguna."""
    raw = None
    for u in thumb_urls(name, width):
        try:
            raw = fetch(u, binary=True, tries=40, wait=15)  # el límite va a rachas
            break
        except urllib.error.HTTPError as e:
            if e.code not in (400, 404):  # 400/404: no hay miniatura de ese tamaño
                raise
    if raw is None:
        return False
    save_webp(Image.open(io.BytesIO(raw)), dst, width)
    time.sleep(3)
    return True


def save_webp(im, dst, width):
    """WebP de calidad 60 en `dst` (ruta o búfer), sin pasar de `width` de ancho ni de LONG de lado largo."""
    im = im.convert('RGB')
    r = min(1, width / im.width, LONG / max(im.size))
    if r < 1:
        im = im.resize((round(im.width * r), round(im.height * r)), Image.LANCZOS)
    im.save(dst, 'WEBP', quality=60, method=6)


def download_extras(more):
    out = {}
    for k, xs in sorted(more.items()):
        for x in xs:
            dst = os.path.join(CACHE, os.path.basename(x['ruta']))
            # La caché guarda de qué archivo salió cada extra, por si cambia la elección.
            tag = dst + '.archivo'
            if os.path.exists(dst) and (not os.path.exists(tag) or open(tag).read() != x['archivo']):
                os.remove(dst)
            if os.path.exists(dst) or fetch_webp(x['archivo'], dst, WIDE):
                open(tag, 'w').write(x['archivo'])
                out[x['ruta']] = packed(dst, PART)
    return out


def download(chosen):
    out, picked = {}, reviewed()
    for k, c in sorted(chosen.items()):
        dst = os.path.join(CACHE, k + '.webp')
        if os.path.exists(dst) or fetch_webp(c['archivo'], dst, WIDE if k in picked else WIDTH):
            out[k] = packed(dst, MAIN)
    return out


def packed(path, width):
    """Los bytes de una foto de la caché para el ZIM: tal cual o, si es más grande, reducida."""
    im = Image.open(path)
    if im.width <= width and max(im.size) <= LONG:
        return open(path, 'rb').read()
    out = io.BytesIO()
    save_webp(im, out, width)
    return out.getvalue()


class Page(Item):
    def __init__(self, path, title, mime, content, front=False):
        super().__init__()
        self.p, self.t, self.m, self.c, self.front = path, title, mime, content, front

    def get_path(self): return self.p
    def get_title(self): return self.t
    def get_mimetype(self): return self.m
    def get_contentprovider(self): return StringProvider(self.c)
    def get_hints(self): return {Hint.FRONT_ARTICLE: self.front}


def icon():
    im = Image.new('RGBA', (48, 48), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([0, 0, 47, 47], 12, fill=(46, 160, 90, 255))
    d.ellipse([14, 10, 34, 38], fill=(255, 255, 255, 255))      # hoja
    d.line([(24, 14), (24, 40)], fill=(46, 160, 90, 255), width=2)
    b = io.BytesIO()
    im.save(b, 'PNG')
    return b.getvalue()


def gallery(spp, chosen):
    rows = []
    for k in sorted(chosen, key=lambda k: spp[k][1].lower()):
        c = chosen[k]
        rows.append(
            f'<figure><img src="fotos/{k}.webp" loading="lazy" alt="">'
            f'<figcaption><b>{html.escape(spp[k][1].capitalize())}</b> <i>{html.escape(spp[k][0])}</i>'
            f'<br><small>{html.escape(c["autor"])} · {html.escape(c["licencia"])} · '
            f'<a href="{html.escape(c["url"])}">Wikimedia Commons</a></small></figcaption></figure>')
    css = ('body{margin:0;background:#f2f2f4;font:15px/1.45 -apple-system,Roboto,sans-serif;color:#1d1d1f}'
           'main{max-width:900px;margin:0 auto;padding:16px}h1{font-size:24px;margin:8px 4px}'
           'p{color:#6e6e73;margin:4px 4px 16px}.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:12px}'
           'figure{margin:0;background:#fff;border-radius:18px;overflow:hidden}img{width:100%;aspect-ratio:4/3;object-fit:cover;display:block}'
           'figcaption{padding:8px 10px 10px;overflow-wrap:anywhere}small{color:#6e6e73}a{color:#2f6bf2}')
    return (f'<!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
            f'<title>Fotos de plantas y setas</title><style>{css}</style><main><h1>Fotos de plantas y setas</h1>'
            f'<p>{len(chosen)} fotos para reconocer las especies de Saber. Son de Wikimedia Commons, con licencia libre: '
            f'debajo de cada una, su autor y su licencia. Una foto ayuda, pero no basta para comer nada: '
            f'mira la ficha entera.</p><div class="g">{"".join(rows)}</div></main></html>')


def main():
    args = sys.argv[1:]
    only = None
    if len(args) == 3 and args[0] == '--solo':
        only, args = set(args[1].split(',')), args[2:]
    if len(args) != 1:
        sys.exit(__doc__)
    dst = args[0]
    spp = species()
    chosen = resolve({k: v for k, v in spp.items() if only is None or k in only})
    if only is not None:
        chosen = {k: v for k, v in chosen.items() if k in only}
    print(f'{len(chosen)} de {len(spp)} especies con foto libre', file=sys.stderr)
    print('Sin foto:', ', '.join(sorted(spp[k][0] for k in spp if k not in chosen)), file=sys.stderr)
    images = download(chosen)
    chosen = {k: chosen[k] for k in images}
    more = extras(chosen)
    parts = download_extras(more)
    credits = {k: {f: chosen[k][f] for f in ('archivo', 'autor', 'licencia', 'url')} for k in chosen}
    for k, xs in more.items():
        got = [x for x in xs if x['ruta'] in parts]
        if got:
            credits[k]['extra'] = got
    if os.path.exists(dst):
        os.remove(dst)
    with Creator(dst).config_indexing(False, 'spa') as c:
        c.set_mainpath('index.html')
        c.add_metadata('Name', 'centinela_es_plantas_fotos')
        c.add_metadata('Title', 'Fotos de plantas y setas')
        c.add_metadata('Description', 'Una foto por especie de Saber, de Wikimedia Commons')
        c.add_metadata('Language', 'spa')
        c.add_metadata('Creator', 'Autores de Wikimedia Commons (ver créditos)')
        c.add_metadata('Publisher', 'Centinela')
        c.add_metadata('Date', time.strftime('%Y-%m-%d'))
        c.add_metadata('Tags', 'plants;plantas;_category:other;_pictures:yes')
        c.add_metadata('Illustration_48x48@1', icon())
        c.add_item(Page('index.html', 'Fotos de plantas y setas', 'text/html', gallery(spp, chosen), front=True))
        c.add_item(Page('fotos.json', 'Créditos', 'application/json', json.dumps(credits, ensure_ascii=False)))
        for k, data in images.items():
            c.add_item(Page(f'fotos/{k}.webp', spp[k][0], 'image/webp', data))
        for path, data in parts.items():
            c.add_item(Page(path, path, 'image/webp', data))
    total = sum(len(d) for d in images.values()) + sum(len(d) for d in parts.values())
    print(f'{dst}: {len(images)} fotos y {len(parts)} de partes, {total / 1e6:.1f} MB de imágenes', file=sys.stderr)
    if os.path.getsize(dst) > 25 * 2**20:
        print('Aviso: pasa de 25 MiB, el límite por archivo de los assets del worker', file=sys.stderr)


if __name__ == '__main__':
    main()
