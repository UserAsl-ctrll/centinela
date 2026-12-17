#!/usr/bin/env python3
"""Genera un paquete regional de senderos (.cwp) para el mapa sin conexión.

Fuente: Overture Maps (datos de OpenStreetMap, licencia ODbL), leído
directamente de su copia pública en Amazon S3. Solo se descargan los
bloques de Parquet que tocan la región: unos 0,5 GB por región, en ~20 s.

Requisitos: Python 3.10+, `pip install shapely pyarrow requests`.
Uso:
  python3 tool/trailpack/build_trail_pack.py --name "Cabo de Gata" \\
      --bbox -2.35,36.70,-1.95,36.95 [--out cabo_de_gata.cwp]

Formato CWP1 = cabecera + cuerpo CWM1 (el mismo del mapa del mundo):
  'CWP1'  varint nMeta, JSON utf8 {name, bbox:[oeste,sur,este,norte], date, source}
  u8 nTilesets, tilesets... (ver tool/worldmap/build_world_map.py)
Tipos nuevos: 7 carretera, 8 calle/pista asfaltada, 9 pista de tierra,
10 arroyo, 11 sendero, 12 cumbre, 13 agua, 14 cortado, 15 refugio/cueva.
"""
import argparse
import datetime
import io
import json
import os
import re
import struct
import sys
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import pyarrow as pa
import pyarrow.compute as pc
import pyarrow.parquet as pq
import requests
import shapely
from shapely import wkb
from shapely.geometry import box
from shapely.validation import make_valid

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'worldmap'))
from build_world_map import EXTENT, MAX_LAT, Layer, clip_down, mercator, parts_of, varint  # noqa: E402

BUCKET = 'https://overturemaps-us-west-2.s3.us-west-2.amazonaws.com'
RELEASE = '2026-12-16.0'

LAKE = 2
ROAD, MINOR, TRACK, STREAM, PATH, PEAK, WATER, CLIFF, SHELTER = 7, 8, 9, 10, 11, 12, 13, 14, 15
POLYGONS = {LAKE}
POINTS = {PEAK, WATER, SHELTER}

ROAD_CLASS = {
    'motorway': ROAD, 'trunk': ROAD, 'primary': ROAD, 'secondary': ROAD,
    'tertiary': MINOR, 'residential': MINOR, 'living_street': MINOR, 'unclassified': MINOR,
    'service': MINOR, 'unknown': MINOR,
    'track': TRACK,
    'path': PATH, 'footway': PATH, 'steps': PATH, 'bridleway': PATH, 'cycleway': PATH, 'pedestrian': PATH,
}
SKIP_SUBCLASS = {'sidewalk', 'crosswalk', 'parking_aisle', 'driveway'}
WATER_AREA_SKIP = {'ocean', 'physical', 'human_made'}
WATER_LINE = {'stream', 'river', 'canal', 'drain', 'ditch'}

# (tileZ, minZoom, tipos): un nivel general y otro de detalle.
TILESETS = [
    (10, 10, [LAKE, ROAD, MINOR, TRACK, STREAM, PEAK, WATER, SHELTER]),
    (13, 13, [LAKE, ROAD, MINOR, TRACK, STREAM, PATH, CLIFF]),
]
# A z10 solo lo principal: sin calles de servicio ni arroyos menores.
COARSE_SKIP = {('minor', 'service'), ('minor', 'unknown'), ('stream', 'drain'), ('stream', 'ditch')}

http = requests.Session()
http.mount('https://', requests.adapters.HTTPAdapter(pool_maxsize=16))


class RangeFile(io.RawIOBase):
    """Fichero remoto de solo lectura: cada lectura es una petición HTTP Range."""

    def __init__(self, url, size):
        self.url, self.size, self.pos, self.fetched = url, size, 0, 0

    def readable(self):
        return True

    def seekable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        self.pos = offset if whence == 0 else self.pos + offset if whence == 1 else self.size + offset
        return self.pos

    def readinto(self, b):
        n = min(len(b), self.size - self.pos)
        if n <= 0:
            return 0
        for attempt in range(4):
            try:
                r = http.get(self.url, headers={'Range': f'bytes={self.pos}-{self.pos + n - 1}'}, timeout=120)
                r.raise_for_status()
                break
            except requests.RequestException:
                if attempt == 3:
                    raise
                time.sleep(2 ** attempt)
        d = r.content
        b[:len(d)] = d
        self.pos += len(d)
        self.fetched += len(d)
        return len(d)


