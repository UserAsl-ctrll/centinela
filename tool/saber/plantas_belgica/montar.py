#!/usr/bin/env python3
"""Fichas y fotos de plantas y setas de Bélgica que el inventario español no trae.

  python3 montar.py SALIDA_DE_bajar.py

Texto: Wikipedia en español (CC BY-SA 4.0), solo descripción, hábitat y toxicidad.
Nunca se guarda si algo se come: esas frases se quitan. Si Wikipedia en español o en
francés habla de toxicidad, la ficha avisa. Fotos: Commons, con su autor y licencia.
Escribe assets/saber/belgica.json.gz y assets/saber/belgica_fotos.bin (índice y fotos).
"""
import collections, gzip, json, os, re, struct, sys
SRC = sys.argv[1]; H = os.path.dirname(os.path.abspath(__file__)); A = H + '/../../../assets/saber'
I = re.I
EAT = re.compile(r'comestib|comer|culinari|cocina|ensalad|gastronom|infusi|aliment|condiment|sabor|consum|medicin|remedio|tisana|propiedades|indicad|tratamient|insuficien|cura\b|curar|efectos? parecid|principio activo|homeop|digest|diur[ée]|usos?\b|utiliza|emplea|flores de Bach|farmac', I)
TOX = re.compile(r'\b(t[óo]xic|venenos|envenena|intoxica|mortal|letal|irrita|dermatitis|fotosensib|al[ée]rgic|urticante)', I)
NOTOX = re.compile(r'(no (es|son|se considera|resulta)|sin ser|no conten\w+|atóxic|no t[óo]xic|metal|suelo|fitot|antit[óo]x|ant[íi]doto|tos irrit|bronquit|expectorante|calma|alivia|estomatitis|antiinflam)', I)
KILL = re.compile(r'\b(mortal|letal|muerte|muy t[óo]xic|altamente t[óo]xic|extremadamente|sumamente venen)', I)
FTOX = re.compile(r"\b(toxique|v[ée]n[ée]neu|mortel|empoisonn|intoxication|irritant|dermatite|photosensib)", I)
FNO = re.compile(r"(n'est pas|non toxique|atoxique|sans être|métaux|phytotox|antidote|contrepoison)", I)
FKILL = re.compile(r'\b(mortel|tr[èe]s toxique|tr[èe]s v[ée]n[ée]neu)', I)
FUNGI_WORD = re.compile(r'(aceae|ales)$')
SP = {tuple(x[1:2]): x for x in json.load(open(H + '/especies.json'))}


def sents(t):
    t = re.sub(r'=+[^=\n]+=+', '. ', t); t = re.sub(r'\[\d+\]|\u200b', '', t); t = re.sub(r'\s+', ' ', t)
    return [s.strip() for s in re.split(r'(?<=[a-záéíóúñ)»0-9][.;])\s+(?=[A-ZÁÉÍÓÚÑ«])', t) if len(s.strip()) > 12]


def sections(t):
    out = collections.OrderedDict(); cur = ''
    for l in t.split('\n'):
        m = re.match(r'^=+\s*(.*?)\s*=+$', l)
        if m: cur = m[1].lower(); continue
        out[cur] = out.get(cur, '') + ' ' + l
    return out


def cut(ss, n):
    o = []; k = 0
    for s in ss:
        if k + len(s) > n and o: break
        o.append(s); k += len(s)
    return ' '.join(o)


# Muy peligrosas de verdad, repasadas a mano. Que Wikipedia escriba «mortal» no basta:
# casi siempre habla de otra especie con la que se confunde.
DEADLY = {'Convallaria majalis', 'Phytolacca americana', 'Phytolacca acinosa', 'Prunus laurocerasus', 'Eranthis hyemalis',
          'Euphorbia lathyris', 'Senecio inaequidens', 'Senecio vulgaris', 'Heracleum mantegazzianum', 'Oenanthe aquatica', 'Oenanthe fistulosa', 'Paris quadrifolia',
          'Rhododendron ponticum', 'Galega officinalis'}
