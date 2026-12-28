#!/usr/bin/env python3
"""Monta los manuales que van en la app a partir de la salida de construir.py.

  python3 tool/saber/manuales/montar.py CARPETA_CON_JSON

1. Glosario: corrige los términos que el traductor no conoce (bowline → as de guía).
2. Medidas: añade el valor métrico, entre paréntesis, a pulgadas, pies, libras, °F…
3. Quita lo que no pinta nada en una app de supervivencia: armas, combate, evasión,
   veneno para peces, anuncios, índices y lenguaje racista de los libros viejos.
4. Marca con su corrección lo que hoy se sabe que hace daño. Lo marcado se lee, con
   el aviso, pero no se usa para contestar.
Escribe assets/saber/manuales/<id>.json.gz y assets/saber/manuales.json.
"""
import collections, glob, gzip, json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..', '..')
I = re.I

# (condición en inglés, patrón en español, sustituto)
GLOSS = [
    (r'bowline', r'\b(la |una |el |un )?(bolina|boliche|bowline)\b', lambda m: {'la ': 'el ', 'una ': 'un '}.get((m[1] or '').lower(), m[1] or '') + 'as de guía'),
    (r'clove hitch', r'\b(enganches?|nudos?|cabo|gancho) (de |del )?clavos?\b|\bclove hitch\b', 'ballestrinque'),
    (r'square knot', r'\bnudos? cuadrados?\b', 'nudo llano'),
    (r'half hitch', r'\b(medios? enganches?|medias? trabas?)\b', 'cotes'),
    (r'sheet bend', r'\b(sheet bend|curva de (la )?(hoja|sábana)|nudo de hoja)\b', 'vuelta de escota'),
    (r'canteen', r'\bcantina', 'cantimplora'),
    (r'\blitters?\b', r'\b(la |una )?(camada|basura|litera)(s?)\b', lambda m: (m[1] or '') + 'camilla' + m[3]),
    (r'\bcombs?\b', r'\bpeine(s?)\b', r'panal\1'),
    (r'\bpanales\b|\bcombs\b', r'\bpanals\b', 'panales'),
    (r'smoker', r'\bfumador(es)?\b', r'ahumador\1'),
    (r'kindling', r'\b(leña de encendido|encendido)\b', 'astillas'),
    (r'trench foot', r'\bpie de (zanja|la zanja)\b', 'pie de trinchera'),
    (r'\bcasing', r'\b(carcasa|cubierta)(s?)\b', r'entubado\2'),
    (r'carcass', r'\bcadáver(es)?\b', r'canal\1'),
    (r'fallout', r'\blas consecuencias\b', 'la lluvia radiactiva'),
    (r'fallout', r'\bconsecuencias\b', 'lluvia radiactiva'),
    (r'lean-?to', r'\b(lean[- ]to|inclinado a|inclinación a)\b', 'cobertizo'),
    (r'bleach', r'\bblanqueador\b', 'lejía'),
    (r'windchill|wind chill', r'\b(windchill|escalofríos del viento|frío del viento)\b', 'sensación térmica'),
    (r'\bbearing', r'\b(portadora|portador) de agua\b', 'con agua'),
    (r'\bsaddle\b', r'\b(silla|sillín) de montar\b', 'collado'),
    (r'cravat', r'\bcravats?\b', 'pañuelo doblado'),
    (r'field dressing', r'\bvestidor de campo\b', 'vendaje de campaña'),
    (r'cold frame', r'\bmarcos? fríos?\b', 'cajonera'),
    (r'hot ?bed', r'\b(lecho|cama)s? calientes?\b', 'semillero caliente'),
    (r'fish ?hook', r'\bganchos?\b', 'anzuelo'),
    (r'\bfry\b.*\bpond|\bpond.*\bfry\b', r'\bfreír\b', 'alevines'),
    (r'deadfall', r'\bcaídas? (muertas?|mortal(es)?)\b', 'trampa de peso'),
    (r'\bsnares?\b', r'\bsnares?\b', 'lazo'),
    (r'\bkickshaws', r'\bkickshaws\b', 'cachivaches'),
    (r'headspace', r'\b(espacio de cabeza|espacio (superior|libre))\b', 'hueco libre'),
    (r'heavy shower', r'\b(duchas|lluvias) pesadas\b', 'chaparrones'),
    (r'\bdress(es|ed|ing)? (and|the|a|it|wound)', r'\b([Vv])[íi]stase y ven[dt]a\b', 'Cubra y vende'),
    (r'\bdress\b', r'\b[Vv][ií]sta(se)? la herida', 'cubra la herida'),
    (r'contour line', r'\blíneas? de contorno\b', 'curvas de nivel'),
    (r'contour interval', r'\bintervalo de contorno\b', 'equidistancia'),
    (r'\bbight', r'\b(bight|bucle de la cuerda)s?\b', 'seno'),
    (r'\bdress (the|down|and)', r'\bV(iste|ista)\b', 'Peine'),
    (r'\bgores?\b', r'\bgores\b', 'gajos'),
    (r'munter', r'\benganche de Munter\b', 'nudo dinámico'),
    (r'figure.eight', r'\bocho figuras\b', 'ocho'),
    (r'maggot', r'\bterapia de gusanos?\b', 'terapia con larvas'),
    (r'soldier', r'\bSoldados\b', 'soldados'),
    (r'\btan(s|ned|ning)?\b', r'\b([Bb])roncead(o|a|os|as)\b', lambda m: ('C' if m[1] == 'B' else 'c') + 'urtid' + m[2]),
    (r'\btan(s|ned|ning)?\b', r'\b([Bb])roncea(r|ndo)\b', lambda m: ('C' if m[1] == 'B' else 'c') + ('urtir' if m[2] == 'r' else 'urtiendo')),
    (r'\blogs?\b', r'\b(registro|rollizo)(s?)\b', r'tronco\2'),
    (r'\bstuds?\b', r'\b(tachuela|espárrago|perno prisionero|perno)(s?)\b', r'montante\2'),
    (r'\bshakes?\b', r'\b(temblor|sacudida|batido)(es|s)?\b', 'tablillas'),
    (r'\bdrills?\b.*\b(seed|sow|row)|\b(seed|sow).*\bdrills?\b', r'\btaladro(s?)\b', r'surco\1'),
    (r'\bspawn\b.*(mushroom|manure|compost|casing|beds?)|(mushroom|manure|compost|casing|beds?).*\bspawn\b', r'\bdesove\b', 'micelio'),
]
# En el cultivo de setas, «casing» es la capa de tierra, no el tubo de un pozo.
GLOSS_DOC = {'usda-setas': [(r'\bcasing', r'\b(carcasa|cubierta|entubado)(s?)\b', r'capa de tierra')]}

