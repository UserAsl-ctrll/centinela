#!/usr/bin/env python3
"""Genera assets/saber/venenosas.json: las plantas y setas muy tóxicas de España que no recoge el
Inventario Español de los Conocimientos Tradicionales (plantas.json), con el mismo formato.

Cada ficha la redacta Centinela con sus propias palabras y se contrasta con los artículos de
Wikipedia que lleva en «enlaces» (síntomas, plazos, confusiones). En la app sale como ficha de
Centinela (página 0), con esos enlaces para comprobarla. Al cambiar un dato, cita dónde se ha
comprobado y vuelve a generar el JSON.

Uso:
  python3 tool/saber/build_venenosas.py assets/saber/venenosas.json
"""
import json, sys
W = 'https://es.wikipedia.org/wiki/'
E = 'https://en.wikipedia.org/wiki/'
FUENTE = {'obra': 'Ficha redactada por Centinela y contrastada con Wikipedia (CC BY-SA); comprueba los enlaces', 'pagina': 0, 'autores': ''}
PLANTA_QH = ('Llama al 112 si le cuesta respirar, convulsiona o pierde el conocimiento; si no, al Servicio de '
             'Información Toxicológica (91 562 04 20, 24 h). No provoques el vómito. Guarda la planta o una foto '
             'para los médicos.')
AMATOX_QH = ('Ve a urgencias en cuanto lo sospeches, aunque aún no haya síntomas o parezca que mejora: el tratamiento '
             'funciona mejor cuanto antes. Llama al 112 o al Servicio de Información Toxicológica (91 562 04 20). '
             'Lleva los restos de setas (también los crudos o los de la basura) y avisa a todos los que comieron del '
             'mismo plato.')
SETA_QH = ('Llama al Servicio de Información Toxicológica (91 562 04 20, 24 h) o al 112 si hay confusión, convulsiones '
           'o mucha deshidratación. Guarda los restos de setas para identificarlas. Avisa a todos los que comieron.')
def sp(cientifico, familia, grupo, nombres, descripcion, habitat, peligro, aviso, partes, sintomas, que_hacer,
       confusiones, enlaces):
    return {
        'cientifico': cientifico, 'familia': familia, 'nombres': nombres, 'grupo': grupo,
        'descripcion': descripcion, 'habitat': habitat,
        'toxico': [{'t': 'Qué es peligroso', 'x': partes}, {'t': 'Síntomas', 'x': sintomas},
                   {'t': 'Qué hacer', 'x': que_hacer}],
        'comestible': False, 'toxica': True, 'peligro': peligro, 'aviso': aviso,
        'confusiones': confusiones, 'fuente': FUENTE, 'enlaces': enlaces,
    }
S = []
# ------------------------------------------------------------------ plantas
S.append(sp('Ricinus communis L.', 'Euphorbiaceae', 'planta', ['ricino', 'higuerilla', 'tártago', 'higuera infernal'],
  'Arbusto de 1 a 4 m, de crecimiento rápido. Tallos huecos, a menudo rojizos o morados y con un polvillo blanquecino. '
  'Hojas muy grandes, palmeadas, con 5 a 9 lóbulos dentados y un pecíolo largo. Flores en racimos erguidos: las '
  'masculinas abajo y las femeninas arriba. Fruto: cápsula redonda cubierta de púas blandas, con tres semillas '
  'grandes, lisas, brillantes y jaspeadas.',
  'Originario de África tropical. En España, asilvestrado sobre todo en el litoral mediterráneo, el sur, Baleares y '
  'Canarias: ramblas, cauces, cunetas, solares y escombreras. También se planta como ornamental. No soporta las '
  'heladas. Florece casi todo el año.',
  2, 'Las semillas son de lo más venenoso que existe: unas pocas masticadas pueden matar a un adulto, y menos a un niño.',
  'Las semillas, por la ricina, una de las toxinas naturales más potentes que se conocen. El aceite de ricino de '
  'farmacia no es tóxico: al procesarlo se elimina la ricina.',
  'Vómitos, dolor de vientre y diarrea intensos, a veces con sangre, que llevan a una deshidratación grave. En los '
  'casos graves, daño en el hígado y el riñón.',
  PLANTA_QH,
  ['Las semillas, brillantes y jaspeadas, parecen judías pintas o frutos secos y atraen a los niños.',
   'Las hojas recuerdan a las de la higuera, pero las del ricino tienen forma de estrella, el borde dentado y son '
   'lisas.'],
  [W + 'Ricinus_communis', E + 'Ricinus']))