OWN = {'Heracleum mantegazzianum': 'Su savia con el sol causa quemaduras graves en la piel y puede dañar los ojos. No la toques: lava con agua y jabón y no te dé el sol.',
       'Convallaria majalis': 'Toda la planta es muy venenosa: afecta al corazón. Se confunde con el ajo de oso.',
       'Allium ursinum': 'Sus hojas se confunden con las del muguete y el cólquico, que matan.',
       'Eranthis hyemalis': 'Toda la planta es venenosa: afecta al corazón.',
       'Oenanthe aquatica': 'Venenosa, de un género con especies mortales. No toques las umbelíferas de agua.',
       'Oenanthe fistulosa': 'Venenosa, de un género con especies mortales. No toques las umbelíferas de agua.',
       'Senecio inaequidens': 'Daña el hígado, también en pequeñas cantidades repetidas y a través de la miel o el pienso.',
       'Senecio vulgaris': 'Daña el hígado, también en pequeñas cantidades repetidas.',
       'Paris quadrifolia': 'Toda la planta es venenosa, sobre todo la baya negra.',
       'Galega officinalis': 'Venenosa para el ganado y las personas: baja mucho el azúcar en sangre.',
       'Rhododendron ponticum': 'Toda la planta y su miel son venenosas: afectan al corazón y a los nervios.',
       'Prunus laurocerasus': 'Hojas y huesos sueltan cianuro. No la quemes ni la podes en un sitio cerrado.',
       'Phytolacca americana': 'Toda la planta es muy venenosa, sobre todo la raíz y las bayas.',
       'Phytolacca acinosa': 'Toda la planta es venenosa, sobre todo la raíz y las bayas.',
       'Coprinopsis atramentaria': 'Con alcohol, aunque sea días después, causa una intoxicación fuerte.'}


def build(x):
    es, fr = x.get('tes') or '', x.get('tfr') or ''
    sec = sections(es)
    des = ' '.join(v for k, v in sec.items() if re.search(r'descripci|caracter|morfolog|identific|reconoc', k))
    hab = ' '.join(v for k, v in sec.items() if re.search(r'h[áa]bitat|distribuci|ecolog|localiza', k))
    intro = sec.get('', '')
    clean = lambda t: [s for s in sents(t) if not EAT.search(s) and not re.search(r'fue descrit|publicad|sin[óo]nim|etimolog|epíteto|IUCN|\bISBN|Linneo', s)]
    D = clean(des) or clean(intro)[1:] ; D = D or clean(intro)
    B = clean(hab)
    warn = None; danger = 0
    for s in sents(es):
        if TOX.search(s) and not NOTOX.search(s) and len(s) < 420:
            other = re.search(r'confund|parecid|similar|mortales? (como|del g)', s, I)
            if not danger and not other: warn, danger = s, 1
    if not danger:
        for s in sents(fr):
            if FTOX.search(s) and not FNO.search(s) and len(s) < 420:
                danger = 1
        if danger: warn = 'Wikipedia en francés habla de toxicidad o irritación.'
    if x['corto'] in DEADLY: danger = 2
    warn = OWN.get(x['corto'], warn)
    if warn and not danger: danger = 1
    n = x.get('nombres', {})
    sci = x['corto']; seen = set(); names = []
    for a in [x.get('es', '')] + n.get('es', []) + n.get('alias', []):
        a = a.strip().strip('.'); f = a.lower()
        if not a or f in seen or f.split()[0] == sci.split()[0].lower() or not re.match(r'^[a-záéíóúñü]', f) or len(a) > 40 or sci.lower() in f or 'comestible' in f: continue
        if re.search(r'\b(L|Mill|subsp|var)\.', a): continue
        if re.fullmatch(r'[a-z-]+ [a-z-]+(us|um|is|ii|ens|ense)', f): continue
        seen.add(f); names.append(a[0].lower() + a[1:])
    # Primero el nombre que usa el propio artículo.
    low = es[:900].lower(); names.sort(key=lambda a: (low.find(a.lower()) if a.lower() in low else 9999))
    com = []
    for k, tag in (('fr', 'francés'), ('nl', 'neerlandés')):
        l = [q for q in [x.get(k, '')] + n.get(k, []) if q and q.lower() != sci.lower() and sci.split()[0].lower() != q.lower().split()[0]]
        l = list({z.lower(): z[0].lower() + z[1:] for z in reversed(l)}.values())[::-1][:3]
        com += l
    fungus = x['familia'] in FUN
    p = dict(cientifico=x['cientifico'], familia=x['familia'], nombres=names[:6] or ([com[0]] if com else []), grupo='hongo' if fungus else 'planta')
    if com: p['comunes'] = com
    d = cut(D, 900); h = cut(B, 420)
    if d: p['descripcion'] = d
    if h: p['habitat'] = h
    if danger: p.update(toxica=True, peligro=danger, aviso=warn)
    conf = [s for s in sents(es) if re.search(r'confund|confusi|(hojas|flores|especies?|planta|seta|sombrero)[^.]*\b(similar|parecid)\w* (a|al)\b', s, I) and not EAT.search(s) and len(s) < 350][:2]
    if conf: p['confusiones'] = conf
    p['fuente'] = dict(obra='Wikipedia en español (CC BY-SA 4.0)' if es else 'Wikidata (CC0)', pagina=0, autores='')
    link = [f"https://{l}.wikipedia.org/wiki/{t.replace(' ', '_')}" for l, t in (('es', x.get('wes')), ('fr', x.get('wfr'))) if t]
    if link: p['enlaces'] = link
    return p