# Fuera del todo.
DROP = [
    r'field-expedient weapon|bow trap|pig spear|spear shaft|throwing stick|rabbit stick|\bbola\b|arrowhead|club\b.*weapon',
    r'fish poison|rotenone|poison(s|ed)? .{0,40}\bfish\b',
    r'explosive|detonat|demolition|booby|grenade|ammunition|bayonet|artillery|machine ?gun|mortar fire|napalm|land ?mine|minefield|trip ?wire|ambush|sniper|firing position|kill zone|weapons? (squad|system|team)|fire support|troops? contact',
    r'strychnine|cyanide|arsenic poison|poison(ed|ing)? bait|steel trap',
    r'\b(negro|negroes|squaw|darky|nigger|half-?breed|redskin|savages)\b',
    r'(\. ?){6,}|\.{5,}',
    r'price,? \$|\$\d+\.\d\d.*(cloth|bound|postpaid)|sent postpaid|copyright 19',
]
MILITARY = re.compile(r'\b(enem(y|ies)|combat|weapons?|rifles?|hostile|camouflage|attack|assault|patrol|evad(e|er|ing)|evasion|captur(e|ed) by|tactical|platoon|squad leader|battalion|brigade|commander|infantry|tanks?|vehicles? column)\b', I)
MIL_DOCS = {'fm3-05-70', 'fm31-70', 'fm3-25-26', 'tc3-97-61', 'afr64-4', 'fm4-25-11', 'fm5-125', 'tc4-02-3'}
PAGES_OUT = {'fm3-05-70': [(1, 14), (191, 199), (138, 139), (334, 357), (640, 676)], 'nudos': [(100, 999)], 'trampas': [(330, 999)], 'fm4-25-11': [(140, 170), (1, 12)], 'nwss': [(1, 6)], 'beard-refugios': [(1, 24)], 'usda-medicinales': [(1, 2), (16, 17), (40, 41)], 'pc-tierra': [(1, 5)], 'pc-construir': [(1, 8)]}
# Plantas que matan o prohibidas: no se enseña a cultivarlas.
DROP_DOC = {'usda-medicinales': r'belladonna|digitalis|foxglove|aconit|henbane|stramon|cannabis|hemp\b|castor[- ]bean|poppy|lobelia|wormseed|pennyroyal|tansy|insect flowers|pyrethrum'}