S.append(sp('Oenanthe crocata L.', 'Apiaceae', 'planta', ['nabo del diablo', 'apio del diablo'],
  'Hierba robusta y sin pelos de hasta 1,5 m, con tallos huecos y estriados. Hojas muy divididas, de un verde '
  'brillante, que huelen a apio o perejil. Flores blancas en umbelas (como un paraguas). Raíz con varios tubérculos '
  'carnosos, blanquecinos, en manojo: al cortarlos sueltan un jugo que amarillea y mancha.',
  'Junto al agua: orillas de arroyos y ríos, acequias, prados encharcados y bosques húmedos, sobre todo en la mitad '
  'oeste y el norte de la Península (la fachada atlántica). Florece a finales de primavera y en verano.',
  2, 'Toda la planta es muy venenosa, sobre todo la raíz. Las intoxicaciones en personas suelen ser mortales.',
  'Toda la planta, y sobre todo los tubérculos de la raíz, por la enantotoxina, que provoca convulsiones. Cocerla '
  'no la hace segura.',
  'Náuseas y vómitos, y después convulsiones, que pueden llegar en poco tiempo. Sin atención médica rápida puede ser '
  'mortal.',
  PLANTA_QH,
  ['La raíz se ha tomado por chirivía o nabo, y es la causa de casi todas las muertes.',
   'Las hojas y tallos se parecen a los del apio y el perejil, y huelen parecido.'],
  [W + 'Oenanthe_crocata', E + 'Oenanthe_crocata']))
S.append(sp('Colchicum autumnale L.', 'Colchicaceae', 'planta', ['cólquico', 'quitameriendas', 'mataperros',
  'azafrán silvestre', 'azafrán bastardo'],
  'Hierba de 10 a 30 cm que sale de un bulbo (cormo). En otoño echa flores rosa lila, sin hojas, parecidas a las del '
  'azafrán pero con 6 estambres (el azafrán tiene 3). En primavera salen las hojas: anchas, lanceoladas, de verde '
  'oscuro y hasta 30 cm, con el fruto en medio.',
  'Prados húmedos y de montaña de Europa. En España, sobre todo en la mitad norte.',
  2, 'Toda la planta es mortal por la colchicina, sobre todo el bulbo. Sus hojas se confunden con las del ajo de oso.',
  'Toda la planta, por la colchicina; el bulbo y las semillas son lo más tóxico. No se destruye al cocinarla.',
  'Primero vómitos, dolor de vientre y diarrea intensos, que tardan unas horas en aparecer. Después, fallo de varios '
  'órganos. Puede ser mortal.',
  PLANTA_QH,
  ['Las hojas, con las del ajo de oso (Allium ursinum): las del ajo de oso huelen a ajo al estrujarlas; las del '
   'cólquico, no. Ante la duda, no la comas.',
   'Las flores, con las del azafrán (Crocus): el azafrán tiene 3 estambres y el cólquico 6.'],
  [W + 'Colchicum_autumnale', E + 'Colchicum_autumnale']))
S.append(sp('Hyoscyamus niger L.', 'Solanaceae', 'planta', ['beleño negro', 'beleño', 'hierba loca'],
  'Hierba de olor desagradable, cubierta de pelos pegajosos, de hasta 70 cm. Hojas grandes, blandas y con dientes '
  'anchos. Flores en embudo, de color amarillo pálido con una red de venas moradas. El fruto es una cápsula con tapa, '
  'llena de semillas diminutas. En España también es común el beleño blanco (H. albus), igual de tóxico.',
  'Cunetas, escombreras, muros, solares, corrales y bordes de caminos (le gustan los suelos ricos en nitrógeno). '
  'Florece de primavera a otoño.',
  2, 'Muy tóxica: hojas y semillas tienen escopolamina e hiosciamina (de la familia de la belladona).',
  'Toda la planta, sobre todo las hojas y las semillas, por la escopolamina y la hiosciamina.',
  'Boca muy seca, sed, pupilas dilatadas y visión borrosa, piel caliente y roja, pulso rápido, agitación, '
  'alucinaciones y delirio. En casos graves, coma.',
  PLANTA_QH,
  ['Las semillas y cápsulas atraen a los niños.'],
  [W + 'Hyoscyamus_niger', E + 'Hyoscyamus_niger']))
