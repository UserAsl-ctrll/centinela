#!/usr/bin/env python3
"""Fuentes de foto aérea oficial y su cobertura -> assets/mapa/fuentes.json

Fronteras: Natural Earth 1:10m (dominio público), simplificadas.
  python3 tool/mapa/construir.py CARPETA_CON_NATURAL_EARTH
Comprobadas una a una el 29-12-2026, menos lu y de-nw, que no responden a
servidores en la nube (visto=false): si fallan, la app enseña Sentinel-2.
"""
import json, os, sys
from shapely.geometry import shape, box
from shapely.ops import unary_union

NE = sys.argv[1]
OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'assets', 'mapa', 'fuentes.json')
A1 = json.load(open(f'{NE}/ne_10m_admin_1_states_provinces.json'))['features']
A0 = json.load(open(f'{NE}/ne_10m_admin_0_countries.json'))['features']

def regions(*codes):
    return unary_union([shape(f['geometry']).buffer(0) for f in A1 if f['properties']['iso_3166_2'] in codes])

def country(a3, clip=None):
    g = unary_union([shape(f['geometry']).buffer(0) for f in A0 if f['properties']['ADM0_A3'] == a3])
    return g.intersection(box(*clip)) if clip else g

def coast(g):
    """Hacia el mar, 1,5 km de más: al simplificar la costa, las ciudades con
    puerto se quedaban fuera. Hacia tierra, ni un metro: ahí la foto es de otro."""
    zone = g.buffer(.05)
    others = [o for o in COUNTRIES if o.intersects(zone)] + [r for r in STATES if r.intersects(zone)]
    rest = unary_union([o.difference(g.buffer(1e-4)) for o in others])
    return unary_union([g, g.buffer(.02).difference(rest)]).buffer(0)

def wms(base, layer, extra=''):
    return (f'{base}SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&LAYERS={layer}&STYLES=&FORMAT=image/jpeg'
            f'&CRS=EPSG:3857&WIDTH=512&HEIGHT=512&BBOX={{bbox}}{extra}')

COUNTRIES = [shape(f['geometry']).buffer(0) for f in A0]
STATES = [shape(f['geometry']).buffer(0) for f in A1 if f['properties']['iso_a2'] in ('BE', 'DE')]