NOTES = {
    'serpiente': ('No cortes, no succiones y no pongas torniquete, banda ni hielo en una mordedura de serpiente: hace daño. Quieto, miembro inmovilizado y 112.', 'ERC 2025, primeros auxilios'),
    'garrapata': ('No tapes la garrapata con aceite, vaselina ni nada, ni la quemes. Pinzas finas, pegadas a la piel, y tirar recto.', 'CDC, garrapatas'),
    'vomito': ('No provoques el vómito: puede quemar otra vez o acabar en los pulmones. Llama a Toxicología o al 112.', 'ERC 2025, primeros auxilios'),
    'torniquete': ('Hoy el torniquete no es el último recurso: si apretar la herida no para la sangre de un brazo o una pierna, se pone enseguida, 5 a 7 cm por encima, y no se afloja.', 'ERC 2025, primeros auxilios'),
    'orina': ('No uses orina en heridas ni quemaduras. Agua potable, mucha y a presión.', 'Wilderness Medical Society, 2014'),
    'larvas': ('Las larvas silvestres infectan la herida. Solo se usan larvas estériles en hospitales.', 'Wilderness Medical Society, 2014'),
    'farmacos': ('Este pasaje habla de fármacos militares o antiguos. No los tomes ni los des sin un sanitario.', 'Criterio de Centinela'),
    'quemadura': ('Las quemaduras se enfrían con agua corriente 20 minutos. Nada de ácido tánico, grasa, mantequilla ni pomadas.', 'NHS, quemaduras'),
    'rcp': ('La reanimación ha cambiado mucho desde este manual. Sigue la tarjeta «No responde o no respira» de la app.', 'ERC 2025'),
    'torax': ('Hoy se recomienda no tapar una herida abierta en el pecho. Aprieta solo si sangra, y llama al 112.', 'ERC 2025, primeros auxilios'),
    'hipotermia': ('Meter en agua caliente a alguien con hipotermia grave es peligroso fuera de un hospital. Aísla, seca y abriga, y calienta el tronco.', 'ERC 2025, primeros auxilios'),
    'plantas': ('Centinela no da ninguna planta ni seta silvestre por comestible: esta ficha es de otro continente o no basta para identificarla, y las que se parecen pueden matar.', 'Criterio de Centinela'),
    'crudo': ('No comas pescado, marisco ni carne crudos: llevan parásitos y bacterias. Cocínalos siempre.', 'OMS, inocuidad de los alimentos'),
    'pesticida': ('Este pasaje recomienda venenos que hoy están prohibidos por peligrosos. No los uses.', 'Criterio de Centinela'),
    'conserva': ('Este método antiguo de hacer conservas puede causar botulismo. Usa solo las recetas de la guía del USDA de 2015.', 'USDA, AIB 539'),
    'yodo': ('El yodo estable se toma solo si lo dicen las autoridades, en la dosis que digan y a su hora.', 'OMS, 2017'),
    'amianto': ('Este pasaje usa amianto, que causa cáncer y está prohibido. Usa lana mineral o ladrillo refractario.', 'OMS, amianto'),
    'agua_quimica': ('Desinfectar el agua con esto no está recomendado hoy. Hiérvela o usa lejía sin perfume con su dosis.', 'CDC, agua en una emergencia'),
}