S.append(sp('Nicotiana glauca Graham', 'Solanaceae', 'planta', ['tabaco moruno', 'tabaco bobo', 'falso tabaco',
  'gandul', 'venenero'],
  'Arbusto o arbolillo de 2 a 6 m, de ramas flexibles. Hojas lisas, gruesas, de color verde azulado (glaucas) y con '
  'pecíolo. Flores amarillas en tubo largo, de 3 a 4 cm, en racimos colgantes.',
  'De América del Sur, invasora en España: Levante, sureste, Andalucía, Canarias y Baleares. Taludes, ramblas, muros, '
  'solares y bordes de caminos, en sitios secos y removidos.',
  2, 'Muy tóxica, cruda o cocinada: se han descrito muertes por comer sus hojas como verdura.',
  'Toda la planta, por la anabasina (un alcaloide de la familia de la nicotina).',
  'Vómitos, salivación, temblores y debilidad muscular que pueden llegar a parálisis y parada respiratoria.',
  PLANTA_QH,
  ['Sus hojas lisas y carnosas se han tomado por verdura de hoja (como espinaca o acelga) en varios países.'],
  [W + 'Nicotiana_glauca', E + 'Nicotiana_glauca']))
S.append(sp('Aethusa cynapium L.', 'Apiaceae', 'planta', ['cicuta menor', 'perejil de perro', 'etusa'],
  'Hierba anual de 20 a 80 cm, parecida al perejil. Hojas muy divididas, de verde oscuro y brillantes por debajo. '
  'Flores blancas en umbelas; bajo cada umbelita cuelgan, hacia fuera, 3 brácteas largas y estrechas, como una '
  'barba. Al estrujarla huele mal, no a perejil.',
  'Huertos, campos de cultivo, bordes de caminos y escombreras.',
  1, 'Tóxica, aunque menos que la cicuta. Se confunde con el perejil.',
  'Toda la planta fresca. Al secarse pierde buena parte de la toxicidad.',
  'Ardor en la boca y la garganta, vómitos y malestar; en dosis altas, efectos parecidos a los de la cicuta.',
  PLANTA_QH,
  ['Con el perejil: la cicuta menor huele mal al estrujarla y tiene esas 3 brácteas colgantes bajo cada umbelita.'],
  [W + 'Aethusa_cynapium', E + 'Aethusa_cynapium']))
S.append(sp('Laburnum anagyroides Medik.', 'Fabaceae', 'planta', ['lluvia de oro', 'laburno', 'citiso',
  'falso ébano'],
  'Árbol pequeño de hasta 7 m. Hojas de tres folíolos (como el trébol). En primavera, racimos colgantes de flores '
  'amarillas de 15 a 30 cm. Fruto: vainas como de guisante, con semillas negras.',
  'De Europa central y del sur. En España se ve sobre todo plantado en parques, jardines y calles.',
  2, 'Toda la planta es tóxica por la citisina, sobre todo las semillas; peligrosa para los niños.',
  'Toda la planta, sobre todo las semillas y las vainas verdes, por la citisina.',
  'Vómitos repetidos, salivación, sudor, dolor de cabeza y somnolencia; en casos graves, convulsiones.',
  PLANTA_QH,
  ['Las vainas y semillas parecen guisantes o judías.'],
  [W + 'Laburnum_anagyroides', E + 'Laburnum_anagyroides']))
