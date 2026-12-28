#!/usr/bin/env python3
"""Junta las guías en assets/saber/guias.json y las comprueba.

Falla si un enlace, un vídeo, una página o un tema no existen. Y enseña cada
número que no sale en las páginas citadas, para revisarlo a mano (-v).
"""
import glob, gzip, json, os, re, runpy, sys
H = os.path.dirname(os.path.abspath(__file__)); A = os.path.join(H, '..', '..', '..', 'assets', 'saber')
TOPICS = [
    ('salud', 'Heridas y enfermedades', 'Hemorragias, infecciones, quemaduras, huesos rotos.'),
    ('hierbas', 'Preparar plantas', 'Recoger, secar, pesar e infusionar.'),
    ('agua', 'Agua', 'Encontrarla, limpiarla, recogerla y guardarla.'),
    ('fuego', 'Fuego', 'Con lluvia, con nieve y sin mechero.'),
    ('refugio', 'Refugio', 'Dónde y cómo dormir a cubierto.'),
    ('frio', 'Frío y nieve', 'Ropa, hipotermia, hielo y aludes.'),
    ('construir', 'Construir tu casa', 'Tierra, troncos, paja y tiendas que se desmontan.'),
    ('comida', 'Conseguir comida', 'Qué buscar primero y cómo limpiar la pieza.'),
    ('trampas', 'Trampas y pesca', 'En río, en mar y en tierra.'),
    ('conservar', 'Conservar comida', 'Secar, ahumar, salar, fermentar y embotar.'),
    ('huerto', 'Cultivar', 'Del césped a la despensa, con calendario belga.'),
    ('animales', 'Criar animales', 'Gallinas, abejas y peces.'),
    ('casa', 'Aguantar en casa', 'Sin luz, sin gas o sin agua.'),
    ('higiene', 'Higiene', 'No enfermar cuando falta el agua.'),
    ('orientacion', 'Orientarse', 'Sin cobertura: sol, estrellas, mapa y brújula.'),
    ('senales', 'Pedir rescate', 'Que te vean y te oigan.'),
    ('campamento', 'Campamento y herramientas', 'Cocinar, cortar y organizarse fuera.'),
    ('cuerdas', 'Nudos y cuerdas', 'Atar, amarrar y mover peso.'),
    ('nuclear', 'Nuclear y químico', 'Meterse dentro, cerrar y esperar.'),
]
G = [g for f in sorted(glob.glob(H + '/[a-z]_*.py')) for g in runpy.run_path(f)['G']]
VIDEOS = {
    'frio_hipotermia': ['ntis-ava11657vnb1'], 'frio_congelacion': ['dod-dimoc-65021'],
    'frio_ropa': ['faa-survival-1'], 'frio_refugio_nieve': ['111-fb-220', 'inuit-iglu'], 'orientar_mapa': ['dod-dimoc-29407'], 'agua_lluvia': ['bidon-lluvia'],
    'huerto_empezar': ['victory_garden'], 'conservar_botes': ['ak-fnh-01281-1', 'ak-fnh-01281-2', 'ak-fnh-01290', 'ak-fnh-01284-3'],
    'campamento_montar': ['dod-dimoc-28925'], 'salud_calor': ['faa-survival-2'], 'comida_nasa': ['nasa-embudo', 'mosela-anguilas'], 'cuerda_nudos': ['nudos-ejercito', 'nudo-amarre'],
    'conservar_secar': ['ak-fnh-01285-1', 'ak-fnh-01285-2', 'ak-fnh-01285-3', 'ak-fnh-01287-2'],
    'comida_red': ['mosela-redes', 'rin-redes'], 'trampa_palangre': ['mosela-anguilas'], 'trampa_recorrido': ['trampas-brao'], 'trampa_arroyo': ['trampas-brao'],
    'construir_troncos': ['tablas-sierra', 'entramado', 'hacha-2'], 'construir_tierra': ['barro-1'], 'construir_adobe': ['barro-ladrillos', 'superadobe'],
    'construir_paja': ['pared-paja'], 'construir_tienda': ['grass-nomadas'], 'construir_chimenea': ['horno-comunal'],
    'herramienta_curtir': ['corteza-roble', 'cuero-1', 'cuero-2'], 'campamento_cuchillo': ['piedra-afilar', 'hacha-1'], 'campamento_pan': ['pan-arena', 'pan-comunal'],
    'herramienta_jabon': ['ceniza-lejia', 'colada-ceniza'], 'huerto_patata': ['patata-arado'], 'conservar_grano': ['trillar', 'ratoneras'],
    'cuerda_plantas': ['cesto-mimbre', 'cesto-zarza'], 'hierbas_secar': ['ak-fnh-01285-4'], 'fuego_preparar': ['faa-survival-3', 'lenera'],
}
for g in G:
    if g['id'] in VIDEOS: g['videos'] = VIDEOS[g['id']]
