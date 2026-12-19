#!/usr/bin/env python3
"""Genera la base de plantas que la app lleva dentro (funciona sin conexión):

  assets/saber/plantas.json   ~340 especies silvestres de España: cómo reconocerlas, dónde viven,
                              qué se come y cómo, si es tóxica, usos medicinales tradicionales y
                              otros usos (fibras, utensilios, fuego).

Fuente: Inventario Español de los Conocimientos Tradicionales relativos a la Biodiversidad (IECTB),
Ministerio para la Transición Ecológica (MITECO) y CSIC. Fase I (2014) y Fase II (2018, tomos 1-3).
Aviso legal de la obra: "los contenidos de esta publicación podrán ser reutilizados, citando la fuente
y la fecha". Cada ficha lleva su obra, página y autores.

El texto es el de la ficha, sin tocar: solo se quitan las llamadas a la bibliografía ([12,34]) y los
nombres por comunidad, para que se lea bien en el móvil. Lo que es saber popular (la medicina, sobre
todo) se muestra como tal en la app: es lo que la gente usaba, no un tratamiento comprobado.

Requisitos: Python 3.10+ y pdftotext (poppler-utils).
Uso: python3 tool/saber/build_plantas.py [--cache DIR] [--dump FILE]
"""
import argparse
import html
import json
import os
import re
import subprocess
import sys
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
BASE = 'https://www.miteco.gob.es/content/dam/miteco/es/biodiversidad/temas/inventarios-nacionales/'
WORKS = [  # (archivo, obra tal como se cita)
    ('pbl_iect_tcm30-164090.pdf', 'IECTB Fase I (MAGRAMA, 2014)'),
    ('ict_2018_tomo1web_tcm30-448312.pdf', 'IECTB Fase II, tomo 1 (MAPAMA, 2018)'),
    ('ict_2018_tomo2web_tcm30-448313.pdf', 'IECTB Fase II, tomo 2 (MAPAMA, 2018)'),
    ('ict_2018_tomo3web_tcm30-448314.pdf', 'IECTB Fase II, tomo 3 (MAPAMA, 2018)'),
]

# Secciones de la ficha: las que se guardan, con su clave en el JSON.
KEEP = {
    'DESCRIPCIÓN': 'descripcion',
    'HÁBITAT, FENOLOGÍA Y COROLOGÍA': 'habitat',
    'DESCRIPCIÓN / HÁBITAT, FENOLOGÍA Y COROLOGÍA': 'descripcion',  # fichas con las dos juntas
    'ALIMENTACIÓN HUMANA': 'comer',
    'USO TÓXICO Y NOCIVO': 'toxico',
    'MEDICINA': 'medicina',
    'INDUSTRIA Y ARTESANÍA': 'usos',
    'USO COMBUSTIBLE': 'usos',
    'CONSTRUCCIÓN': 'usos',
    'CONOCIMIENTOS TRADICIONALES': 'general',  # en las fichas cortas, sin apartados, todo va aquí
}
# Las demás secciones también se reconocen, para saber dónde acaba cada una.
SKIP = {
    'NOMBRES VULGARES', 'ALIMENTACIÓN ANIMAL', 'VETERINARIA',
    'USO ORNAMENTAL', 'USOS MEDIOAMBIENTALES', 'USOS SOCIALES, SIMBÓLICOS Y RITUALES', 'ECOLOGÍA',
    'MANEJO DE LAS ESPECIES', 'VALORACIÓN', 'REFERENCIAS', 'REFERENCIAS HISTÓRICAS', 'OBSERVACIONES',
    'MANEJO DE RECURSOS GEOLÓGICOS', 'MANEJO DE ECOSISTEMAS', 'MANEJO GANADERO', 'VARIEDADES',
    'MANEJO DE ACTIVIDADES SIMBÓLICAS O DE SOCIABILIDAD', 'RECOLECCIÓN', 'GRADO DE AMENAZA Y PROTECCIÓN LEGAL',
    'USOS PRINCIPALES', 'DISTRIBUCIÓN GEOGRÁFICA', 'ESPECIE ORIGINAL',
    'FÓRMULA QUÍMICA', 'NOMBRE', 'COMUNIDAD AUTÓNOMA', 'CATÁLOGOS AUTONÓMICOS', 'OTROS USOS',
    'ESPECIES RELACIONADAS',
}
HEADINGS = set(KEEP) | SKIP
PLAIN = ('descripcion', 'habitat', 'general')  # texto seguido, sin subapartados

