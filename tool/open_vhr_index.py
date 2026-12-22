#!/usr/bin/env python3
"""Índice de escenas abiertas de alta resolución cerca de los sitios del Vigía.

Recorre los tres programas de datos abiertos (CC BY 4.0, uso comercial
permitido con atribución) y guarda las escenas a menos de 25 km de algún sitio
de assets/imint/sites.json:

- Umbra Open Data (SAR de 16 cm a 1 m): bucket público
  umbra-open-data-catalog. Tiene un árbol STAC estático en
  stac/AAAA/AAAA-MM/AAAA-MM-DD/<id>/<id>.json (sin API de búsqueda), pero solo
  recoge 7561 de las ~17 800 tomas. Las tomas están en carpetas
  sar-data/tasks/<tarea>/<uuid>/<fecha>_UMBRA-NN/, sar-data/task-data/<uuid>/…
  y open-data/<uuid>/…, cada una con su _GEC.tif (GeoTIFF en teselas de 8
  bits con overviews) y su metadato: <fecha>_UMBRA-NN.stac.v2.json (Item
  STAC) o, en las antiguas, _METADATA.json (con footprintPolygonLla). Se
  listan las carpetas con la API S3 y se lee el metadato de cada toma.
- Capella Open Data (SAR en COG): bucket público capella-open-data, STAC
  estático en stac/catalog.json con seis subcatálogos (por fecha, producto,
  modo, uso, capital y el concurso IEEE); se usa
  stac/capella-open-data-by-datetime/capella-open-data-AAAA/…-AAAA-MM/
  …-AAAA-MM-DD/<producto>/<producto>.json (un Item por producto: CPHD, SLC,
  SICD, SIDD, GEC y GEO). Solo se leen los GEO (terreno corregido, COG de 16
  bits con Deflate y overviews en data/AAAA/M/D/…) y, si una toma no tiene
  GEO, el GEC.
- Satellogic EarthView (óptico de 1 m, julio–diciembre de 2022): bucket
  público satellogic-earthview con particiones Hive
  data/{json,tif,png}/zone=35N/region=ESTE_NORTE/date=AAAA-MM-DD/ y un Item
  STAC por chip (<fecha>_<hora>_<satélite>_<zona>_<región>_metadata.json).
  La región es la esquina noroeste del chip en UTM (rejilla de 384 m). Solo
  se listan las franjas de 1 km de «este» que tocan cada sitio; como los
  chips miden 384 m, solo se guardan los que tocan el recuadro del sitio.

Solo la biblioteca estándar. La red la pone GitHub Actions
(.github/workflows/open_vhr_index.yml), que publica open_vhr.json en la
release «indices».

Uso:
  python3 tool/open_vhr_index.py --out open_vhr.json
  python3 tool/open_vhr_index.py --explore   # solo enseña la estructura
"""

from __future__ import annotations

import argparse
import concurrent.futures as cf
import datetime as dt
import gzip
import json
import math
import os
import re
import struct
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

RADIUS_KM = 25.0
REGION = 'us-west-2'
UA = 'centinela-open-vhr-index/1.0 (+https://github.com/UserAsl-ctrll/centinela)'
S3NS = '{http://s3.amazonaws.com/doc/2006-03-01/}'
CC_BY = 'CC BY 4.0'
CC_BY_URL = 'https://creativecommons.org/licenses/by/4.0/'

SOURCES = {
    'umbra': {
        'name': 'Umbra Open Data',
        'provider': 'Umbra',
        'bucket': 'umbra-open-data-catalog',
        'catalog': 'https://umbra-open-data-catalog.s3.us-west-2.amazonaws.com/stac/catalog.json',
        'registry': 'https://registry.opendata.aws/umbra-open-data/',
        'license': CC_BY,
        'licenseUrl': CC_BY_URL,
        'credit': 'Contains Umbra open data, licensed under CC BY 4.0',
        'sar': True,
    },
    'capella': {
        'name': 'Capella Open Data',
        'provider': 'Capella Space',
        'bucket': 'capella-open-data',
        'catalog': 'https://capella-open-data.s3.us-west-2.amazonaws.com/stac/catalog.json',
        'registry': 'https://registry.opendata.aws/capella_opendata/',
        'license': CC_BY,
        'licenseUrl': CC_BY_URL,
        'credit': 'Contains Capella Space open data, licensed under CC BY 4.0',
        'sar': True,
    },
    'earthview': {
        'name': 'Satellogic EarthView',
        'provider': 'Satellogic',
        'bucket': 'satellogic-earthview',
        'catalog': 'https://satellogic-earthview.s3.us-west-2.amazonaws.com/index.html',
        'registry': 'https://satellogic-earthview.s3.us-west-2.amazonaws.com/index.html',
        'license': CC_BY,
        'licenseUrl': CC_BY_URL,
        'credit': 'Contains Satellogic EarthView open data, licensed under CC BY 4.0',
        'sar': False,
    },
}

EXPLORE = False
BUCKETS = {v['bucket'] for v in SOURCES.values()}


def log(*a):
    print(*a, file=sys.stderr, flush=True)


# ───────────────────────────────────────────────────────────── Red ──


def get(url: str, rng: tuple[int, int] | None = None, tries: int = 5) -> bytes:
    headers = {'User-Agent': UA}
    if rng is not None:
        headers['Range'] = f'bytes={rng[0]}-{rng[1]}'
    delay = 1.0
    for i in range(tries):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            if e.code in (403, 404):
                raise
            if i == tries - 1:
                raise
        except (urllib.error.URLError, TimeoutError, ConnectionError, OSError):
            if i == tries - 1:
                raise
        time.sleep(delay)
        delay *= 2
    raise RuntimeError('inalcanzable')