def note(d, en):
    s = en
    f = lambda p: re.search(p, s, I | re.S)
    if f(r'asbestos'): return 'amianto'
    if f(r'snake|\bbite\b|venom') and f(r'incision|suction|suck|constricti|tourniquet|\bice\b|cut .{0,30}(bite|wound)|whisk'):
        return 'serpiente'
    if f(r'\bticks?\b') and f(r'petroleum|\boil\b|\bsap\b|cigarette|air supply|kerosene|heat|burn|nail'):
        return 'garrapata'
    if f(r'induce vomiting|cause vomiting|make .{0,20}vomit|emetic|mustard water'):
        return 'vomito'
    if f(r'tourniquet') and f(r'last resort|only (when|if)|other methods|all other|loosen|not .{0,30}control'):
        return 'torniquete'
    if f(r'maggot'):
        return 'larvas'
    if f(r'urine') and f(r'wound|burn|flush|rinse|maggot') and not f(r'urine color|color of'):
        return 'orina'
    if f(r'morphine|atropine|pralidoxime|2-?PAM|diazepam|\bCANA\b|codeine|calomel|laudanum|opium|strychnia|quinine|sulfa\b|penicillin|tetracycline|erythromycin|ciprofloxacin|antibiotic tablets|epinephrine'):
        return 'farmacos'
    if f(r'tannic acid') or f(r'\bburns?\b|scald') and f(r'butter|lard|grease|ointment|vaseline|soda paste|baking soda'):
        return 'quemadura'
    if f(r'rescue breath|mouth-to-(mouth|nose)|chest (compress|thrust)|finger sweep|abdominal thrust|cardiopulmonary|\bCPR\b|artificial respiration'):
        return 'rcp'
    if f(r'sucking chest|chest wound') and f(r'plastic|airtight|seal|cellophane|foil'):
        return 'torax'
    if f(r'hypotherm|chilled|exposure') and f(r'(hot|warm) (bath|water|tub)|immers'):
        return 'hipotermia'
    if f(r'edibility test|universal edib') or f(r'\bedib|eat (the|its|them)|good to eat|eaten') and f(r'\b(leaves|roots?|tubers?|shoots|berries|nuts|acorns|seeds|plants?|mushrooms?|fungi|fungus|bark|ferns?|seaweeds?|flowers|bulbs?|rhizomes?|greens|cattail|dandelion|nettle)\b') and d in ('fm3-05-70', 'afr64-4', 'kephart', 'fm31-70'):
        return 'plantas'
    if f(r'\braw\b') and f(r'\beat|eaten') and f(r'fish|meat|shellfish|oyster|clam|egg|worm|insect|liver|mollus'):
        return 'crudo'
    if f(r'\bDDT\b|lindane|aldrin|dieldrin|chlordane|endrin|parathion|methyl bromide|arsenate|paris green|london purple|nicotine|hellebore|bichlorid|corrosive sublimate|carbon (bi|di)sul|mercury|formaldehyde|kerosene emulsion|BHC|toxaphene|malathion|pentachloro|creosote'):
        return 'pesticida'
    if d in ('huerto-guerra', 'kephart', 'usda-cerdo', 'usda-cordero') and f(r'\bcann(ing|ed)|sterili[sz]|\bjars?\b') and f(r'boil|steam|minutes|hours|process'):
        return 'conserva'
    if d == 'nwss' and f(r'potassium iodide|iodide|iodine') and f(r'dose|thyroid|gram|tablet|drops'):
        return 'yodo'
    if f(r'permanganate|calcium hypochlorite|HTH|pool chlorine') and f(r'water'):
        return 'agua_quimica'
    return None


UNITS = {
    'pulgada': (2.54, 'cm'), 'pie': (0.3048, 'm'), 'yarda': (0.9144, 'm'), 'milla': (1.609, 'km'), 'libra': (0.4536, 'kg'),
    'onza': (28.35, 'g'), 'galón': (3.785, 'l'), 'galon': (3.785, 'l'), 'pinta': (0.473, 'l'), 'acre': (4047, 'm²'), 'bushel': (35.2, 'l'), 'cuarto': (0.946, 'l'),
}
NUM = r'(\d+(?:[.,]\d+)?(?:[ -]\d/\d+)?|\d/\d+)'
RANGE = re.compile(NUM + r'(?:( a | o | y |-|–)' + NUM + r')? (pulgadas?|pies|pie|yardas?|millas?|libras?|onzas?|galones|galón|pintas?|acres?|bushels?)\b(?! (cuadrad|cúbic|por|de (madera|tabla)))', I)
TEMP = re.compile(NUM + r'(?: ?[°º] ?)?(?:( a |-|–| y )' + NUM + r')? ?(?:°|º|grados )? ?(?:F\b|Fahrenheit)', I)