# Grupos que no son plantas, por familia (el inventario incluye hongos, líquenes y algún animal).
FUNGI = {'Terfeziaceae', 'Russulaceae', 'Pleurotaceae', 'Tricholomataceae', 'Amanitaceae', 'Boletaceae',
         'Agaricaceae', 'Cantharellaceae', 'Morchellaceae', 'Tuberaceae', 'Polyporaceae', 'Lycoperdaceae',
         'Pezizaceae', 'Helvellaceae', 'Hymenochaetaceae', 'Ganodermataceae', 'Physalacriaceae'}
LICHENS = {'Parmeliaceae', 'Lobariaceae', 'Cladoniaceae', 'Roccellaceae', 'Usneaceae', 'Teloschistaceae'}

CITE = re.compile(r'\s*\[[\d\s,;–\-]+\]')
REGIONS = re.compile(r'\s*\((?:[A-Z]{2}(?:,\s*)?)+\)')


def fetch(name, cache):
    path = os.path.join(cache, name)
    if os.path.exists(path):
        return path
    os.makedirs(cache, exist_ok=True)
    url = BASE + name
    req = urllib.request.Request(url, method='HEAD', headers={'User-Agent': 'Mozilla/5.0'})
    total = int(urllib.request.urlopen(req, timeout=60).headers['Content-Length'])
    tmp = path + '.part'
    for _ in range(40):  # el servidor corta las descargas largas: se reanuda por tramos
        have = os.path.getsize(tmp) if os.path.exists(tmp) else 0
        if have >= total:
            break
        req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0', 'Range': f'bytes={have}-'})
        try:
            with urllib.request.urlopen(req, timeout=300) as r, open(tmp, 'ab') as f:
                while chunk := r.read(1 << 16):
                    f.write(chunk)
        except OSError as e:
            print('  reanudando', name, e, file=sys.stderr)
    if os.path.getsize(tmp) != total:
        sys.exit(f'No se pudo descargar {url}')
    os.replace(tmp, path)
    return path


def pages(pdf):
    """Cada página: (número, ancho, [bloques]); un bloque es dict con caja, altura de línea y líneas."""
    out = subprocess.run(['pdftotext', '-bbox-layout', pdf, '-'], capture_output=True, text=True,
                         check=True).stdout
    for n, pg in enumerate(re.findall(r'<page.*?</page>', out, re.S), 1):
        w = float(re.search(r'width="([\d.]+)"', pg).group(1))
        blocks = []
        for b in re.finditer(r'<block xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)">(.*?)</block>',
                             pg, re.S):
            x0, y0, x1, y1 = map(float, b.groups()[:4])
            lines, hs = [], []
            for ln in re.finditer(r'<line xMin="[\d.]+" yMin="([\d.]+)" xMax="[\d.]+" yMax="([\d.]+)">(.*?)</line>',
                                  b.group(5), re.S):
                words = [html.unescape(x) for x in re.findall(r'>([^<]*)</word>', ln.group(3))]
                lines.append(' '.join(words))
                hs.append(float(ln.group(2)) - float(ln.group(1)))
            if lines:
                blocks.append(dict(x0=x0, y0=y0, x1=x1, y1=y1, lh=sum(hs) / len(hs), lines=lines))
        yield n, w, blocks


