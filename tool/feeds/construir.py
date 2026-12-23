#!/usr/bin/env python3
"""Hace assets/intel/feeds.json y docs/FUENTES.md con lo que respondió en la sonda.

Uso: python3 -I construir.py CANDIDATAS RESULTADO.json [RESULTADO_ANTERIOR.json…] FEEDS.json FUENTES.md
Solo entra lo que respondió con algo de los últimos 14 días en la última
sonda (y en las anteriores que la incluyeran).
"""
import collections
import json
import pathlib
import re
import sys

# Fuera a mano, con el motivo.
FUERA = {
    'vrt-en': 'sirve el mismo mapa que VRT', 'sr-en': 'solo responde en sueco', 'delfi-en': 'solo responde en lituano',
    'i24': 'solo responde el mapa en francés', 'n1-rs': 'solo responde en serbio, y N1 ya sale por Balkan Insight',
    'who-emro': '2 MB por lectura', 'imec': '0,9 MB por lectura y sin 304', 'cert-at': '0,4 MB por lectura',
    'rapid7': '0,45 MB por lectura', 'kommersant': '0,57 MB por lectura y sin 304', 'reliefweb-dis': 'igual que ReliefWeb',
    'google-ti': '0,36 MB por lectura y sin 304', 'cdc-mmwr': '0,37 MB por lectura y sin 304',
    'cdc': '0,3 MB por lectura y sin 304; quedan sus avisos de viaje',
    'edf': 'solo previsiones de producción', 'telenet': 'casi todo fútbol y tarifas', 'brusselsairlines': 'casi todo publicidad',
    '7sur7': 'mismo dueño y titulares que HLN', 'dhnet': 'mismo dueño que La Libre', 'c4isrnet': 'mismo dueño y titulares que Defense News',
    'hln': 'mismo dueño que De Morgen; sobre todo sucesos', 'theloc-se': 'poco de lo que se busca', 'theloc-de': 'poco de lo que se busca',
    'rfi-fr': 'mismos textos que France 24', 'nzz': 'solo de pago', 'independent': 'sobra prensa británica',
    'fox': 'sobra prensa de EE. UU.', 'abcnews': 'sobra prensa de EE. UU.', 'cbs': 'sobra prensa de EE. UU.', 'nbc': 'sobra prensa de EE. UU.',
    'marketwatch': 'bolsa del día', 'investing': 'bolsa del día', 'lavanguardia': 'sobra prensa española', 'eldiario': 'sobra prensa española',
    'elconfidencial': 'sobra prensa española', 'galaxiamilitar': 'copia de otros', 'taskpurpose': 'poco de lo que se busca',
    'militarytimes': 'mismo dueño que Defense News', '19fortyfive': 'opinión', 'heritage': 'opinión', 'quincy': 'ya sale Responsible Statecraft',
    'icelandreview': 'poco de lo que se busca', 'aviandiary': 'recopilación de otros', 'virology': 'poco de lo que se busca',
    'newscientist': 'divulgación', 'nejm': 'investigación clínica', 'databreaches': 'recopilación de otros', 'schneier': 'opinión',
    'sofiaglobe': 'ya sale Novinite', 'protothema': 'ya sale Kathimerini', 'rigzone': 'poco de lo que se busca',
}
IDIOMA = {'osw': 'pl', 'topwar': 'ru', 'mod-ua': 'uk', 'swp': 'de', 'paho': 'es', 'mfa-be': 'nl', 'luminus': 'nl', 'portrotterdam': 'nl'}
NOMBRE = {'oecd': 'OCDE (blog de economía)'}
# Medios públicos con independencia de redacción: se dice quién los paga, pero
# no se les trata como la voz de su gobierno. El mismo criterio para todos.
PUBLICOS = {
    'bbc-mundo', 'bbc', 'bbc-europe', 'bbc-africa', 'bbc-ru', 'dw', 'dw-es', 'f24-es', 'france24-en', 'franceinfo', 'rfi-fr', 'rfi-en',
    'rfi-afrique', 'rtve', 'efe', 'vrt', 'rtbf', 'rte', 'swissinfo', 'tagesschau', 'orf', 'nos', 'rtp', 'polskieradio', 'tvpworld', 'pap',
    'err', 'lsm', 'lrt', 'yle', 'svt', 'sr-en', 'nrk', 'dr', 'czradio', 'suspilne', 'cbc', 'abc-au', 'rnz', 'nhk', 'yonhap', 'yonhap-nk',
    'focustaiwan', 'agenciabrasil', 'radiookapi',
}
LICENCIAS = {
    'titular': 'Titular, entradilla corta y enlace; los derechos son del medio. Sirve para uso personal. Para cobrar por la app hay que revisar las condiciones de cada uno.',
    'ue': 'Reutilización permitida citando la fuente (Decisión 2011/833/UE), también comercial, salvo que la página diga otra cosa.',
    'ogl': 'Open Government Licence v3 (Reino Unido): también comercial, citando la fuente.',
    'eeuu': 'Obra del Gobierno federal de EE. UU.: dominio público, también comercial.',
    'oficial': 'Comunicado oficial: se cita y se enlaza. Uso comercial sin confirmar.',
    'prensa': 'Nota de prensa de empresa, pensada para difundirse. Se cita y se enlaza.',
}
BLOQUES = {
    'euNato': 'Europa y OTAN', 'us': 'EE. UU. y Canadá', 'russia': 'Rusia', 'china': 'China', 'iran': 'Irán', 'turkey': 'Turquía', 'india': 'India',
    'arab': 'Mundo árabe', 'latam': 'América Latina', 'africa': 'África', 'asia': 'Asia-Pacífico', 'intl': 'Internacional',
}
TIPOS = {'media': 'Medio', 'agency': 'Agencia', 'official': 'Oficial', 'company': 'Empresa', 'thinktank': 'Centro de análisis', 'scientific': 'Ciencia'}
CAPAS = {
    'military': 'Militar', 'hybrid': 'Híbrido', 'cyber': 'Ciber', 'political': 'Política', 'social': 'Social', 'economic': 'Economía',
    'energy': 'Energía', 'cbrn': 'Química y nuclear', 'health': 'Salud', 'natural': 'Naturaleza', 'space': 'Espacio',
}
NIVELES = {'critical': 'Alta', 'normal': 'Normal', 'slow': 'Baja'}