def read_overture(theme, typ, columns, bbox):
    """Filas de Overture que tocan bbox, leyendo solo los grupos de filas necesarios."""
    w, s, e, n = bbox
    listing = http.get(f'{BUCKET}/?list-type=2&prefix=release/{RELEASE}/theme={theme}/type={typ}/', timeout=60).text
    files = re.findall(r'<Key>([^<]*\.parquet)</Key>.*?<Size>(\d+)</Size>', listing)
    if not files:
        sys.exit(f'No encuentro datos de {theme}/{typ} en la versión {RELEASE}.')
    fetched = []

    def one(item):
        key, size = item
        raw = RangeFile(f'{BUCKET}/{key}', int(size))
        pf = pq.ParquetFile(io.BufferedReader(raw, buffer_size=1 << 20))
        md = pf.metadata
        names = [md.row_group(0).column(i).path_in_schema for i in range(md.row_group(0).num_columns)]
        ix = {k: names.index(f'bbox.{k}') for k in ('xmin', 'xmax', 'ymin', 'ymax')}
        groups = []
        for g in range(md.num_row_groups):
            st = lambda k: md.row_group(g).column(ix[k]).statistics  # noqa: E731
            if st('xmin').min > e or st('xmax').max < w or st('ymin').min > n or st('ymax').max < s:
                continue
            groups.append(g)
        table = None
        if groups:
            cols = [c for c in columns if c in pf.schema_arrow.names] + ['bbox']
            t = pf.read_row_groups(groups, columns=cols)
            bb = t.column('bbox').combine_chunks()
            keep = pc.and_(
                pc.and_(pc.less_equal(bb.field('xmin'), e), pc.greater_equal(bb.field('xmax'), w)),
                pc.and_(pc.less_equal(bb.field('ymin'), n), pc.greater_equal(bb.field('ymax'), s)),
            )
            table = t.filter(keep)
        fetched.append(raw.fetched)
        return table

    t0 = time.time()
    with ThreadPoolExecutor(12) as ex:
        parts = [t for t in ex.map(one, files) if t is not None and t.num_rows]
    rows = pa.concat_tables(parts, promote_options='default').to_pylist() if parts else []
    print(f'  {theme}/{typ}: {len(rows)} elementos ({sum(fetched) / 1e6:.0f} MB, {time.time() - t0:.0f} s)', file=sys.stderr)
    return rows


def mercator_array(c):
    """Como mercator(), pero para un array N×2 de lon, lat (mucho más rápido)."""
    lat = np.radians(np.clip(c[:, 1], -MAX_LAT, MAX_LAT))
    return np.column_stack([(c[:, 0] + 180.0) / 360.0, (1.0 - np.log(np.tan(lat) + 1.0 / np.cos(lat)) / np.pi) / 2.0])


def name_of(row):
    names = row.get('names') or {}
    return (names.get('primary') or '').strip()


def collect(bbox):
    """Devuelve ({tipo: [(geom, etiqueta)]}, [(tipo, lon, lat, nombre, minZoom)])."""
    lines = {k: [] for k in (LAKE, ROAD, MINOR, TRACK, STREAM, PATH, CLIFF)}
    points = []

    for r in read_overture('transportation', 'segment', ['subtype', 'class', 'subclass', 'geometry'], bbox):
        if r['subtype'] != 'road' or r.get('subclass') in SKIP_SUBCLASS:
            continue
        kind = ROAD_CLASS.get(r['class'])
        if kind:
            tag = ('minor', r['class']) if kind == MINOR else None
            lines[kind].append((wkb.loads(r['geometry']), tag))

    for r in read_overture('base', 'water', ['subtype', 'class', 'names', 'geometry'], bbox):
        g = wkb.loads(r['geometry'])
        if g.geom_type in ('Polygon', 'MultiPolygon'):
            if r['subtype'] not in WATER_AREA_SKIP and r['class'] not in ('wastewater', 'swimming_pool'):
                lines[LAKE].append((g, None))
        elif g.geom_type in ('LineString', 'MultiLineString'):
            if r['subtype'] in WATER_LINE or r['class'] in WATER_LINE:
                lines[STREAM].append((g, ('stream', r['class'])))
        elif g.geom_type == 'Point' and r['class'] == 'spring':
            points.append((WATER, g.x, g.y, name_of(r) or 'Manantial', 13))

    for r in read_overture('base', 'land', ['subtype', 'class', 'names', 'elevation', 'geometry'], bbox):
        g = wkb.loads(r['geometry'])
        if r['class'] == 'peak' and g.geom_type == 'Point':
            ele = r.get('elevation')
            nm = name_of(r)
            label = ' '.join(x for x in [nm, f'{ele} m' if ele else ''] if x) or 'Cumbre'
            points.append((PEAK, g.x, g.y, label, 11.5 if nm else 13.5))
        elif r['class'] == 'cliff' and g.geom_type in ('LineString', 'MultiLineString'):
            lines[CLIFF].append((g, None))
        elif r['class'] == 'cave_entrance' and g.geom_type == 'Point':
            points.append((SHELTER, g.x, g.y, name_of(r) or 'Cueva', 14))

    for r in read_overture('base', 'infrastructure', ['subtype', 'class', 'names', 'geometry'], bbox):
        g = wkb.loads(r['geometry'])
        if g.geom_type != 'Point':
            g = g.representative_point()
        cls = r['class'] or ''
        if cls in ('drinking_water', 'water_tap', 'water_point', 'fountain'):
            points.append((WATER, g.x, g.y, name_of(r) or 'Agua potable', 13))
        elif 'shelter' in cls or cls.endswith('_hut'):
            points.append((SHELTER, g.x, g.y, name_of(r) or 'Refugio', 12.5))
    return lines, points