S.append(sp('Anagyris foetida L.', 'Fabaceae', 'planta', ['altramuz del diablo', 'hediondo', 'garrofero borde',
  'anagiris'],
  'Arbusto de 1 a 4 m que pierde las hojas en verano. Hojas de tres folíolos que huelen muy mal al frotarlas. Flores '
  'amarillas, a menudo con manchas oscuras, en invierno. Vainas largas y colgantes con semillas grandes, violáceas o '
  'amarillentas, como judías.',
  'Matorrales y ribazos mediterráneos, en sitios cálidos: sur, Levante y Baleares.',
  2, 'Muy tóxica, sobre todo las semillas: tiene citisina, que en dosis altas puede matar.',
  'Toda la planta, sobre todo las semillas, por la anagirina y la citisina.',
  'Vómitos violentos y, en dosis altas, depresión respiratoria.',
  PLANTA_QH,
  ['Las semillas parecen judías o altramuces.'],
  [W + 'Anagyris_foetida', E + 'Anagyris_foetida']))
S.append(sp('Delphinium staphisagria L.', 'Ranunculaceae', 'planta', ['estafisagria', 'albarraz', 'matapiojos',
  'hierba piojera'],
  'Hierba de 30 cm a 1 m, con pelos. Hojas grandes, palmeadas, divididas en 5 a 9 lóbulos. Flores de color azul '
  'violeta, con un espolón corto, en racimos. Fruto con semillas grandes, oscuras y rugosas.',
  'Mediterránea. En España, en Murcia, Andalucía y Baleares, en sitios removidos y bordes de caminos; a veces en '
  'jardines.',
  2, 'Muy tóxica, sobre todo las semillas: la delfinina actúa como la del acónito.',
  'Toda la planta, sobre todo las semillas, por la delfinina y otros alcaloides.',
  'Hormigueo, vómitos y debilidad que avanzan hasta la parálisis; la muerte llega por asfixia.',
  PLANTA_QH,
  ['Se usaba contra los piojos: no la apliques ni la tomes como remedio.'],
  [W + 'Delphinium_staphisagria', E + 'Delphinium_staphisagria']))
# -------------------------------------------------------------------- setas
S.append(sp('Amanita phalloides (Vaill. ex Fr.) Link', 'Amanitaceae', 'hongo', ['oronja verde', 'cicuta verde',
  'oronja mortal', 'hongo de la muerte'],
  'Sombrero de 5 a 15 cm, verde oliva a amarillento (a veces casi blanco), liso. Láminas blancas, libres. Pie blanco '
  'con un anillo en falda y, en la base, una volva: un saco blanco membranoso, a veces enterrado. Para verla hay que '
  'sacar la seta entera.',
  'Bosques de robles, encinas, castaños, hayas y también pinares. De finales de verano a otoño.',
  2, 'La seta más mortal: causa la mayoría de muertes por setas. Media seta puede bastar para matar a un adulto.',
  'Toda la seta, cruda o cocinada, por las amanitinas, que destruyen el hígado. Ni cocerla ni secarla sirve.',
  'Nada durante 6 a 24 horas. Luego vómitos y diarrea muy intensos. Al segundo o tercer día parece mejorar, pero '
  'el hígado está fallando. Sin tratamiento, a menudo es mortal.',
  AMATOX_QH,
  ['Con rúsulas verdes (Russula virescens, R. cyanoxantha), que no tienen anillo ni volva.',
   'Con champiñones (Agaricus), que tienen las láminas rosadas o pardas y no tienen volva.',
   'Si una seta tiene láminas blancas, anillo y volva, no la comas.'],
  [W + 'Amanita_phalloides', E + 'Amanita_phalloides']))
S.append(sp('Amanita verna (Bull.) Lam.', 'Amanitaceae', 'hongo', ['amanita de primavera', 'cicuta blanca',
  'oronja blanca'],
  'Toda blanca: sombrero de 5 a 10 cm, láminas, pie, anillo y una volva grande como una bolsa. Muy parecida a la '
  'Amanita virosa, igual de mortal.',
  'Bosques de árboles de hoja ancha (encinas, alcornoques, robles), en primavera.',
  2, 'Mortal, como la oronja verde. Se confunde con champiñones y con otras setas blancas.',
  'Toda la seta, cruda o cocinada, por las amanitinas, que destruyen el hígado.',
  'Nada durante 6 a 24 horas; luego vómitos y diarrea muy intensos, una mejoría falsa y fallo del hígado.',
  AMATOX_QH,
  ['Con el champiñón de campo (Agaricus campestris): el champiñón tiene láminas rosadas o pardas y no tiene volva.',
   'Con el gurumelo (Amanita ponderosa) del suroeste:: confundirlos ha causado intoxicaciones graves. '
   'Solo los recolectores expertos deben cogerlos.'],
  [W + 'Amanita_verna', E + 'Amanita_verna']))
