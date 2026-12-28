#!/usr/bin/env python3
"""assets/saber/videos.json y los subtítulos, a partir de la salida de procesar.py.

  python3 montar.py CARPETA_VID videos480.json
Los elegidos se han revisado por su transcripción y sus fotogramas. Se descartan los que
enseñan algo peligroso hoy (comer lo que coman los pájaros, plantas silvestres, evasión).
"""
import glob, gzip, json, os, sys, urllib.parse
H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H + '/../manuales')
from montar import gloss, metric
from construir import same_numbers
sys.path.insert(0, H)
from correcciones import corrige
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
 ('nasa-embudo', 'trampas', 'Tejer una nasa de pesca', 'Un pescador la hace con bambú, de principio a fin.', 'Francisco Lacaz Ruiz', 'CC BY 3.0', 'https://commons.wikimedia.org/wiki/File:ARTISANAL_FUNNEL_FISH-TRAP_-_ENGLISH_SUBTITLES.webm', 'En Bélgica las nasas están prohibidas o reguladas fuera de una emergencia. Lleva los subtítulos en inglés en la imagen.'),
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

# Los de la fase 3: autor, licencia y página salen de lista.json.
LVR = 'Es un oficio de hace décadas. '
V3 = [
 ('trampas-brao', 'trampas', 'Trampas de bambú en la selva', 'Una familia brao de Camboya teje la valla que lleva al animal hasta la trampa. Se entiende mirando: hablan en su lengua.', 'En Bélgica cazar con trampas es delito. Solo para sobrevivir.'),
 ('mosela-anguilas', 'trampas', 'Nasa y cuerda para anguilas', 'Pescadores del Mosela: arrastre desde la orilla, línea con muchos anzuelos y nasa de anguilas.', 'La anguila está en peligro y protegida. En Bélgica estas artes están prohibidas fuera de una emergencia.'),
 ('mosela-redes', 'trampas', 'Tres redes de río', 'Red fija, red que se lanza sobre el pez y red doble, desde una barca del Mosela.', 'En Bélgica pescar con red está prohibido sin permiso.'),
 ('rin-redes', 'trampas', 'Red de mano y red de bolsa', 'Un maestro pescador del Rin usa él solo tres redes sencillas.', 'En Bélgica pescar con red está prohibido sin permiso.'),
 ('entramado', 'construir', 'Levantar una casa de vigas', 'De troncos a estructura: medir, hacer las uniones y alzar el armazón.', None),
 ('barro-1', 'construir', 'Sacar el barro para construir', 'Cortar bloques de arcilla de la ladera con cuñas y agua.', 'Una pared de tierra puede caer y enterrarte. Nunca caves por debajo ni solo.'),
 ('barro-ladrillos', 'construir', 'Hacer ladrillos y cocerlos en el campo', 'Amasar, moldear, secar, apilar el horno y cocer miles de ladrillos sin fábrica.', None),
 ('suelo-barro', 'construir', 'Suelo de barro apisonado', 'Todo un pueblo pisa y golpea el barro hasta que queda duro y liso.', None),
 ('pared-paja', 'construir', 'Pared de barro forrada de paja', 'Preparar el mortero de barro y paja y clavar encima haces que escurren la lluvia.', 'La paja arde. Lejos de chimeneas y estufas.'),
 ('superadobe', 'construir', 'Casa redonda con sacos de tierra', 'Dos minutos a cámara rápida, sin palabras: hilera sobre hilera.', None),
 ('horno-comunal', 'construir', 'Construir un horno de pan de piedra', 'La base, la bóveda y el tiro de un horno para todo el pueblo.', None),
 ('cal-1', 'construir', 'Hacer cal, 1: cargar el horno', 'Montar la bóveda de piedra que aguanta toneladas de caliza.', LVR + 'La bóveda puede hundirse: es trabajo de expertos.'),
 ('cal-2', 'construir', 'Hacer cal, 2: cocer y sacar', 'Días de fuego, y sacar la cal viva para mortero.', 'La cal viva quema ojos y piel y hierve al mojarse. El humo del horno mata: monóxido.'),
 ('tablas-sierra', 'construir', 'De tronco a tabla sin motor', 'Escuadrar con hacha y serrar entre dos, uno arriba y otro abajo.', None),
 ('grass-nomadas', 'construir', 'Nómadas: 50.000 personas en marcha', 'Los bajtiari de Persia cruzan ríos helados y montañas con sus tiendas y rebaños. Muda, con rótulos en inglés.', 'Es de 1925 y cuenta a su manera. Se ven animales sufrir en los cruces.'),
 ('nanuk', 'frio', 'Una familia inuit en el hielo', 'Un año de vida nómada en el Ártico: trineo, kayak, caza, ropa, pesca bajo el hielo e iglú. Muda, con rótulos en inglés.', 'Es de 1922, usa la palabra «esquimal» y parte estaba preparada para la cámara. Hay escenas de caza.'),
 ('inuit-iglu', 'frio', 'Un inuit construye su iglú', 'Nanook corta la nieve, cierra la cúpula y pone una ventana de hielo. Muda, con rótulos en inglés.', 'Es de 1922 y parte estaba preparada para la cámara. Deja siempre un agujero de ventilación.'),
 ('pan-arena', 'fuego', 'Pan de los nómadas sin horno', 'Bereberes del Sáhara cuecen pan entre piedras calientes y arena. Sin traducir.', None),
 ('carbon-1', 'fuego', 'Hacer carbón vegetal, 1: el montón', 'Apilar la leña de pie y taparla con hojas y tierra.', None),
 ('carbon-2', 'fuego', 'Hacer carbón vegetal, 2: la quema', 'Encender por dentro, leer el humo y sacar el carbón.', 'El humo lleva monóxido: siempre al aire libre. No subas encima: puedes hundirte en las brasas.'),
 ('turba', 'fuego', 'Turba de las Hautes Fagnes', 'En Sourbrodt, Bélgica: cortar la turba y ponerla a secar para el invierno.', 'Hoy esta zona está protegida: no se puede cortar.'),
 ('lenera', 'fuego', 'Hacer una leñera', 'Un cobertizo sencillo para que la leña se seque: seca calienta más y ahúma menos.', None),
 ('hacha-1', 'campamento', 'El hacha, 1: afilar y poner mango', 'Limar, afinar y colgar un mango nuevo, con un guarda forestal.', None),
 ('hacha-2', 'campamento', 'El hacha, 2: usarla sin cortarte', 'Talar, desramar, cortar, partir y escuadrar troncos.', None),
 ('sierra-larga', 'campamento', 'La sierra de dos personas', 'Cortar troncos caídos y talar árboles sin motor, y no morir en el intento.', 'Talar mata a profesionales. No lo hagas solo.'),
 ('piedra-afilar', 'campamento', 'Afilar un cuchillo con piedra natural', 'Tres piedras, agua y paciencia. En sueco y sin traducir, pero se entiende mirando las manos.', None),
 ('cesto-mimbre', 'campamento', 'Cesto de mimbre', 'De las varas al cesto terminado: fondo, costillas, pared y borde.', None),
 ('cesto-roble', 'campamento', 'Cesto de tiras de roble', 'Cocer el roble joven, rajarlo en tiras y tejer.', None),
 ('cesto-zarza', 'campamento', 'Cesto con zarzas, en el momento', 'Quitar las espinas y tejer un cesto pequeño en el mismo camino.', None),
 ('escobas', 'campamento', 'Escobas de abedul', 'Cortar las ramas en invierno, atar y poner el mango.', None),
 ('escalera', 'campamento', 'Hacer una escalera de madera', 'Banco de rajar, cuchilla de dos manos y peldaños encajados.', None),
 ('barriles', 'campamento', 'Hacer un barril', 'Dar forma a las tablas, doblarlas con fuego y cerrar con aros.', None),
 ('corteza-roble', 'campamento', 'Sacar corteza de roble para curtir', 'Pelar el tronco en primavera y secar la corteza.', None),
 ('cuero-1', 'campamento', 'Curtir cuero, 1: de la piel a la fosa', 'Lavar, quitar pelo y grasa y dejar la piel meses entre corteza de roble.', 'Aquí usan cal y productos fuertes: guantes y gafas.'),
 ('cuero-2', 'campamento', 'Curtir cuero, 2: acabar el cuero', 'Engrasar, estirar, secar y alisar.', None),
 ('nudos-ejercito', 'cuerdas', 'Nudos, vueltas y empalmes', 'Los nudos que más sirven, de cerca y despacio.', 'No es un curso de escalada: tu vida, de una cuerda y un nudo probados.'),
 ('colada-ceniza', 'higiene', 'Lavar la ropa con ceniza', 'Agua caliente a través de ceniza de haya: la lejía de las abuelas.', 'La lejía de ceniza quema: guantes y gafas.'),
 ('pan-comunal', 'comida', 'Un día de pan en el horno del pueblo', 'Masa madre, calentar el horno con ramas y cocer por turnos.', None),
 ('mantequilla', 'conservar', 'Hacer mantequilla', 'Batir la nata, lavar, salar y dar forma.', None),
 ('sirope-fruta', 'conservar', 'Sirope de manzana y pera', 'En Hombourg, Bélgica: cocer la fruta, prensarla y espesar el jugo hasta que se conserva solo.', None),
 ('hielo-lago', 'conservar', 'Cortar hielo para el verano', 'Serrar el lago helado y guardar los bloques entre paja.', 'Nunca solo ni con menos de 15 cm de hielo.'),
 ('ratoneras', 'conservar', 'Ratoneras de alambre', 'Cómo se hacían a mano las jaulas que salvan el grano de los ratones.', None),
 ('trillar', 'huerto', 'Trillar y limpiar el grano', 'Cinco personas con mayales, y la máquina de aventar a mano.', None),
 ('patata-arado', 'huerto', 'Plantar patatas con caballo', 'Abrir el surco, plantar, tapar y aporcar.', None),
]
SIN_VOZ = {'torniquete-sof', 'ceniza-lejia', 'nasa-embudo'}