DE = 'dl-de/by-2-0'
# id, sitio, cm por píxel, lado de la tesela, zoom máximo, url, crédito, licencia, geometría, tolerancia, visto
S = [
 ('be-vl', 'Flandes y Bruselas', 15, 512, 19, wms('https://geo.api.vlaanderen.be/OMWRGBMRVL/wms?', 'Ortho'), 'Digitaal Vlaanderen', 'Gratis Open Data Licentie Vlaanderen', regions('BE-VWV','BE-VOV','BE-VAN','BE-VLI','BE-VBR','BE-BRU'), .0015, True),
 ('be-wa', 'Valonia', 25, 512, 18, wms('https://geoservices.wallonie.be/arcgis/services/IMAGERIE/ORTHO_LAST/MapServer/WmsServer?', '0'), 'Service public de Wallonie (SPW)', 'CC BY 4.0', regions('BE-WHT','BE-WNA','BE-WLX','BE-WLG','BE-WBR'), .0015, True),
 ('nl', 'Países Bajos', 8, 256, 20, 'https://service.pdok.nl/hwh/luchtfotorgb/wmts/v1_0/Actueel_orthoHR/EPSG:3857/{z}/{x}/{y}.jpeg', 'Beeldmateriaal.nl / PDOK', 'CC BY 4.0', country('NLD', (3, 50, 8, 54)), .003, True),
 ('lu', 'Luxemburgo', 10, 256, 20, 'https://wmts.geoportail.lu/opendata/wmts/ortho_latest/GLOBAL_WEBMERCATOR_4_V3/{z}/{x}/{y}.jpeg', 'Administration du cadastre et de la topographie', 'CC0', country('LUX'), .002, False),
 ('fr', 'Francia', 20, 256, 19, 'https://data.geopf.fr/tms/1.0.0/ORTHOIMAGERY.ORTHOPHOTOS/{z}/{x}/{y}.jpeg', 'IGN-F / Géoplateforme', 'Licence Ouverte 2.0', country('FRA'), .006, True),
 ('es', 'España', 25, 256, 19, 'https://tms-pnoa-ma.idee.es/1.0.0/pnoa-ma/{z}/{x}/{-y}.jpeg', 'PNOA, scne.es', 'CC BY 4.0', country('ESP'), .006, True),
 ('pt', 'Portugal', 25, 512, 18, wms('https://cartografia.dgterritorio.gov.pt/wms/ortos2025?', 'Ortos2025-RGB'), 'Direção-Geral do Território', 'CC BY 4.0', country('PRT', (-10, 36, -6, 43)), .005, True),
 ('at', 'Austria', 30, 256, 19, 'https://mapsneu.wien.gv.at/basemap/bmaporthofoto30cm/normal/google3857/{z}/{y}/{x}.jpeg', 'basemap.at', 'CC BY 4.0', country('AUT'), .005, True),
 ('ch', 'Suiza', 10, 256, 20, 'https://wmts.geo.admin.ch/1.0.0/ch.swisstopo.swissimage/default/current/3857/{z}/{x}/{y}.jpeg', 'swisstopo', 'OGD, con atribución', country('CHE'), .004, True),
 ('cz', 'Chequia', 20, 512, 18, wms('https://ags.cuzk.gov.cz/arcgis1/services/ORTOFOTO/MapServer/WMSServer?', '0'), 'ČÚZK', 'CC BY 4.0', country('CZE'), .005, True),
 ('de-nw', 'Renania del Norte-Westfalia', 10, 512, 19, wms('https://www.wms.nrw.de/geobasis/wms_nw_dop?', 'nw_dop_rgb'), 'Geobasis NRW', 'dl-de/zero-2-0', regions('DE-NW'), .003, False),
 ('de-rp', 'Renania-Palatinado', 20, 512, 18, wms('https://geo4.service24.rlp.de/wms/rp_dop20.fcgi?', 'rp_dop20'), 'GeoBasis-DE / LVermGeoRP', DE, regions('DE-RP'), .003, True),
 ('de-sl', 'Sarre', 20, 512, 18, wms('https://geoportal.saarland.de/freewms/truedop?', 'sl_dop20_rgb'), 'LVGL Saarland', DE, regions('DE-SL'), .003, True),
 ('de-he', 'Hesse', 20, 512, 18, wms('https://www.gds-srv.hessen.de/cgi-bin/lika-services/ogc-free-images.ows?', 'he_dop20_rgb'), 'HVBG', 'Uso libre (Hesse)', regions('DE-HE'), .004, True),
 ('de-ni', 'Baja Sajonia', 20, 512, 18, wms('https://opendata.lgln.niedersachsen.de/doorman/noauth/dop_wms?', 'ni_dop20'), 'GeoBasis-DE / LGLN', 'CC BY 4.0', regions('DE-NI'), .004, True),
 ('de-by', 'Baviera', 20, 512, 18, wms('https://geoservices.bayern.de/od/wms/dop/v1/dop20?', 'by_dop20c'), 'Bayerische Vermessungsverwaltung', 'CC BY 4.0', regions('DE-BY'), .004, True),
 ('de-sn', 'Sajonia', 20, 512, 18, wms('https://geodienste.sachsen.de/wms_geosn_dop-rgb/guest?', 'sn_dop_020'), 'GeoSN', DE, regions('DE-SN'), .004, True),
 ('de-th', 'Turingia', 20, 512, 18, wms('https://www.geoproxy.geoportal-th.de/geoproxy/services/DOP?', 'th_dop'), 'GDI-Th', DE, regions('DE-TH'), .004, True),
 ('de-bb', 'Berlín y Brandeburgo', 20, 512, 18, wms('https://isk.geobasis-bb.de/mapproxy/dop20c/service/wms?', 'bebb_dop20c'), 'GeoBasis-DE/LGB, Geoportal Berlin', DE, regions('DE-BB','DE-BE'), .004, True),
 ('de-mv', 'Mecklemburgo-Pomerania', 20, 512, 18, wms('https://www.geodaten-mv.de/dienste/adv_dop?', 'mv_dop'), 'GeoBasis-DE/M-V', 'CC BY 4.0', regions('DE-MV'), .004, True),
 ('us', 'Estados Unidos', 120, 256, 16, 'https://basemap.nationalmap.gov/arcgis/rest/services/USGSImageryOnly/MapServer/tile/{z}/{y}/{x}', 'USGS', 'Dominio público', country('USA', (-179.9, 18, -66, 72)), .08, True),
]
# Si el servidor no contesta. El Instituto Geográfico Nacional cubre toda Bélgica.
IGN = {'url': wms('https://wms.ngi.be/inspire/ortho/service?', 'orthoimage_coverage'), 'credito': 'IGN/NGI', 'licencia': 'CC BY 4.0'}
RESERVA = {'be-vl': IGN, 'be-wa': IGN}
out = []
for id, place, cm, px, mz, url, credit, lic, g, tol, seen in S:
    g = coast(g).simplify(tol)
    polys = [p for p in (g.geoms if hasattr(g, 'geoms') else [g]) if p.geom_type == 'Polygon' and p.area > (4e-5 if tol < .02 else .02)]
    assert polys, id
    rings = [[round(v, 4) for c in p.exterior.coords[:-1] for v in c] for p in polys]
    out.append({'id': id, 'sitio': place, 'cm': cm, 'px': px, 'zoom': mz, 'url': url, 'credito': credit, 'licencia': lic, **({} if seen else {'visto': False}), **({'reserva': RESERVA[id]} if id in RESERVA else {}), 'bordes': rings})
    print(id, len(rings), sum(len(r) // 2 for r in rings))
os.makedirs(os.path.dirname(OUT), exist_ok=True)
json.dump({'fuentes': out}, open(OUT, 'w'), ensure_ascii=False, separators=(',', ':'))
print(os.path.getsize(OUT))
