#!/usr/bin/env python3
"""Genera el libro ZIM «Manual de supervivencia» de Saber.

Contenido:
  * Guía rápida en español: un resumen (traducción no oficial) de las partes más útiles del
    ATP 3-50.21 «Survival» del Ejército de EE. UU. (sept. 2018), con el número de párrafo de
    cada dato para comprobarlo en el original. Con notas para España donde la recomendación
    civil de aquí es distinta (vómito, torniquete, hora solar).
  * El manual completo en inglés (PDF oficial, «Approved for public release; distribution is
    unlimited»): https://armypubs.army.mil/epubs/DR_pubs/DR_a/pdf/web/ARN12086_ATP%203-50x21%20FINAL%20WEB%202.pdf

Se dejan fuera, a propósito, las armas improvisadas (cap. 8, «Field-expedient weapons»).

Uso:
  python3 tool/saber/build_manual.py RUTA/atp3-50-21.pdf SALIDA.zim

Requiere python-libzim y Pillow (pip install libzim pillow). El .zim resultante se publica
en el worker de Cloudflare (saber/centinela_supervivencia.zim) y lo cita assets/saber/biblioteca.json.
"""
import hashlib
import io
import os
import sys

from libzim.writer import Creator, FileProvider, Hint, Item, StringProvider
from PIL import Image, ImageDraw

PDF_URL = ('https://armypubs.army.mil/epubs/DR_pubs/DR_a/pdf/web/'
           'ARN12086_ATP%203-50x21%20FINAL%20WEB%202.pdf')
PDF_SHA256 = None  # se imprime al generar, para comprobar que es el mismo archivo

CSS = """
:root{--ink:#1d1d1f;--soft:#6e6e73;--bg:#f2f2f4;--card:#fff;--acc:#ff6a1a;--red:#d93a2b;--line:#e3e3e8}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.55 -apple-system,Roboto,"Segoe UI",sans-serif}
main{max-width:720px;margin:0 auto;padding:16px 16px 48px}
h1{font-size:26px;line-height:1.2;margin:8px 4px 6px}
h2{font-size:13px;letter-spacing:.08em;text-transform:uppercase;color:var(--soft);margin:26px 4px 10px}
p.lead{color:var(--soft);margin:0 4px 16px}
section{background:var(--card);border-radius:24px;padding:18px 20px;margin:0 0 12px;box-shadow:0 2px 14px rgba(0,0,0,.04)}
section h3{margin:0 0 8px;font-size:18px}
ol,ul{padding-left:22px;margin:8px 0}
li{margin:4px 0}
.src{color:var(--soft);font-size:13px;margin-top:10px;overflow-wrap:anywhere}
.es{border-left:4px solid var(--acc);padding:8px 12px;background:#fff4ec;border-radius:10px;margin:10px 0}
.warn{border-left:4px solid var(--red);padding:8px 12px;background:#fdeeee;border-radius:10px;margin:10px 0}
a{color:#2f6bf2}
nav a{display:block;background:var(--card);border-radius:20px;padding:14px 20px;margin:0 0 10px;
  text-decoration:none;color:var(--ink);box-shadow:0 2px 14px rgba(0,0,0,.04)}
nav a span{display:block;color:var(--soft);font-size:14px;margin-top:2px}
nav a b{font-size:17px}
table{border-collapse:collapse;width:100%;font-size:15px}
td,th{border-bottom:1px solid var(--line);padding:6px 4px;text-align:left;vertical-align:top}
.back{display:inline-block;margin:4px 4px 0;text-decoration:none}
"""

NOTE = ('Resumen en español del ATP 3-50.21 «Survival» (Ejército de EE. UU., 2018). Traducción no '
        'oficial hecha para Centinela: ante la duda, manda el original en inglés (al final de la portada). '
        'Entre paréntesis, el párrafo del manual de donde sale cada dato.')


