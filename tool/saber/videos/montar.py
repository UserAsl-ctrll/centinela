#!/usr/bin/env python3
"""assets/saber/videos.json y los subtítulos, a partir de la salida de procesar.py.

  python3 montar.py CARPETA_VID videos480.json
Los elegidos se han revisado por su transcripción y sus fotogramas. Se descartan los que
enseñan algo peligroso hoy (comer lo que coman los pájaros, plantas silvestres, evasión).
"""
import glob, gzip, json, os, sys, urllib.parse
H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H + '/../manuales')
from montar import gloss, metric
A = H + '/../../../assets/saber'
PD = 'Dominio público'; AK = 'Universidad de Alaska Fairbanks, extensión'; FAA = 'FAA, formación de tripulaciones'
IA = 'https://archive.org/details/'
VIEJO = 'Película del ejército de hace décadas. '
V = [  # clave, tema, título, de qué va, autor, licencia, página, aviso
 ('faa-survival-3', 'fuego', 'El equipo y el fuego', 'Qué llevar encima y cómo encender y mantener un fuego, paso a paso.', FAA, PD, IA + 'gov.faa.survival.3', None),
 ('faa-survival-1', 'frio', 'Sobrevivir al frío', 'Hipotermia, congelación, ropa por capas y refugio en la nieve.', FAA, PD, IA + 'gov.faa.survival.1', 'La cabeza no pierde la mitad del calor del cuerpo, como dice: pierde más o menos lo que su tamaño. Tápala igual.'),
 ('dod-dimoc-65021', 'frio', 'Que el frío no te haga daño', 'Congelación, pie de trinchera, ropa y vigilarse de dos en dos.', 'Ejército de EE. UU.', PD, IA + 'gov.dod.dimoc.65021', None),
 ('ntis-ava11657vnb1', 'frio', 'Hipotermia: tratarla sin matar', 'Por qué una ducha caliente es peligrosa y cómo calentar el tronco.', 'Gobierno de EE. UU. (NTIS)', PD, IA + 'gov.ntis.ava11657vnb1', None),
 ('111-fb-220', 'refugio', 'Hacer un iglú', 'Cortar los bloques, colocarlos en espiral y ventilar.', 'Ejército de EE. UU.', PD, IA + '111-fb-220', 'Deja siempre un agujero de ventilación y no hagas fuego dentro.'),
 ('dod-dimoc-28925', 'campamento', 'Acampar en la nieve', 'Elegir sitio, montar la tienda, la estufa, el agua y la letrina bajo cero.', 'Ejército de EE. UU.', PD, IA + 'gov.dod.dimoc.28925', VIEJO + 'La estufa dentro de la tienda exige ventilación: el monóxido mata.'),
 ('faa-survival-2', 'agua', 'Sobrevivir al calor', 'Beber, sombra, horas de moverse y golpe de calor.', FAA, PD, IA + 'gov.faa.survival.2', None),
 ('faa-survival-8', 'agua', 'Ocho días en el desierto', 'La historia real de un hombre perdido y qué le salvó.', FAA, PD, IA + 'gov.faa.survival.8', None),
 ('faa-survival-5', 'frio', 'Sobrevivir en el agua', 'Balsa, frío del agua, postura para no perder calor y agua de beber.', FAA, PD, IA + 'gov.faa.survival.5', 'No comas pescado crudo como dice: puede llevar parásitos.'),
 ('faa-survival-7', 'refugio', 'Sobrevivir en la selva', 'Refugio, fuego húmedo, insectos y rescate en el trópico.', FAA, PD, IA + 'gov.faa.survival.7', 'Habla de frutas del trópico. No sirve para reconocer plantas de aquí.'),
 ('faa-survival-4', 'salud', 'Medicina lejos de un hospital', 'Hemorragias, fracturas, quemaduras, picaduras y shock.', FAA, PD, IA + 'gov.faa.survival.4', 'Ha cambiado: el torniquete ya no es el último recurso. Si apretar no para la sangre, ponlo enseguida.'),
 ('torniquete-sof', 'salud', 'Poner un torniquete', 'Medio minuto, sin palabras: colocarlo, girar y fijar.', 'Dctrzl, Wikimedia Commons', 'CC BY 2.0', 'https://commons.wikimedia.org/wiki/File:SOF_Tactical_Tourniquet_application_ukr.webm', None),
 ('faa-survival-6', 'senales', 'Que te encuentren', 'Espejo, humo, bengalas, señales en el suelo y radio.', FAA, PD, IA + 'gov.faa.survival.6', None),
 ('espejo-senales', 'senales', 'Señales con espejo', 'Apuntar el reflejo a un barco o un avión lejano.', 'OSS, 1943', PD, 'https://commons.wikimedia.org/wiki/File:Signaling_Mirror_WWII_US_Government_Training_Film.ogv', None),
 ('dod-dimoc-29407', 'orientacion', 'Mapa y brújula', 'Orientar el mapa, sacar un rumbo y encontrarte.', 'Ejército de EE. UU.', PD, IA + 'gov.dod.dimoc.29407', None),
 ('nudo-amarre', 'cuerdas', 'Atar una cuerda por el medio', 'Tres formas de fijarla a una anilla sin usar las puntas.', 'Slashme, Wikimedia Commons', 'CC BY-SA 4.0', 'https://commons.wikimedia.org/wiki/File:Tying_off_onto_the_middle_of_a_rope.webm', None),
 ('nasa-embudo', 'comida', 'Tejer una nasa de pesca', 'Un pescador la hace con bambú, de principio a fin.', 'Francisco Lacaz Ruiz', 'CC BY 3.0', 'https://commons.wikimedia.org/wiki/File:ARTISANAL_FUNNEL_FISH-TRAP_-_ENGLISH_SUBTITLES.webm', 'En Bélgica las nasas están prohibidas o reguladas fuera de una emergencia. Lleva los subtítulos en inglés en la imagen.'),
 ('ak-fnh-01285-1', 'conservar', 'Secar comida: lo básico', 'Temperaturas, aire y aparatos para secar.', AK, PD, IA + 'edu.alaska.fnh-01285.1', None),
 ('ak-fnh-01285-2', 'conservar', 'Secar fruta', 'Cortar, evitar que se oscurezca, secar y guardar.', AK, PD, IA + 'edu.alaska.fnh-01285.2', None),
 ('ak-fnh-01285-3', 'conservar', 'Secar verdura', 'Escaldar, secar y saber cuándo está.', AK, PD, IA + 'edu.alaska.fnh-01285.3', None),
 ('ak-fnh-01285-4', 'conservar', 'Secar hierbas', 'Cuándo cogerlas y cómo secarlas sin perder aroma.', AK, PD, IA + 'edu.alaska.fnh-01285.4', None),
 ('ak-fnh-01285-5', 'conservar', 'Láminas de fruta seca', 'Comida ligera que dura, para llevar encima.', AK, PD, IA + 'edu.alaska.fnh-01285.5', None),
 ('ak-fnh-01287-2', 'conservar', 'Cecina segura', 'Secar carne sin enfermar: el paso que casi todos olvidan.', AK, PD, IA + 'edu.alaska.fnh-01287.2', None),
 ('ak-fnh-01287-1', 'conservar', 'Hacer embutido', 'Picar, mezclar en frío, embutir y cocinar a la temperatura buena.', AK, PD, IA + 'edu.alaska.fnh-01287.1', None),
 ('ak-fnh-01281-1', 'conservar', 'Pescado en bote', 'Olla a presión: la única forma segura.', AK, PD, IA + 'edu.alaska.fnh-01281.1', 'Los tiempos son para esos botes y esa olla. Usa la tabla del manual de conservas.'),
 ('ak-fnh-01281-2', 'conservar', 'Carne en bote', 'Olla a presión con carne en trozos o picada.', AK, PD, IA + 'edu.alaska.fnh-01281.2', 'Los tiempos son para esos botes y esa olla. Usa la tabla del manual de conservas.'),
 ('ak-fnh-01290', 'conservar', 'Mermeladas y jaleas', 'Con pectina y sin ella, y cerrar los botes.', AK, PD, IA + 'edu.alaska.fnh-01290', None),
 ('ak-fnh-01284-1', 'conservar', 'Chucrut', 'Col y sal: cortar, prensar, fermentar y guardar.', AK, PD, IA + 'edu.alaska.fnh-01284.1', None),
 ('ak-fnh-01284-3', 'conservar', 'Encurtidos en vinagre', 'Judías y otras verduras en vinagre, sin riesgo.', AK, PD, IA + 'edu.alaska.fnh-01284.3', None),
 ('victory_garden', 'huerto', 'Un huerto para toda la familia', 'Un año entero en un huerto de 1942: preparar, sembrar, cuidar y guardar.', 'USDA, 1942', PD, IA + 'victory_garden', 'Es de 1942 y usa venenos hoy prohibidos (arsénico, criolita). Sáltate esa parte.'),
 ('bidon-lluvia', 'agua', 'Bidón para la lluvia', 'Conectar un bidón a la bajante y usarlo en el huerto.', 'USDA', PD, 'https://commons.wikimedia.org/wiki/File:20140530-AMS-LSC-9001_-_Peoples_Garden_-_Rain_Barrel.webm', None),
 ('ceniza-lejia', 'campamento', 'Sacar lejía de la ceniza', 'Filtrar agua por ceniza para lavar, como en Assam.', 'Jyoti Chiring', 'CC BY 4.0', 'https://commons.wikimedia.org/wiki/File:Ash-leach_through_leach_trough.webm', 'Quema la piel y los ojos: guantes y gafas.'),
 ('ntis-ava21190vnb1', 'nuclear', 'Encerrarse por una nube química', 'Qué cerrar, dónde meterse y cuándo ventilar.', 'Gobierno de EE. UU. (CSEPP)', PD, IA + 'gov.ntis.ava21190vnb1', None),
]
SIN_VOZ = {'torniquete-sof', 'ceniza-lejia', 'nasa-embudo'}