def join_lines(lines):
    text = ''
    for ln in lines:
        text = glue(text, ln)
    return text


def glue(a, b):
    """Une dos trozos de texto quitando el guion de final de línea."""
    a, b = a.rstrip(), b.strip()
    if not a:
        return b
    if not b:
        return a
    if a.endswith('-') and not a.endswith(' -'):
        return a[:-1] + b if b[0].islower() else a + b
    return a + ' ' + b


def noise(b, w):
    t = ' '.join(b['lines']).strip()
    if b['x1'] - b['x0'] < 14:  # texto girado: créditos de fotos y pies de foto
        return True
    if re.fullmatch(r'·\s*\d+\s*·', t) or t.startswith('Inventario Español de los Conocimientos'):
        return True
    if t in ('km', 'MAPA DE USO TRADICIONAL') or re.fullmatch(r'[\d\s.,]+', t):  # el mapa y su escala
        return True
    return False


def heading(b):
    t = re.sub(r'\s*/\s*', ' / ', ' '.join(b['lines']).strip())  # «DESCRIPCIÓN /HÁBITAT» también
    if t in HEADINGS:
        return t
    # A veces dos títulos seguidos salen en un bloque ("DESCRIPCIÓN / HÁBITAT..."): vale el primero.
    if len(b['lines']) > 1 and all(ln.strip() in HEADINGS for ln in b['lines']):
        return b['lines'][0].strip()
    return None


def subheading(b):
    """Subapartado ("Comestibles-Verduras y hortalizas"): una línea, letra algo mayor, sin punto final."""
    t = ' '.join(b['lines']).strip()
    return (len(b['lines']) == 1 and 10.4 <= b['lh'] <= 11.2 and len(t) < 80 and not t.endswith('.')
            and t[:1].isupper())


def clean(t):
    t = CITE.sub('', t)
    t = re.sub(r'\s+([.,;:)])', r'\1', t)
    t = re.sub(r'\(\s*\)', '', t)
    return re.sub(r'\s{2,}', ' ', t).strip()


def castellano(names):
    m = re.search(r'Castellano:(.*?)(?:Catalán:|Gallego:|Euskera:|Valenciano:|Bable:|Aragonés:|$)', names, re.S)
    if not m:
        return []
    raw = REGIONS.sub('', CITE.sub('', m.group(1)))
    raw = re.sub(r'\((?:nombre generalizado|[^)]*)\)', '', raw)
    out = []
    for part in re.split(r'[;,]', raw):
        p = re.sub(r'\s+', ' ', part).strip(' .')
        if p and not p.startswith(('Inflorescencias', 'Frutos', 'Flores', 'Hojas', 'Raíz', 'Semillas')) \
                and len(p) < 40 and p not in out:
            out.append(p)
    return out


def parse_work(pdf, work):
    fichas, cur = [], None
    for n, w, blocks in pages(pdf):
        blocks = [b for b in blocks if not noise(b, w)]
        fam = next((b for b in blocks if b['lines'][0].startswith('Familia:')), None)
        if fam:
            if cur:
                fichas.append(cur)
            cur = start_ficha(n, blocks, fam, work)
            body = [b for b in blocks if b.get('meta') is None]
        elif cur is None:
            continue
        else:
            body = blocks
        mid = w / 2
        left = sorted((b for b in body if b['x0'] < mid - 15), key=lambda b: b['y0'])
        right = sorted((b for b in body if b['x0'] >= mid - 15), key=lambda b: b['y0'])
        for b in left + right:
            feed(cur, b)
    if cur:
        fichas.append(cur)
    return fichas


