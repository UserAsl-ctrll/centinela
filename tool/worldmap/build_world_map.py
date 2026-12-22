#!/usr/bin/env python3
"""Genera assets/map/world.cwm: mapa del mundo vectorial, cuantizado y en teselas.

Fuente: Natural Earth v5.1.2 (dominio público), descargada de GitHub.
Requisitos: Python 3.10+ y shapely (`pip install shapely`).
Uso:        python3 tool/worldmap/build_world_map.py [--cache DIR] [--no-10m]

Formato CWM1 (todo varint LEB128 salvo donde se indica):
  'CWM1'  u8 nTilesets
  tileset: u8 tileZ, u8 minZoom, u16le extent, u8 nKinds, u8 kinds[nKinds], varint nTiles
    tile: varint x, varint y, varint nBytes, payload
      payload: u8 nLayers
        layer: u8 kind, varint nFeatures   (el cursor x,y es continuo dentro de la capa)
          línea/polígono: varint nParts; parte: varint nPoints, (zigzag dx, zigzag dy) * nPoints
          lugar: zigzag dx, zigzag dy, u8 minZoom*10, varint len, utf8
Coordenadas: Web Mercator, relativas a la tesela, 0..extent (con un pequeño margen).
Los polígonos se pintan con la regla par-impar (los agujeros salen solos).
"""
import argparse
import json
import math
import os
import struct
import sys
import urllib.request

from shapely.geometry import box, shape, LineString, MultiLineString, Polygon, MultiPolygon, GeometryCollection
from shapely.ops import transform
from shapely.validation import make_valid

SOURCE = 'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/v5.1.2/geojson/{}.geojson'
EXTENT = 4096
BUFFER = 16  # unidades de tesela: evita rendijas entre teselas al rellenar
MAX_LAT = 85.05112878

# 3 queda libre (costa): el contraste tierra/mar ya dibuja la costa y ahorra ~40 %.
LAND, LAKE, BORDER, RIVER, PLACE = 1, 2, 4, 5, 6
POLYGON_KINDS = {LAND, LAKE}

# (tileZ, minZoom, {tipo: capa Natural Earth})
TILESETS = [
    (0, 0, {LAND: 'ne_110m_land', LAKE: 'ne_110m_lakes',
            BORDER: 'ne_110m_admin_0_boundary_lines_land', RIVER: 'ne_110m_rivers_lake_centerlines'}),
    (3, 3, {LAND: 'ne_50m_land', LAKE: 'ne_50m_lakes',
            BORDER: 'ne_50m_admin_0_boundary_lines_land', RIVER: 'ne_50m_rivers_lake_centerlines'}),
    (6, 6, {LAND: 'ne_10m_land'}),
    (3, 0, {PLACE: 'ne_10m_populated_places_simple'}),
]


def load(name, cache):
    path = os.path.join(cache, name + '.geojson')
    if not os.path.exists(path):
        print('  descargando', name, file=sys.stderr)
        urllib.request.urlretrieve(SOURCE.format(name), path)
    with open(path, encoding='utf-8') as f:
        return json.load(f)['features']


def mercator(lon, lat, *_):
    lat = max(-MAX_LAT, min(MAX_LAT, lat))
    x = (lon + 180.0) / 360.0
    y = (1.0 - math.log(math.tan(math.radians(lat)) + 1.0 / math.cos(math.radians(lat))) / math.pi) / 2.0
    return x, y


def merc_geom(g):
    return transform(lambda xs, ys, zs=None: tuple(zip(*[mercator(x, y) for x, y in zip(xs, ys)])), g)


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def zigzag(n):
    return (n << 1) ^ (n >> 63)


def parts_of(g, polygon):
    """Lista de anillos/líneas (listas de (x, y)) de cualquier geometría recortada."""
    if g.is_empty:
        return []
    if isinstance(g, (GeometryCollection, MultiPolygon, MultiLineString)):
        return [p for sub in g.geoms for p in parts_of(sub, polygon)]
    if polygon and isinstance(g, Polygon):
        return [list(g.exterior.coords)] + [list(r.coords) for r in g.interiors]
    if not polygon and isinstance(g, LineString):
        return [list(g.coords)]
    return []  # p. ej. puntos sueltos que deja un recorte


class Layer:
    def __init__(self, kind):
        self.kind = kind
        self.cx = self.cy = 0
        self.features = []

    def add_parts(self, parts, polygon):
        enc = bytearray()
        kept = 0
        body = bytearray()
        for pts in parts:
            q = []
            for x, y in pts:
                p = (round(x), round(y))
                if not q or q[-1] != p:
                    q.append(p)
            if len(q) < (4 if polygon else 2):
                continue
            body += varint(len(q))
            for x, y in q:
                body += varint(zigzag(x - self.cx)) + varint(zigzag(y - self.cy))
                self.cx, self.cy = x, y
            kept += 1
        if kept:
            enc += varint(kept) + body
            self.features.append(bytes(enc))

    def add_place(self, x, y, min_zoom, name):
        x, y = round(x), round(y)
        raw = name.encode('utf-8')[:64]
        self.features.append(varint(zigzag(x - self.cx)) + varint(zigzag(y - self.cy))
                             + bytes([max(0, min(255, round(min_zoom * 10)))]) + varint(len(raw)) + raw)
        self.cx, self.cy = x, y

    def encode(self):
        return bytes([self.kind]) + varint(len(self.features)) + b''.join(self.features)