def main(src, small):
    small = json.load(open(small)) if os.path.exists(small) else {}
    subs = A + '/subtitulos'; os.makedirs(subs, exist_ok=True)
    for f in glob.glob(subs + '/*.gz'): os.remove(f)
    out = []
    for k, tema, tit, de, by, lic, page, warn in V:
        d = json.load(open(f'{src}/{k}.json')); s = small.get(k, {})
        if 'sha256' in s: d.update(url=s['url'], bytes=s['bytes'], sha256=s['sha256'])
        elif 'wikimedia' in d['url'] and k in small: print('OJO', k, s); continue
        v = dict(id=k, titulo=tit, de=de, tema=tema, s=round(d['s']), bytes=d['bytes'], sha256=d['sha256'], url=d['url'].split('?')[0], licencia=lic, autor=by, pagina=page)
        if warn: v['aviso'] = warn
        if k not in SIN_VOZ:
            v['habla'] = 'en'
            L = [[round(x[0], 1), round(x[1], 1), metric(gloss(x[3], x[2] if x[2] and x[4] else x[3]))] for x in d['subs'] if x[3].strip()]
            open(f'{subs}/{k}.json.gz', 'wb').write(gzip.compress(json.dumps(L, ensure_ascii=False, separators=(',', ':')).encode(), 9, mtime=0))
        out.append(v)
    json.dump(dict(videos=out), open(A + '/videos.json', 'w'), ensure_ascii=False, indent=1)
    print(len(out), 'vídeos', sum(v['s'] for v in out) // 60, 'min', sum(v['bytes'] for v in out) // 2**20, 'MB; subtítulos', sum(os.path.getsize(f) for f in glob.glob(subs + '/*.gz')) // 1024, 'KB')


main(sys.argv[1], sys.argv[2])
