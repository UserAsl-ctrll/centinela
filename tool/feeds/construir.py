#!/usr/bin/env python3
"""Hace assets/intel/feeds.json y docs/FUENTES.md con lo que respondió en la sonda.

Uso: python3 -I construir.py CANDIDATAS RESULTADO.json [RESULTADO_ANTERIOR.json…] FEEDS.json FUENTES.md
Solo entra lo que respondió con algo de los últimos 14 días en la última
sonda y, si se probó más veces, al menos en dos.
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
    'technode': '1,9 MB por lectura', 'neftegaz': '1,9 MB por lectura', 'prensalibre': '1 MB por lectura', 'hurriyet-w': 'igual que Hürriyet y pesa más',
    'bloomberglinea': '0,26 MB por lectura y sin 304', 'firstpost': 'demasiado ruido', 'deccanherald': 'noticias locales', 'scroll-in': 'noticias locales',
    'medyascope': 'política de casa', 'belsat': 'solo responde en bielorruso', 'sfen': 'casi sin noticias', 'eid': 'casi sin noticias',
    'wattagnet': 'casi sin noticias', 'newsmedical': 'investigación clínica', 'medrxiv-id': 'estudios sin revisar', 'sciencedaily-id': 'divulgación',
    'armytech': 'publicidad de proveedores', 'navaltech': 'publicidad de proveedores', 'energylive': 'poco de lo que se busca', 'runrunes': 'política de casa',
    'fontanka': 'sucesos locales', 'mk-ru': 'sucesos y tabloide', 'businessline': 'bolsa del día', 'et-intl': 'sobra prensa india', 'gov-hk': 'avisos locales',
    'hespress': 'noticias locales', 'akipress': 'noticias locales', 'ghanaweb': 'noticias locales', 'vanguard-ng': 'noticias locales',
    'medicalxpress': 'investigación clínica', 'semafor': '0,3 MB por lectura y sin 304', 'amwaj': '0,27 MB por lectura y sin 304', 'siemens': '0,26 MB por lectura y sin 304',
    'infobae': '0,26 MB por lectura y sin 304', 'lanacion-ar': '0,3 MB por lectura y sin 304', 'news24': 'noticias locales', 'latercera': '0,22 MB por lectura y sin 304',
    'khaleej': 'noticias locales', 'aerotime': 'poco de lo que se busca', 'nrc': '0,18 MB por lectura y sin 304', 'g1': '0,19 MB por lectura y sin 304',
    'supplychainbrain': 'mucho artículo patrocinado', 'elcomercio-pe': '0,17 MB por lectura y sin 304', 'huntress': 'publicidad propia', 'proofpoint': 'publicidad propia',
    'bbc-europe': 'repite BBC News', 'telegraph': 'sobra prensa británica', 'irishtimes': 'noticias locales', 'liberation': 'sobra prensa francesa', 'lefigaro': 'sobra prensa francesa',
    'faz': 'sobra prensa alemana', 'ntv-de': 'sobra prensa alemana', 'welt': 'mismo dueño que Politico', 'elmundo': 'sobra prensa española', 'rtve': 'sobra prensa española',
    'corriere': 'sobra prensa italiana', 'dutchnews': 'noticias locales', 'volkskrant': 'mismo dueño que De Morgen', 'rmf24': 'sobra prensa polaca', 'nieuwsblad': 'mismo dueño que De Standaard',
    'romania-insider': 'ya sale Digi24', 'newsmaker-md': 'ya sale IPN Moldavia', 'czradio': 'ya sale ČTK', 'israelhayom': 'sobra prensa israelí', 'euronews': 'ya sale en español',
    'bruzz': 'noticias locales', 'ansa': 'ya sale en inglés', 'lemonde': 'ya sale en inglés', 'difesaonline': 'opinión', 'covertshores': 'casi sin noticias',
    'overtdefense': 'casi sin noticias', 'merics': 'casi sin noticias', 'fiia': 'casi sin noticias', 'prif': 'casi sin noticias', 'disinfolab': '0,4 MB por lectura',
    'no10': 'ya salen Exteriores y Defensa', 'elysee': 'agenda del presidente', 'moncloa': 'agenda del Gobierno', 'admin-ch': 'casi todo política interna',
    'wapo': 'sobra prensa de EE. UU.', 'csmonitor': 'sobra prensa de EE. UU.', 'thehill': 'política interna', 'theintercept': 'opinión', 'pbs': 'sobra prensa de EE. UU.',
    'justsecurity': 'opinión jurídica', 'kff': 'política interna', 'globalnews-ca': 'ya sale CBC', 'airandspace': 'ya hay bastante defensa de EE. UU.', 'gao': 'política interna',
    'wh-actions': 'repite Casa Blanca', 'dod-releases': 'repite Pentágono', 'af-mil': 'poco de lo que se busca', 'fda': 'retirada de productos en EE. UU.', 'eos': 'divulgación',
    'nasaspaceflight': 'solo lanzamientos', 'krebs': 'casi sin noticias', 'wired-sec': 'divulgación', 'scmedia': 'sobra prensa ciber', 'google-sec': 'casi sin noticias',
    'lockheed': 'publicidad propia', 'boeing': 'publicidad propia', 'nvidia': 'publicidad propia', 'solvay': 'publicidad propia', 'syensqo': 'publicidad propia',
    'cisa-news': 'repite CISA: avisos', 'certfr': 'cientos de avisos de programas; quedan sus alertas', 'incibe': 'cientos de avisos de programas',
    'cccs': 'cientos de avisos de programas', 'bsi': 'cientos de avisos de programas', 'ncsc-nl': 'cientos de avisos de programas', 'utilitydive': 'política interna',
    'eetimes': 'poco de lo que se busca', 'semieng': 'poco de lo que se busca', 'carbonbrief': 'divulgación', 'nature-news': 'investigación', 'flutrackers': 'foro',
    'rfi-en': 'repite a otra del mismo dueño', 'franceinfo': 'repite a otra del mismo dueño', 'lecho': 'repite a otra del mismo dueño',
    'nu': 'repite a otra del mismo dueño', 'bbc-ru': 'repite a otra del mismo dueño', 'defence24-en': 'repite a otra del mismo dueño',
    'ynet': 'repite a otra del mismo dueño', 'bloomberg-mk': 'repite a otra del mismo dueño', 'volexity': 'repite a otra del mismo dueño',
    'certfr-cti': 'repite a otra del mismo dueño',
    'orf': 'ya hay bastante de ese país', 'rtp': 'ya hay bastante de ese país', 'sz': 'ya hay bastante de ese país',
    'kyivpost': 'ya hay bastante de ese país', 'nv-ua': 'ya hay bastante de ese país', 'censor': 'ya hay bastante de ese país',
    'unn': 'ya hay bastante de ese país', 'charter97': 'ya hay bastante de ese país', 'defensacom': 'ya hay bastante de ese país',
    'esut': 'ya hay bastante de ese país', 'analisidifesa': 'ya hay bastante de ese país', 'bundesreg': 'ya hay bastante de ese país',
    'smh': 'ya hay bastante de ese país', 'mainichi': 'ya hay bastante de ese país', 'philstar': 'ya hay bastante de ese país',
    'inquirer': 'ya hay bastante de ese país', 'rnz': 'ya hay bastante de ese país', 'iraqinews': 'ya hay bastante de ese país',
    'gulfbusiness': 'ya hay bastante de ese país', 'timesofoman': 'ya hay bastante de ese país', 'ng-ru': 'ya hay bastante de ese país',
    'verstka': 'ya hay bastante de ese país', 'dakaractu': 'ya hay bastante de ese país', 'eswatini': 'ya hay bastante de ese país',
    '14ymedio': 'ya hay bastante de ese país', 'stimson': 'ya hay bastante de ese país', 'smallwars': 'ya hay bastante de ese país',
    'mwi': 'ya hay bastante de ese país', 'cepa': 'ya hay bastante de ese país', 'defensescoop': 'ya hay bastante de ese país',
    'defenseone': 'ya hay bastante de ese país', 'gnw-fr': 'ya hay bastante de ese país', 'gnw-de': 'ya hay bastante de ese país',
    'seatrade': 'ya hay bastante de ese país',
    'navylookout': 'poco de lo que se busca', 'defence-blog': 'poco de lo que se busca', 'grandcontinent': 'poco de lo que se busca',
    'gcsp': 'poco de lo que se busca', 'armadaint': 'poco de lo que se busca', 'iris-fr': 'poco de lo que se busca',
    'dassault': 'poco de lo que se busca', 'bollore': 'poco de lo que se busca', 'nokia': 'poco de lo que se busca',
    'biontech': 'poco de lo que se busca', 'eenews': 'poco de lo que se busca', 'ea-gb': 'poco de lo que se busca',
    'totaltele': 'poco de lo que se busca', 'powertech': 'poco de lo que se busca', 'balkangreen': 'poco de lo que se busca',
    'cleanenergywire': 'poco de lo que se busca', 'pvmag': 'poco de lo que se busca', 'voxeu': 'poco de lo que se busca',
    'hellenicship': 'poco de lo que se busca', 'eba': 'poco de lo que se busca', 'severeweather': 'poco de lo que se busca',
    'chinadigital': 'poco de lo que se busca', 'sinocism': 'poco de lo que se busca', 'supplychaindive': 'poco de lo que se busca',
    'foodsafety': 'poco de lo que se busca', 'contagion': 'poco de lo que se busca', 'powermag': 'poco de lo que se busca',
    'ogj': 'poco de lo que se busca', 'lightreading': 'poco de lo que se busca', 'gnw-pharma': 'poco de lo que se busca',
    'timesca': 'poco de lo que se busca', 'astanatimes': 'poco de lo que se busca', 'navalgr': 'poco de lo que se busca',
    'kun-uz': 'poco de lo que se busca', 'valor': 'poco de lo que se busca', 'naval-br': 'poco de lo que se busca',
    'haitilibre': 'poco de lo que se busca', 'sixthtone': 'poco de lo que se busca',
    'security-affairs': 'ya hay bastante ciber', 'infosecmag': 'ya hay bastante ciber', 'sophos': 'ya hay bastante ciber',
    'arstechnica': 'ya hay bastante ciber', 'recordedfuture': 'ya hay bastante ciber', 'sentinellabs': 'ya hay bastante ciber',
    'hungarytoday': 'ya hay bastante de ese país', 'derstandard': 'ya hay bastante de ese país', 'slovakspectator': 'ya hay bastante de ese país',
    'publico-pt': 'ya hay bastante de ese país', 'rp-pl': 'ya hay bastante de ese país', 'dawn': 'ya hay bastante de ese país',
    'jakartapost': 'ya hay bastante de ese país', 'koreaherald': 'ya hay bastante de ese país', 'businessstandard': 'ya hay bastante de ese país',
    'shafaq': 'ya hay bastante de ese país',
    'world-grain': 'poco de lo que se busca', 'datacenterdynamics': 'poco de lo que se busca', 'luminus': 'poco de lo que se busca',
    'science-news': 'poco de lo que se busca', 'process': 'poco de lo que se busca', 'khaama': 'poco de lo que se busca',
    'abna': 'poco de lo que se busca', 'telesur': 'poco de lo que se busca', 'worldbank': 'poco de lo que se busca',
    'newarab': 'pesa mucho y aporta poco', 'thenational': 'pesa mucho y aporta poco', 'zamaneh': 'pesa mucho y aporta poco',
    # Respondieron a la sonda, pero no al motor de la app en tres pruebas seguidas.
    'lesoir': 'rechaza a la app (403)', 'detijd': 'rechaza a la app (403)', 'president-ua': 'rechaza a la app (403)', 'eia': 'rechaza a la app (403)',
    'belgium-news': 'rechaza a la app (403)', 'swift': 'rechaza a la app (403)', 'acsc': 'no contesta a tiempo a la app',
    'sofiaglobe': 'ya sale Novinite', 'protothema': 'ya sale Kathimerini', 'rigzone': 'poco de lo que se busca',
}
IDIOMA = {'osw': 'pl', 'topwar': 'ru', 'mod-ua': 'uk', 'swp': 'de', 'paho': 'es', 'mfa-be': 'nl', 'luminus': 'nl', 'portrotterdam': 'nl'}
# Pesan demasiado para mirarlas cada cuarto de hora.
NIVEL = {'twz': 'normal', 'cisa-adv': 'normal', 'whitehouse': 'normal', 'yonhap': 'normal', 'cgtn': 'normal'}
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


def nivel(c, r):
    # Las que pesan mucho y hay que bajar enteras, pocas veces al día: el tope
    # de datos es de todas.
    n = NIVEL.get(c['id'], c['lvl'])
    whole = r['wire'] / 1024 * (0.35 if r.get('sorted') else 1) * (0.5 if r.get('cond') == 304 else 1)
    return 'slow' if n == 'normal' and whole > 28 else n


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
        runs = [bool((r or {}).get('d14'))] + [bool(o.get('d14')) for o in others]
        # Tiene que responder ahora y, si se ha probado más veces, en dos al menos.
        if not runs[0] or (len(runs) > 1 and sum(runs) < 2):
            why = (r or {}).get('tried') or [['', 'sin probar']]
            dead.append((c['name'], 'su robots.txt no lo permite' if any(t[1] == 'robots' for t in why) and not (r or {}).get('ok') else 'no respondió con algo reciente'))
            tally[dead[-1][1]] += 1
            continue
        pub = c['id'] in PUBLICOS
        x = {
            'id': c['id'], 'name': NOMBRE.get(c['id'], c['name']), 'url': r['feed'], 'web': c['site'], 'lang': IDIOMA.get(c['id'], c['lang']),
            'bloc': c['bloc'], 'cc': c['cc'], 'type': c['type'], 'layers': c['layers'].split(','), 'rel': c['rel'], 'level': nivel(c, r),
            'lic': licencia({**c}), 'kb': max(1, round(r['wire'] / 1024)), 'n': r['n'], 'c304': r.get('cond') == 304, 'top': bool(r.get('sorted')),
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
    pathlib.Path(doc_out).write_text(documento(items, dead, results[0], json.loads(pathlib.Path(sys.argv[2]).with_name('titulares.json').read_text())), encoding='utf-8')
    print(len(items), 'fuentes;', dict(tally))
    print(collections.Counter(x['bloc'] for x in items), collections.Counter(x['level'] for x in items), collections.Counter(x['type'] for x in items))
    print(collections.Counter(l for x in items for l in x['layers']))


def documento(items, dead, result, titles):
    import gasto
    at = result['at'][:10]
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
        'Después el motor de la propia app leyó el catálogo entero tres veces (`tool/feeds/en_vivo_test.dart`), y se quitaron las que lo rechazaron las tres. '
        'La comprobación se hizo desde los servidores de GitHub. Una web que rechace esos servidores puede funcionar desde un móvil, '
        'pero como no se ha podido comprobar, no está.', '',
        '## Equilibrio', '', '| Bloque | Fuentes | |', '|---|---:|---:|',
        *[f'| {BLOQUES[k]} | {v} | {pct(v)} |' for k, v in b.most_common()], '',
        'El número no es el peso: al contar orígenes, todos los medios de un mismo bloque e idioma cuentan como uno, y quien habla por un Estado o una empresa '
        'cuenta como «dice», no como prueba.', '',
        '| Tipo | Fuentes |', '|---|---:|', *[f'| {TIPOS[k]} | {v} |' for k, v in t.most_common()], '',
        '| Capa | Fuentes que la miran |', '|---|---:|', *[f'| {CAPAS[k]} | {v} |' for k, v in l.most_common()], '',
        '## Cuántos datos gasta', '',
        *gasto.tabla(items, result, titles), '',
        'Es una simulación con los tamaños y las horas de publicación reales de la sonda (`tool/feeds/gasto.py`), no una medida en un móvil. '
        'Cuenta 5 kB por abrir cada conexión. El tope lo hace cumplir la app: 36 MB al día con wifi, 15 con datos móviles y 10 con batería baja; '
        'en modo vigilancia se permite el doble.', '',
        '**Con el tope de 40 MB no se puede leer todo cada hora.** Las de frecuencia alta se miran cada 15 a 45 minutos; las normales, unas siete '
        'veces al día, y las lentas, una. Si una normal trae novedades y sobran datos, se mira cada 45 minutos.', '',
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