def clip_down(geoms, z, x, y, target, emit):
    """Recorte recursivo por cuadrantes: cada nivel trabaja con piezas ya pequeñas."""
    if z == target:
        emit(x, y, geoms)
        return
    b = BUFFER / EXTENT / (1 << target)
    for cx in (2 * x, 2 * x + 1):
        for cy in (2 * y, 2 * y + 1):
            n = 1 << (z + 1)
            x0, y0, x1, y1 = cx / n - b, cy / n - b, (cx + 1) / n + b, (cy + 1) / n + b
            clip = box(x0, y0, x1, y1)
            sub = []
            for g in geoms:
                gx0, gy0, gx1, gy1 = g.bounds
                if gx1 < x0 or gx0 > x1 or gy1 < y0 or gy0 > y1:
                    continue
                r = g if (gx0 >= x0 and gx1 <= x1 and gy0 >= y0 and gy1 <= y1) else g.intersection(clip)
                if not r.is_empty:
                    sub.append(r)
            if sub:
                clip_down(sub, z + 1, cx, cy, target, emit)


def build_tileset(tile_z, min_zoom, layers, cache):
    n = 1 << tile_z
    tiles = {}  # (x, y) -> {kind: Layer}
    for kind, name in layers.items():
        feats = load(name, cache)
        print(f'  z{tile_z} {name}: {len(feats)} elementos', file=sys.stderr)
        if kind == PLACE:
            # Nombres en español: la versión completa de los lugares trae NAME_ES.
            es = {f['properties']['NE_ID']: f['properties'].get('NAME_ES')
                  for f in load('ne_10m_populated_places', cache)}
            for f in feats:
                p = f['properties']
                mx, my = mercator(f['geometry']['coordinates'][0], f['geometry']['coordinates'][1])
                tx, ty = min(n - 1, int(mx * n)), min(n - 1, int(my * n))
                layer = tiles.setdefault((tx, ty), {}).setdefault(kind, Layer(kind))
                layer.add_place((mx * n - tx) * EXTENT, (my * n - ty) * EXTENT,
                                p.get('min_zoom') or 10,
                                es.get(p.get('ne_id')) or p.get('name') or p.get('nameascii') or '')
            continue
        polygon = kind in POLYGON_KINDS
        tol = 0.6 / EXTENT / n  # simplifica a la resolución final antes de recortar
        geoms = []
        for f in feats:
            if not f['geometry']:
                continue
            g = merc_geom(shape(f['geometry']))
            if polygon:
                g = make_valid(g)  # la proyección puede dejar anillos inválidos
            g = g.simplify(tol, preserve_topology=polygon)
            if not g.is_empty:
                geoms.append(g)

        def emit(tx, ty, pieces):
            to_tile = lambda xs, ys, zs=None: (tuple((x * n - tx) * EXTENT for x in xs),
                                               tuple((y * n - ty) * EXTENT for y in ys))
            for piece in pieces:
                parts = parts_of(transform(to_tile, piece), polygon)
                if parts:
                    tiles.setdefault((tx, ty), {}).setdefault(kind, Layer(kind)).add_parts(parts, polygon)

        clip_down(geoms, 0, 0, 0, tile_z, emit)
    out = bytearray(struct.pack('<BBHB', tile_z, min_zoom, EXTENT, len(layers)) + bytes(layers.keys()))
    out += varint(len(tiles))
    for (tx, ty), kinds in sorted(tiles.items()):
        payload = bytes([len(kinds)]) + b''.join(l.encode() for _, l in sorted(kinds.items()))
        out += varint(tx) + varint(ty) + varint(len(payload)) + payload
    return bytes(out)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(here, '.cache'))
    ap.add_argument('--out', default=os.path.join(here, '..', '..', 'assets', 'map', 'world.cwm'))
    ap.add_argument('--no-10m', action='store_true', help='sin la tierra de detalle 1:10M (mapa más pequeño)')
    args = ap.parse_args()
    os.makedirs(args.cache, exist_ok=True)
    sets = [t for t in TILESETS if not (args.no_10m and t[0] == 6)]
    blobs = []
    for tile_z, min_zoom, layers in sets:
        blob = build_tileset(tile_z, min_zoom, layers, args.cache)
        print(f'tileset z{tile_z} desde zoom {min_zoom}: {len(blob) / 1024:.0f} KB', file=sys.stderr)
        blobs.append(blob)
    data = b'CWM1' + bytes([len(blobs)]) + b''.join(blobs)
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, 'wb') as f:
        f.write(data)
    print(f'{os.path.normpath(args.out)}: {len(data) / 1024:.0f} KB', file=sys.stderr)


if __name__ == '__main__':
    main()