ids = {g['id'] for g in G}
bad = []
if len(ids) != len(G): bad.append('ids repetidos')
topics = {t[0] for t in TOPICS}
vids = {v['id'] for v in json.load(open(A + '/videos.json'))['videos']} if os.path.exists(A + '/videos.json') else None
cards = {m['id'] for m in json.load(open(A + '/manuales.json'))['manuales']}
pages = {}
def text(k, p):
    if k not in pages:
        d = json.loads(gzip.open(f'{A}/manuales/{k}.json.gz').read()); pages[k] = {}
        for x in d['pasajes']: pages[k][x[0]] = pages[k].get(x[0], '') + ' ' + x[2] + ' ' + x[3]
    return pages[k].get(p)
num = lambda s: {float(x.replace('.', '').replace(',', '.') if re.fullmatch(r'\d{1,3}(\.\d{3})+', x) else x.replace(',', '.')) for x in re.findall(r'\d+(?:[.,]\d+)*', s) if x.count('.') + x.count(',') < 3 and re.fullmatch(r'\d+([.,]\d+)?|\d{1,3}(\.\d{3})+', x)}
loose = 0
for g in G:
    if g['tema'] not in topics: bad.append(f"{g['id']}: tema {g['tema']}")
    for x in g.get('ver', []):
        if x not in ids: bad.append(f"{g['id']}: ver {x}")
    if vids is not None:
        for x in g.get('videos', []):
            if x not in vids: bad.append(f"{g['id']}: vídeo {x}")
    t = ''
    for s in g['fuentes']:
        if len(s) > 1 and isinstance(s[1], int):
            if s[0] not in cards: bad.append(f"{g['id']}: manual {s[0]}"); continue
            y = text(*s[:2])
            if y is None: bad.append(f"{g['id']}: {s} sin página")
            else: t += y
        elif len(s) > 1 and s[1] is None: bad.append(f"{g['id']}: fuente {s} sin página")
    have = num(t); web = [s[0] for s in g['fuentes'] if len(s) < 2 or not isinstance(s[1], int)]
    miss = [n for n in sorted(num(' '.join(g['pasos'] + g.get('ojo', []) + g.get('trucos', [])))) if n > 2 and n != 112 and not any(abs(n - h) <= 0.12 * n for h in have)]
    if miss:
        loose += len(miss)
        if '-v' in sys.argv: print(g['id'], miss, web)
if bad: print('\n'.join(bad)); sys.exit(1)
order = {t[0]: i for i, t in enumerate(TOPICS)}
G.sort(key=lambda g: order[g['tema']])
json.dump(dict(revisado='2026-12-28', temas=[dict(id=a, titulo=b, de=c) for a, b, c in TOPICS], guias=G), open(A + '/guias.json', 'w'), ensure_ascii=False, separators=(',', ':'))
print(len(G), 'guías', os.path.getsize(A + '/guias.json') // 1024, 'KB; números sin página:', loose)