def licencia(x):
    if x['type'] == 'company':
        return 'prensa'
    if x['type'] in ('official', 'scientific'):
        u = x['site']
        if '.europa.eu' in u:
            return 'ue'
        if '.gov.uk' in u:
            return 'ogl'
        if x.get('cc') == 'US' and re.search(r'\.(gov|mil)(/|$)', u):
            return 'eeuu'
        if x['type'] == 'official':
            return 'oficial'
    return 'titular'


def main():
    *_, feeds_out, doc_out = sys.argv
    results = [json.loads(pathlib.Path(p).read_text()) for p in sys.argv[2:-2]]
    last = {x['id']: x for x in results[0]['items']}
    sys.path.insert(0, str(pathlib.Path(__file__).parent))
    import sonda
    items, dead, tally = [], [], collections.Counter()
    for c in sonda.candidates(sys.argv[1]):
        r = last.get(c['id'])
        others = [y for o in results[1:] for y in o['items'] if y['id'] == c['id']]
        if c['id'] in FUERA:
            tally['fuera a mano'] += 1
            continue
        if not r or not r.get('d14') or any(not o.get('d14') for o in others):
            why = (r or {}).get('tried') or [['', 'sin probar']]
            dead.append((c['name'], 'su robots.txt no lo permite' if any(t[1] == 'robots' for t in why) and not (r or {}).get('ok') else 'no respondió con algo reciente'))
            tally[dead[-1][1]] += 1
            continue
        pub = c['id'] in PUBLICOS
        x = {
            'id': c['id'], 'name': NOMBRE.get(c['id'], c['name']), 'url': r['feed'], 'web': c['site'], 'lang': IDIOMA.get(c['id'], c['lang']),
            'bloc': c['bloc'], 'cc': c['cc'], 'type': c['type'], 'layers': c['layers'].split(','), 'rel': c['rel'], 'level': c['lvl'],
            'lic': licencia({**c}), 'kb': max(1, round(r['wire'] / 1024)), 'c304': r.get('cond') == 304,
        }
        if c.get('owner'):
            x['owner'] = c['owner']
        if c.get('stake'):
            x['public' if pub else 'stake'] = c['stake']
        items.append(x)
    same = [u for u, n in collections.Counter(x['url'] for x in items).items() if n > 1]
    assert not same, same
    head = json.dumps({'v': 1, 'checked': results[0]['at'][:10], 'licenses': LICENCIAS}, ensure_ascii=False)[:-1]
    pathlib.Path(feeds_out).write_text(
        head + ',\n"items": [\n' + ',\n'.join(json.dumps(x, ensure_ascii=False, separators=(',', ':')) for x in items) + '\n]}\n', encoding='utf-8')
    pathlib.Path(doc_out).write_text(documento(items, dead, results[0]['at'][:10]), encoding='utf-8')
    print(len(items), 'fuentes;', dict(tally))
    print(collections.Counter(x['bloc'] for x in items), collections.Counter(x['level'] for x in items), collections.Counter(x['type'] for x in items))
    print(collections.Counter(l for x in items for l in x['layers']))