def page(title, body, back=True):
    nav = '<a class="back" href="index.html">← Manual</a>' if back else ''
    return (f'<!DOCTYPE html><html lang="es"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1">'
            f'<title>{title}</title><link rel="stylesheet" href="estilo.css"></head>'
            f'<body><main>{nav}<h1>{title}</h1>{body}</main></body></html>')


SECTIONS = [
    ('agua', 'Agua', 'Cuánta hace falta, dónde buscarla y cómo potabilizarla', """
<p class="lead">El agua es una de las necesidades más urgentes. Toda el agua de ríos, lagos, charcas y
fuentes se considera contaminada mientras no se trate.</p>
<section><h3>Cuánta hace falta</h3><ul>
<li>A unos 20 °C y con poca actividad: <b>2 a 3 litros al día</b> (3-3).</li>
<li>Con calor, el sudor puede llegar a <b>3,3 litros por hora</b> (3-4). Una persona con quemaduras puede perder
hasta 4,7 litros al día (3-4).</li>
<li>Raciona el sudor, no el agua: no trabajes en las horas de más calor y bebe poco y a menudo (cap. 2,
deshidratación).</li>
<li>Señales de deshidratación: orina oscura y con olor fuerte, poca orina, ojos hundidos, cansancio (cap. 2).</li>
</ul></section>
<section><h3>Lo que no se bebe</h3><ul>
<li>Agua de mar, ni un poco: tiene un 4 % de sal y deshidrata más (3-2, cap. 2).</li>
<li>Orina, alcohol ni sangre (3-2, cap. 2).</li>
<li>Agua estancada en hoyos del terreno: suele estar muy contaminada (3-2).</li>
<li>No comas nieve: el cuerpo gasta calorías en fundirla. Fúndela antes (3-2).</li>
<li>Entre agua que corre y agua quieta, la que corre; y aun así, trátala (3-2).</li>
</ul></section>
<section><h3>Filtrar (no potabiliza)</h3>
<p>Si está turbia o huele mal: déjala reposar varias horas para que se asiente el sedimento y pásala de un recipiente
a otro para airearla. Un filtro casero en capas de arena, grava y carbón vegetal quita partículas y mejora el sabor;
el carbón de la hoguera, 45 minutos en el agua, quita olores (3-38, 3-39). <b>Después de filtrar hay que
potabilizar</b> (3-39).</p>
<p>Un hoyo junto a la orilla se llena de agua que ya ha pasado por la tierra; luego se potabiliza (3-39).</p></section>
<section><h3>Potabilizar</h3>
<table>
<tr><th>Método</th><th>Cómo</th><th>Espera</th></tr>
<tr><td><b>Hervir</b> (el más seguro)</td><td>Hervor fuerte <b>1 minuto</b>; por encima de 2400 m, <b>3 minutos</b>
(3-41)</td><td>—</td></tr>
<tr><td>Lejía (hipoclorito sódico 5,25 %)</td><td><b>2 gotas por litro</b> (3-43)</td><td>30 min; fría o turbia, 60 min</td></tr>
<tr><td>Tintura de yodo al 2 %</td><td><b>5 gotas por litro</b>; fría o turbia, 10 gotas (3-43)</td>
<td>30 min; fría y turbia, 60 min</td></tr>
<tr><td>Povidona yodada al 10 %</td><td>2 gotas por litro; la del 2 %, 10 gotas (3-43)</td><td>30 min; fría, 60 min</td></tr>
<tr><td>Pastillas</td><td>Según el fabricante y sin caducar (3-43)</td><td></td></tr>
</table>
<div class="es"><b>Nota de Centinela:</b> usa solo lejía <b>apta para la desinfección de agua de bebida</b> (lo pone
la etiqueta), sin perfume ni detergente. Mira en la etiqueta los gramos de cloro activo por litro: el manual cuenta con
unos 52 g/l (5,25 %); si la tuya lleva menos, pon proporcionalmente más gotas.</div>
<div class="warn">Quien sea alérgico al marisco puede serlo al yodo: que use lejía o hierva (3-43). Ni el yodo ni la
lejía eliminan del todo el <i>Cryptosporidium</i>: contra él, hervir o un microfiltro (3-36).</div>
<p>Al tratar el agua con productos químicos, deja que el agua tratada lave la rosca del recipiente antes de beber
(3-42). Si le añades sabor, que sea después de la espera (3-44).</p>
<p class="src">Las dosis del manual van por cuarto de galón (0,95 l); aquí se dan por litro, la misma cantidad
redondeada.</p></section>
"""),
    ('plantas', 'Plantas: comer sin envenenarse', 'Reglas, señales de peligro y la prueba de comestibilidad', """
<p class="lead">Lo más seguro es <b>identificar la planta con certeza</b> (4-47). En España, consulta su ficha en
Saber → Plantas silvestres. La prueba de abajo es el último recurso.</p>
<section><h3>Nunca setas</h3><p>Identificarlas es muy difícil; algunas matan deprisa y no tienen antídoto (cap. 2,
«Rules for avoiding poisonous plants»).</p></section>
<section><h3>Evita las plantas silvestres desconocidas que tengan…</h3><ul>
<li>savia lechosa o de color;</li><li>judías, bulbos o semillas dentro de vainas;</li>
<li>sabor amargo o jabonoso;</li><li>espinas, pelillos finos o pinchos;</li>
<li>hojas como las del eneldo, la zanahoria, la chirivía o el perejil;</li>
<li>olor a almendra en hojas o madera;</li>
<li>espigas con espolones rosas, morados o negros;</li><li>hojas que crecen de tres en tres.</li></ul>
<p class="src">(4-61) Con estas reglas se descartan algunas comestibles, pero sobre todo se evitan las tóxicas.</p>
<div class="es"><b>Nota de Centinela:</b> la regla del eneldo y la zanahoria es la de la <b>cicuta</b>
(<i>Conium maculatum</i>) y el <b>nabo del diablo</b> (<i>Oenanthe crocata</i>), mortales y comunes en España.</div>
</section>
<section><h3>Falsas creencias</h3><ul>
<li>«Lo que comen los animales es comestible»: no siempre (cap. 2; 4-48).</li>
<li>«Hervirla quita el veneno»: quita muchos, no todos (cap. 2).</li>
<li>Muchas tóxicas se parecen a parientes comestibles; la cicuta, a la zanahoria silvestre (cap. 2).</li>
<li>Algunas solo son comestibles en cierta época o maduras; de la patata y el tomate, las partes verdes son tóxicas
(cap. 2).</li>
</ul></section>
<section><h3>Prueba universal de comestibilidad</h3>
<p>Una sola planta, y una sola parte (raíz, hoja, flor…), cada vez. Cada parte lleva más de 24 horas; solo merece la pena
si la planta abunda (4-58, 4-59).</p><ol>
<li>Si huele mal (a moho, a humedad) o <b>a almendra</b>, descártala.</li>
<li>Rompe un trozo y mira la savia: sigue solo si es transparente.</li>
<li>Frota la savia en la cara interna del antebrazo. Si escuece o sale sarpullido, para.</li>
<li>Pon un poco de jugo en el labio por fuera, <b>8 minutos</b>. Si reacciona, para.</li>
<li>Pon un pellizco en la boca, <b>8 minutos</b>. Si amarga, adormece la lengua o los labios, escúpelo y para. Si no,
trágalo.</li>
<li>Espera <b>8 horas</b>. Si no pasa nada, come un puñado, trágalo y espera <b>otras 8 horas</b>. Si sigue sin pasar
nada, esa parte se considera comestible.</li>
<li>Come lo nuevo con moderación hasta que el cuerpo se acostumbre.</li></ol>
<p class="src">(4-58) Lo que resultó comestible cocinado no lo es por fuerza crudo. Los fumadores pueden no notar
algunos venenos amargos.</p></section>
<section><h3>Diez plantas que hay en casi todas partes</h3>
<p>Enea (espadaña), gramíneas, diente de león, zarzamoras y frambuesas, cardos, cebollas silvestres, trébol, llantén,
escaramujo y brotes de helecho (4-62).</p>
<div class="es"><b>Nota de Centinela:</b> las «cebollas silvestres» se confunden con bulbos muy tóxicos (cólquico,
narcisos): sin olor a cebolla, no es cebolla. El helecho común (<i>Pteridium</i>) es tóxico; no lo comas.</div></section>
<section><h3>Si alguien se ha intoxicado</h3>
<p>Síntomas: náuseas, vómitos, diarrea, dolor de tripa, pulso y respiración lentos, dolor de cabeza, alucinaciones,
boca seca, pérdida de conciencia (cap. 2).</p>
<div class="warn"><b>Nota de Centinela:</b> el manual, pensado para un soldado aislado sin ayuda, dice provocar el
vómito. La recomendación civil en España es la contraria: <b>no provoques el vómito</b>; llama al <b>112</b> o al
Servicio de Información Toxicológica, <b>91 562 04 20</b> (24 h), y guarda un trozo de la planta.</div>
<p>Contra las plantas que irritan la piel: lava cuanto antes con agua fría y jabón; sin agua, frota con tierra o arena
(no si hay ampollas). Nunca quemes una planta urticante: el humo también daña (cap. 2).</p></section>
"""),
    ('fuego', 'Fuego', 'Dónde, cómo prepararlo y en qué orden', """
<p class="lead">El fuego calienta, seca la ropa, potabiliza el agua hirviéndola, cocina, ahuyenta animales e insectos,
se ve de lejos y da ánimo (5-1).</p>
<section><h3>El triángulo del fuego</h3><p>Calor, oxígeno y combustible. Si falta uno, se apaga; si arde mal, cambia
la forma de la hoguera para ajustar la mezcla (5-3).</p></section>
<section><h3>El sitio</h3><ul>
<li>Llano, seco, resguardado del viento, cerca del refugio y de la leña; no bajo árboles cargados de nieve (5-5).</li>
<li>Limpia el suelo de hojas y hierba hasta la tierra, <b>al menos 1 m de diámetro</b> (5-6).</li>
<li>Quita las piedras porosas: con el calor pueden reventar (5-6, 5-8).</li>
<li>Una pared de piedra o de troncos verdes detrás refleja el calor hacia el refugio (5-7).</li>
</ul>
<div class="warn"><b>Nota de Centinela:</b> en España hacer fuego en el monte está prohibido o restringido gran parte
del año (riesgo de incendio). Úsalo solo cuando la vida depende de ello, lejos de pasto seco, y apágalo del todo con
agua y tierra.</div></section>
<section><h3>Tres fases, sin saltarse ninguna</h3><ol>
<li><b>Yesca</b>: lo que prende con una chispa. Corteza de abedul, virutas finas, hierba seca, musgo, liquen,
resina de pino, pelusa de semillas (enea, cardo), «palitos pluma» (virutas que siguen unidas al palo). De fabricación:
algodón (mejor con vaselina), pelusa de secadora, papel, lana de acero, vela. Hace falta un puñado; si está húmeda,
llévala entre la ropa para que se seque (5-10 a 5-12).</li>
<li><b>Astillas</b>: ramitas secas, agujas de pino secas, las ramitas muertas de la parte baja de los pinos. Se ponen a
puñados, cruzadas, dejando huecos para que respire (5-14, 5-16).</li>
<li><b>Leña</b>: cuando ya hay brasa. La madera de dentro de las ramas muertas es la más seca; partida arde antes y más
caliente (5-15, 5-17).</li></ol>
<p>Prepara una <b>base</b> (tabla o piedra no porosa) para que la yesca no toque el suelo húmedo, y un <b>apoyo</b>
(una rama del grosor del antebrazo) atravesado para dar aire. Enciende la yesca por el borde de abajo (5-8, 5-13).</p>
<p class="src">El bambú, siempre partido: los tramos cerrados revientan (5-16).</p></section>
"""),
    ('refugio', 'Refugio', 'Elegir el sitio y construir con lo que hay', """
<p class="lead">Según el tiempo, el refugio puede ser lo primero. Con frío, el orden suele ser fuego, refugio, agua,
comida (1-19, 6-8).</p>
<section><h3>El sitio</h3><ul>
<li>Con materiales cerca y llano y amplio para tumbarse (6-9).</li>
<li>Protegido del sol, el viento, la lluvia y la nieve (6-9).</li>
<li><b>Sin árboles muertos</b> que puedan caer; fuera de zonas de aludes, desprendimientos y riadas, y por encima de
las marcas de crecida (6-9).</li>
<li>Ni hondonadas, que acumulan el aire frío, ni maleza baja y espesa, con más insectos (6-9, 6-11).</li>
<li>Que se vea bien para pedir ayuda y con agua y comida cerca (6-9).</li>
<li>Limpia piedras y ramas, y mira si hay serpientes, garrapatas, escorpiones u hormigas (6-11).</li>
</ul></section>
<section><h3>Cómo construirlo</h3><ul>
<li><b>Pequeño</b>: lo justo para caber, con el mínimo esfuerzo (6-12).</li>
<li>Aprovecha troncos caídos, rocas y árboles grandes como pared; reflejan el calor de la hoguera (6-12).</li>
<li>Deja <b>ventilación</b>: entra aire y sale el monóxido de carbono (6-12).</li>
<li>Con lona o plástico, tenso y con una inclinación de <b>40 a 60 grados</b> para que escurra. No toques la tela
cuando corre el agua: empezará a gotear por ahí (6-12).</li>
<li><b>Aísla del suelo</b> con ramas de pino, musgo o hierba: se pierde mucho calor por contacto (6-12).</li>
<li>Estructura firme para el peso de la nieve y el viento (6-12).</li>
</ul></section>
<section><h3>Refugio inmediato</h3><p>Un muro, un coche, una lona, un poncho, una manta térmica, una cueva o un saliente
de roca, mientras se hace algo mejor (6-13).</p></section>
"""),
    ('orientacion', 'Orientarse sin brújula', 'Sol, sombra, reloj y estrellas', """
<section><h3>Método de la punta de la sombra</h3><ol>
<li>Clava un palo en un sitio donde dé sombra clara y marca la punta con una piedra. <b>Esa primera marca es el
oeste</b>.</li>
<li>Espera <b>10 a 15 minutos</b> y marca la nueva punta.</li>
<li>La línea entre las dos marcas va de oeste a este.</li>
<li>Con la primera marca a tu izquierda, tienes el <b>norte delante</b>, el este a la derecha y el sur detrás.</li></ol>
<p class="src">(7-22) Vale en toda España; no funciona más allá de los 66° de latitud. El palo puede estar inclinado
(7-23).</p></section>
<section><h3>Sombras iguales (más preciso)</h3>
<p>Antes del mediodía, marca la punta de una sombra de al menos 30 cm y traza un arco con ese radio alrededor del palo.
Después del mediodía, marca donde la sombra vuelve a tocar el arco. La línea entre las dos marcas va de oeste a este
(7-25).</p></section>
<section><h3>Con un reloj de agujas</h3>
<p>En el hemisferio norte, apunta la aguja de las horas al sol: el sur queda a mitad de camino entre esa aguja y las
12 (7-26).</p>
<div class="es"><b>Nota de Centinela:</b> la hora oficial española va adelantada respecto al sol. En España usa la
mitad entre la aguja y <b>las 13 en invierno</b> o <b>las 14 en verano</b> (también en Canarias). Antes del mediodía
el sol está al este; después, al oeste.</div></section>
<section><h3>De noche: la estrella Polar</h3>
<p>Busca el Carro (Osa Mayor). Prolonga unas <b>cinco veces</b> la distancia entre las dos estrellas del borde
exterior del «cazo»: ahí está la Polar, que marca el norte. Casiopea, la «W», queda al otro lado de la Polar y sirve
para confirmarla. La Polar está a tantos grados sobre el horizonte como tu latitud: en España, entre 28° y 44°
(7-33 a 7-36).</p></section>
"""),
    ('heridas', 'Hemorragias, frío y calor', 'Lo urgente para salvar una vida', """
<section><h3>Hemorragia que amenaza la vida</h3>
<p>Es grave si hay amputación, la sangre sale a chorros o sin parar, forma charco, empapa la ropa o el vendaje, o la
persona está en shock (inconsciente, confusa, pálida). Una arteria del muslo puede desangrar a alguien en <b>tres
minutos</b> (cap. 2, «Bleeding»).</p>
<p><b>Torniquete improvisado</b> (solo en brazos o piernas): una banda de tela de al menos <b>4 cm</b> de ancho (pañuelo,
toalla, camiseta, cincha) y un palo.</p><ol>
<li>Pon la banda <b>5 a 8 cm por encima</b> de la herida y átala fuerte con un nudo simple.</li>
<li>Pon el palo encima del nudo y ata otro nudo encima del palo.</li>
<li>Gira el palo hasta que <b>deje de sangrar</b>, no más.</li>
<li>Sujeta el palo con los cabos para que no se afloje.</li>
<li>Si sigue sangrando, pon un segundo torniquete junto al primero.</li></ol>
<p>Cinturones y bridas, solo como último recurso (cap. 2).</p>
<div class="warn"><b>Nota de Centinela:</b> llama al <b>112</b>. Apunta la hora en que lo pusiste (en la frente o en la
piel). Con ayuda en camino, <b>no lo aflojes</b>: lo retira el médico. El manual dice que puede estar hasta 2 horas
y que, aislado y sin ayuda, se afloje entonces y se vuelva a apretar si sigue sangrando.</div>
<p>Antes de vendar, lava la herida con suero o agua limpia. Una vez puesta la gasa, no se quita (cap. 2).</p></section>
<section><h3>Hipotermia</h3>
<p>No hace falta mucho frío. Señales: frío, ropa mojada, <b>tiritona que no se controla</b>, torpeza; luego pérdida de
conciencia. Temperatura interna por debajo de 35 °C (cap. 2).</p><ul>
<li>Quítale la ropa mojada y ponle ropa seca.</li>
<li>Bebidas calientes, a sorbos (si está consciente).</li>
<li>Caliéntalo por igual y enseguida; protégelo del viento y del agua.</li>
<li>Si es grave: piel con piel dentro de un saco de dormir.</li></ul>
<p class="src">(cap. 2, «Hypothermia»)</p></section>
<section><h3>Deshidratación</h3>
<p>Ver <a href="agua.html">Agua</a>. Beber demasiado también es peligroso: baja el sodio en sangre (cap. 2).</p></section>
"""),
    ('utensilios', 'Cuerdas y utensilios', 'Fabricar lo que falta con lo que hay', """
<section><h3>Cuerda</h3><ul>
<li>Deshilacha un cinturón de tela o desmonta un cordino: el alma sirve de hilo de coser, sedal o atadura (8-38).</li>
<li>Varios cordones trenzados o retorcidos juntos hacen una cuerda; las sábanas también (8-38).</li>
<li>Fibra natural: tira de ella, retuércela entre los dedos y haz un nudo simple. Si aguanta las tres cosas, vale
(8-39).</li>
<li>La corteza interior de tilo, olmo, roble, morera o castaño da fibra para cuerda (8-40).</li>
</ul></section>
<section><h3>Mochila de emergencia</h3><p>Pon las cosas en un borde de una manta o un poncho (las duras, acolchadas),
enróllalo y ata los dos extremos y varios puntos más. Se lleva cruzada al hombro con una cuerda entre los extremos
(8-42).</p></section>
<section><h3>Hervir sin cazo</h3>
<p>En un cuenco de madera, corteza o un tramo de bambú abierto: mete <b>piedras calientes</b> de la hoguera en el agua y
cámbialas cuando se enfríen hasta que hierva o se cocine (8-44, 8-45).</p>
<div class="warn">No uses piedras con poros (caliza, arenisca): revientan con el calor. Un tramo de bambú cerrado por
los dos nudos <b>revienta</b> al calentarlo (8-44, 8-45).</div>
<p>Cubiertos: tállalos en madera sin resina (roble, abedul); no uses árboles que sueltan resina o savia pegajosa (8-46).</p></section>
<section><h3>Nudos</h3><p>El manual trae un anexo ilustrado de nudos y amarres (as de guía, ballestrinque, nudo llano,
vuelta de escota…): está en el PDF, anexo A.</p></section>
"""),
]