def main(src, small):
    small = json.load(open(small)) if os.path.exists(small) else {}
    subs = A + '/subtitulos'; os.makedirs(subs, exist_ok=True)
    for f in glob.glob(subs + '/*.gz'): os.remove(f)
    out = []
    L3 = {x['key']: x for x in json.load(open(H + '/lista.json'))}
    IAU = {'hacha-1': 'Servicio Forestal de EE. UU.', 'hacha-2': 'Servicio Forestal de EE. UU.', 'sierra-larga': 'Servicio Forestal de EE. UU.', 'nudos-ejercito': 'Ejército de EE. UU., 1973'}
    más = []
    for k, tema, tit, de, warn in V3:
        x = L3[k]
        if 'pagina' in x:
            by = 'LVR-Institut, Renania (Gabriel Simons y otros)' if 'LVR' in x['autor'] or 'Rheinland' in x['autor'] or 'Simons' in x['autor'] else x['autor']
            más.append((k, tema, tit, de, by, PD if x['licencia'].lower().startswith('public') else x['licencia'], x['pagina'], warn))
        else: más.append((k, tema, tit, de, IAU[k], PD, IA + x['id'], warn))
    for k, tema, tit, de, by, lic, page, warn in V + más:
        d = json.load(open(f'{src}/{k}.json')); s = small.get(k, {})
        if 'sha256' in s: d.update(url=s['url'], bytes=s['bytes'], sha256=s['sha256'])
        elif 'wikimedia' in d['url'] and k in small: print('OJO', k, s); continue
        v = dict(id=k, titulo=tit, de=de, tema=tema, s=round(d['s']), bytes=d['bytes'], sha256=d['sha256'], url=d['url'].split('?')[0], licencia=lic, autor=by, pagina=page)
        if warn: v['aviso'] = warn
        if k not in SIN_VOZ and d['subs'] and d['lang']:
            v['habla'] = d['lang']
            if d['lang'] == 'de': L = [[round(a, 1), round(b, 1), t] for a, b, t in corrige(d, same_numbers)]
            else: L = [[round(x[0], 1), round(x[1], 1), metric(gloss(x[3], x[2] if x[2] and x[4] else x[3]))] for x in d['subs'] if x[3].strip()]
            open(f'{subs}/{k}.json.gz', 'wb').write(gzip.compress(json.dumps(L, ensure_ascii=False, separators=(',', ':')).encode(), 9, mtime=0))
        out.append(v)
    json.dump(dict(videos=out), open(A + '/videos.json', 'w'), ensure_ascii=False, indent=1)
    print(len(out), 'vídeos', sum(v['s'] for v in out) // 60, 'min', sum(v['bytes'] for v in out) // 2**20, 'MB; subtítulos', sum(os.path.getsize(f) for f in glob.glob(subs + '/*.gz')) // 1024, 'KB')


main(sys.argv[1], sys.argv[2])
