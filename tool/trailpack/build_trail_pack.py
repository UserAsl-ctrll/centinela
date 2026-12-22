#!/usr/bin/env python3
"""Genera un paquete regional de senderos (.cwp) para el mapa sin conexión.

Fuente: Overture Maps (datos de OpenStreetMap, licencia ODbL), leído
directamente de su copia pública en Amazon S3. Solo se descargan los
bloques de Parquet que tocan la región: unos 0,5 GB por región, en ~20 s.

Requisitos: Python 3.10+, `pip install shapely pyarrow requests tifffile imagecodecs contourpy`.
Uso:
  python3 tool/trailpack/build_trail_pack.py --name "Cabo de Gata" \\
      --bbox -2.35,36.70,-1.95,36.95 [--out cabo_de_gata.cwp]

Formato CWP1 = cabecera + cuerpo CWM1 (el mismo del mapa del mundo):
  'CWP1'  varint nMeta, JSON utf8 {name, bbox:[oeste,sur,este,norte], date, source}
  u8 nTilesets, tilesets... (ver tool/worldmap/build_world_map.py)
Tipos nuevos: 7 carretera, 8 calle/pista asfaltada, 9 pista de tierra,
10 arroyo, 11 sendero, 12 cumbre, 13 agua, 14 cortado, 15 refugio/cueva.
Puntos de emergencia (v0.14): 16 hospital, 17 centro de salud, 18 farmacia, 19 policía, 20 bomberos.
Detalle topográfico (v0.51): 21 curva de nivel, 22 curva maestra, 23 cota de curva (punto), 24 bosque,
25 matorral, 26 pasto, 27 roca o arena, 28 cultivo, 29 humedal, 30 casco urbano, 31 edificio; 6 pueblos.
Las curvas salen del modelo digital de elevaciones Copernicus GLO-30 (30 m, © DLR e.V. 2010-2014 y
© Airbus Defence and Space GmbH 2014-2018, distribuido por la ESA; uso libre con atribución), leído de
su copia pública en Amazon S3. La vegetación, de Overture base/land_cover (ESA WorldCover, CC BY 4.0);
los edificios, de Overture buildings (OSM y otros, ODbL); los pueblos, de Overture divisions.
Hospitales y centros de salud salen de los recintos de OpenStreetMap (base/land_use, subtipo medical):
nombre y sitio fiables. Lo demás, de los lugares de Overture (CDLA-Permissive-2.0), que tienen errores:
su "hospital" mezcla clínicas de todo tipo y hay fichas en otra ciudad (el Ramón y Cajal de Madrid
aparecía en la sierra). Por eso se filtra por nombre (emergency_kind) y un hospital de Overture solo
entra con confianza alta y si no hay uno de OSM cerca: mejor que falte uno a mandar a alguien con una
urgencia a un sitio que no existe.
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

import contourpy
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
HOSPITAL, HEALTH, PHARMACY, POLICE, FIRE = 16, 17, 18, 19, 20
EMERGENCY = (HOSPITAL, HEALTH, PHARMACY, POLICE, FIRE)
PLACE = 6
CONTOUR, CONTOUR_MAJOR, CONTOUR_LABEL = 21, 22, 23
FOREST, SCRUB, GRASS, BARE, CROP, WETLAND, URBAN, BUILDING = 24, 25, 26, 27, 28, 29, 30, 31
COVER = (FOREST, SCRUB, GRASS, BARE, CROP, WETLAND, URBAN)
POLYGONS = {LAKE, *COVER, BUILDING}
POINTS = {PLACE, PEAK, WATER, SHELTER, *EMERGENCY, CONTOUR_LABEL}

# Clases de cubierta del suelo de Overture (ESA WorldCover) → tipo.
COVER_CLASS = {'forest': FOREST, 'mangrove': FOREST, 'shrub': SCRUB, 'grass': GRASS, 'moss': GRASS,
               'barren': BARE, 'snow': BARE, 'crop': CROP, 'wetland': WETLAND, 'urban': URBAN}
# Pueblos: localidad > aldea; zoom mínimo de su nombre.
PLACE_ZOOM = {'locality': 10.5, 'macrohood': 12.5, 'neighborhood': 14, 'microhood': 15}

DEM_URL = 'https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_{t}_DEM/Copernicus_DSM_COG_10_{t}_DEM.tif'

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
    (10, 10, [*COVER, LAKE, CONTOUR_MAJOR, ROAD, MINOR, TRACK, STREAM, PLACE, PEAK, WATER, SHELTER, *EMERGENCY]),
    (13, 13, [*COVER, LAKE, CONTOUR, CONTOUR_MAJOR, ROAD, MINOR, TRACK, STREAM, PATH, CLIFF, CONTOUR_LABEL]),
    (14, 14, [BUILDING]),
]
# A z10 solo lo principal: sin calles de servicio ni arroyos menores; la cubierta, sin teselas diminutas.
COARSE_MIN_AREA = 2e-11  # en unidades Mercator² (~0,3 ha a 37°)
# A z10 solo lo principal: sin calles de servicio ni arroyos menores.
COARSE_SKIP = {('minor', 'service'), ('minor', 'unknown'), ('stream', 'drain'), ('stream', 'ditch')}

# Nombre (o zoom mínimo) por defecto de cada punto de emergencia.
EMERGENCY_LABEL = {HOSPITAL: 'Hospital', HEALTH: 'Centro de salud', PHARMACY: 'Farmacia', POLICE: 'Policía', FIRE: 'Bomberos'}
EMERGENCY_ZOOM = {HOSPITAL: 11, HEALTH: 12.5, PHARMACY: 13, POLICE: 12.5, FIRE: 12.5}
HOSPITAL_NAME = re.compile(
    r'hospital|h[oô]pital|ospedale|krankenhaus|klinikum|ziekenhuis|szpital|nemocnice|k[oó]rh[aá]z|spital|sjukhus|'
    r'sykehus|sairaala|hastane|bolnica|больниц|госпитал|医院|病院|병원|urgencias|emergenc|\bchu\b|medical cent',
    re.I)
HEALTH_NAME = re.compile(
    r'centro de salud|centro de sa[uú]de|consultorio|ambulatorio|centre de sant|health cent|poliklinik|policl[ií]nic|urgent care|'
    r'centro m[eé]dico|cap\b|\bpac\b|punto de atenci', re.I)
NOT_EMERGENCY = re.compile(
    r'veterin|mental|psic|psych|dental|dentist|odont|\bfiv\b|reproducc|fertil|est[eé]tic|fisio|physio|ortoped|'
    r'[oó]ptic|optic|auditiv|mutua|seguro|insurance|laborator|transfusi|parafarm|herbo|di[aá]lisis|podolog|'
    r'nutrici|belleza|beauty|spa\b|sindicat|\bcsi-?f\b|\bsup\b|asociaci|union|extint|formaci[oó]n|'
    r'direcci[oó]n general|academ', re.I)
# Confianza mínima de un hospital o centro de salud de Overture sin recinto de OSM cerca (los
# demás tipos, 0,5): con menos salían fichas de otro pueblo.
PLACE_MIN_CONFIDENCE = {HOSPITAL: 0.9, HEALTH: 0.7}
OSM_NEAR_KM = {HOSPITAL: 1.5, HEALTH: 0.3}
HEALTH_CATEGORIES = {'health_care', 'medical_center', 'medical_service', 'urgent_care_clinic', 'community_health_center',
                     'emergency_room', 'family_practice', 'public_health_clinic'}


def emergency_kind(category, name, confidence, status):
    """Tipo de punto de emergencia de un lugar de Overture, o None si no lo es (o es dudoso)."""
    if not category or (confidence or 0) < 0.5 or status in ('permanently_closed', 'temporarily_closed'):
        return None
    name = name or ''
    if NOT_EMERGENCY.search(name):
        return None
    if category == 'pharmacy_and_drug_store' or category == 'pharmacy':
        return PHARMACY
    if category == 'police_station' or category == 'police_department':
        return POLICE
    if category == 'fire_station' or category == 'fire_department':
        return FIRE
    if category == 'emergency_room' or (category in ('hospital', *HEALTH_CATEGORIES) and HOSPITAL_NAME.search(name)):
        return HOSPITAL
    if category in ('hospital', *HEALTH_CATEGORIES) and (HEALTH_NAME.search(name) or category == 'urgent_care_clinic'):
        return HEALTH
    return None


def dedupe(points):
    """Overture repite sitios (Google, Meta, Microsoft…): uno por tipo y nombre en 80 m."""
    out, seen = [], {}
    for p in sorted(points, key=lambda p: -p[5]):
        kind, lon, lat, label = p[:4]
        key = (kind, re.sub(r'\W+', '', label.lower()))
        near = [q for q in seen.get(key, []) if abs(q[0] - lon) < 0.001 and abs(q[1] - lat) < 0.0008]
        if near:
            continue
        seen.setdefault(key, []).append((lon, lat))
        out.append(p[:5])
    return out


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

    OSM = 2.0  # "confianza" de los recintos de OSM: por encima de cualquiera de Overture (0–1)
    osm = []  # (tipo, lon, lat, nombre, zoom, confianza)
    for r in read_overture('base', 'land_use', ['subtype', 'class', 'names', 'geometry'], bbox):
        if r['subtype'] != 'medical' or r['class'] not in ('hospital', 'clinic'):
            continue
        name = name_of(r)
        if NOT_EMERGENCY.search(name) or (r['class'] == 'clinic' and not name):
            continue
        kind = HOSPITAL if r['class'] == 'hospital' else HEALTH
        g = wkb.loads(r['geometry']).representative_point()
        osm.append((kind, g.x, g.y, name.rstrip('. ') or EMERGENCY_LABEL[kind], EMERGENCY_ZOOM[kind], OSM))

    def osm_near(kind, lon, lat, name, confidence):
        """¿Ya está en OSM? Si el de OSM no tiene nombre, toma el de Overture (si es fiable)."""
        km = OSM_NEAR_KM.get(kind)
        if km is None:
            return False
        for i, (k, x, y, label, *rest) in enumerate(found):
            if k == kind and abs(x - lon) * 85 < km and abs(y - lat) * 111 < km and rest[-1] == OSM:
                if label == EMERGENCY_LABEL[kind] and name and confidence >= 0.7:
                    found[i] = (k, x, y, name, *rest)
                return True
        return False

    found = list(osm)
    for r in read_overture('places', 'place', ['names', 'basic_category', 'confidence', 'operating_status', 'geometry'], bbox):
        kind = emergency_kind(r.get('basic_category'), name_of(r), r.get('confidence'), r.get('operating_status'))
        if kind:
            g = wkb.loads(r['geometry'])
            if osm_near(kind, g.x, g.y, name_of(r), r.get('confidence') or 0):
                continue
            if (r.get('confidence') or 0) < PLACE_MIN_CONFIDENCE.get(kind, 0):
                continue
            found.append((kind, g.x, g.y, name_of(r) or EMERGENCY_LABEL[kind], EMERGENCY_ZOOM[kind], r.get('confidence') or 0))
    found = dedupe(found)
    print('  emergencias:', ', '.join(f'{sum(1 for p in found if p[0] == k)} {EMERGENCY_LABEL[k].lower()}' for k in EMERGENCY),
          file=sys.stderr)
    return lines, points + found


def dem_tiles(bbox):
    w, s, e, n = bbox
    for lat in range(int(np.floor(s)), int(np.ceil(n))):
        for lon in range(int(np.floor(w)), int(np.ceil(e))):
            ns, ew = ('N' if lat >= 0 else 'S'), ('E' if lon >= 0 else 'W')
            yield lat, lon, f'{ns}{abs(lat):02d}_00_{ew}{abs(lon):03d}_00'


def read_dem(bbox):
    """Alturas (m) de Copernicus GLO-30 que cubren bbox: (rejilla, lon0, lat0, paso_lon, paso_lat)."""
    import tifffile
    w, s, e, n = bbox
    pieces = []
    for lat, lon, name in dem_tiles(bbox):
        r = http.get(DEM_URL.format(t=name), timeout=300)
        if r.status_code == 404:  # mar abierto: no hay tesela
            continue
        r.raise_for_status()
        with tifffile.TiffFile(io.BytesIO(r.content)) as t:
            a = t.pages[0].asarray().astype(np.float32)
        pieces.append((lat, lon, a))
    if not pieces:
        return None
    # Las teselas al norte de 50° son más estrechas: se remuestrean todas a 1 segundo.
    step = 1 / 3600
    x0, y1 = np.floor(w * 3600) / 3600, np.ceil(n * 3600) / 3600
    nx, ny = int(round((e - x0) / step)) + 2, int(round((y1 - s) / step)) + 2
    grid = np.zeros((ny, nx), np.float32)
    for lat, lon, a in pieces:
        rows, cols = a.shape
        ys = y1 - np.arange(ny) * step
        xs = x0 + np.arange(nx) * step
        iy = np.clip(((lat + 1 - ys) * rows).astype(int), 0, rows - 1)
        ix = np.clip(((xs - lon) * cols).astype(int), 0, cols - 1)
        inside_y = (ys > lat) & (ys <= lat + 1)
        inside_x = (xs >= lon) & (xs < lon + 1)
        sub = a[np.ix_(iy, ix)]
        m = np.outer(inside_y, inside_x)
        grid[m] = sub[m]
    print(f'  relieve: {len(pieces)} teselas de 30 m, {grid.min():.0f}–{grid.max():.0f} m', file=sys.stderr)
    return grid, x0, y1, step


def dem_section(dem, bbox):
    """Rejilla de alturas para la app (sombreado, altitud, perfil, línea de visión).

    'DEM1' u16 columnas, u16 filas, 4×f64 oeste, sur, este, norte (bordes de la rejilla),
    u32 bytes, y zlib de int16 LE en metros, por filas de norte a sur, cada valor como
    diferencia con el de su izquierda (el primero de cada fila, con el primero de la
    anterior): el terreno cambia poco de una celda a la siguiente y así comprime mucho.
    Celdas de 3″ (~90 m): la media de 3×3 celdas de 1″ del modelo de 30 m.
    """
    import zlib
    grid, x0, y1, step = dem
    w, s, e, n = bbox
    k = 3
    c0, r0 = int((w - x0) / step), int((y1 - n) / step)
    cols, rows = int((e - w) / step) // k, int((n - s) / step) // k
    sub = grid[r0:r0 + rows * k, c0:c0 + cols * k]
    rows, cols = sub.shape[0] // k, sub.shape[1] // k
    sub = sub[:rows * k, :cols * k].reshape(rows, k, cols, k).mean(axis=(1, 3))
    q = np.clip(np.round(sub), -500, 9000).astype(np.int32)
    d = np.empty_like(q)
    d[:, 1:] = q[:, 1:] - q[:, :-1]
    d[1:, 0] = q[1:, 0] - q[:-1, 0]
    d[0, 0] = q[0, 0]
    raw = zlib.compress(d.astype('<i2').tobytes(), 9)
    gw, gn = x0 + c0 * step, y1 - r0 * step
    ge, gs = gw + cols * k * step, gn - rows * k * step
    print(f'  alturas: {cols}×{rows} celdas de 3″, {len(raw) / 1024:.0f} KB', file=sys.stderr)
    return b'DEM1' + struct.pack('<HH4dI', cols, rows, gw, gs, ge, gn, len(raw)) + raw


def contours(dem):
    """Curvas de nivel cada 10 m (maestras cada 50 m) y cotas a lo largo de las maestras."""
    lines = {CONTOUR: [], CONTOUR_MAJOR: []}
    labels = []
    if dem is None:
        return lines, labels
    grid, x0, y1, step = dem
    # Suavizado 3×3 dos veces: el modelo de superficie tiene ruido de árboles y tejados.
    for _ in range(2):
        p = np.pad(grid, 1, mode='edge')
        grid = sum(p[dy:dy + grid.shape[0], dx:dx + grid.shape[1]] for dy in range(3) for dx in range(3)) / 9
    relief = float(grid.max() - max(grid.min(), 0))
    interval = 10 if relief < 1200 else 20
    major = interval * 5
    gen = contourpy.contour_generator(z=grid, line_type='Separate')
    lo = max(interval, int(np.ceil(max(grid.min(), 0) / interval)) * interval)
    for level in range(lo, int(grid.max()) + 1, interval):
        kind = CONTOUR_MAJOR if level % major == 0 else CONTOUR
        for seg in gen.lines(level):
            if len(seg) < 4:
                continue
            ll = np.column_stack([x0 + seg[:, 0] * step, y1 - seg[:, 1] * step])
            g = shapely.LineString(ll)
            lines[kind].append((g, None))
            if kind == CONTOUR_MAJOR and g.length > 0.01:
                # Una cota cada ~1,5 km de curva.
                for d in np.arange(0.005, g.length, 0.015):
                    pt = g.interpolate(d)
                    labels.append((CONTOUR_LABEL, pt.x, pt.y, f'{level}', 13.5))
    print(f'  curvas: cada {interval} m, {len(lines[CONTOUR]) + len(lines[CONTOUR_MAJOR])} líneas, '
          f'{len(labels)} cotas', file=sys.stderr)
    return lines, labels


def land_detail(bbox):
    """Cubierta del suelo, edificios y pueblos."""
    lines = {k: [] for k in (*COVER, BUILDING)}
    points = []
    for r in read_overture('base', 'land_cover', ['subtype', 'geometry'], bbox):
        kind = COVER_CLASS.get(r['subtype'])
        if kind:
            lines[kind].append((wkb.loads(r['geometry']), None))
    for r in read_overture('buildings', 'building', ['geometry'], bbox):
        lines[BUILDING].append((wkb.loads(r['geometry']), None))
    for r in read_overture('divisions', 'division', ['subtype', 'names', 'geometry'], bbox):
        mz = PLACE_ZOOM.get(r['subtype'])
        name = name_of(r)
        if mz and name:
            g = wkb.loads(r['geometry'])
            if g.geom_type != 'Point':
                g = g.representative_point()
            points.append((PLACE, g.x, g.y, name, mz))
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
            for g, tag in lines.get(kind, ()):
                if tile_z == 10 and tag in COARSE_SKIP:
                    continue
                g = shapely.transform(g, mercator_array)
                if polygon:
                    g = make_valid(g)
                    if tile_z == 10 and kind in COVER and g.area < COARSE_MIN_AREA:
                        continue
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
    ap.add_argument('--no-relief', action='store_true', help='sin curvas de nivel (más rápido)')
    args = ap.parse_args()
    bbox = [float(v) for v in args.bbox.split(',')]
    w, s, e, n = bbox
    if not (-180 <= w < e <= 180 and -85 <= s < n <= 85):
        sys.exit('bbox no válido: oeste,sur,este,norte')
    if (e - w) * (n - s) > 4:
        sys.exit('Región demasiado grande (máx. 4 grados², p. ej. 2°×2°). Divídela en varias.')
    print(f'{args.name}: {bbox}', file=sys.stderr)
    lines, points = collect(bbox)
    dem = None if args.no_relief else read_dem(bbox)
    if dem is not None:
        relief_lines, labels = contours(dem)
        lines.update(relief_lines)
        points += labels
    detail_lines, places = land_detail(bbox)
    lines.update(detail_lines)
    points += places
    body = build(bbox, lines, points)
    meta = json.dumps({
        'name': args.name,
        'bbox': bbox,
        'date': datetime.date.today().isoformat(),
        'source': f'© OpenStreetMap (ODbL), Overture Maps Foundation (CDLA-Permissive-2.0), versión {RELEASE}; '
                  'ESA WorldCover (CC BY 4.0); relieve Copernicus GLO-30 © DLR e.V. y Airbus DS, distribuido por la ESA',
        'format': 2,
    }, ensure_ascii=False).encode('utf-8')
    data = b'CWP1' + varint(len(meta)) + meta + body
    if dem is not None:
        # Al final: las versiones anteriores de la app leen las teselas y no miran lo que sigue.
        data += dem_section(dem, bbox)
    out = args.out or re.sub(r'[^a-z0-9]+', '_', args.name.lower()).strip('_') + '.cwp'
    with open(out, 'wb') as f:
        f.write(data)
    print(f'{out}: {len(data) / 1024:.0f} KB', file=sys.stderr)


if __name__ == '__main__':
    main()