def val(s):
    s = s.replace('-', ' ').replace(',', '.') if re.search(r'\d,\d{1,2}$', s) else s.replace('-', ' ').replace(',', '')
    t = 0.0
    for x in s.split():
        if '/' in x:
            a, b = x.split('/')
            t += int(a) / max(1, int(b))
        else:
            t += float(x)
    return t


def show(x):
    if x >= 100: r = f'{round(x, -1 if x < 1000 else -2):.0f}'
    elif x >= 10: r = f'{x:.0f}'
    else: r = f'{x:.1f}'.rstrip('0').rstrip('.')
    return r.replace('.', ',')


def outside(t, m):
    """¿Está suelto, sin su equivalencia ya al lado?"""
    before = t[:m.start()]
    if before.rfind('(') > before.rfind(')') or before.rfind('[') > before.rfind(']'):
        return False
    after = t[m.end():m.end() + 30]
    return not re.match(r'(\s+de \w+)?\s*[(\[]\s*(aprox\w* )?\d', after)


HEADS = {'Bronceado en casa': 'Curtir en casa', 'Cueros y pieles de bronceado para cuero': 'Curtir cueros y pieles', 'Pieles de bronceado': 'Pieles para curtir', 'Tener pieles bronceadas': 'Encargar el curtido', 'Pieles de piel': 'Pieles con pelo',
         'Suela y arnés de cuero': 'Cuero de suela y arnés', 'Comprar cuero a un lado': '', 'Judías de ricino': '', 'Flores de insectos en polvo': '', 'Bandera azul': '', 'Estados': '', 'Nébalo': '', 'Wintergreen': 'Gaulteria', 'Amateur cultura de la seta': 'Champiñón para aficionados',
         'Desove y cubierta': 'Micelio y capa de tierra', 'Fabricación de spawn': 'Hacer micelio', 'Preparando los registros': 'Preparar los troncos', 'Rafters de poste con muescas': 'Cabios con muescas', 'Sill': 'Solera', 'Edificio': '', 'Fin Frente': '', 'Para recibir los marcos': '',
         'Construyendo la Fundación': 'Hacer los cimientos', 'Encuadre de techo': 'Armar el techo', 'Encuadre de chimenea': 'Hueco de la chimenea', 'Compostaje en el Rick': 'Compost en montón', 'Burbujas': '', 'Ghee': '', 'Cajas': '', 'Plumb Bob': 'Plomada', '¿Éxito o fracaso?': ''}


def heading(h):
    if h in HEADS: return HEADS[h]
    h = re.sub(r'^\W*(\d+[-–.]\d*[-–.]?\d*\.?|[a-zA-Z]\.|\d+)\s+', '', h).strip(' .:-')
    if not h or not h[0].isupper() or len(h) > 60 or len(h) < 4 or re.search(r'[|{}\[\]_]|\d{3}|\bFig|\b(de|la|el|un|una|y|o|en|del|con|para|que|no|se)$', h): return ''
    return h


def metric(t):
    def u(m):
        if not outside(t, m): return m[0]
        w = m[4].lower()
        k = next(x for x in UNITS if w.startswith(x[:4]))
        f, name = UNITS[k]
        a, b = val(m[1]) * f, val(m[3]) * f if m[3] else None
        top = max(a, b or 0)
        if name == 'm' and top < 1: f, name, a, b = 1, 'cm', a * 100, b * 100 if b is not None else None
        if name == 'cm' and top < 1: a, b, name = a * 10, b * 10 if b is not None else None, 'mm'
        if name == 'kg' and top < 1: a, b, name = a * 1000, b * 1000 if b is not None else None, 'g'
        if name == 'g' and top >= 1000: a, b, name = a / 1000, b / 1000 if b is not None else None, 'kg'
        if a == 0: return m[0]
        return f'{m[0]} ({show(a)}{"-" + show(b) if b is not None else ""} {name})'

    def c(m):
        if not outside(t, m): return m[0]
        g = lambda s: round((val(s) - 32) / 1.8)
        neg = t[max(0, m.start() - 1):m.start()] in '-–' and m.start() > 0
        if neg: return m[0]
        return f'{m[0]} ({g(m[1])}{" a " + str(g(m[3])) if m[3] else ""} °C)'

    t2 = RANGE.sub(u, t)
    t = t2
    return TEMP.sub(c, t2)