def documento(items, dead, at):
    C = collections.Counter
    n = len(items)
    pct = lambda k: f'{100 * k / n:.0f} %'
    b, t, l = C(x['bloc'] for x in items), C(x['type'] for x in items), C(y for x in items for y in x['layers'])
    out = [
        '# Fuentes', '',
        '<!-- Generado por tool/feeds/construir.py: no se edita a mano. -->', '',
        f'{n} fuentes comprobadas en vivo el {at}: cada una respondió, se pudo leer y tenía algo de los últimos 14 días. '
        'De cada noticia se guarda el titular, una entradilla corta y el enlace; nunca el texto. '
        'Si el robots.txt de una web no permite leer su feed, no se lee. Los medios sancionados en la UE no entran (ver `lib/core/sanctions.dart`).', '',
        'La comprobación se hizo desde los servidores de GitHub. Una web que rechace esos servidores puede funcionar desde un móvil, '
        'pero como no se ha podido comprobar, no está.', '',
        '## Equilibrio', '', '| Bloque | Fuentes | |', '|---|---:|---:|',
        *[f'| {BLOQUES[k]} | {v} | {pct(v)} |' for k, v in b.most_common()], '',
        'El número no es el peso: al contar orígenes, todos los medios de un mismo bloque e idioma cuentan como uno, y quien habla por un Estado o una empresa '
        'cuenta como «dice», no como prueba.', '',
        '| Tipo | Fuentes |', '|---|---:|', *[f'| {TIPOS[k]} | {v} |' for k, v in t.most_common()], '',
        '| Capa | Fuentes que la miran |', '|---|---:|', *[f'| {CAPAS[k]} | {v} |' for k, v in l.most_common()], '',
        '## Lista', '',
        'Fiabilidad (escala A–F, la misma vara para todos): A, organismo técnico; B, redacción independiente o gobierno contando lo suyo; '
        'C, medio estatal, alineado o con menos controles; D, propaganda o errores frecuentes. «Parte» dice de quién habla en nombre; «pública», '
        'quién paga a un medio con redacción independiente.', '',
    ]
    for k, _ in b.most_common():
        out += [f'### {BLOQUES[k]}', '', '| Fuente | País | Idioma | Tipo | Capas | Fiab. | Frecuencia | Parte o dueño | Condiciones |', '|---|---|---|---|---|---|---|---|---|']
        for x in sorted((x for x in items if x['bloc'] == k), key=lambda x: (list(TIPOS).index(x['type']), x['name'].lower())):
            who = []
            if x.get('stake'):
                who.append('la propia empresa o sector' if x['stake'] == 'company' else f'parte: {x["stake"]}')
            if x.get('public'):
                who.append(f'pública: {x["public"]}')
            if x.get('owner'):
                who.append(f'dueño: {x["owner"]}')
            out.append(f'| [{x["name"]}]({x["web"]}) | {x["cc"]} | {x["lang"]} | {TIPOS[x["type"]]} | {", ".join(CAPAS[y] for y in x["layers"])} | '
                       f'{x["rel"].upper()} | {NIVELES[x["level"]]} | {"; ".join(who)} | {x["lic"]} |')
        out.append('')
    out += ['## Condiciones', '', *[f'- **{k}**: {v}' for k, v in LICENCIAS.items()], '',
            '## Probadas y descartadas', '',
            f'{len(dead)} candidatas no entraron por no responder con algo reciente o porque su robots.txt no lo permite: '
            + ', '.join(f'{a}{" (robots)" if "robots" in w else ""}' for a, w in dead) + '.', '',
            'Otras respondieron y se dejaron fuera a mano; el motivo está en `tool/feeds/construir.py`.', '']
    return '\n'.join(out)


if __name__ == '__main__':
    main()