class Page(Item):
    def __init__(self, path, title, mime, content=None, file=None, front=True):
        super().__init__()
        self.p, self.t, self.m, self.c, self.f, self.front = path, title, mime, content, file, front

    def get_path(self): return self.p
    def get_title(self): return self.t
    def get_mimetype(self): return self.m

    def get_contentprovider(self):
        return FileProvider(self.f) if self.f else StringProvider(self.c)

    def get_hints(self): return {Hint.FRONT_ARTICLE: self.front}


def icon():
    im = Image.new('RGBA', (48, 48), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([0, 0, 47, 47], 12, fill=(255, 106, 26, 255))
    d.polygon([(10, 36), (24, 10), (38, 36)], fill=(255, 255, 255, 255))   # montaña
    d.polygon([(19, 36), (24, 27), (29, 36)], fill=(255, 106, 26, 255))
    b = io.BytesIO()
    im.save(b, 'PNG')
    return b.getvalue()


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    pdf, dst = sys.argv[1], sys.argv[2]
    digest = hashlib.sha256(open(pdf, 'rb').read()).hexdigest()
    if os.path.exists(dst):
        os.remove(dst)
    links = ''.join(f'<a href="{s}.html"><b>{t}</b><span>{sub}</span></a>' for s, t, sub, _ in SECTIONS)
    home = page('Manual de supervivencia', f"""
<p class="lead">{NOTE}</p>
<h2>Guía rápida en español</h2><nav>{links}</nav>
<h2>Manual completo (inglés)</h2>
<nav><a href="ATP_3-50.21_Survival.pdf"><b>ATP 3-50.21 Survival</b><span>PDF · 228 págs.</span></a></nav>
<section><h3>Sobre este libro</h3>
<p>El ATP 3-50.21 (septiembre de 2018) es el manual de supervivencia del Ejército de EE. UU., de difusión pública
(«Approved for public release; distribution is unlimited»). Los manuales de los Navy SEAL no son públicos; este es
lo más parecido que sí lo es.</p>
<p>Esta guía deja fuera las armas improvisadas. Las notas «de Centinela» añaden lo que cambia en España.</p>
<p class="src">Original: {PDF_URL}<br>SHA-256 del PDF: {digest}</p></section>
""", back=False)
    with Creator(dst).config_indexing(True, 'spa') as c:
        c.set_mainpath('index.html')
        c.add_metadata('Name', 'centinela_es_supervivencia')
        c.add_metadata('Title', 'Manual de supervivencia')
        c.add_metadata('Description', 'Guía rápida en español del ATP 3-50.21 y el manual completo')
        c.add_metadata('Language', 'spa,eng')
        c.add_metadata('Creator', 'Ejército de EE. UU. (ATP 3-50.21); guía: Centinela')
        c.add_metadata('Publisher', 'Centinela')
        c.add_metadata('Date', '2026-12-17')
        c.add_metadata('Tags', 'survival;supervivencia;_category:other')
        c.add_metadata('Illustration_48x48@1', icon())
        c.add_item(Page('index.html', 'Manual de supervivencia', 'text/html', home))
        for slug, title, _, body in SECTIONS:
            c.add_item(Page(f'{slug}.html', title, 'text/html', page(title, body)))
        c.add_item(Page('estilo.css', 'estilo', 'text/css', CSS, front=False))
        c.add_item(Page('ATP_3-50.21_Survival.pdf', 'ATP 3-50.21 Survival (PDF)', 'application/pdf',
                        file=pdf, front=False))
    print(dst, os.path.getsize(dst), 'bytes · PDF sha256', digest)


if __name__ == '__main__':
    main()