def get_json(url: str):
    return json.loads(get(url).decode('utf-8'))


def https(bucket: str, key: str) -> str:
    return f'https://{bucket}.s3.{REGION}.amazonaws.com/' + urllib.parse.quote(key, safe='/=')


def to_https(href: str, bucket: str, base: str | None = None) -> str:
    """s3://bucket/key, rutas relativas y https sin región → https con región."""
    if not href:
        return ''
    if href.startswith('s3://'):
        b, _, k = href[5:].partition('/')
        return https(b, urllib.parse.unquote(k))
    if href.startswith('http://') or href.startswith('https://'):
        m = re.match(r'https?://([a-z0-9.-]+)\.s3(?:[.-]([a-z0-9-]+))?\.amazonaws\.com/(.*)$', href)
        if m and m.group(1) in BUCKETS:
            return https(m.group(1), urllib.parse.unquote(m.group(3)))
        m = re.match(r'https?://s3(?:[.-]([a-z0-9-]+))?\.amazonaws\.com/([^/]+)/(.*)$', href)
        if m and m.group(2) in BUCKETS:
            return https(m.group(2), urllib.parse.unquote(m.group(3)))
        return href
    if base:
        return urllib.parse.urljoin(base, href)
    return href


def s3_list(bucket: str, prefix: str, delimiter: str | None = None, limit: int | None = None):
    """ListObjectsV2 sin firma: tuplas ('key', clave, tamaño) o ('prefix', prefijo)."""
    token = None
    n = 0
    pages = 0
    while True:
        q = {'list-type': '2', 'prefix': prefix}
        if delimiter:
            q['delimiter'] = delimiter
        if token:
            q['continuation-token'] = token
        url = f'https://{bucket}.s3.{REGION}.amazonaws.com/?' + urllib.parse.urlencode(q)
        root = None
        for attempt in range(4):
            body = get(url)
            try:
                root = ET.fromstring(body)
            except ET.ParseError:
                root = None
            # Una página buena es un ListBucketResult con su IsTruncated.
            if root is not None and root.tag == f'{S3NS}ListBucketResult' and root.find(f'{S3NS}IsTruncated') is not None:
                break
            log(f'  S3: página rara en {bucket}/{prefix} (intento {attempt + 1}): {body[:200]!r}')
            time.sleep(2 * (attempt + 1))
            root = None
        if root is None:
            raise RuntimeError(f'listado de {bucket}/{prefix} ilegible')
        pages += 1
        for c in root.findall(f'{S3NS}Contents'):
            yield ('key', c.findtext(f'{S3NS}Key'), int(c.findtext(f'{S3NS}Size') or 0))
            n += 1
        for p in root.findall(f'{S3NS}CommonPrefixes'):
            yield ('prefix', p.findtext(f'{S3NS}Prefix'), 0)
            n += 1
        if limit is not None and n >= limit:
            return
        if (root.findtext(f'{S3NS}IsTruncated') or '').lower() != 'true':
            if pages > 5:
                log(f'  S3: {bucket}/{prefix}: {pages} páginas, {n} entradas')
            return
        token = root.findtext(f'{S3NS}NextContinuationToken')
        if not token:
            raise RuntimeError(f'listado de {bucket}/{prefix} truncado sin token')


def pmap(fn, items, workers=32):
    out = []
    with cf.ThreadPoolExecutor(max_workers=workers) as ex:
        futs = {ex.submit(fn, it): it for it in items}
        for f in cf.as_completed(futs):
            try:
                out.append((futs[f], f.result(), None))
            except Exception as e:  # noqa: BLE001
                out.append((futs[f], None, e))
    return out


# ──────────────────────────────────────────────────────── Geometría ──

A = 6378137.0
F = 1 / 298.257223563
E2 = F * (2 - F)
EP2 = E2 / (1 - E2)
K0 = 0.9996


def utm_zone(lon: float) -> int:
    return max(1, min(60, int(math.floor((lon + 180) / 6)) + 1))