def start_ficha(page, blocks, fam, work):
    # Nombre científico: las líneas grandes (≈17 pt) encima de la familia; "= ..." son sinónimos.
    above = sorted((b for b in blocks if b['lh'] > 15 and b['y1'] <= fam['y0'] + 2), key=lambda b: b['y0'])
    names = [ln for b in above for ln in b['lines']]
    for b in above:
        b['meta'] = 1
    fam['meta'] = 1
    sci = ' '.join(n for n in names if not n.startswith('=')).strip() or names[0]
    family = fam['lines'][0].removeprefix('Familia:').strip()
    # Nombres comunes destacados: el bloque justo debajo de la familia, a la derecha.
    common = next((b for b in sorted(blocks, key=lambda b: b['y0'])
                   if b['y0'] > fam['y0'] and 12 < b['lh'] < 15 and heading(b) is None), None)
    if common:
        common['meta'] = 1
    # Cabecera a la derecha: nombre, familia, nombres comunes y la columna de protección legal, que
    # acaba en "Directiva Hábitats". Nada de eso es texto de la ficha.
    side = [b for b in blocks if heading(b) in ('GRADO DE AMENAZA Y PROTECCIÓN LEGAL', 'USOS PRINCIPALES')
            or re.match(r'(Lista Roja|RD 139/2011|Catálogos|Directiva|CITES|Convenio)', b['lines'][0])]
    bottom = max([b['y1'] for b in side] + [fam['y1']])
    for b in blocks:
        if b['x0'] >= fam['x0'] - 160 and b['y0'] < bottom + 4:
            b['meta'] = 1
    return dict(cientifico=clean(sci), sinonimos=[n.lstrip('= ').strip() for n in names if n.startswith('=')],
                familia=family, comunes=[c.strip() for c in ', '.join(common['lines']).split(',') if c.strip()]
                if common else [], fuente=dict(obra=work, pagina=page), sections={}, sec=None, sub=None,
                autores='', nombres='')


def feed(f, b):
    t = join_lines(b['lines'])
    if t.startswith('Autores:'):
        f['autores'] = t.removeprefix('Autores:').strip()
        return
    if f['sec'] == 'REFERENCIAS':  # la ficha acaba aquí; lo que siga (ecosistemas, minerales…) no es suyo
        return
    # «ESPECIES RELACIONADAS»: lo que sigue son otras especies, cada una con su nombre (línea de ≈13 pt) y
    # sus apartados. Van aparte, en `relacionadas`: no son de la especie de la ficha.
    if heading(b) == 'ESPECIES RELACIONADAS' and 'rel' not in f:
        f['rel'] = []
        return
    if 'rel' in f:
        if heading(b) == 'REFERENCIAS':
            f['sec'] = 'REFERENCIAS'
            return
        if len(b['lines']) == 1 and 12.4 <= b['lh'] <= 13.6 and RELATED.match(t):
            f['rel'].append(dict(cientifico=clean(t), sections={}, sec=None, sub=None, nombres=''))
            return
        if f['rel']:
            feed_section(f['rel'][-1], b, t)
        return
    feed_section(f, b, t)


RELATED = re.compile(r'^[A-Z][a-z]+ (?:×\s?)?[a-z][a-z-]+(?: .*)?$')


def feed_section(f, b, t):
    h = heading(b)
    if h:
        f['sec'], f['sub'] = h, None
        return
    sec = f['sec']
    if sec == 'NOMBRES VULGARES':
        f['nombres'] = glue(f['nombres'], t)
        return
    if sec not in KEEP:
        return
    key = KEEP[sec]
    parts = f['sections'].setdefault(key, [])
    if key not in PLAIN and subheading(b):
        f['sub'] = t
        parts.append([t, ''])
        return
    if not parts or (key in PLAIN and parts[-1][0] is not None):
        parts.append([None if key in PLAIN else (f['sub'] or ''), ''])
    last = parts[-1]
    # Un bloque que empieza en minúscula o con cifras sigue el párrafo anterior (salto de columna o página).
    cont = last[1] and (t[:1].islower() or re.match(r'^[\d\]\),;]', t) or last[1].rstrip().endswith('-'))
    last[1] = glue(last[1], t) if cont or not last[1] else last[1] + '\n' + t