def gloss(en, es, doc=None):
    for cond, pat, rep in GLOSS_DOC.get(doc, []) + [g for g in GLOSS if not (doc in GLOSS_DOC and g[0] == r'\bcasing')]:
        if re.search(cond, en, I):
            es = re.sub(pat, rep, es, flags=I)
    es = re.sub(r'\b([Aa]) el as de guía', r'\1l as de guía', es)
    es = re.sub(r'\b([Dd])e el as de guía', r'\1el as de guía', es)
    es = es.replace('°F.', '°F').replace('® ', ' ')
    return re.sub(r'\s+([,.;:])', r'\1', es)


ABOUT = {
    'fm3-05-70': 'El manual de supervivencia del ejército, completo: agua, fuego, refugio, comida, medicina, frío, calor, mar y señales.',
    'afr64-4': 'El de las tripulaciones de la Fuerza Aérea: más detallado en frío, ropa, cuerdas, viaje y rescate.',
    'fm4-25-11': 'Heridas, fracturas, quemaduras, frío, calor y traslado. Lo que ha cambiado lleva su corrección.',
    'fm31-70': 'Dormir, comer, moverse y hacer fuego a muchos grados bajo cero.',
    'tc3-97-61': 'Aludes, glaciares, cruces de río, rescate y cuerdas. El más reciente, de 2025.',
    'fm3-25-26': 'Mapas, brújula, rumbos y cómo no perderse. Con todos los ejercicios.',
    'fm5-125': 'Nudos, empalmes, amarres, anclajes y poleas para mover peso.',
    'nudos': 'Clásico de los nudos, uno por uno.',
    'kephart': 'El clásico del bosque: campamento, hacha, fuego, cocina, orientación y cuero.',
    'tc4-02-3': 'Agua, retretes, plagas e higiene cuando se vive fuera.',
    'epa-agua': 'Pozos, manantiales, cisternas y desinfección para una casa sin red.',
    'pc-pozos': 'Excavar o perforar un pozo sin maquinaria, y que no se hunda.',
    'usda-conservas': 'La referencia para conservar en bote sin botulismo, receta a receta.',
    'huerto-guerra': 'Cómo dar de comer a una familia con un huerto y guardar la cosecha sin frío.',
    'usda-compost': 'Abono de hojas y restos, montón a montón.',
    'usda-semillas': 'Humedad y temperatura para que las semillas duren años.',
    'pc-suelo': 'Terrazas, abonos verdes y agua: que la tierra no se agote ni se vaya.',
    'pc-abejas': 'Colmenas, enjambres, cosecha de miel y cera, con lo que haya.',
    'pc-peces': 'Hacer un estanque, llenarlo, criar carpas o tilapias y cosecharlas.',
    'usda-cerdo': 'De la matanza a la despensa: despiece, curado y ahumado.',
    'usda-cordero': 'Matanza, despiece y conservación del cordero.',
    'pc-gallinas': 'De los pollitos a los huevos: gallinero, comida, enfermedades y sacrificio con pocos medios.',
    'usda-conejos': 'Jaulas, razas, cría, comida y enfermedades. Carne en poco espacio.',
    'pc-cultivos': 'Entender tu suelo, regar, abonar y cuánto sembrar, cultivo a cultivo.',
    'pc-grano': 'Secar trigo, maíz y legumbre, silos caseros y mantener fuera insectos y ratas.',
    'usda-jabon': 'Jabón con grasa y lejía, en caliente y en frío.',
    'nwss': 'Refugios, ventilación, agua y comida contra la lluvia radiactiva. Del laboratorio de Oak Ridge.',
    'pc-tierra': 'Elegir la tierra, hacer adobe o tapial, cimientos, paredes, techo y revoco, con pruebas caseras de suelo.',
    'pc-construir': 'Cimientos, muros, puertas, techo y letrina de una casa sencilla, medido con cuerda y plomada.',
    'usfs-troncos': 'Elegir y secar troncos, esquinas, paredes, techo y suelo de una cabaña, según el Servicio Forestal.',
    'beard-refugios': 'De un cobertizo de ramas a una cabaña de troncos, con todo lo de en medio. Clásico de 1914.',
    'usda-chimeneas': 'Que tire bien y no prenda la casa: medidas, tubo, hogar y arreglos.',
    'usda-curtir': 'De la piel cruda al cuero con corteza, alumbre o cromo, y pieles con pelo.',
    'usda-medicinales': 'Sembrar, cosechar y secar manzanilla, valeriana, malvavisco, menta, salvia y otras.',
    'usda-setas': 'Champiñón en un sótano o cobertizo: estiércol, micelio, riego y plagas.',
    'trampas': 'Trampas de peso y lazos tradicionales, con dibujos.',
}
ORDER = list(ABOUT)