raw = json.load(open(SRC + '/plantas.json'))
FUN = json.load(open(H + '/familias_hongos.json'))
out = []; idx = {}; blob = bytearray(); stat = collections.Counter()
for x in raw:
    p = build(x); f = x.get('foto'); has = f and os.path.exists(f"{SRC}/fotos/{f['clave']}.webp")
    if not (p.get('descripcion') or has):
        stat['fuera'] += 1; continue
    out.append(p); stat[p['grupo']] += 1; stat['tóxicas'] += bool(p.get('toxica')); stat['con texto'] += 'descripcion' in p
    if has:
        b = open(f"{SRC}/fotos/{f['clave']}.webp", 'rb').read()
        idx[f['clave']] = [len(blob), len(b), f['autor'], f['licencia'], f['url']]; blob += b; stat['fotos'] += 1
out.append(dict(cientifico='Cicuta virosa L.', familia='Apiaceae', nombres=['cicuta acuática'], comunes=['ciguë aquatique', 'waterscheerling'], grupo='planta', toxica=True, peligro=2,
    aviso='De las plantas más venenosas de Europa: un trozo de raíz puede matar en horas, con convulsiones. Llama al 112 aunque no haya síntomas.',
    descripcion='Hierba de agua, de 60 a 120 cm, sin pelos. Tallo hueco. Raíz gruesa y corta que, cortada a lo largo, tiene cámaras vacías y suelta un líquido amarillento: es su rasgo propio. Hojas divididas dos o tres veces en foliolos estrechos y aserrados. Flores blancas en umbelas redondas.',
    habitat='Orillas de charcas, acequias y turberas, a menudo entre carrizos. Rara, pero presente en Bélgica, sobre todo en Flandes.',
    confusiones=['Se ha confundido su raíz con la chirivía y el apio, y sus hojas con las de otras umbelíferas de agua.'],
    fuente=dict(obra='Ficha de Centinela, contrastada con Wikipedia', pagina=0, autores=''), enlaces=['https://es.wikipedia.org/wiki/Cicuta_virosa', 'https://fr.wikipedia.org/wiki/Cigu%C3%AB_aquatique']))
open(A + '/belgica.json.gz', 'wb').write(gzip.compress(json.dumps(dict(fuente='Plantas y setas más vistas en Bélgica (GBIF). Texto de Wikipedia en español (CC BY-SA 4.0), nombres de Wikidata (CC0).', especies=out), ensure_ascii=False, separators=(',', ':')).encode(), 9, mtime=0))
j = json.dumps(idx, ensure_ascii=False, separators=(',', ':')).encode()
open(A + '/belgica_fotos.bin', 'wb').write(struct.pack('<I', len(j)) + j + blob)
print(dict(stat), 'KB', os.path.getsize(A + '/belgica.json.gz') // 1024, 'fotos MB', round(len(blob) / 2**20, 1))