def related(r):
    """Especie relacionada: nombre, nombres en castellano, cómo es (para distinguirla) y, si su texto
    habla de toxicidad, el aviso (con las mismas reglas que la especie de la ficha)."""
    full = finish(dict(r, familia='', comunes=[], fuente={}, autores='', sinonimos=[]))
    out = dict(cientifico=r['cientifico'], nombres=full['nombres'] if r['nombres'] else [])
    for key in ('descripcion', 'habitat'):
        if full.get(key):
            out[key] = full[key]
    if full['toxica']:
        out.update(toxica=True, peligro=full['peligro'], aviso=full['aviso'])
    return out


def finish(f):
    out = dict(cientifico=f['cientifico'], familia=f['familia'])
    if f['sinonimos']:
        out['sinonimos'] = f['sinonimos']
    names = castellano(f['nombres'])
    out['nombres'] = names or f['comunes'][:3]
    out['comunes'] = f['comunes']
    fam = f['familia'].split()[0] if f['familia'] else ''
    out['grupo'] = 'hongo' if fam in FUNGI else 'liquen' if fam in LICHENS else \
        'animal' if fam.endswith('idae') else 'planta'
    for key, parts in f['sections'].items():
        if key in PLAIN:
            out[key] = clean('\n'.join(p[1] for p in parts if p[1]))
        else:
            secs = []
            for sub, text in parts:
                text = clean(text)
                if not text:
                    continue
                if secs and secs[-1]['t'] == sub:
                    secs[-1]['x'] += '\n' + text
                else:
                    secs.append({'t': sub, 'x': text})
            if secs:
                out[key] = secs
    if 'general' in out and any(k in out for k in ('comer', 'toxico', 'medicina', 'usos')):
        del out['general']  # con apartados, el texto suelto habla de especies parecidas
    flags(out)
    rel = [r for r in map(related, f.get('rel', [])) if r.get('descripcion')]
    if rel:
        out['relacionadas'] = rel
    out['fuente'] = dict(f['fuente'], autores=f['autores'])
    return out


FOOD = ('Comestibles', 'Condimentos', 'Golosinas', 'Bebidas no alcohólicas', 'Azúcares', 'Grasas',
        'Otros usos alimentarios')
TOXIC_SUB = ('Tóxica', 'Irritantes', 'Alergógenos')
DEADLY = re.compile(r'muy (?:tóxic|venenos|peligros)|mortal|letal|\bmuerte|altamente tóxic|sumamente tóxic|'
                    r'extremadamente tóxic|venenosísim|de las más tóxicas', re.I)
TOXIC_WORD = re.compile(r'tóxic|venenos', re.I)
CONFUSE = re.compile(r'[^.]*\bconfund[^.]*\.')


# Fin de frase: punto seguido de mayúscula. No corta tras una inicial ("A. napellus", "P. broteri")
# ni ante minúscula, cifra o paréntesis ("subsp. mariana", "c. 1 cm", "(Boiss.) Hinz").
END = re.compile(r'(?<![\s(][A-ZÁÉÍÓÚ])[.!?](?=\s+[¿¡"“«(]?[A-ZÁÉÍÓÚÑ])')


def sentences(t):
    t = t.replace('\n', ' ')
    out, start = [], 0
    for m in END.finditer(t):
        out.append(t[start:m.end()])
        start = m.end()
    out.append(t[start:])
    return [x.strip() for x in out if len(x.strip()) > 3]


def texts(f):
    for k in PLAIN:
        if k in f:
            yield f[k]
    for k in ('comer', 'toxico', 'medicina', 'usos'):
        for s in f.get(k, []):
            yield s['x']