def main(src):
    meta = {x['id']: x for x in json.load(open(f'{HERE}/fuentes.json'))}
    out = os.path.join(ROOT, 'assets', 'saber', 'manuales')
    os.makedirs(out, exist_ok=True)
    for f in glob.glob(out + '/*.gz'): os.remove(f)
    cards, used, stat = [], collections.Counter(), collections.Counter()
    for k in ORDER:
        p = f'{src}/{k}.json'
        if not os.path.exists(p):
            print('FALTA', k); continue
        d = json.load(open(p))
        heads = collections.Counter(x[1] for x in d['pasajes'])
        keep = []
        for x in d['pasajes']:
            page, head, es, en = x[:4]
            pdf = x[4] if len(x) > 4 else 0
            if any(a <= page <= b for a, b in PAGES_OUT.get(k, [])): stat['páginas fuera'] += 1; continue
            if any(re.search(q, en, I) for q in DROP): stat['quitado'] += 1; continue
            if k in DROP_DOC and re.search(DROP_DOC[k], en + ' ' + head, I): stat['plantas fuera'] += 1; continue
            if k in MIL_DOCS and len(MILITARY.findall(en)) >= 2: stat['militar'] += 1; continue
            if len(re.findall(r'\d', en)) > len(en) * 0.16: stat['tablas'] += 1; continue
            if heads[head] > max(12, len(d['pasajes']) * 0.12) : head = ''
            head = heading(head)
            n = note(k, en)
            if n: used[n] += 1
            if es: es = metric(gloss(en, es, k))
            keep.append([page, head, es, en, pdf, n])
        heads = sorted({x[1] for x in keep})
        ix = {h: i for i, h in enumerate(heads)}
        m = meta[k]
        js = dict(id=k, titulo=m['titulo'], ref=m['ref'], tema=m['tema'], ia=m['ia'], pdf=d['pdf'], titulos=heads,
                  pasajes=[[x[0], ix[x[1]], x[2], x[3]] + ([x[4], x[5]] if x[5] else [x[4]] if x[4] else []) for x in keep])
        raw = json.dumps(js, ensure_ascii=False, separators=(',', ':')).encode()
        with open(f'{out}/{k}.json.gz', 'wb') as g: g.write(gzip.compress(raw, 9, mtime=0))
        cards.append(dict(id=k, titulo=m['titulo'], ref=m['ref'], tema=m['tema'], de=ABOUT[k], paginas=len({(x[0], x[4]) for x in keep})))
        print(k, len(d['pasajes']), '→', len(keep), 'KB', os.path.getsize(f'{out}/{k}.json.gz') // 1024)
    json.dump(dict(manuales=cards, correcciones={k: dict(texto=NOTES[k][0], fuente=NOTES[k][1]) for k in NOTES}),
              open(os.path.join(ROOT, 'assets', 'saber', 'manuales.json'), 'w'), ensure_ascii=False, indent=1)
    print(dict(stat)); print(dict(used)); print('MB', sum(os.path.getsize(f) for f in glob.glob(out + '/*.gz')) / 2**20)


if __name__ == '__main__':
    main(sys.argv[1])