def utm_forward(lat: float, lon: float, zone: int, south: bool = False) -> tuple[float, float]:
    phi = math.radians(lat)
    lam = math.radians(lon)
    lam0 = math.radians((zone - 1) * 6 - 180 + 3)
    n = A / math.sqrt(1 - E2 * math.sin(phi) ** 2)
    t = math.tan(phi) ** 2
    c = EP2 * math.cos(phi) ** 2
    a = math.cos(phi) * (lam - lam0)
    e4, e6 = E2 * E2, E2 * E2 * E2
    m = A * (
        (1 - E2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi
        - (3 * E2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * math.sin(2 * phi)
        + (15 * e4 / 256 + 45 * e6 / 1024) * math.sin(4 * phi)
        - (35 * e6 / 3072) * math.sin(6 * phi)
    )
    x = K0 * n * (a + (1 - t + c) * a**3 / 6 + (5 - 18 * t + t * t + 72 * c - 58 * EP2) * a**5 / 120) + 500000
    y = K0 * (
        m
        + n
        * math.tan(phi)
        * (a * a / 2 + (5 - t + 9 * c + 4 * c * c) * a**4 / 24 + (61 - 58 * t + t * t + 600 * c - 330 * EP2) * a**6 / 720)
    )
    if south:
        y += 10000000
    return x, y


def utm_inverse(x: float, y: float, zone: int, south: bool = False) -> tuple[float, float]:
    x -= 500000
    if south:
        y -= 10000000
    e4, e6 = E2 * E2, E2 * E2 * E2
    m = y / K0
    mu = m / (A * (1 - E2 / 4 - 3 * e4 / 64 - 5 * e6 / 256))
    e1 = (1 - math.sqrt(1 - E2)) / (1 + math.sqrt(1 - E2))
    p1 = (
        mu
        + (3 * e1 / 2 - 27 * e1**3 / 32) * math.sin(2 * mu)
        + (21 * e1**2 / 16 - 55 * e1**4 / 32) * math.sin(4 * mu)
        + (151 * e1**3 / 96) * math.sin(6 * mu)
        + (1097 * e1**4 / 512) * math.sin(8 * mu)
    )
    n1 = A / math.sqrt(1 - E2 * math.sin(p1) ** 2)
    t1 = math.tan(p1) ** 2
    c1 = EP2 * math.cos(p1) ** 2
    r1 = A * (1 - E2) / (1 - E2 * math.sin(p1) ** 2) ** 1.5
    d = x / (n1 * K0)
    lat = p1 - (n1 * math.tan(p1) / r1) * (
        d * d / 2
        - (5 + 3 * t1 + 10 * c1 - 4 * c1 * c1 - 9 * EP2) * d**4 / 24
        + (61 + 90 * t1 + 298 * c1 + 45 * t1 * t1 - 252 * EP2 - 3 * c1 * c1) * d**6 / 720
    )
    lon = (d - (1 + 2 * t1 + c1) * d**3 / 6 + (5 - 2 * c1 + 28 * t1 - 3 * c1 * c1 + 8 * EP2 + 24 * t1 * t1) * d**5 / 120) / math.cos(p1)
    return math.degrees(lat), (zone - 1) * 6 - 180 + 3 + math.degrees(lon)


def local_xy(lat0, lon0, lat, lon):
    return ((lon - lon0) * 111.320 * math.cos(math.radians(lat0)), (lat - lat0) * 110.574)


def point_in_ring(x, y, ring):
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, yi = ring[i]
        xj, yj = ring[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / ((yj - yi) or 1e-12) + xi:
            inside = not inside
        j = i
    return inside


def seg_dist(px, py, ax, ay, bx, by):
    dx, dy = bx - ax, by - ay
    L = dx * dx + dy * dy
    t = 0.0 if L == 0 else max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / L))
    qx, qy = ax + t * dx, ay + t * dy
    return math.hypot(px - qx, py - qy)


def dist_km(site, ring_latlon):
    """Distancia (km) del centro del sitio al polígono (0 si cae dentro)."""
    lat0, lon0 = site['lat'], site['lon']
    ring = [local_xy(lat0, lon0, la, lo) for la, lo in ring_latlon]
    if len(ring) >= 3 and point_in_ring(0.0, 0.0, ring):
        return 0.0
    best = float('inf')
    for i in range(len(ring)):
        ax, ay = ring[i]
        bx, by = ring[(i + 1) % len(ring)]
        best = min(best, seg_dist(0.0, 0.0, ax, ay, bx, by))
    return best


def site_box(site):
    h = float(site.get('halfKm', 2.5))
    dlat = h / 111.32
    c = max(0.05, math.cos(math.radians(site['lat'])))
    dlon = h / (111.32 * c)
    return (site['lat'] - dlat, site['lon'] - dlon, site['lat'] + dlat, site['lon'] + dlon)


def ring_bbox(ring):
    lats = [p[0] for p in ring]
    lons = [p[1] for p in ring]
    return [min(lons), min(lats), max(lons), max(lats)]


def touches_box(ring, box):
    s, w, n, e = box
    b = ring_bbox(ring)
    return not (b[0] > e or b[2] < w or b[1] > n or b[3] < s)


def ring_of(geom, bbox=None):
    """Anillo exterior en pares (lat, lon) de un GeoJSON (Polygon o MultiPolygon)."""
    if isinstance(geom, dict):
        t = geom.get('type')
        c = geom.get('coordinates')
        try:
            if t == 'Polygon':
                return [(float(p[1]), float(p[0])) for p in c[0]]
            if t == 'MultiPolygon':
                big = max(c, key=lambda poly: len(poly[0]))
                return [(float(p[1]), float(p[0])) for p in big[0]]
            if t == 'Point':
                return [(float(c[1]), float(c[0]))]
        except (TypeError, IndexError, ValueError):
            pass
    if bbox and len(bbox) >= 4:
        w, s, e, n = bbox[0], bbox[1], bbox[-2], bbox[-1]
        return [(s, w), (s, e), (n, e), (n, w), (s, w)]
    return None


def near_sites(sites, ring, radius=RADIUS_KM):
    out = []
    for s in sites:
        # Descarte rápido por grados.
        if abs(ring[0][0] - s['lat']) > 3 or abs(((ring[0][1] - s['lon'] + 180) % 360) - 180) > 6:
            continue
        d = dist_km(s, ring)
        if d <= radius:
            out.append({'id': s['id'], 'km': round(d, 2), 'side': s.get('side', ''), 'inBox': touches_box(ring, site_box(s))})
    out.sort(key=lambda x: x['km'])
    return out


def fp_of(ring, max_points=64):
    pts = ring[:-1] if len(ring) > 1 and ring[0] == ring[-1] else ring
    if len(pts) > max_points:
        step = math.ceil(len(pts) / max_points)
        pts = pts[::step]
    return [[r6(a), r6(b)] for a, b in pts]


def r6(v):
    return round(float(v), 6)


def iso(v):
    if not v:
        return None
    try:
        t = dt.datetime.fromisoformat(str(v).replace('Z', '+00:00'))
    except ValueError:
        return None
    if t.tzinfo is None:
        t = t.replace(tzinfo=dt.timezone.utc)
    return t.astimezone(dt.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')


def num(v):
    if isinstance(v, (int, float)) and not isinstance(v, bool):
        return float(v)
    if isinstance(v, list) and v and isinstance(v[0], (int, float)):
        return float(v[0])
    try:
        return float(v)
    except (TypeError, ValueError):
        return None


# ─────────────────────────────────────────────────────── TIFF (sonda) ──


TIFF_TAGS = {
    254: 'NewSubfileType', 256: 'ImageWidth', 257: 'ImageLength', 258: 'BitsPerSample', 259: 'Compression',
    262: 'Photometric', 273: 'StripOffsets', 277: 'SamplesPerPixel', 278: 'RowsPerStrip', 284: 'PlanarConfig',
    317: 'Predictor', 322: 'TileWidth', 323: 'TileLength', 339: 'SampleFormat', 33550: 'PixelScale',
    33922: 'Tiepoint', 34264: 'Transformation', 34735: 'GeoKeys', 42113: 'GDAL_NODATA', 42112: 'GDAL_METADATA',
}


def tiff_probe(url: str) -> dict:
    """Lee la cabecera de un GeoTIFF por rangos y resume sus IFD."""
    head = get(url, (0, 262143))
    bo = '<' if head[:2] == b'II' else '>'
    magic = struct.unpack(bo + 'H', head[2:4])[0]
    big = magic == 43
    off = struct.unpack(bo + 'Q', head[8:16])[0] if big else struct.unpack(bo + 'I', head[4:8])[0]
    sizes = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8, 16: 8, 17: 8, 18: 8}
    fmts = {1: 'B', 2: 'c', 3: 'H', 4: 'I', 5: 'II', 6: 'b', 7: 'B', 8: 'h', 9: 'i', 10: 'ii', 11: 'f', 12: 'd', 16: 'Q', 17: 'q', 18: 'Q'}
    buf = head

    def ensure(o, n):
        nonlocal buf
        if o + n > len(buf):
            more = get(url, (len(buf), o + n + 65536))
            buf = buf + more

    ifds = []
    guard = 0
    while off and guard < 30:
        guard += 1
        ensure(off, 8)
        if big:
            n = struct.unpack(bo + 'Q', buf[off:off + 8])[0]
            ent, esz, p = off + 8, 20, 8
        else:
            n = struct.unpack(bo + 'H', buf[off:off + 2])[0]
            ent, esz, p = off + 2, 12, 4
        ensure(ent, n * esz + p)
        tags = {}
        for i in range(n):
            e = ent + i * esz
            tag, typ = struct.unpack(bo + 'HH', buf[e:e + 4])
            cnt = struct.unpack(bo + ('Q' if big else 'I'), buf[e + 4:e + 4 + (8 if big else 4)])[0]
            vpos = e + (12 if big else 8)
            sz = sizes.get(typ, 1) * cnt
            if sz > p:
                vo = struct.unpack(bo + ('Q' if big else 'I'), buf[vpos:vpos + p])[0]
                if tag in TIFF_TAGS and tag not in (273,) and sz < 1 << 20:
                    ensure(vo, sz)
                    vpos = vo
                else:
                    tags[TIFF_TAGS.get(tag, str(tag))] = f'<{cnt} valores en {vo}>'
                    continue
            if tag not in TIFF_TAGS:
                continue
            if typ == 2:
                tags[TIFF_TAGS[tag]] = buf[vpos:vpos + cnt].decode('latin-1').rstrip('\x00')[:300]
            else:
                f = fmts.get(typ, 'B')
                vals = struct.unpack(bo + f * cnt, buf[vpos:vpos + sizes.get(typ, 1) * cnt])
                tags[TIFF_TAGS[tag]] = list(vals[:40])
        ifds.append(tags)
        ensure(ent + n * esz, p)
        off = struct.unpack(bo + ('Q' if big else 'I'), buf[ent + n * esz:ent + n * esz + p])[0]
    return {'bigtiff': big, 'byteorder': bo, 'ifds': ifds}


# ────────────────────────────────────────────────────────────── Umbra ──


UMBRA_ROOTS = ('sar-data/', 'open-data/')


def umbra_collects(limit=None):
    """Las tomas del bucket: cada carpeta con un _GEC.tif y su metadato
    (.stac.v2.json o, en las antiguas, _METADATA.json). El árbol stac/ solo
    tiene una parte (7561 de unas 17 800), así que se recorren las carpetas."""
    src = SOURCES['umbra']
    folders = {}
    for root in UMBRA_ROOTS:
        for kind, key, size in s3_list(src['bucket'], root):
            if kind != 'key':
                continue
            folder, _, name = key.rpartition('/')
            f = folders.setdefault(folder, {})
            if name.endswith('_GEC.tif'):
                f['gec'] = key
                f['size'] = size
            elif name.endswith('.stac.v2.json'):
                f['stac'] = key
            elif name.endswith('_METADATA.json'):
                f['meta'] = key
            elif name.endswith('_SICD.nitf'):
                f['sicd'] = key
    # La misma toma reprocesada sale en tasks/<nombre>/<tarea>/ y en
    # task-data/<tarea>/ con la hora de la carpeta cambiada en uno o dos
    # segundos: se queda una por tarea, satélite y hora (±10 s), mejor la que
    # trae .stac.v2.json.
    groups = {}
    for folder, f in sorted(folders.items()):
        if 'gec' not in f or ('stac' not in f and 'meta' not in f):
            continue
        parts = folder.split('/')
        m = re.match(r'(\d{4}-\d{2}-\d{2}-\d{2}-\d{2}-\d{2})_(UMBRA-\d+)', parts[-1])
        if not m or len(parts) < 2:
            groups.setdefault((folder,), []).append((0.0, f))
            continue
        t = dt.datetime.strptime(m.group(1), '%Y-%m-%d-%H-%M-%S').replace(tzinfo=dt.timezone.utc).timestamp()
        groups.setdefault((parts[-2], m.group(2)), []).append((t, f))
    out = []
    dupes = 0
    for items in groups.values():
        items.sort(key=lambda x: x[0])
        kept = []
        for t, f in items:
            if kept and t - kept[-1][0] <= 10:
                dupes += 1
                if 'stac' in f and 'stac' not in kept[-1][1]:
                    kept[-1] = (t, f)
                continue
            kept.append((t, f))
        out += [f for _, f in kept]
    out.sort(key=lambda f: f['gec'])
    if limit:
        out = out[:limit]
    log(f'Umbra: {len(folders)} carpetas, {len(out)} tomas con GEC y metadatos ({dupes} repetidas)')
    return out


def umbra_ring_from_meta(meta):
    """Contorno, fecha, resolución y sensor de un _METADATA.json antiguo."""
    collects = meta.get('collects') or []
    c = collects[0] if collects else {}
    ring = ring_of(c.get('footprintPolygonLla'))
    at = iso(c.get('startAtUTC'))
    gsd = None
    gec = ((meta.get('derivedProducts') or {}).get('GEC') or [{}])[0]
    gr = gec.get('groundResolution') or c.get('maxGroundResolution') or {}
    vals = [num(gr.get('azimuthMeters')), num(gr.get('rangeMeters'))]
    vals = [v for v in vals if v]
    if vals:
        gsd = max(vals)
    platform = str(meta.get('umbraSatelliteName') or 'Umbra')
    mode = str(meta.get('imagingMode') or '')
    pols = c.get('polarizations') or []
    return ring, at, gsd, platform, mode, pols


def umbra_scene(f, doc, sites):
    src = SOURCES['umbra']
    b = src['bucket']
    if 'stac' in f:
        props = doc.get('properties') or {}
        ring = ring_of(doc.get('geometry'), doc.get('bbox'))
        at = iso(props.get('datetime') or props.get('start_datetime'))
        rr = num(props.get('sar:resolution_range'))
        ra = num(props.get('sar:resolution_azimuth'))
        gsd = num(props.get('gsd')) or max([v for v in (rr, ra) if v] or [0]) or None
        platform = str(props.get('platform') or 'Umbra')
        mode = str(props.get('sar:instrument_mode') or '')
        pols = props.get('sar:polarizations') or []
        sid = str(doc.get('id') or f['gec'])
        item = https(b, f['stac'])
    else:
        ring, at, gsd, platform, mode, pols = umbra_ring_from_meta(doc)
        sid = str(((doc.get('collects') or [{}])[0]).get('id') or f['gec'])
        item = https(b, f['meta'])
    if not ring or not at:
        return None
    near = near_sites(sites, ring)
    if not near:
        return None
    return {
        'id': 'umbra:' + sid,
        'source': 'umbra',
        'provider': src['provider'],
        'sensor': ' '.join(x for x in [platform.upper().replace('_', '-'), mode.upper(), '/'.join(map(str, pols))] if x),
        'sar': True,
        'at': at,
        'gsd': round(gsd, 3) if gsd else None,
        'bbox': [r6(v) for v in ring_bbox(ring)],
        'fp': fp_of(ring),
        'asset': https(b, f['gec']),
        'sicd': https(b, f['sicd']) if 'sicd' in f else None,
        'item': item,
        'license': src['license'],
        'credit': src['credit'],
        'sites': near,
    }


def crawl_umbra(sites, limit=None, samples=None):
    t0 = time.time()
    src = SOURCES['umbra']
    collects = umbra_collects(limit)
    log(f'Umbra: listado en {time.time() - t0:.0f} s')

    def one(f):
        doc = get_json(https(src['bucket'], f.get('stac') or f['meta']))
        return umbra_scene(f, doc, sites), doc

    out, errors = [], 0
    for f, res, err in pmap(one, collects, workers=48):
        if err:
            errors += 1
            if errors <= 5:
                log(f'  Umbra: error en {f.get("stac") or f.get("meta")}: {err}')
            continue
        scene, raw = res
        if samples is not None and 'umbra' not in samples:
            samples['umbra'] = {'key': f.get('stac') or f.get('meta'), 'item': raw}
        if scene:
            out.append(scene)
    log(f'Umbra: {len(out)} escenas cerca de los sitios, {errors} errores ({time.time() - t0:.0f} s)')
    return out, {'scanned': len(collects), 'errors': errors}


def explore_umbra():
    src = SOURCES['umbra']
    log('── Umbra: stac/catalog.json (hijos)')
    try:
        log([l.get('href') for l in get_json(src['catalog']).get('links', [])])
    except Exception as e:  # noqa: BLE001
        log('   error', e)
    for p in ('', 'sar-data/', 'sar-data/tasks/MIL/'):
        log(f'── Umbra: {p or "raíz"}')
        for i, k in enumerate(s3_list(src['bucket'], p, '/')):
            if i < 30:
                log('  ', k)


# ──────────────────────────────────────────────────────────── Capella ──

CAPELLA_PREFIX = 'stac/capella-open-data-by-datetime/'


def capella_items(limit=None):
    src = SOURCES['capella']
    geo, gec = {}, {}
    n = 0
    keys = set()
    for _ in range(2):
        before = len(keys)
        keys |= {k for kind, k, _ in s3_list(src['bucket'], CAPELLA_PREFIX) if kind == 'key'}
        log(f'Capella: listado con {len(keys)} claves (+{len(keys) - before})')
    for key in sorted(keys):
        if not key.endswith('.json') or key.endswith('catalog.json') or key.endswith('collection.json'):
            continue
        n += 1
        name = key.rsplit('/', 1)[-1][:-5]
        m = re.match(r'(CAPELLA_[A-Z0-9]+_[A-Z]+)_(GEO|GEC)_([A-Z]+)_(\d{14})_(\d{14})', name)
        if not m:
            continue
        collect = m.group(1) + '_' + m.group(3) + '_' + m.group(4)
        (geo if m.group(2) == 'GEO' else gec)[collect] = key
        if limit and len(geo) + len(gec) >= limit:
            break
    keys = dict(gec)
    keys.update(geo)  # GEO manda sobre GEC
    log(f'Capella: {n} productos en el STAC; {len(geo)} GEO y {len(gec)} GEC; {len(keys)} tomas')
    return list(keys.values())


def capella_scene(item, item_url, sites):
    src = SOURCES['capella']
    props = item.get('properties') or {}
    ring = ring_of(item.get('geometry'), item.get('bbox'))
    if not ring:
        return None
    near = near_sites(sites, ring)
    if not near:
        return None
    assets = item.get('assets') or {}
    main, thumb, preview = '', '', ''
    for name, a in assets.items():
        href = to_https(a.get('href', ''), src['bucket'], item_url)
        roles = a.get('roles') or []
        low = name.lower()
        if 'thumbnail' in roles or 'thumb' in low:
            thumb = href
        elif 'preview' in low or 'overview' in roles:
            preview = href
        elif ('data' in roles or low in ('hh', 'vv', 'hv', 'vh')) and href.lower().endswith('.tif'):
            main = main or href
    if not main:
        for name, a in assets.items():
            href = to_https(a.get('href', ''), src['bucket'], item_url)
            if href.lower().endswith('.tif') and 'preview' not in href.lower():
                main = href
                break
    rr = num(props.get('sar:resolution_range'))
    ra = num(props.get('sar:resolution_azimuth'))
    ps = num(props.get('sar:pixel_spacing_range'))
    gsd = num(props.get('gsd')) or max([v for v in (rr, ra) if v] or [0]) or ps
    platform = str(props.get('platform') or props.get('constellation') or 'Capella')
    mode = str(props.get('sar:instrument_mode') or '')
    pols = props.get('sar:polarizations') or []
    product = str(props.get('sar:product_type') or '')
    at = iso(props.get('datetime') or props.get('start_datetime'))
    if not at:
        return None
    return {
        'id': 'capella:' + str(item.get('id')),
        'source': 'capella',
        'provider': src['provider'],
        'sensor': ' '.join(x for x in [platform.upper(), mode.upper(), product.upper(), '/'.join(map(str, pols))] if x),
        'sar': True,
        'at': at,
        'gsd': round(gsd, 3) if gsd else None,
        'bbox': [r6(v) for v in ring_bbox(ring)],
        'fp': fp_of(ring),
        'asset': main,
        'preview': preview or None,
        'thumb': thumb or None,
        'item': item_url,
        'license': src['license'],
        'credit': src['credit'],
        'sites': near,
    }


def crawl_capella(sites, limit=None, samples=None):
    t0 = time.time()
    src = SOURCES['capella']
    keys = capella_items(limit)

    def one(key):
        url = https(src['bucket'], key)
        item = get_json(url)
        return capella_scene(item, url, sites), item

    out, errors = [], 0
    for key, res, err in pmap(one, keys):
        if err:
            errors += 1
            if errors <= 5:
                log(f'  Capella: error en {key}: {err}')
            continue
        scene, raw = res
        if samples is not None and 'capella' not in samples:
            samples['capella'] = {'key': key, 'item': raw}
        if scene:
            out.append(scene)
    log(f'Capella: {len(out)} escenas cerca de los sitios, {errors} errores ({time.time() - t0:.0f} s)')
    return out, {'scanned': len(keys), 'errors': errors}


def explore_capella():
    src = SOURCES['capella']
    n, years, last = 0, {}, []
    for kind, key, size in s3_list(src['bucket'], CAPELLA_PREFIX):
        if kind != 'key':
            continue
        n += 1
        m = re.search(r'capella-open-data-(\d{4})/', key)
        y = m.group(1) if m else '?'
        years[y] = years.get(y, 0) + 1
        last = (last + [key])[-3:]
    log(f'── Capella: {n} claves en {CAPELLA_PREFIX}; por año {years}; últimas {last}')


# ────────────────────────────────────────────────────────── EarthView ──

EV_GRID = 384


def ev_zone_tag(zone: int, south: bool) -> str:
    return f'{zone:02d}{"S" if south else "N"}'


def earthview_partitions(site, margin_km=0.5):
    """Zonas UTM y franjas de este (prefijos de 3 cifras = 1 km) que tocan el
    recuadro del sitio más un margen."""
    s, w, n, e = site_box(site)
    south = site['lat'] < 0
    z = utm_zone(site['lon'])
    zones = {z}
    # Cerca del borde de la zona, los chips pueden estar en la vecina.
    lon0 = (z - 1) * 6 - 180
    if site['lon'] - lon0 < 0.6:
        zones.add(z - 1)
    if lon0 + 6 - site['lon'] < 0.6:
        zones.add(z + 1)
    out = []
    for zz in sorted(zones):
        pts = [utm_forward(la, lo, zz, south) for la in (s, n) for lo in (w, e)]
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        x0 = min(xs) - margin_km * 1000 - EV_GRID
        x1 = max(xs) + margin_km * 1000
        y0 = min(ys) - margin_km * 1000 - EV_GRID
        y1 = max(ys) + margin_km * 1000
        prefixes = sorted({str(int(x))[:3] for x in range(int(x0), int(x1) + 1000, 1000) if 100000 <= x < 1000000})
        out.append((zz, south, prefixes, (x0, y0, x1, y1)))
    return out


EV_KEY = re.compile(
    r'^data/json/zone=(\d{2})([NS])/region=(\d+)_(\d+)/date=(\d{4}-\d{2}-\d{2})/(.+)_metadata\.json$'
)


def ev_chip_ring(zone, south, ex, ny, meta=None):
    """Contorno del chip (lat, lon). Con metadatos (un Item STAC), su
    geometría o su proj:transform; sin ellos, la región es la esquina
    noroeste del chip en UTM (así lo dice proj:transform) y mide 384 m."""
    size = EV_GRID
    props = (meta or {}).get('properties') or {}
    if meta:
        ring = ring_of(meta.get('geometry'), meta.get('bbox'))
        if ring and len(ring) >= 4:
            return ring if ring[0] == ring[-1] else ring + [ring[0]]
        tr = props.get('proj:transform')
        shape = props.get('proj:shape') or [size, size]
        try:
            if isinstance(tr, list) and len(tr) >= 6:
                a_, b_, c_, d_, e_, f_ = [float(v) for v in tr[:6]]
                h, w = int(shape[0]), int(shape[-1])
                corners = [(c_, f_), (c_ + a_ * w, f_ + d_ * w), (c_ + a_ * w + b_ * h, f_ + d_ * w + e_ * h), (c_ + b_ * h, f_ + e_ * h)]
                ring = [utm_inverse(x, y, zone, south) for x, y in corners]
                return ring + [ring[0]]
        except (TypeError, ValueError, IndexError):
            pass
    corners = [(ex, ny), (ex + size, ny), (ex + size, ny - size), (ex, ny - size)]
    ring = [utm_inverse(x, y, zone, south) for x, y in corners]
    return ring + [ring[0]]


def crawl_earthview(sites, samples=None, max_meta=20000):
    t0 = time.time()
    src = SOURCES['earthview']
    jobs = set()
    want = {}
    for s in sites:
        for zone, south, prefixes, rect in earthview_partitions(s):
            for p in prefixes:
                jobs.add((zone, south, p))
            want.setdefault((zone, south), []).append((s, rect))
    log(f'EarthView: {len(jobs)} franjas de 1 km que listar')

    def list_strip(job):
        zone, south, p = job
        prefix = f'data/json/zone={ev_zone_tag(zone, south)}/region={p}'
        return [k for kind, k, _ in s3_list(src['bucket'], prefix) if kind == 'key']

    chips = {}
    listed, errors = 0, 0
    for job, keys, err in pmap(list_strip, sorted(jobs), workers=24):
        if err:
            errors += 1
            if errors <= 5:
                log(f'  EarthView: error al listar {job}: {err}')
            continue
        listed += len(keys)
        zone, south, _ = job
        for k in keys:
            m = EV_KEY.match(k)
            if not m:
                continue
            ex, ny = int(m.group(3)), int(m.group(4))
            for s, (x0, y0, x1, y1) in want.get((zone, south), []):
                if x0 <= ex <= x1 and y0 <= ny - EV_GRID <= y1:
                    chips[k] = (zone, south, ex, ny, m.group(5), m.group(6))
                    break
    log(f'EarthView: {listed} chips listados, {len(chips)} cerca de algún sitio ({time.time() - t0:.0f} s)')
    if len(chips) > max_meta:
        log(f'EarthView: demasiados chips ({len(chips)}); se leen los {max_meta} primeros')
    keys = sorted(chips)[:max_meta]

    def one(key):
        return get_json(https(src['bucket'], key))

    out = []
    for key, meta, err in pmap(one, keys, workers=32):
        zone, south, ex, ny, date, stem = chips[key]
        if err:
            errors += 1
            meta = None
        if samples is not None and meta and 'earthview' not in samples:
            samples['earthview'] = {'key': key, 'item': meta}
        ring = ev_chip_ring(zone, south, ex, ny, meta)
        near = [n for n in near_sites(sites, ring) if n['inBox']]
        if not near:
            continue
        zt = ev_zone_tag(zone, south)
        base = f'data/tif/zone={zt}/region={ex}_{ny}/date={date}/{stem}'
        png = f'data/png/zone={zt}/region={ex}_{ny}/date={date}/{stem}'
        at = None
        gsd = None
        platform = ''
        if meta:
            props = meta.get('properties') or {}
            at = iso(props.get('datetime'))
            gsd = num(props.get('gsd'))
            platform = str(props.get('platform') or '')
        if not at:
            m = re.match(r'(\d{8})_(\d{6})', stem)
            if m:
                at = dt.datetime.strptime(m.group(1) + m.group(2), '%Y%m%d%H%M%S').strftime('%Y-%m-%dT%H:%M:%SZ')
            else:
                at = date + 'T00:00:00Z'
        if not platform:
            m = re.match(r'\d{8}_\d{6}_([A-Z0-9]+)_', stem)
            platform = m.group(1) if m else 'Satellogic'
        out.append({
            'id': 'earthview:' + stem,
            'source': 'earthview',
            'provider': src['provider'],
            'sensor': f'{platform} RGB',
            'sar': False,
            'at': at,
            'gsd': round(gsd, 3) if gsd else 1.0,
            'bbox': [r6(v) for v in ring_bbox(ring)],
            'fp': fp_of(ring),
            'asset': https(src['bucket'], base + '_VISUAL.tif'),
            'thumb': https(src['bucket'], png + '_preview.png'),
            'item': https(src['bucket'], key),
            'license': src['license'],
            'credit': src['credit'],
            'epsg': (32700 if south else 32600) + zone,
            'sites': near,
        })
    log(f'EarthView: {len(out)} chips que tocan el recuadro de algún sitio, {errors} errores ({time.time() - t0:.0f} s)')
    return out, {'scanned': listed, 'near': len(chips), 'errors': errors}


def explore_earthview(sites):
    src = SOURCES['earthview']
    log('── EarthView: raíz y data/')
    for k in s3_list(src['bucket'], '', '/'):
        log('  ', k)
    for k in s3_list(src['bucket'], 'data/', '/'):
        log('  ', k)
    s = next((x for x in sites if x.get('side') == 'russia'), sites[0])
    for zone, south, prefixes, rect in earthview_partitions(s):
        log(f'── EarthView: {s["id"]} zona {zone} franjas {prefixes[:5]}… rect {rect}')
        for p in prefixes[:2]:
            pre = f'data/json/zone={ev_zone_tag(zone, south)}/region={p}'
            for i, k in enumerate(s3_list(src['bucket'], pre, limit=5)):
                if i < 5:
                    log('  ', k)
    for zt in ('35N', '36N', '37N', '34N'):
        log(f'── EarthView: primeras regiones de la zona {zt}')
        for i, k in enumerate(s3_list(src['bucket'], f'data/json/zone={zt}/', limit=3)):
            if i < 3:
                log('  ', k)
                if k[0] == 'key':
                    log(json.dumps(get_json(https(src['bucket'], k[1])), indent=1)[:4000])
                    tif = k[1].replace('data/json/', 'data/tif/').replace('_metadata.json', '_VISUAL.tif')
                    try:
                        log(json.dumps(tiff_probe(https(src['bucket'], tif)), indent=1)[:4000])
                    except Exception as e:  # noqa: BLE001
                        log('   sonda TIFF:', e)
                    break


# ─────────────────────────────────────────────────────────── Principal ──


def load_sites(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def probe_assets(scenes):
    """Resume la cabecera TIFF del primer asset de cada fuente (para el log)."""
    seen = set()
    for sc in scenes:
        if sc['source'] in seen or not sc.get('asset'):
            continue
        seen.add(sc['source'])
        try:
            p = tiff_probe(sc['asset'])
            log(f'── Cabecera TIFF de {sc["source"]}: {sc["asset"]}')
            log(json.dumps(p, indent=1)[:6000])
        except Exception as e:  # noqa: BLE001
            log(f'── Sonda TIFF de {sc["source"]} falló: {e}')


def main():
    global EXPLORE
    ap = argparse.ArgumentParser()
    ap.add_argument('--sites', default=os.path.join(os.path.dirname(__file__), '..', 'assets', 'imint', 'sites.json'))
    ap.add_argument('--out', default='open_vhr.json')
    ap.add_argument('--explore', action='store_true')
    ap.add_argument('--only', choices=sorted(SOURCES), action='append')
    ap.add_argument('--limit', type=int, default=None, help='tope de escenas por fuente (pruebas)')
    ap.add_argument('--samples', default=None, help='guardar un ejemplo crudo de cada fuente')
    args = ap.parse_args()
    sites = load_sites(args.sites)
    log(f'{len(sites)} sitios')
    if args.explore:
        EXPLORE = True
        for fn in (explore_umbra, explore_capella, lambda: explore_earthview(sites)):
            try:
                fn()
            except Exception as e:  # noqa: BLE001
                log('   error de exploración:', repr(e))
        return 0

    only = set(args.only or SOURCES)
    samples = {}
    scenes, stats = [], {}
    for name, fn in (
        ('umbra', lambda: crawl_umbra(sites, args.limit, samples)),
        ('capella', lambda: crawl_capella(sites, args.limit, samples)),
        ('earthview', lambda: crawl_earthview(sites, samples)),
    ):
        if name not in only:
            continue
        try:
            got, st = fn()
        except Exception as e:  # noqa: BLE001
            log(f'{name}: fallo del rastreo: {e!r}')
            got, st = [], {'failed': repr(e)}
        scenes += got
        stats[name] = st
    # Sin duplicados (mismo id) y de la más nueva a la más antigua.
    uniq = {}
    for sc in scenes:
        uniq[sc['id']] = {k: v for k, v in sc.items() if v is not None}
    scenes = sorted(uniq.values(), key=lambda s: (s['at'], s['id']), reverse=True)

    per_site = {}
    for sc in scenes:
        for n in sc['sites']:
            d = per_site.setdefault(n['id'], {'umbra': 0, 'capella': 0, 'earthview': 0, 'inBox': 0})
            d[sc['source']] += 1
            if n.get('inBox'):
                d['inBox'] += 1

    doc = {
        'version': 1,
        'generated': dt.datetime.now(dt.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'radiusKm': RADIUS_KM,
        'sources': {k: {kk: vv for kk, vv in v.items() if kk != 'bucket'} | {'stats': stats.get(k, {})} for k, v in SOURCES.items()},
        'scenes': scenes,
    }
    raw = json.dumps(doc, ensure_ascii=False, separators=(',', ':')).encode('utf-8')
    with open(args.out, 'wb') as f:
        f.write(raw)
    # La misma copia comprimida (la app baja esta: ocupa unas 10 veces menos).
    with open(args.out + '.gz', 'wb') as f:
        f.write(gzip.compress(raw, 9, mtime=0))
    log(f'{len(scenes)} escenas en {args.out} ({len(raw) / 1024:.0f} KB; '
        f'{os.path.getsize(args.out + ".gz") / 1024:.0f} KB comprimido)')
    for sid, d in sorted(per_site.items()):
        log(f'  {sid}: {d}')
    if args.samples:
        with open(args.samples, 'w', encoding='utf-8') as f:
            json.dump(samples, f, ensure_ascii=False, indent=1)
    for k, v in samples.items():
        log(f'── Ejemplo crudo de {k}: {v["key"]}')
        log(json.dumps(v['item'], indent=1)[:6000])
    probe_assets(scenes)
    return 0


if __name__ == '__main__':
    sys.exit(main())
