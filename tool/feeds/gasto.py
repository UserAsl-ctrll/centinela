"""Cuántos datos gasta el sondeo en un día, simulado minuto a minuto con los
tamaños y las horas de publicación reales de la sonda y las mismas reglas que
lib/modules/watch/feeds/poller.dart. Es un cálculo, no una medida en un móvil."""
import datetime as dt
import zlib

NIVELES = {'critical': (15, 45), 'normal': (45, 180), 'slow': (240, 720)}
ABRIR = 5 * 1024  # abrir la conexión cifrada y las cabeceras
MB = 1048576


def dia(items, result, titles, tope=36, primera=1, resto=1, niveles=tuple(NIVELES), c304=True):
    at = dt.datetime.fromisoformat(result['at'])
    n = {x['id']: x['n'] for x in result['items'] if x.get('ok')}
    estado = {}
    for x in items:
        hace = [(at - dt.datetime.fromisoformat(t['d'].replace('Z', '+00:00'))).total_seconds() / 60 for t in titles.get(x['id'], []) if t['d']]
        cada = NIVELES[x['level']][0]
        estado[x['id']] = {'pub': [1440 - m for m in hace if 0 <= m <= 1440], 'toca': zlib.crc32(x['id'].encode()) % 1000 / 1000 * cada, 'vista': 0, 'estira': 1.0}
    gastado, veces, por = 0, 0, dict.fromkeys(NIVELES, 0)
    for t in range(1440):
        lista = [x for x in items if x['level'] in niveles and estado[x['id']]['toca'] <= t]
        lista.sort(key=lambda x: (x['level'] != 'critical', -(t - estado[x['id']]['toca']) / NIVELES[x['level']][0]))
        for x in lista:
            alta = x['level'] == 'critical'
            if not alta and gastado > tope * MB * (0.2 + 0.8 * t / 1440):
                continue
            s = estado[x['id']]
            nuevas = sum(s['vista'] < p <= t for p in s['pub'])
            pesa = x['kb'] * 1024
            if x['top']:  # deja de leer al llegar a lo ya visto
                pesa = min(pesa, 10240 + (nuevas + 3) * pesa / n[x['id']])
            gastado += ABRIR + (pesa if nuevas or not (c304 and x['c304']) else 0)
            veces += 1
            por[x['level']] += 1
            s['vista'] = t
            s['estira'] = max(1, s['estira'] * 0.6) if nuevas else min(6, s['estira'] * 1.4)
            cada, max_ = NIVELES[x['level']]
            s['toca'] = t + min(cada * s['estira'], max_) * (primera if alta else resto)
    cuantas = {k: sum(x['level'] == k for x in items) for k in NIVELES}
    return gastado / MB, veces, {k: por[k] / max(1, cuantas[k]) for k in NIVELES}


def tabla(items, result, titles):
    casos = [
        ('Wifi, modo normal', {}),
        ('Datos móviles', {'tope': 15, 'primera': 2, 'resto': 3}),
        ('Batería baja', {'tope': 10, 'primera': 4, 'resto': 6, 'niveles': ('critical', 'normal')}),
        ('Si no hubiera tope', {'tope': 10 ** 6}),
        ('Sin tope ni «sin cambios» (304)', {'tope': 10 ** 6, 'c304': False}),
    ]
    es = lambda v, d=0: f'{v:.{d}f}'.replace('.', ',')
    out = ['| Situación | MB al día | Lecturas | Veces al día: alta | normal | baja |', '|---|---:|---:|---:|---:|---:|']
    for name, kw in casos:
        mb, veces, por = dia(items, result, titles, **kw)
        out.append(f'| {name} | {es(mb)} | {veces} | {es(por["critical"])} | {es(por["normal"])} | {es(por["slow"], 1)} |')
    return out