S.append(sp('Lepiota brunneoincarnata Chodat & C. Martín', 'Agaricaceae', 'hongo', ['lepiota mortal',
  'lepiota pequeña'],
  'Seta pequeña: sombrero de hasta 4 o 5 cm, con escamas pardo rojizas o vinosas sobre fondo claro. Láminas blancas. '
  'Pie corto con un anillo poco marcado y escamas vinosas por debajo. Hay otras lepiotas pequeñas igual de mortales.',
  'Prados, parques, jardines y bordes de caminos, en otoño.',
  2, 'Mortal: tiene las mismas toxinas que la oronja verde.',
  'Toda la seta, por las amanitinas.',
  'Más de 6 horas sin síntomas; luego vómitos y diarrea, una mejoría falsa hacia el segundo día y fallo del hígado '
  'hacia el tercero.',
  AMATOX_QH,
  ['Con parasoles pequeños: no comas nunca "parasoles" con el sombrero de menos de 10 cm.',
   'Con la senderuela (Marasmius oreades) y la seta de los prados: salen en los mismos sitios.'],
  [W + 'Lepiota_brunneoincarnata', E + 'Lepiota_brunneoincarnata']))
S.append(sp('Galerina marginata (Batsch) Kühner', 'Hymenogastraceae', 'hongo', ['galerina'],
  'Seta pequeña de color pardo anaranjado. Sombrero de 2 a 4 cm, que con humedad deja ver las láminas por '
  'transparencia. Láminas pardas; esporada de color óxido. Anillo fino en el pie, que con la edad puede desaparecer.',
  'En grupos sobre madera muerta, sobre todo de coníferas. Otoño.',
  2, 'Mortal: tiene amanitinas, como la oronja verde.',
  'Toda la seta, por las amanitinas.',
  'De 6 a 24 horas sin síntomas; luego vómitos y diarrea, una mejoría falsa y fallo del hígado y el riñón.',
  AMATOX_QH,
  ['Con setas de cepa comestibles que salen en matas sobre madera, como la Kuehneromyces mutabilis o la '
   'armilaria (Armillaria mellea).'],
  [W + 'Galerina_marginata', E + 'Galerina_marginata']))
S.append(sp('Cortinarius orellanus Fr.', 'Cortinariaceae', 'hongo', ['cortinario de montaña', 'cortinario'],
  'Sombrero de 3 a 8 cm, de color leonado a rojizo anaranjado, seco y algo fibroso. Láminas separadas, del mismo '
  'color. Pie amarillento, sin anillo; de joven, una telilla como una tela de araña (cortina) une el sombrero y el pie.',
  'Bosques de robles, castaños y hayas, sobre suelo ácido. Finales de verano y otoño.',
  2, 'Mortal o deja el riñón dañado para siempre. Los síntomas pueden tardar días: cuando aparecen, el daño ya está hecho.',
  'Toda la seta, por la orellanina, que destruye el riñón.',
  'Al principio, nada o malestar leve. Días después (normalmente de 2 a 14): mucha sed, dolor en la zona de los riñones y orinar '
  'poco o nada.',
  AMATOX_QH,
  ['Con el rebozuelo y otras setas anaranjadas.'],
  [W + 'Cortinarius_orellanus', E + 'Cortinarius_orellanus']))