def build(bbox, lines, points):
    w, s, e, n = bbox
    (mx0, my1), (mx1, my0) = mercator(w, s), mercator(e, n)
    region = box(mx0, my0, mx1, my1)
    blobs = []
    for tile_z, min_zoom, kinds in TILESETS:
        nt = 1 << tile_z
        tol = 0.6 / EXTENT / nt
        tiles = {}
        for kind in kinds:
            if kind in POINTS:
                for k, lon, lat, label, mz in points:
                    if k != kind or not (w <= lon <= e and s <= lat <= n):
                        continue
                    x, y = mercator(lon, lat)
                    tx, ty = min(nt - 1, int(x * nt)), min(nt - 1, int(y * nt))
                    tiles.setdefault((tx, ty), {}).setdefault(kind, Layer(kind)).add_place(
                        (x * nt - tx) * EXTENT, (y * nt - ty) * EXTENT, mz, label)
                continue
            polygon = kind in POLYGONS
            geoms = []
            for g, tag in lines[kind]:
                if tile_z == 10 and tag in COARSE_SKIP:
                    continue
                g = shapely.transform(g, mercator_array)
                if polygon:
                    g = make_valid(g)
                g = g.intersection(region).simplify(tol, preserve_topology=polygon)
                if not g.is_empty:
                    geoms.append(g)

            def emit(tx, ty, pieces, kind=kind, polygon=polygon):
                origin = np.array([tx, ty])
                for piece in pieces:
                    parts = parts_of(shapely.transform(piece, lambda c: (c * nt - origin) * EXTENT), polygon)
                    if parts:
                        tiles.setdefault((tx, ty), {}).setdefault(kind, Layer(kind)).add_parts(parts, polygon)

            clip_down(geoms, 0, 0, 0, tile_z, emit)
        out = bytearray(struct.pack('<BBHB', tile_z, min_zoom, EXTENT, len(kinds)) + bytes(kinds))
        out += varint(len(tiles))
        for (tx, ty), ks in sorted(tiles.items()):
            payload = bytes([len(ks)]) + b''.join(layer.encode() for _, layer in sorted(ks.items()))
            out += varint(tx) + varint(ty) + varint(len(payload)) + payload
        print(f'  nivel z{tile_z}: {len(tiles)} teselas, {len(out) / 1024:.0f} KB', file=sys.stderr)
        blobs.append(bytes(out))
    return bytes([len(blobs)]) + b''.join(blobs)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--name', required=True, help='nombre que verá el usuario')
    ap.add_argument('--bbox', required=True, help='oeste,sur,este,norte en grados')
    ap.add_argument('--out', help='fichero de salida (por defecto, el nombre en minúsculas)')
    args = ap.parse_args()
    bbox = [float(v) for v in args.bbox.split(',')]
    w, s, e, n = bbox
    if not (-180 <= w < e <= 180 and -85 <= s < n <= 85):
        sys.exit('bbox no válido: oeste,sur,este,norte')
    if (e - w) * (n - s) > 4:
        sys.exit('Región demasiado grande (máx. 4 grados², p. ej. 2°×2°). Divídela en varias.')
    print(f'{args.name}: {bbox}', file=sys.stderr)
    lines, points = collect(bbox)
    body = build(bbox, lines, points)
    meta = json.dumps({
        'name': args.name,
        'bbox': bbox,
        'date': datetime.date.today().isoformat(),
        'source': f'© OpenStreetMap (ODbL), vía Overture Maps {RELEASE}',
    }, ensure_ascii=False).encode('utf-8')
    data = b'CWP1' + varint(len(meta)) + meta + body
    out = args.out or re.sub(r'[^a-z0-9]+', '_', args.name.lower()).strip('_') + '.cwp'
    with open(out, 'wb') as f:
        f.write(data)
    print(f'{out}: {len(data) / 1024:.0f} KB', file=sys.stderr)


if __name__ == '__main__':
    main()