def flags(f):
    """Marcas para buscar y avisar, sacadas solo de lo que dice la ficha. Ante la duda, avisa de más:
    se marca comestible solo con un apartado de alimentación; tóxica, también si el texto lo menciona."""
    f['comestible'] = any(s['t'].startswith(FOOD) for s in f.get('comer', []))
    tox = [s['x'] for s in f.get('toxico', []) if s['t'].startswith(TOXIC_SUB)]
    every = list(texts(f))
    f['toxica'] = bool(tox) or any(TOXIC_WORD.search(t) for t in every)
    # La frase que lo dice va a la ficha: la app la cita tal cual, así se ve si habla de personas o de ganado.
    pool = [x for t in tox + [f.get('general', ''), f.get('descripcion', '')] for x in sentences(t)]
    deadly = [x for x in pool if DEADLY.search(x)]
    f['peligro'] = 2 if deadly else 1 if f['toxica'] else 0
    if f['toxica']:
        f['aviso'] = (deadly or [x for x in pool + [y for t in every for y in sentences(t)]
                                 if TOXIC_WORD.search(x)] or [x for t in tox for x in sentences(t)] or [''])[0]
    seen, conf = set(), []
    for t in every:
        for m in CONFUSE.finditer(t):
            c = m.group(0).strip()
            if c not in seen:
                seen.add(c)
                conf.append(c)
    if conf:
        f['confusiones'] = conf


def drop_headers(fichas):
    """Quita la cabecera de página ("Sonchus oleraceus L.") que el PDF a veces deja en mitad de una
    frase: un nombre científico completo entre dos palabras en minúscula."""
    names = sorted({f['cientifico'] for f in fichas}, key=len, reverse=True)
    header = re.compile(r'(?<=[a-záéíóúñ,;]) (?:' + '|'.join(map(re.escape, names)) + r') (?=[a-záéíóúñ(])')

    def walk(o, key=None):
        if isinstance(o, str):
            return o if key in ('cientifico', 'obra', 'autores') else header.sub(' ', o)
        if isinstance(o, dict):
            return {k: walk(v, k) for k, v in o.items()}
        if isinstance(o, list):
            return [walk(v, key) for v in o]
        return o

    return [walk(f) for f in fichas]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(HERE, '.cache'))
    ap.add_argument('--dump', help='escribe también un texto legible para revisar')
    args = ap.parse_args()
    fichas = []
    for name, work in WORKS:
        pdf = fetch(name, args.cache)
        got = [g for g in (finish(f) for f in parse_work(pdf, work)) if g['grupo'] != 'animal']
        print(f'{work}: {len(got)} fichas', file=sys.stderr)
        fichas += got
    fichas.sort(key=lambda f: (f['nombres'][0] if f['nombres'] else f['cientifico']).lower())
    fichas = drop_headers(fichas)
    os.makedirs(os.path.join(ROOT, 'assets', 'saber'), exist_ok=True)
    dst = os.path.join(ROOT, 'assets', 'saber', 'plantas.json')
    with open(dst, 'w', encoding='utf-8') as fh:
        json.dump({'fuente': 'Inventario Español de los Conocimientos Tradicionales relativos a la '
                             'Biodiversidad (MITECO/CSIC), fases I (2014) y II (2018). Reutilización permitida '
                             'citando la fuente.', 'especies': fichas}, fh, ensure_ascii=False, separators=(',', ':'))
    print(f'{dst}: {len(fichas)} especies, {os.path.getsize(dst) // 1024} KB', file=sys.stderr)
    if args.dump:
        with open(args.dump, 'w', encoding='utf-8') as fh:
            for f in fichas:
                fh.write(f"\n##### {f['cientifico']} — {', '.join(f['nombres'][:4])} [{f['grupo']}] "
                         f"{f['fuente']['obra']} p{f['fuente']['pagina']}\n")
                for k in PLAIN:
                    if k in f:
                        fh.write(f'-- {k}: {f[k]}\n')
                for k in ('comer', 'toxico', 'medicina', 'usos'):
                    for s in f.get(k, []):
                        fh.write(f"-- {k} / {s['t']}: {s['x']}\n")


if __name__ == '__main__':
    main()