S.append(sp('Amanita muscaria (L.) Lam.', 'Amanitaceae', 'hongo', ['matamoscas', 'falsa oronja', 'oronja falsa'],
  'Sombrero de 8 a 20 cm, rojo intenso o anaranjado, con verrugas blancas (la lluvia puede quitarlas). Láminas '
  'blancas. Pie blanco con anillo y base en bulbo, rodeada de anillos de escamas.',
  'Bajo abedules, pinos y otros árboles, de finales de verano a otoño.',
  1, 'Tóxica: causa confusión, agitación y alucinaciones. Rara vez mortal.',
  'Toda la seta, por el ácido iboténico y el muscimol.',
  'De 30 a 90 minutos después (lo peor, hacia las 3 horas): mareo, confusión, agitación o somnolencia profunda, alucinaciones.',
  SETA_QH,
  ['Con la oronja o huevo de rey (Amanita caesarea), muy apreciada: la oronja tiene las láminas y el pie amarillos y '
   'una volva blanca en forma de saco; la matamoscas, láminas blancas.'],
  [W + 'Amanita_muscaria', E + 'Amanita_muscaria']))
S.append(sp('Amanita pantherina (DC.) Krombh.', 'Amanitaceae', 'hongo', ['amanita pantera', 'pantera',
  'falso galipierno'],
  'Sombrero de 5 a 12 cm, pardo, con pequeñas verrugas blancas. Láminas blancas y libres. Pie blanco con anillo en '
  'medio y base en bulbo, rematada por un reborde (como un calcetín vuelto).',
  'Bosques de árboles de hoja ancha y de coníferas, de verano a otoño.',
  2, 'Muy tóxica: el mismo síndrome que la matamoscas pero más fuerte; puede ser mortal.',
  'Toda la seta, por el ácido iboténico y el muscimol.',
  'De 1 a 3 horas después: confusión, agitación, delirio, alucinaciones o somnolencia profunda. Dura unas 12 horas.',
  SETA_QH,
  ['Con la Amanita spissa y la Amanita rubescens (comestibles con precauciones): no cojas amanitas si no las '
   'distingues con total seguridad.'],
  [W + 'Amanita_pantherina', E + 'Amanita_pantherina']))
S.append(sp('Gyromitra esculenta (Pers.) Fr.', 'Discinaceae', 'hongo', ['falsa colmenilla', 'falsa morilla',
  'giromitra'],
  'Sombrero de 3 a 10 cm, pardo rojizo, irregular y lleno de pliegues, como un cerebro. Pie blanquecino, corto y '
  'grueso. Por dentro, hueco con cámaras.',
  'Pinares de montaña, sobre suelo arenoso, en primavera.',
  2, 'Muy tóxica incluso cocinada: hasta los vapores al cocerla intoxican.',
  'Toda la seta, por la giromitrina, que el cuerpo convierte en un tóxico del hígado y el sistema nervioso.',
  'Horas después: vómitos, diarrea y dolor de cabeza; en los casos graves, daño en el hígado, convulsiones y coma.',
  AMATOX_QH,
  ['Con las colmenillas (Morchella): la colmenilla tiene el sombrero con alveolos como un panal, es hueca de una '
   'pieza de arriba abajo y está unida al pie; la falsa, pliegues como un cerebro.'],
  [W + 'Gyromitra_esculenta', E + 'Gyromitra_esculenta']))
S.append(sp('Entoloma sinuatum (Bull.) P. Kumm.', 'Entolomataceae', 'hongo', ['pérfido', 'entoloma lívido'],
  'Seta grande: sombrero de 6 a 20 cm, gris blanquecino. Láminas amarillentas de joven y rosadas después. Pie '
  'blanco y robusto. Huele a harina.',
  'Bosques de árboles de hoja ancha, sobre todo robles y hayas. Otoño.',
  1, 'Tóxica: causa una gastroenteritis muy fuerte.',
  'Toda la seta.',
  'De 30 minutos a 2 horas después: vómitos, diarrea muy fuerte y dolor de cabeza, con deshidratación. Puede '
  'durar hasta 2 días.',
  SETA_QH,
  ['Con la seta de San Jorge o perretxiko (Calocybe gambosa) y con la molinera (Clitopilus prunulus).'],
  [W + 'Entoloma_sinuatum', E + 'Entoloma_sinuatum']))
S.append(sp('Omphalotus olearius (DC.) Singer', 'Omphalotaceae', 'hongo', ['seta del olivo', 'seta de olivo'],
  'Setas de color naranja intenso, en matas. Sombrero de 5 a 12 cm, con el centro hundido. Láminas que bajan por el '
  'pie. En la oscuridad, las láminas pueden brillar.',
  'En matas al pie de olivos, encinas, castaños y otros árboles de hoja ancha, sobre madera o raíces. Otoño.',
  1, 'Tóxica: causa una gastroenteritis fuerte.',
  'Toda la seta.',
  'Poco después de comerla: vómitos, dolor de vientre y diarrea.',
  SETA_QH,
  ['Con el rebozuelo (Cantharellus cibarius): el rebozuelo sale suelto en el suelo, no en matas sobre madera, y '
   'tiene pliegues en vez de láminas.'],
  [W + 'Omphalotus_olearius', E + 'Omphalotus_olearius']))
S.append(sp('Clitocybe dealbata (Sowerby) P. Kumm.', 'Tricholomataceae', 'hongo', ['clitocibe blanca',
  'clitocybe de los prados'],
  'Seta pequeña y blanquecina: sombrero de 2 a 4 cm, como empolvado de blanco. Láminas que bajan por el pie. Hay '
  'otras parecidas igual de tóxicas (Clitocybe rivulosa) y muchas Inocybe con el mismo veneno.',
  'Prados, céspedes y bordes de caminos, a veces en corros. Verano y otoño.',
  1, 'Tóxica: tiene muscarina.',
  'Toda la seta, por la muscarina.',
  'De 15 a 30 minutos después: mucho sudor, saliva y lágrimas, pupilas pequeñas, vómitos, diarrea y pulso lento. '
  'Suele pasar en unas 2 horas, pero en casos graves falla el corazón o la respiración. En el hospital tienen '
  'antídoto (atropina).',
  SETA_QH,
  ['Con la senderuela (Marasmius oreades), que sale en los mismos corros de los prados.'],
  [W + 'Clitocybe_dealbata', E + 'Clitocybe_dealbata']))
S.append(sp('Tricholoma equestre (L.) P. Kumm.', 'Tricholomataceae', 'hongo', ['seta de los caballeros',
  'verderol', 'tricoloma ecuestre'],
  'Sombrero de 5 a 12 cm, amarillo verdoso con el centro más oscuro. Láminas amarillo azufre. Pie amarillo.',
  'Pinares sobre suelo arenoso, en otoño.',
  2, 'Se consideraba comestible, pero comerla varias veces seguidas ha causado muertes por daño muscular.',
  'Toda la seta, sobre todo si se come en varias comidas seguidas.',
  'Días después: dolores y debilidad muscular, orina oscura y fatiga; en casos graves, fallo del corazón o la '
  'respiración.',
  SETA_QH,
  ['Con otras setas amarillas de los pinares.'],
  [W + 'Tricholoma_equestre', E + 'Tricholoma_equestre']))
S.append(sp('Paxillus involutus (Batsch) Fr.', 'Paxillaceae', 'hongo', ['enrollado', 'paxilo'],
  'Sombrero de 5 a 12 cm, pardo, con el borde enrollado hacia dentro. Láminas que bajan por el pie y se manchan de '
  'marrón al tocarlas.',
  'Bosques de árboles de hoja ancha y coníferas, parques y jardines. Verano y otoño.',
  2, 'Se creía comestible, pero puede destruir los glóbulos rojos aunque esté bien cocinada; puede ser mortal.',
  'Toda la seta, cruda o cocinada. El daño viene del sistema inmune: a quien la ha comido antes, le afecta más.',
  'Vómitos y diarrea, y en los casos graves, destrucción de glóbulos rojos con dolor de vientre, orina oscura y '
  'fallo del riñón.',
  SETA_QH,
  ['Con otras setas pardas de láminas: no se debe comer aunque alguien diga que "siempre la ha comido".'],
  [W + 'Paxillus_involutus', E + 'Paxillus_involutus']))
out = {'fuente': 'Especies muy tóxicas que no recoge el Inventario Español de los Conocimientos Tradicionales: '
                 'fichas de Centinela contrastadas con Wikipedia.', 'especies': S}
json.dump(out, open(sys.argv[1], 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
print(len(S), 'especies')
