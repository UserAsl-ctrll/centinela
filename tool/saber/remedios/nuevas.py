"""Fichas de remedios añadidas en diciembre de 2026: plantas de Europa y del mundo.

La dosis se traduce de la monografía de la EMA y se guarda el texto original al lado;
construir.py comprueba que cada cifra de la dosis esté en ese original.
"""
A12 = ('No en menores de 12 años.', 12)
A18 = ('No en menores de 18 años.', 18)
NOEMB = 'No recomendado: la EMA dice que su seguridad en embarazo y lactancia no está establecida.'
RESP = 'Dificultad para respirar, fiebre o flemas con pus: médico.'
ORINA = 'Fiebre, dolor en la espalda, sangre en la orina o escozor que no mejora en 48 horas: médico. Una infección que sube al riñón necesita antibiótico.'
DIG = 'Dolor fuerte, vómitos con sangre, heces negras, adelgazar sin querer o más de 2 semanas igual: médico.'
BILIS = 'Piedras en la vesícula, obstrucción de las vías biliares o enfermedad del hígado.'
AGUA = 'Corazón o riñón enfermos, si te han dicho que bebas poco.'
ARTI = 'Articulación hinchada, roja o caliente, o con fiebre: médico el mismo día.'
PIEL = 'Fiebre, rojez que crece, pus o calor: es una infección, médico.'

F = []
def f(id, remedio, cient, slug, latin, problema, nombres, problemas, nivel, como, dosis, orig, cifras, dura, no, edad, basta, origen, conseguir, pruebas, inter=(), emb=NOEMB, apto=False):
    F.append(dict(id=id, remedio=remedio, cientificos=cient, slug=slug, latin=latin, problema=problema, nombres=nombres, problemas=problemas,
                  nivel=nivel, como=como, dosis=dosis, dosis_fuente=orig, cifras=cifras, duracion_max=dura, no_usar=no, edad=edad,
                  cuando_no_basta=basta, origen=origen, conseguir=conseguir, pruebas=pruebas, interacciones=list(inter), embarazo=emb, embarazo_apto=apto))
TU, WEU = 'EMA-TU', 'EMA-WEU'
def sin(t): return ('sin_estudios', t, [])
def deb(t, *p): return ('evidencia_debil', t, p)
def cor(t, *p): return ('corroborada', t, p)
def con(t, *p): return ('contradicha', t, p)

# ---------------------------------------------------------------- respirar
f('pelargonio_resfriado', 'Raíz de pelargonio africano', ['Pelargonium sidoides'], 'pelargonii-radix', 'Pelargonium sidoides DC, radix',
  'Síntomas del resfriado (desde 3 años)', ['pelargonio', 'pelargonium', 'geranio africano'], ['resfriado', 'catarro', 'constipado', 'bronquitis', 'sinusitis'], TU,
  'Extracto de farmacia en gotas o comprimidos. La raíz suelta no se usa en casa: no hay dosis conocida.',
  'Extracto seco, desde 12 años: 20 mg, 3 veces al día. Niños de 6 a 12 años: 20 mg, 2 veces al día. Niños de 3 a 5 años: 6,67 mg, 3 veces al día, en líquido.',
  'Adolescents over the age of 12 years, adults and elderly Single dose: 20 mg, 3 times daily Daily dose: 60 mg Children between 6-12 years Single dose: 13.3 mg, 3 times daily; or 20 mg, 2 times daily Daily dose: 40 mg Children between 3 and 5 years Single dose: 6.67 mg, 3 times daily',
  [('20 mg', 'de extracto seco, desde 12 años'), ('3', 'veces al día')], 'Si dura más de 1 semana, médico.',
  ['Alergia a la planta.', 'Enfermedad del hígado: se han dado casos de hepatitis. Déjalo si se pone amarilla la piel o la orina oscura.'], ('Desde 3 años, con su dosis.', 3), RESP,
  'Sudáfrica', 'Solo comprada, en farmacia.',
  deb('Cochrane reunió 8 ensayos: puede aliviar la bronquitis aguda en adultos y niños, con pruebas de baja calidad. En resfriado y sinusitis, muy baja.', 24146345))
f('equinacea_resfriado', 'Equinácea', ['Echinacea purpurea'], 'echinaceae-purpureae-herba', 'Echinacea purpurea (L.) Moench, herba recens',
  'Prevenir y acortar el resfriado (12 años o más)', ['equinacea', 'echinacea'], ['resfriado', 'catarro', 'constipado'], WEU,
  'Zumo exprimido de la planta fresca en flor, de farmacia. Empieza con los primeros síntomas.',
  'Zumo exprimido: 1,5 a 4,5 ml por toma; 6 a 9 ml al día.',
  'Single dose: 1.5-4.5 ml expressed juice 10 to 20 g /100 g of expressed juice or Daily dose: 6-9 ml expressed juice.',
  [('1,5–4,5 ml', 'de zumo por toma'), ('6–9 ml', 'al día')], 'No más de 10 días.',
  ['Alergia a las margaritas, la manzanilla o la ambrosía (misma familia).', 'Enfermedades autoinmunes, defensas bajas o tuberculosis.'], A12, RESP,
  'Norteamérica', 'Se cultiva bien en Bélgica. El zumo preparado, en farmacia.',
  con('Cochrane revisó 24 ensayos: como tratamiento no demuestra que ayude. Para prevenir hay una tendencia pequeña y dudosa.', 24554461))
f('hiedra_tos', 'Hoja de hiedra (extracto)', ['Hedera helix'], 'hederae-helicis-folium', 'Hedera helix L., folium',
  'Tos con flemas (desde 2 años)', ['hiedra', 'jarabe de hiedra'], ['tos con flemas', 'tos', 'flemas', 'mocos', 'bronquitis'], WEU,
  'Solo jarabe o comprimidos de farmacia. La planta del jardín es tóxica: no hagas infusión.',
  'Extracto seco (6-7:1, etanol 40 %), desde 12 años: 14 a 18 mg, 3 veces al día. Niños de 6 a 11 años: 9 a 18 mg, 1 a 3 veces al día. Niños de 2 a 5 años: 7 a 9 mg, 2 o 3 veces al día.',
  'b) Single dose: 14-18 mg three times daily Daily dose: 42-54 mg … Children between 6-11 years of age b) Single dose: 9-18 mg, one to three times daily … Children between 2-5 years of age b) Single dose: 7-9 mg, two to three times daily (Dry extract (DER 6-7:1), extraction solvent ethanol 40% m/m; adolescents: 12 years and over)',
  [('14–18 mg', 'de extracto, desde 12 años'), ('3', 'veces al día')], 'Si dura más de 1 semana, médico.',
  ['Menores de 2 años: puede empeorar la respiración.', 'Alergia a la hiedra.', 'Gastritis o úlcera, con cuidado.'], ('Desde 2 años, con su dosis.', 2), RESP,
  'Europa', 'Crece en toda Bélgica, pero solo vale el preparado de farmacia.',
  deb('En varios ensayos la tos baja antes, pero el efecto es pequeño y los estudios, flojos.', 33523253, 17063641))
f('eucalipto_tos', 'Hoja de eucalipto', ['Eucalyptus globulus'], 'eucalypti-folium', 'Eucalyptus globulus Labill., folium',
  'Tos del resfriado (12 años o más)', ['eucalipto', 'vahos de eucalipto', 'vaho'], ['tos', 'catarro', 'nariz tapada', 'congestion', 'sinusitis'], TU,
  'En infusión o en vahos. Pon el agua en un cuenco sobre la mesa y no te acerques demasiado: los vahos queman.',
  'Infusión: 1,5 a 3 g de hoja troceada en 150 ml de agua hirviendo, hasta 4 veces al día. Vahos: 3 g en agua hirviendo, hasta 3 veces al día.',
  'Herbal tea: 1.5 - 3 g of the comminuted herbal substance in 150 ml of boiling water as a herbal infusion, up to 4 times daily. Inhalation: 3 g of the comminuted herbal substance in boiling water, up to 3 times daily.',
  [('1,5–3 g', 'de hoja en 150 ml de agua hirviendo'), ('4', 'veces al día como mucho')], 'Si dura más de 1 semana, médico.',
  ['Menores de 2 años y medio: puede cerrarles la garganta.', 'Vahos con niños cerca: el agua hirviendo es la causa de muchas quemaduras.', 'Nunca te tragues el aceite esencial.'], A12, RESP,
  'Australia; plantado en el sur de Europa', 'Comprado seco. En Bélgica se hiela.',
  deb('Seis ensayos con preparados de eucalipto: menos tos que con placebo, pero la mejora es mínima.', 35294302))
f('ajo_resfriado', 'Ajo', ['Allium sativum'], 'allii-sativi-bulbus', 'Allium sativum L., bulbus',
  'Síntomas del resfriado (12 años o más)', ['ajo', 'ajos'], ['resfriado', 'catarro', 'constipado'], TU,
  'Extracto seco en cápsulas. En la comida, el que quieras.',
  'Extracto seco (5:1, etanol 34 %): 100 a 200 mg, 1 o 2 veces al día.',
  'c) Dry extract: Single dose: 100-200 mg 1-2 times daily Daily dose: 100-400 mg (Dry extract (DER 5:1), extraction solvent ethanol 34% V/V)',
  [('100–200 mg', 'de extracto seco'), ('1–2', 'veces al día')], 'Si dura más de 1 semana, médico.',
  ['No pongas ajo crudo sobre la piel ni en una herida: quema.', 'Déjalo 7 días antes de una operación: sangras más.', 'Alergia al ajo.'], A12, RESP,
  'Asia central; se cultiva en toda Europa', 'Se cultiva en cualquier huerto: se planta en otoño.',
  deb('Cochrane solo encontró un ensayo válido (146 personas): menos resfriados en quien lo tomó, pero duraban casi lo mismo. No basta para afirmarlo.', 25386977),
  inter=['Anticoagulantes y antiagregantes (Sintrom, aspirina): más riesgo de sangrar.', 'Saquinavir (VIH): le quita efecto.'])
f('andrografis_resfriado', 'Andrografis', ['Andrographis paniculata'], None, None,
  'Síntomas de infección respiratoria leve', ['andrografis', 'andrographis'], ['resfriado', 'dolor de garganta', 'tos'], 'A',
  'Extracto en comprimidos, muy usado en Asia y en Escandinavia. Es muy amargo.', None, None, [], 'En los ensayos, menos de 1 semana.',
  ['Embarazo y lactancia.', 'Alergia a la planta. Nunca inyectado.'], A18, RESP,
  'India y sudeste de Asia', 'Solo comprada. En Bélgica no aguanta el invierno.',
  deb('Una revisión de 33 ensayos ve menos tos y dolor de garganta y menos días de baja, pero la calidad de los estudios es mala.', 28783743),
  emb='No: falta saber si es segura.')
f('gordolobo_garganta', 'Flor de gordolobo', ['Verbascum thapsus', 'Verbascum phlomoides', 'Verbascum densiflorum'], 'verbasci-flos', 'Verbascum thapsus L., V. densiflorum Bertol. y V. phlomoides L., flos',
  'Dolor de garganta con tos seca del resfriado (12 años o más)', ['gordolobo', 'verbasco'], ['dolor de garganta', 'garganta irritada', 'tos seca', 'carraspera', 'garganta'], TU,
  'En infusión. Cuélala por un paño fino: los pelillos de la planta irritan la garganta.',
  '1,5 a 2 g de flores en 150 ml de agua hirviendo, 3 o 4 veces al día.',
  '1.5-2 g of the herbal substance or the comminuted herbal substance in 150 ml boiling water as a herbal infusion three to four times daily.',
  [('1,5–2 g', 'de flores en 150 ml de agua hirviendo'), ('3–4', 'veces al día')], 'Si dura más de 1 semana, médico.',
  ['Alergia a la planta.', 'No la confundas sin flor con la dedalera, que es mortal.'], A12, RESP,
  'Europa', 'Silvestre en Bélgica. En huerto: segundo año, flor amarilla en verano.', sin('No hay ensayos en personas. Se admite por su uso de siempre.'))
f('liquen_islandia_garganta', 'Liquen de Islandia', ['Cetraria islandica'], 'lichen-islandicus', 'Cetraria islandica (L.) Acharius s.l., thallus',
  'Garganta irritada con tos seca (12 años o más)', ['liquen de islandia', 'musgo de islandia'], ['garganta irritada', 'dolor de garganta', 'tos seca', 'carraspera'], TU,
  'En infusión o en agua fría. Suelta una gelatina que recubre la garganta.',
  '1,5 g de liquen troceado en 150 ml de agua hirviendo, o en agua fría, 3 o 4 veces al día. En total, 4 a 6 g al día.',
  'Herbal tea: 1.5 g of the comminuted herbal substance in 150 ml of boiling water as a herbal infusion or as a macerate 3 to 4 times daily Daily dose: 4–6 g',
  [('1,5 g', 'de liquen en 150 ml de agua'), ('3–4', 'veces al día')], 'Si dura más de 1 semana, médico.',
  ['Alergia a los líquenes.', 'Toma otras medicinas media hora o una hora antes: puede retrasar su absorción.'], A12, RESP,
  'Norte de Europa y montañas', 'Mejor comprado: crece muy despacio y acumula metales.', sin('No hay ensayos buenos en personas para esta infusión.'))
f('malva_garganta', 'Flor de malva', ['Malva sylvestris'], 'malvae-sylvestris-flos', 'Malva sylvestris L., flos',
  'Garganta irritada con tos seca; estómago irritado (12 años o más)', ['malva', 'flor de malva'], ['garganta irritada', 'dolor de garganta', 'tos seca', 'garganta', 'dolor de estomago', 'gastritis'], TU,
  'En infusión o hervida unos minutos. Suelta mucílago, que suaviza.',
  '1 a 2 g de flores en 250 ml de agua hirviendo, 2 o 3 veces al día.',
  '1–2 g of the comminuted herbal substance in 250 ml of boiling water as a herbal infusion or in 250 ml of water as a decoction 2-3 times daily. Average daily dose: 5 g',
  [('1–2 g', 'de flores en 250 ml de agua hirviendo'), ('2–3', 'veces al día')], 'Garganta: 1 semana. Estómago: 2 semanas. Si sigue, médico.',
  ['Alergia a la planta.'], A12, RESP, 'Europa', 'Silvestre en Bélgica, junto a caminos y muros. Fácil en huerto.', sin('No hay ensayos en personas. Se admite por su uso de siempre.'))
f('marrubio_tos', 'Marrubio', ['Marrubium vulgare'], 'marrubii-herba', 'Marrubium vulgare L., herba',
  'Tos con flemas del resfriado; gases y falta de apetito (12 años o más)', ['marrubio'], ['tos con flemas', 'flemas', 'tos', 'gases', 'hinchazon', 'falta de apetito'], TU,
  'En infusión. Es muy amargo. Para el apetito, media hora antes de comer.',
  '1 a 2 g de planta troceada en 250 ml de agua hirviendo, 3 veces al día.',
  'Herbal tea: 1-2 g of the comminuted herbal substance in 250 ml of boiling water as a herbal infusion, 3 times daily. Daily dose: 3-6 g',
  [('1–2 g', 'de planta en 250 ml de agua hirviendo'), ('3', 'veces al día')], 'Tos: 1 semana. Digestión: 2 semanas. Si sigue, médico.',
  [BILIS, 'Úlcera activa.', 'Alergia a la menta, el tomillo o la salvia (misma familia).'], A12, RESP,
  'Sur y centro de Europa', 'Raro en Bélgica. Fácil en maceta o huerto seco.', sin('No hay ensayos buenos en personas.'))
f('anis_tos_gases', 'Anís', ['Pimpinella anisum'], 'anisi-fructus', 'Pimpinella anisum L., fructus',
  'Gases con retortijones; tos con flemas del resfriado (12 años o más)', ['anis', 'anis verde', 'semillas de anis'], ['gases', 'retortijones', 'hinchazon', 'flatulencia', 'tos con flemas'], TU,
  'Machaca los frutos justo antes de la infusión.',
  '1 a 3,5 g de frutos machacados en 150 ml de agua hirviendo, 3 veces al día.',
  'Herbal tea: 1 to 3.5 g of the whole or (freshly) comminuted or crushed aniseed in 150 ml of boiling water as a herbal infusion 3 times daily',
  [('1–3,5 g', 'de frutos en 150 ml de agua hirviendo'), ('3', 'veces al día')], 'No más de 2 semanas.',
  ['Alergia al anís, el hinojo, el apio o el cilantro.', 'No lo confundas con el anís estrellado japonés, que es tóxico: compra anís verde.'], A12, DIG,
  'Mediterráneo oriental', 'Se compra en cualquier tienda de especias. En huerto, solo con verano cálido.',
  deb('En un ensayo con 107 personas con digestión pesada mejoró más que el placebo. Cochrane lo valora como prueba de baja calidad.', 37323050))

# ---------------------------------------------------------------- digestión
f('regaliz_digestion', 'Raíz de regaliz', ['Glycyrrhiza glabra'], 'liquiritiae-radix', 'Glycyrrhiza glabra L., radix',
  'Ardor y digestión pesada; tos con flemas (adultos)', ['regaliz', 'palo de regaliz', 'orozuz'], ['ardor', 'acidez', 'reflujo', 'digestion pesada', 'indigestion', 'gastritis'], TU,
  'En infusión o hervida unos minutos. Una taza después de comer.',
  '1,5 a 2 g de raíz troceada en 150 ml de agua hirviendo, de 2 a 4 veces al día, después de comer.',
  'Herbal tea: 1.5 - 2 g of comminuted herbal substance in 150 ml of boiling water as an herbal infusion or decoction, 2 to 4 times daily. Take one cup after meals.',
  [('1,5–2 g', 'de raíz en 150 ml de agua hirviendo'), ('2–4', 'veces al día')], 'No más de 4 semanas. Si a las 2 semanas sigue igual, médico.',
  ['Tensión alta, corazón, riñón o hígado enfermos: sube la tensión y baja el potasio.', 'Junto con caramelos de regaliz u otros productos con regaliz.'], A18, DIG,
  'Mediterráneo y Asia', 'Comprada. Se puede cultivar, pero tarda 3 o 4 años.', sin('Hay ensayos pequeños con extractos, pero ninguno bueno con la infusión.'),
  inter=['Diuréticos, digoxina, corticoides y laxantes: juntos bajan demasiado el potasio.', 'Medicinas para la tensión: les quita efecto.'])
f('menta_aceite_colon', 'Aceite de menta en cápsulas', ['Mentha x piperita'], 'menthae-piperitae-aetheroleum', 'Mentha x piperita L., aetheroleum',
  'Retortijones, gases y colon irritable (desde 8 años)', ['aceite de menta', 'capsulas de menta'], ['retortijones', 'colon irritable', 'gases', 'dolor de barriga', 'dolor de tripa', 'flatulencia'], WEU,
  'Solo en cápsulas que se deshacen en el intestino, media hora antes de comer y sin masticar. Suelto quema la boca y el estómago.',
  'Desde 12 años: 0,2 a 0,4 ml en cápsula gastrorresistente, 2 o 3 veces al día. Niños de 8 a 11 años: 0,2 ml, 3 veces al día.',
  'Adolescents, adults and elderly 0.2–0.4 ml in solid gastro–resistant dosage forms. Daily dose 0.6–1.2 ml divided in two or three times daily. Children between 8 to 11 years of age 0.2 ml solid gastro–resistant dosage forms three times daily. Daily dose 0.6 ml. (adolescents: 12 years and over)',
  [('0,2–0,4 ml', 'por cápsula, desde 12 años'), ('2–3', 'veces al día')], 'Normalmente 1 o 2 semanas. Nunca más de 3 meses seguidos.',
  ['Hígado enfermo, piedras o inflamación de la vesícula.', 'Ardor o hernia de hiato: lo empeora.', 'Nunca el aceite suelto por boca.'], ('Desde 8 años, con su dosis.', 8), DIG,
  'Europa', 'Las cápsulas, en farmacia. La hoja sí se cultiva en casa: mira la ficha de la infusión.',
  deb('Diez ensayos (1.030 personas) con colon irritable: mejora 1 de cada 4 que lo toman. Las pruebas son de calidad muy baja y da más ardor que el placebo.', 35942669),
  inter=['Antiácidos y omeprazol: la cápsula se abre antes de tiempo. Sepáralos.'])
f('jengibre_digestivo', 'Jengibre', ['Zingiber officinale'], 'zingiberis-rhizoma', 'Zingiber officinale Roscoe, rhizoma',
  'Gases, hinchazón y retortijones leves (adultos)', ['jengibre'], ['gases', 'hinchazon', 'digestion pesada', 'indigestion', 'nauseas', 'ganas de vomitar'], TU,
  'Raíz seca en polvo, con agua o comida.', '0,18 a 1 g de raíz en polvo, 3 veces al día.',
  'Indication 2) Adults and Elderly a) Powdered herbal substance 0.18-1 g 3 times daily.',
  [('0,18–1 g', 'de raíz en polvo'), ('3', 'veces al día')], 'Si dura más de 2 semanas, médico.',
  ['Alergia al jengibre.', 'Puede dar ardor de estómago.'], A18, DIG, 'Asia tropical', 'Comprado. En maceta dentro de casa crece, despacio.',
  deb('Una revisión de revisiones ve efecto claro contra las náuseas del embarazo, con 0,5 a 3 g al día. Para los gases hay menos datos.', 35147170, 27701665),
  emb='Los estudios en embarazadas no ven daño y ayuda con las náuseas. Consúltalo antes con la matrona o el médico.')
f('alcaravea_gases', 'Alcaravea', ['Carum carvi'], 'carvi-fructus', 'Carum carvi L., fructus',
  'Gases e hinchazón (12 años o más)', ['alcaravea', 'carvi', 'comino de prado'], ['gases', 'hinchazon', 'flatulencia', 'digestion pesada', 'indigestion'], TU,
  'Machaca los frutos justo antes y haz la infusión.', '0,5 a 2 g de frutos en 150 ml de agua hirviendo, de 1 a 3 veces al día.',
  'Herbal tea: 0.5-2 g of the herbal substance or comminuted herbal substance in 150 ml of boiling water as a herbal infusion, 1-3 times daily',
  [('0,5–2 g', 'de frutos en 150 ml de agua hirviendo'), ('1–3', 'veces al día')], 'Si dura más de 2 semanas, médico.',
  [BILIS, 'Alergia al apio, el anís, el hinojo o el abedul.'], A12, DIG, 'Europa y Asia', 'Se siembra en huerto en Bélgica y da fruto el segundo año. No la recojas silvestre: se parece a la cicuta.',
  deb('Lo estudiado es la mezcla de aceite de alcaravea y de menta en cápsulas: alivia a corto plazo. De la infusión no hay ensayos.', 31827561))
f('alcachofa_digestivo', 'Hoja de alcachofera', ['Cynara cardunculus'], 'cynarae-folium', 'Cynara cardunculus L. (syn. Cynara scolymus L.), folium',
  'Digestión pesada, hinchazón y gases (12 años o más)', ['alcachofa', 'alcachofera', 'hoja de alcachofa'], ['digestion pesada', 'indigestion', 'hinchazon', 'gases', 'empacho'], TU,
  'La hoja grande de la planta, no la alcachofa que se come. Seca y en infusión. Amarga.',
  '1,5 g de hoja seca en 150 ml de agua hirviendo, 4 veces al día, o 3 g, 1 o 2 veces al día.',
  '1.5 g of the comminuted herbal substance in 150 ml of boiling water as a herbal infusion 4 times daily or 3 g of the comminuted herbal substance in 150 ml of boiling water as a herbal infusion 1-2 times daily Daily dose 3-6 g',
  [('1,5 g', 'de hoja en 150 ml de agua hirviendo'), ('4', 'veces al día')], 'Si dura más de 2 semanas, médico.',
  [BILIS, 'Alergia a las margaritas o la alcachofa.'], A12, DIG, 'Mediterráneo', 'Se cultiva en Bélgica, protegida en invierno.',
  deb('En un ensayo de 6 semanas el extracto de hoja mejoró la digestión pesada algo más que el placebo.', 14653829))
f('curcuma_digestivo', 'Cúrcuma', ['Curcuma longa'], 'curcumae-longae-rhizoma', 'Curcuma longa L., rhizoma',
  'Digestión lenta, pesadez y gases (adultos)', ['curcuma'], ['digestion pesada', 'indigestion', 'gases', 'hinchazon'], TU,
  'En polvo o en infusión.', '0,5 a 1 g de polvo, 2 o 3 veces al día. O 0,5 a 1 g de raíz troceada en 150 ml de agua hirviendo, 2 o 3 veces al día.',
  'a) Powdered herbal substance: 0.5-1 g, 2-3 times daily; b) Herbal tea: 0.5-1.0 g comminuted herbal substance in 150 ml of boiling water as an infusion, 2-3 times daily',
  [('0,5–1 g', 'de polvo'), ('2–3', 'veces al día')], 'Si dura más de 2 semanas, médico.', [BILIS, 'Alergia a la cúrcuma.'], A18, DIG,
  'India y sudeste de Asia', 'Especia fácil de comprar y guardar.', deb('26 estudios, casi todos con fallos: es segura, pero no está claro que ayude a la digestión.', 38503513))
f('genciana_apetito', 'Raíz de genciana', ['Gentiana lutea'], 'gentianae-radix', 'Gentiana lutea L., radix',
  'Falta de apetito y digestión pesada (adultos)', ['genciana'], ['falta de apetito', 'sin apetito', 'inapetencia', 'digestion pesada', 'indigestion'], TU,
  'En infusión, media hora antes de comer. Muy amarga: de eso se trata.', '0,6 a 2 g de raíz troceada en 150 ml de agua hirviendo, de 1 a 3 veces al día.',
  '0.6-2 g of the comminuted herbal substance in 150 ml of boiling water as an infusion 1-3 times per day Daily dose: 0.6-6 g',
  [('0,6–2 g', 'de raíz en 150 ml de agua hirviendo'), ('1–3', 'veces al día')], 'Si dura más de 2 semanas, médico.',
  ['Úlcera de estómago.', 'Alergia a la genciana.', 'No la recojas: sin flor se confunde con el vedegambre, que es mortal, y está protegida.'], A18, DIG,
  'Montañas de Europa', 'Solo comprada.', sin('No hay ensayos en personas de esta infusión sola.'))
f('centaura_digestivo', 'Centaura menor', ['Centaurium erythraea'], 'centaurii-herba', 'Centaurium erythraea Rafn. s.l., herba',
  'Digestión pesada y falta de apetito (adultos)', ['centaura menor', 'centaura'], ['falta de apetito', 'digestion pesada', 'indigestion'], TU,
  'En infusión, media hora antes de comer.', '1 a 4 g de planta troceada en 200 ml de agua hirviendo, hasta 4 veces al día.',
  '1-4 g of the comminuted herbal substance in 200 ml of boiling water as a herbal infusion, up to 4 times daily',
  [('1–4 g', 'de planta en 200 ml de agua hirviendo'), ('4', 'veces al día como mucho')], 'Si dura más de 2 semanas, médico.', ['Úlcera de estómago.', 'Alergia a la planta.'], A18, DIG,
  'Europa', 'Silvestre en Bélgica, en dunas y prados pobres. Poca: mejor comprada.', sin('No hay ensayos en personas.'))
f('boldo_digestivo', 'Hoja de boldo', ['Peumus boldus'], 'boldi-folium', 'Peumus boldus Molina, folium',
  'Digestión pesada y retortijones leves (adultos)', ['boldo'], ['digestion pesada', 'indigestion', 'retortijones', 'empacho'], TU,
  'En infusión.', '1 a 2 g de hoja troceada en 150 ml de agua hirviendo, 2 o 3 veces al día.',
  '1–2 g of the comminuted herbal substance in 150 ml of boiling water as a herbal infusion, 2-3 times daily',
  [('1–2 g', 'de hoja en 150 ml de agua hirviendo'), ('2–3', 'veces al día')], 'Si dura más de 2 semanas, médico.', [BILIS, 'Alergia al boldo.'], A18, DIG,
  'Chile', 'Solo comprada.', sin('No hay ensayos buenos en personas.'), emb='No: los estudios en animales aconsejan evitarlo en embarazo y lactancia.')
f('lino_estrenimiento', 'Semillas de lino', ['Linum usitatissimum'], 'lini-semen', 'Linum usitatissimum L., semen',
  'Estreñimiento habitual (12 años o más)', ['lino', 'linaza', 'semillas de lino'], ['estrenimiento', 'estrenido', 'estrenida', 'no puedo hacer de vientre', 'ir al bano'], WEU,
  'Enteras o rotas, siempre con un vaso grande de agua. Hace efecto a las 12-24 horas. Nunca justo antes de acostarte.',
  '10 a 15 g de semillas con 150 ml de agua, 2 o 3 veces al día, y bebe más agua el resto del día.',
  'Single dose 10 - 15 g, 2 - 3 times daily … Take 10 - 15 g seeds with 150 ml water, milk, fruit juice or similar aqueous liquid 2 - 3 times daily; then maintain adequate fluid intake.',
  [('10–15 g', 'de semillas con 150 ml de agua'), ('2–3', 'veces al día')], 'Si en 3 días no funciona, médico.',
  ['Sin agua suficiente: se hincha y puede atascar la garganta o el intestino.', 'Dificultad para tragar.', 'Tripa dura con vómitos o sin echar gases: puede ser una obstrucción.', 'Cambio en el ritmo de más de 2 semanas o sangre en las heces: médico antes.', 'Tumores que dependen de hormonas.'], A12,
  'Dolor fuerte de tripa, vómitos, no echar gases o sangre: 112 o urgencias.', 'Mediterráneo; cultivado en Bélgica', 'Se cultiva en Bélgica desde siempre. La semilla dura años guardada en seco.',
  deb('En un ensayo con 53 personas con diabetes mejoró el estreñimiento más que el placebo. La EMA lo admite como uso bien establecido.', 29760761),
  inter=['Tómalo media hora o una hora antes o después de otras medicinas: retrasa su absorción.'], emb='No se conocen efectos malos en el embarazo ni en la lactancia.', apto=True)
f('ispagula_estrenimiento', 'Ispágula (cáscara de psyllium)', ['Plantago ovata'], 'plantaginis-ovatae-seminis-tegumentum', 'Plantago ovata Forssk., seminis tegumentum',
  'Estreñimiento habitual; heces blandas con hemorroides o fisura (desde 6 años)', ['psyllium', 'ispagula', 'plantago ovata', 'zaragatona'], ['estrenimiento', 'estrenido', 'estrenida', 'no puedo hacer de vientre', 'hemorroides', 'fisura', 'colon irritable'], WEU,
  'Mezcla la dosis con mucha agua y bébela enseguida: 30 ml de agua por cada gramo. Hace efecto a las 12-24 horas.',
  'Desde 12 años: 7 a 11 g al día, repartidos en 1 a 3 tomas. Niños de 6 a 12 años: 3 a 8 g al día, en 1 a 3 tomas.',
  'Adolescents, adults and elderly Daily dose 7 – 11 g herbal substance/herbal preparation in 1 – 3 single doses Children from 6 to 12 years of age Daily dose 3 – 8 g herbal substance/herbal preparation in 1 – 3 single doses.',
  [('7–11 g', 'al día, desde 12 años'), ('1–3', 'tomas al día')], 'Si en 3 días no funciona, médico.',
  ['Sin agua suficiente: puede atascar la garganta o el intestino.', 'Dificultad para tragar.', 'Tripa dura con vómitos o sin echar gases.', 'Cambio en el ritmo de más de 2 semanas o sangre en las heces: médico antes.'], ('Desde 6 años, con su dosis.', 6),
  'Dolor fuerte de tripa, vómitos, no echar gases o sangre: 112 o urgencias.', 'India e Irán', 'Comprada: en farmacia o supermercado. Dura años en seco.',
  cor('La fibra que mejor funciona en el estreñimiento crónico según una revisión de ensayos: sobre todo con más de 10 g al día y 4 semanas.', 35816465, 34074830),
  inter=['Tómala media hora o una hora antes o después de otras medicinas.', 'Litio, digoxina, carbamazepina y anticoagulantes: puede retrasarlos.', 'Con opioides, solo si lo dice el médico.'], emb='Se puede usar si cambiar la comida no basta. Coméntalo con la matrona.', apto=True)
f('sen_estrenimiento', 'Hoja de sen', ['Senna alexandrina'], 'sennae-folium', 'Senna alexandrina Mill., folium',
  'Estreñimiento de unos días, cuando la fibra no basta (12 años o más)', ['sen', 'hojas de sen', 'senosidos'], ['estrenimiento', 'estrenido', 'estrenida', 'no puedo hacer de vientre'], WEU,
  'Comprimidos o sobres de farmacia con la cantidad medida. A ojo, en infusión, es fácil pasarse. Por la noche: actúa a las 8-12 horas.',
  '10 a 30 mg de derivados (calculados como senósido B) una vez al día, por la noche. Empieza por lo mínimo que funcione.',
  'Herbal preparation equivalent to 10 – 30 mg hydroxyanthracene derivatives, calculated as sennoside B (photometric method) to be taken once daily at night. The correct individual dose is the smallest required to produce a comfortable soft-formed motion.',
  [('10–30 mg', 'de senósidos, por la noche')], 'No más de 1 semana. Suele bastar con 2 o 3 veces.',
  ['Embarazo y lactancia.', 'Dolor de tripa sin saber por qué, apendicitis u obstrucción.', 'Enfermedad de Crohn o colitis ulcerosa.', 'Deshidratación.', 'A diario: el intestino se acostumbra.'], A12,
  'Dolor fuerte de tripa, vómitos, no echar gases o sangre: 112 o urgencias.', 'África e India', 'Solo comprada, en farmacia.',
  cor('En un ensayo con 90 personas con estreñimiento crónico funcionó claramente mejor que el placebo.', 32969946),
  inter=['Digoxina, antiarrítmicos, diuréticos, corticoides y regaliz: baja el potasio.'], emb='No: contraindicado.')
f('arandano_azul_diarrea', 'Arándano azul seco', ['Vaccinium myrtillus'], 'myrtilli-fructus-siccus', 'Vaccinium myrtillus L., fructus siccus',
  'Diarrea leve; llagas de la boca (12 años o más)', ['arandano azul', 'arandanos secos', 'mirtilo'], ['diarrea', 'diarreas', 'descomposicion', 'llagas', 'aftas'], TU,
  'El fruto seco, hervido unos 10 minutos. El fresco no vale: suelta la tripa.',
  'Diarrea: 5 a 15 g de frutos secos hervidos en 250 ml de agua, 3 o 4 veces al día. Boca: 20 g en 200 ml de agua, para enjuagar varias veces al día.',
  'Herbal tea: 15-60 g of herbal substance or comminuted herbal substance as a decoction, in divided doses of 5-15 g in 250 ml of water, 3-4 times daily. Indication 2) 20 g of herbal substance or comminuted herbal substance in 200 ml of water. Rinse the mouth several times daily.',
  [('5–15 g', 'de frutos secos en 250 ml de agua'), ('3–4', 'veces al día')], 'Diarrea: 3 días. Boca: 1 semana. Si sigue, médico.',
  ['Alergia al arándano.', 'Sangre en las heces o fiebre alta: no la cortes, médico.'], A12,
  'Sangre, fiebre alta, mucho sueño, no orinar o más de 3 días: médico. Lo primero es siempre el suero.', 'Europa', 'Silvestre en las Ardenas. Se cultiva en tierra ácida. Sécalo a baja temperatura.',
  sin('No hay ensayos en personas con diarrea.'), emb='La EMA dice que se puede usar en embarazo y lactancia.', apto=True)
f('agrimonia_diarrea', 'Agrimonia', ['Agrimonia eupatoria'], 'agrimoniae-herba', 'Agrimonia eupatoria L., herba',
  'Diarrea leve; gárgaras para boca y garganta (12 años o más)', ['agrimonia'], ['diarrea', 'diarreas', 'descomposicion', 'dolor de garganta', 'llagas'], TU,
  'En infusión para beber. Para gárgaras, no la tragues.',
  'Diarrea: 1,5 a 4 g de planta en 250 ml de agua hirviendo, 2 o 3 veces al día. Gárgaras: 1,5 g en 150 ml de agua hirviendo, de 2 a 4 veces al día.',
  'Herbal tea: 1.5–4 g of the comminuted herbal substance in 250 ml (or less) of boiling water as a herbal infusion, 2-3 times daily … 1.5 g of the comminuted herbal substance in 150 ml of boiling water, 2–4 times daily as a gargle',
  [('1,5–4 g', 'de planta en 250 ml de agua hirviendo'), ('2–3', 'veces al día')], 'Diarrea: 3 días. Garganta: 1 semana. Si sigue, médico.', ['Alergia a la planta.'], A12,
  'Sangre, fiebre alta, mucho sueño, no orinar o más de 3 días: médico. Lo primero es siempre el suero.', 'Europa', 'Silvestre en Bélgica, en bordes de camino. Fácil en huerto.', sin('No hay ensayos controlados en personas.'))
f('fresa_diarrea', 'Hoja de fresa silvestre', ['Fragaria vesca'], 'fragariae-folium', 'Fragaria vesca L., folium',
  'Diarrea leve (12 años o más)', ['hoja de fresa', 'fresa silvestre', 'hojas de fresa'], ['diarrea', 'diarreas', 'descomposicion'], TU,
  'En infusión o hervida unos minutos.', 'Adultos: 4 a 5 g de hoja en 150 a 200 ml de agua hirviendo, 2 o 3 veces al día. De 12 a 17 años, la mitad de la taza.',
  'Adults Herbal tea: 4 - 5 g of comminuted herbal substance in 150-200 ml of boiling water, prepared as herbal tea infusion or decoction. Drink 2 - 3 times daily. The use in children under 12 years. Adolescents (12 to 17) Drink half of the tea, 2 - 3 times daily.',
  [('4–5 g', 'de hoja en 150 a 200 ml de agua'), ('2–3', 'veces al día')], '3 días. Si sigue, médico.', ['Alergia a la fresa.'], A12,
  'Sangre, fiebre alta, mucho sueño, no orinar o más de 3 días: médico. Lo primero es siempre el suero.', 'Europa', 'Silvestre en bosques de Bélgica y facilísima en maceta.', sin('No hay ensayos en personas.'))

# ---------------------------------------------------------------- orina
for i, n, c, sl, la, noms, como, dosis, orig, cif, dura, extra, edad, orig2, cons in [
  ('vara_oro_orina', 'Vara de oro', ['Solidago virgaurea'], 'solidaginis-virgaureae-herba', 'Solidago virgaurea L., herba', ['vara de oro', 'solidago'], 'En infusión, y bebe mucha agua además.',
   '3 a 5 g de planta troceada en una infusión, de 2 a 4 veces al día.', 'Comminuted herbal substance for preparation of an infusion: 3-5 g, 2-4 times daily', [('3–5 g', 'de planta por taza'), ('2–4', 'veces al día')], 'De 2 a 4 semanas.',
   'Alergia a las margaritas.', A12, 'Europa', 'Silvestre en Bélgica. No la confundas con la vara de oro americana de los descampados.'),
  ('abedul_orina', 'Hoja de abedul', ['Betula pendula', 'Betula pubescens'], 'betulae-folium', 'Betula pendula Roth y Betula pubescens Ehrh., folium', ['abedul', 'hoja de abedul'], 'Hojas tiernas secas, en infusión, y bebe mucha agua además.',
   '2 a 3 g de hoja troceada en 150 ml de agua hirviendo, hasta 4 veces al día.', 'Herbal tea: 2-3 g of the comminuted herbal substance in 150 ml of boiling water as a herbal infusion up to 4 times daily', [('2–3 g', 'de hoja en 150 ml de agua hirviendo'), ('4', 'veces al día como mucho')], 'De 2 a 4 semanas.',
   'Alergia al polen de abedul.', A12, 'Europa', 'Muy común en Bélgica. Hojas jóvenes, en mayo y junio.'),
  ('cola_caballo_orina', 'Cola de caballo', ['Equisetum arvense'], 'equiseti-herba', 'Equisetum arvense L., herba', ['cola de caballo', 'equiseto'], 'En infusión o hervida de 5 a 15 minutos, y bebe mucha agua además.',
   '1 a 4 g de planta troceada en 150 ml de agua hirviendo, 3 o 4 veces al día.', 'Herbal tea: single dose: 1-4 g of the comminuted herbal substance in 150 ml of boiling water as an infusion or as a decoction (5-15 minutes), 3-4 times daily', [('1–4 g', 'de planta en 150 ml de agua hirviendo'), ('3–4', 'veces al día')], 'De 2 a 4 semanas.',
   'No la recojas si dudas: la cola de caballo de los pantanos (Equisetum palustre) es tóxica.', A12, 'Europa', 'Silvestre en Bélgica, pero hay especies tóxicas muy parecidas: mejor comprada.'),
]:
    f(i, n, c, sl, la, 'Orinar más para limpiar las vías urinarias en molestias leves (12 años o más)', noms, ['cistitis', 'infeccion de orina', 'escozor al orinar', 'orina'], TU, como, dosis, orig, cif, dura,
      [AGUA, extra], edad, ORINA, orig2, cons, sin('No hay ensayos en personas con infección de orina. Hace orinar más; no mata las bacterias.'))

# ---------------------------------------------------------------- dolor
f('menta_aceite_cabeza', 'Aceite de menta en la frente', ['Mentha x piperita'], 'menthae-piperitae-aetheroleum', 'Mentha x piperita L., aetheroleum',
  'Dolor de cabeza por tensión (adultos)', ['aceite de menta', 'menta en la frente'], ['dolor de cabeza', 'cefalea', 'jaqueca', 'me duele la cabeza', 'duele la cabeza'], WEU,
  'Aceite esencial de menta al 10 % en alcohol. Frótalo en la frente y las sienes, lejos de los ojos. Lávate las manos.',
  'Solución al 10 % en etanol: una aplicación, que se puede repetir 2 veces con 15 minutos entre cada una.',
  'Adults and elderly In liquid or semi-solid preparations 10% in ethanol. The treatment consists of one application, which can be repeated two times at 15 minutes intervals. One treatment daily.',
  [('10 %', 'de aceite de menta en alcohol'), ('15 min', 'entre una aplicación y otra')], 'Una tanda al día.',
  ['Nunca puro ni en los ojos, la nariz o heridas.', 'Cerca de niños menores de 2 años: puede cortarles la respiración.', 'Alergia al mentol.'], A18,
  'El peor dolor de tu vida, de golpe, tras un golpe, con fiebre y cuello rígido, o con problemas para hablar, ver o mover un lado: 112.', 'Europa', 'La solución al 10 %, en farmacia. El aceite se guarda años en frasco oscuro.',
  deb('En un ensayo con 41 personas alivió la cefalea tensional más que el placebo y parecido al paracetamol. Falta repetirlo a lo grande.', 8805113, 32310327))
f('matricaria_migrana', 'Matricaria (Tanacetum)', ['Tanacetum parthenium'], 'tanaceti-parthenii-herba', 'Tanacetum parthenium (L.) Schultz Bip., herba',
  'Prevenir la migraña (adultos)', ['matricaria', 'tanaceto', 'feverfew', 'altamisa'], ['migrana', 'migranas', 'jaqueca'], TU,
  'Planta seca en polvo, en cápsulas, todos los días. No quita el dolor cuando ya ha empezado.',
  '100 mg de polvo una vez al día. Se puede subir poco a poco, sin pasar de 600 mg al día.',
  '100 mg of powdered herbal substance once daily or 200 mg of powdered herbal substance three times daily Daily dose: 100 mg–600 mg The daily dosage of 100 mg may be gradually increased until obtaining an effect, not exceeding the daily dose of 600 mg.',
  [('100 mg', 'de polvo al día para empezar'), ('600 mg', 'al día como máximo')], 'Tarda unos 2 meses. No la dejes de golpe: baja poco a poco.',
  ['Embarazo.', 'Alergia a las margaritas o la manzanilla.', 'Si un médico no ha confirmado aún que es migraña.'], A18,
  'El peor dolor de tu vida, de golpe, tras un golpe, con fiebre y cuello rígido, o con problemas para hablar, ver o mover un lado: 112.', 'Balcanes; naturalizada en Europa', 'Crece sola en jardines de Bélgica. Las cápsulas dan la cantidad exacta.',
  deb('Cochrane reunió 6 ensayos: el mejor quita unas 0,6 crisis al mes más que el placebo. Prueba de baja calidad.', 25892430),
  inter=['Anticoagulantes: por precaución, consúltalo.'], emb='No: en animales afecta a la reproducción.')
f('clavo_muelas', 'Aceite de clavo', ['Syzygium aromaticum'], 'caryophylli-floris-aetheroleum', 'Syzygium aromaticum (L.) Merill et L. M. Perry, floris aetheroleum',
  'Dolor de muelas por caries, mientras llega el dentista (adultos)', ['clavo', 'aceite de clavo', 'eugenol'], ['dolor de muelas', 'dolor de muela', 'muela', 'muelas', 'dolor de dientes', 'diente', 'caries'], TU,
  'Moja un trocito de algodón, ponlo justo en el agujero de la muela y no toques la encía: la quema.',
  'Aceite esencial puro o diluido al 50 % como mínimo. Repite a los 20 minutos y después cada 2 horas si hace falta.',
  'Undiluted essential oil or solutions in a strength of minimum 50% or gels in a strength of 20%. Repeat administration after 20 minutes, then every 2 hours if necessary.',
  [('20 min', 'para repetir la primera vez'), ('2 h', 'entre las siguientes')], 'No más de 1 semana: alivia, pero no cura la caries.',
  ['Tragarlo: es tóxico para el hígado, sobre todo en niños.', 'Alergia al clavo o al bálsamo del Perú.', 'Encía o herida abierta.'], A18,
  'Cara o cuello hinchados, fiebre, no poder abrir la boca o tragar: urgencias. Es un absceso y necesita antibiótico y dentista.', 'Islas Molucas (Indonesia)', 'El aceite, en farmacia: dura años. Es de lo primero que conviene tener.',
  sin('Se usa en dentistas desde hace más de un siglo, pero casi no hay ensayos de su uso en casa.'))
f('cayena_espalda', 'Pimiento picante en parche o crema', ['Capsicum annuum', 'Capsicum frutescens'], 'capsici-fructus', 'Capsicum annuum L. var. minimum y Capsicum frutescens L., fructus',
  'Dolor de espalda y muscular (adultos)', ['capsaicina', 'cayena', 'parche de calor', 'pimiento picante'], ['lumbago', 'lumbalgia', 'dolor de espalda', 'espalda', 'dolor muscular', 'agujetas'], WEU,
  'Crema o parche de farmacia sobre piel sana. Quema un poco: es normal. Lávate las manos con jabón. Casera no: no sabes la fuerza y abrasa.',
  'Crema con 40 a 53 mg de capsaicinoides por 100 g: capa fina de 2 a 4 veces al día. Parche: uno al día como máximo, entre 4 y 12 horas.',
  'A maximum of 1 plaster per day should be applied on the affected area for at least 4 and up to 12 hours. … Semi-solid dosage forms corresponding to 40-53 mg capsaicinoids / 100 g. To be applied in a thin layer on the affected area 2-4 times daily.',
  [('2–4', 'veces al día, en crema'), ('4–12 h', 'el parche, uno al día')], 'Hasta 3 semanas; después, descansa 2.',
  ['Piel rota, heridas o eccema.', 'Cerca de los ojos o la boca.', 'Con calor encima (manta eléctrica).', 'Alergia al pimiento o al chile.'], A18,
  'Debilidad u hormigueo en las dos piernas, no poder orinar o no notar la entrepierna: 112. Fiebre o dolor tras un golpe fuerte: médico.', 'América', 'En farmacia. El chile se cultiva en maceta, pero no sirve para hacer la crema en casa.',
  cor('Cochrane: en dolor de espalda crónico probablemente alivia más que el placebo (3 ensayos, 755 personas, calidad moderada).', 25536022, 11765591))
f('harpagofito_articulaciones', 'Harpagofito (garra del diablo)', ['Harpagophytum procumbens'], 'harpagophyti-radix', 'Harpagophytum procumbens DC. y Harpagophytum zeyheri Decne., radix',
  'Dolor leve de articulaciones (adultos)', ['harpagofito', 'garra del diablo', 'arpagofito'], ['artrosis', 'dolor de articulaciones', 'articulaciones', 'rodilla', 'dolor de rodilla', 'reuma', 'lumbalgia'], TU,
  'Raíz troceada en agua hirviendo, reposando 8 horas. O extracto en comprimidos.',
  '4,5 g de raíz en 500 ml de agua hirviendo, 8 horas de reposo, repartidos en 3 tomas al día.',
  'Herbal tea: 4.5 g in 500 ml of boiling water as herbal infusion divided in 3 single doses Infusion time: 8 hours',
  [('4,5 g', 'de raíz en 500 ml de agua, al día'), ('8 h', 'de reposo')], 'Si a las 4 semanas sigue igual, médico.',
  ['Úlcera de estómago o duodeno.', 'Piedras en la vesícula: consulta antes.', 'Alergia a la planta.'], A18, ARTI, 'Desierto del Kalahari (sur de África)', 'Solo comprada.',
  deb('Cochrane: en dolor de espalda reduce el dolor más que el placebo, con pruebas de calidad moderada como mucho.', 25536022))
f('ortiga_articulaciones', 'Hoja de ortiga', ['Urtica dioica', 'Urtica urens'], 'urticae-folium', 'Urtica dioica L. y Urtica urens L., folium',
  'Dolor leve de articulaciones; orinar más en molestias leves (12 años o más)', ['ortiga', 'hoja de ortiga'], ['artrosis', 'dolor de articulaciones', 'articulaciones', 'reuma', 'rodilla'], TU,
  'Hoja seca en infusión. Recógela con guantes: seca ya no pica.', '2 a 4 g de hoja en una infusión, de 3 a 6 veces al día. En total, 8 a 12 g al día.',
  'Comminuted herbal substance: 2-4 g as single dose for preparation of a herbal tea, 3-6 times daily. The daily dosage is equivalent to 8-12 g of herbal substance.',
  [('2–4 g', 'de hoja por taza'), ('8–12 g', 'al día en total')], 'No más de 4 semanas.', [AGUA, 'Alergia a la ortiga.'], A12, ARTI, 'Europa', 'Muy común en Bélgica. Brotes de primavera, antes de la flor, lejos de carreteras.', sin('Hay pocos ensayos y pequeños: no bastan para afirmarlo.'))
f('casis_articulaciones', 'Hoja de grosellero negro', ['Ribes nigrum'], 'ribis-nigri-folium', 'Ribes nigrum L., folium',
  'Dolor leve de articulaciones (adultos)', ['casis', 'grosellero negro', 'hoja de casis'], ['artrosis', 'dolor de articulaciones', 'articulaciones', 'reuma'], TU,
  'Hoja seca en infusión.', '2 a 4 g de hoja troceada en 200 ml de agua hirviendo, 3 veces al día.',
  'Single dose: 2 to 4 g of the comminuted herbal substance in 200 ml of boiling water as a herbal infusion 3 times daily. Daily dose: 6-12 g.',
  [('2–4 g', 'de hoja en 200 ml de agua hirviendo'), ('3', 'veces al día')], 'Si a las 4 semanas sigue igual, médico.', [AGUA, 'Alergia a la planta.'], A18, ARTI, 'Europa', 'Muy fácil en jardín en Bélgica: da hoja y fruta.', sin('No hay ensayos en personas.'))
f('fresno_articulaciones', 'Hoja de fresno', ['Fraxinus excelsior'], 'fraxini-folium', 'Fraxinus excelsior L. y Fraxinus angustifolia Vahl, folium',
  'Dolor leve de articulaciones (adultos)', ['fresno', 'hoja de fresno'], ['artrosis', 'dolor de articulaciones', 'articulaciones', 'reuma'], TU,
  'En infusión.', '10 a 30 g de hoja en 1 litro (1000 ml) de agua hirviendo, repartidos en 2 o 3 tomas al día.',
  'Herbal tea: 10-30 g of the comminuted herbal substance in 1000 ml of boiling water as a herbal infusion, divided in 2-3 single doses. (per 1 litre)',
  [('10–30 g', 'de hoja en 1 litro de agua, al día'), ('2–3', 'tomas')], 'Si a las 4 semanas sigue igual, médico.', [AGUA, 'Alergia al fresno o al olivo.'], A18, ARTI, 'Europa', 'Común en Bélgica, aunque muchos están enfermos: coge hoja sana y verde en verano.', sin('No hay ensayos en personas.'))
f('arnica_golpes', 'Árnica (solo en la piel)', ['Arnica montana'], 'arnicae-flos', 'Arnica montana L., flos',
  'Moratones, torceduras y dolor muscular (12 años o más)', ['arnica', 'crema de arnica'], ['moraton', 'moratones', 'cardenal', 'golpe', 'torcedura', 'esguince', 'agujetas', 'dolor muscular'], TU,
  'Pomada o tintura en paño, sobre piel sana. Nunca por boca ni en heridas: es tóxica.',
  'Pomada con 20 a 25 % de tintura: capa fina, 2 o 3 veces al día.',
  'a) semi-solid dosage form (20-25% tincture in base): Apply a thin layer on the affected area, two to three times daily.',
  [('2–3', 'veces al día, capa fina'), ('20–25 %', 'de tintura en la pomada')], 'Si a los 3 o 4 días sigue igual, médico.', ['Por boca: es tóxica para el corazón.', 'Piel rota o heridas.', 'Alergia a las margaritas.'], A12,
  'No poder apoyar, deformidad, mucho dolor sobre el hueso o adormecimiento: puede ser una fractura.', 'Montañas de Europa', 'Comprada: es rara y está protegida.',
  deb('En artrosis de manos fue parecida al gel de ibuprofeno, con más molestias en la piel. Para moratones no hay pruebas claras.', 23728701))
f('consuelda_golpes', 'Raíz de consuelda (solo en la piel)', ['Symphytum officinale'], 'symphyti-radix', 'Symphytum officinale L., radix',
  'Torceduras leves y moratones (adultos)', ['consuelda', 'pomada de consuelda'], ['esguince', 'torcedura', 'moraton', 'moratones', 'golpe', 'tobillo'], TU,
  'Pomada de farmacia sobre piel sana. Nunca por boca: daña el hígado.', 'Pomada con 10 % de extracto líquido: capa fina, 2 veces al día.',
  'Single dose for semi-solid dosage forms (10% liquid extract): apply a thin layer, 2 times a daily', [('2', 'veces al día, capa fina'), ('10 %', 'de extracto en la pomada')], 'No más de 10 días.',
  ['Por boca, en cualquier forma: sus alcaloides dañan el hígado.', 'Piel rota, ojos o boca.', 'Embarazo y lactancia.'], A18,
  'No poder apoyar, deformidad, mucho dolor sobre el hueso o adormecimiento: puede ser una fractura.', 'Europa', 'Silvestre en Bélgica, pero la pomada casera lleva los alcaloides que dañan el hígado: mejor la de farmacia.',
  cor('En esguinces de tobillo, dos ensayos: mejor que el placebo y no peor que el gel de diclofenaco.', 15500257, 16323288), emb='No: sus alcaloides dañan al feto en animales.')
f('jengibre_regla', 'Jengibre para la regla', ['Zingiber officinale'], None, None, 'Dolor de regla (adultas)', ['jengibre'], ['dolor de regla', 'regla', 'menstruacion', 'menstrual', 'dismenorrea', 'colicos menstruales'], 'A',
  'Raíz en polvo, en cápsulas o en la comida, los primeros días de la regla.', 'En los estudios: 0,5 a 3 g de raíz en polvo al día.',
  'dosage of 0.5-3 g/d in capsule form administered for up to 3 mo was consistently reported as effective (revisión 2022)', [('0,5–3 g', 'de polvo al día')], 'Los días de dolor.',
  ['Alergia al jengibre.', 'Puede dar ardor de estómago.'], A18, 'Dolor que empeora cada mes, regla muy abundante, dolor fuera de la regla o con las relaciones: médico. Con fiebre o posible embarazo: hoy.', 'Asia tropical', 'Comprado. En polvo dura años.',
  deb('12 ensayos: baja el dolor más que el placebo y parecido al ibuprofeno, pero los estudios tienen fallos.', 38770631, 35147170), emb='No aplica durante la regla. En el embarazo, consulta.')
f('bolsa_pastor_regla', 'Bolsa de pastor', ['Capsella bursa-pastoris'], 'bursae-pastoris-herba', 'Capsella bursa-pastoris (L.) Medikus, herba',
  'Regla abundante con ciclos regulares (adultas)', ['bolsa de pastor', 'zurron de pastor'], ['regla abundante', 'regla muy fuerte', 'menstruacion abundante'], TU,
  'En infusión. Empieza de 3 a 5 días antes de la regla y sigue mientras dure.', '1 a 5 g de planta en una infusión, de 2 a 4 veces al día.',
  'Comminuted herbal substance: 1-5 g as a single dose for the preparation of herbal tea, 2-4 times daily (daily dose: 3-20 g).', [('1–5 g', 'de planta por taza'), ('2–4', 'veces al día')], 'Solo los días de regla.',
  ['Embarazo o posible embarazo.', 'Si un médico no ha descartado antes algo serio.'], A18, 'Empapar una compresa cada hora, mareo o palidez: urgencias.', 'Europa', 'Silvestre en toda Bélgica, en huertos y caminos.', sin('No hay ensayos fiables con la planta sola.'), emb='No recomendado.')

# ---------------------------------------------------------------- piel y boca
f('aloe_quemaduras', 'Gel de aloe vera', ['Aloe vera'], None, None, 'Quemaduras de segundo grado pequeñas y quemadura de sol', ['aloe', 'aloe vera', 'sabila'], ['quemadura', 'quemaduras', 'quemado', 'quemadura de sol', 'escaldadura'], 'A',
  'Primero, 20 minutos de agua fresca. Después, el gel transparente de dentro de la hoja, limpio, o gel comprado sin perfume. Quita bien el jugo amarillo: irrita.', None, None, [], 'Hasta que cierre la piel.',
  ['Quemaduras grandes, profundas, en cara, manos o genitales.', 'Heridas de operación: en un ensayo tardaron más en cerrar.', 'Beber el jugo de la hoja entera: es un laxante fuerte.'], ('En la piel, a cualquier edad. Quemadura de un bebé: médico.', 0),
  'Más grande que la palma de su mano, profunda, blanca o negra, eléctrica, química o con pus o fiebre: médico o 112.', 'Arabia; cultivado en todo el mundo', 'Facilísimo en maceta dentro de casa. Con una planta adulta hay para años.',
  deb('9 ensayos: la quemadura cierra unos 4 días antes que con otras cremas. El dolor no cambia de forma clara. Una revisión anterior, con menos estudios, no vio diferencia.', 38605441, 36264753, 22336851), emb='En la piel, sin problema conocido. Por boca, no.', apto=True)
f('arbol_te_piel', 'Aceite de árbol del té', ['Melaleuca alternifolia'], 'melaleucae-aetheroleum', 'Melaleuca alternifolia (Maiden and Betch) Cheel, aetheroleum',
  'Heridas pequeñas, picaduras y forúnculos pequeños (12 años o más)', ['arbol del te', 'aceite de arbol del te', 'tea tree', 'melaleuca'], ['furunculo', 'forunculo', 'forunculos', 'grano', 'granos', 'picadura', 'herida pequena', 'acne'], TU,
  'Con un bastoncillo, solo en el punto. Prueba antes en el antebrazo: a algunos les da alergia.',
  'Heridas y picaduras: 0,03 a 0,07 ml de aceite puro, de 1 a 3 veces al día. Forúnculos: puro con bastoncillo, 2 o 3 veces al día, o 0,7 a 1 ml en 100 ml de agua templada en un paño.',
  'Single dose 0.03-0.07 ml of undiluted essential oil to be applied to the affected area using a cotton bud 1-3 times daily … 0.7-1 ml of essential oil stirred in 100 ml of lukewarm water to be applied as an impregnated dressing … Undiluted essential oil to be applied to the boil using a cotton bud 2-3 times daily.',
  [('0,03–0,07 ml', 'de aceite: una o dos gotas'), ('1–3', 'veces al día')], '1 semana. Si sigue, médico.', ['Por boca: es tóxico.', 'En ojos, oídos o nariz.', 'Alergia: déjalo si sale sarpullido.'], A12, PIEL,
  'Australia', 'Comprado. En frasco oscuro y cerrado dura 1 o 2 años; viejo da más alergia.', sin('Para heridas y forúnculos no hay ensayos buenos. Para los hongos sí: mira su ficha.'))
f('arbol_te_hongos', 'Árbol del té para hongos', ['Melaleuca alternifolia'], 'melaleucae-aetheroleum', 'Melaleuca alternifolia (Maiden and Betch) Cheel, aetheroleum',
  'Pie de atleta leve (12 años o más)', ['arbol del te', 'aceite de arbol del te', 'tea tree', 'melaleuca'], ['pie de atleta', 'hongos', 'hongo en el pie', 'hongos en los pies', 'tina'], TU,
  'En crema o aceite al 10 %, entre los dedos bien secos. Sigue 2 semanas después de que se cure.',
  'Preparado con 10 % de aceite esencial: de 1 a 3 veces al día. O baño de pies de 5 a 10 minutos al día con 0,17 a 0,33 ml en agua templada.',
  'Oily liquid or semi-solid preparations containing 10% of essential oil, to be applied on the affected area 1-3 times daily. 0.17-0.33 ml of essential oil in an appropriate volume of warm water to cover the feet. Soak feet for 5-10 minutes a day.',
  [('10 %', 'de aceite en crema o aceite vegetal'), ('1–3', 'veces al día')], 'Si en 4 semanas no mejora, médico.', ['Por boca: es tóxico.', 'Piel muy abierta.', 'Alergia: en un ensayo, casi 4 de cada 100 tuvieron dermatitis.'], A12,
  'Diabetes, pie hinchado, rojo y caliente, uñas afectadas o cuero cabelludo: médico.', 'Australia', 'Comprado.',
  deb('Al 25-50 % curó el hongo al 64 % frente al 31 % con placebo. Al 10 % alivia el picor, pero no lo cura mejor que el placebo.', 12121393, 1303075))
f('mirra_boca', 'Tintura de mirra', ['Commiphora myrrha'], 'myrrha', 'Commiphora molmol Engler, gummi-resina',
  'Llagas y encías inflamadas; forúnculos pequeños (12 años o más)', ['mirra', 'tintura de mirra'], ['llagas', 'aftas', 'llaga en la boca', 'encias', 'gingivitis', 'forunculo', 'forunculos'], TU,
  'Tintura de farmacia. En bastoncillo sobre la llaga, o diluida para enjuagar. Escuece un momento.',
  'Enjuague: 0,5 a 5 ml de tintura en 150 ml de agua, 3 veces al día. O sin diluir, con bastoncillo, 2 o 3 veces al día.',
  'i) 0.5-5 ml of tincture in 150 ml of water for rinsing or gargling 3 times daily. or ii) The undiluted tincture is applied to the affected areas with a cotton bud 2-3 times daily.',
  [('0,5–5 ml', 'de tintura en 150 ml de agua'), ('3', 'veces al día')], '1 semana. Si sigue, médico.', ['Alergia a la mirra.', 'Embarazo y lactancia.'], A12,
  'Llaga de más de 3 semanas, muy grande o con fiebre: médico o dentista.', 'Cuerno de África y Arabia', 'Solo comprada. La tintura dura años.', sin('Se admite por su uso de siglos. No hay ensayos buenos.'))
f('rosa_boca', 'Pétalos de rosa', ['Rosa gallica', 'Rosa centifolia', 'Rosa damascena'], 'rosae-flos', 'Rosa gallica L., Rosa centifolia L. y Rosa damascena Mill., flos',
  'Boca y garganta inflamadas; piel irritada (12 años o más)', ['rosa', 'petalos de rosa'], ['llagas', 'aftas', 'encias', 'garganta', 'piel irritada'], TU,
  'En infusión, templada, para enjuagar o empapar un paño. De rosal sin tratar con pesticidas.', '1 a 2 g de pétalos secos en 200 ml de agua hirviendo, hasta 3 veces al día.',
  '1 – 2 g of the herbal substance or comminuted herbal substance in 200 ml of boiling water As a mouth rinse, up to 3 times daily.', [('1–2 g', 'de pétalos en 200 ml de agua hirviendo'), ('3', 'veces al día como mucho')], '1 semana. Si sigue, médico.',
  ['Alergia a las rosas.', 'Rosas de floristería: llevan pesticidas.'], A12, 'Llaga de más de 3 semanas, muy grande o con fiebre: médico o dentista.', 'Europa y Oriente Próximo', 'En cualquier jardín.', sin('No hay ensayos buenos.'))
f('cola_caballo_heridas', 'Cola de caballo para heridas', ['Equisetum arvense'], 'equiseti-herba', 'Equisetum arvense L., herba',
  'Heridas superficiales, en lavados y paños (12 años o más)', ['cola de caballo', 'equiseto'], ['herida', 'heridas', 'herida superficial'], TU,
  'Hervida y colada por un paño limpio. Úsala el mismo día.', '10 g de planta troceada hervidos en 1 litro (1 l) de agua, en paños o lavados, una o varias veces al día.',
  'single dose: 10 g of the comminuted herbal substance in 1 l of water as decoction for impregnated dressing and irrigation daily dose: one to several times', [('10 g', 'de planta en 1 litro de agua')], '1 semana. Si sigue, médico.',
  ['Heridas profundas, sucias o de mordisco.', 'Alergia a la planta.'], A12, PIEL, 'Europa', 'Silvestre en Bélgica, pero hay especies parecidas: mejor comprada.', sin('No hay ensayos buenos en personas.'))
f('agrimonia_piel', 'Agrimonia para la piel', ['Agrimonia eupatoria'], 'agrimoniae-herba', 'Agrimonia eupatoria L., herba',
  'Piel inflamada y heridas pequeñas superficiales (12 años o más)', ['agrimonia'], ['herida', 'heridas', 'piel irritada', 'eccema', 'picor'], TU,
  'Hervida unos minutos y colada. Paño empapado, templado.', '3 a 10 g de planta en 250 ml de agua, en paños sobre la zona.',
  'Comminuted herbal substance for decoction preparation: 3-10 g of the comminuted herbal substance in 250 ml (or less) of water Apply as an impregnated dressing to the affected areas of the skin.', [('3–10 g', 'de planta en 250 ml de agua')], '1 semana. Si sigue, médico.',
  ['Heridas profundas o de mordisco.', 'Alergia a la planta.'], A12, PIEL, 'Europa', 'Silvestre en Bélgica. Fácil en huerto.', sin('No hay ensayos controlados en personas.'))
f('avena_piel', 'Baño de avena', ['Avena sativa'], 'avenae-fructus', 'Avena sativa L., fructus',
  'Piel que pica o inflamada, y quemadura de sol (todas las edades)', ['avena', 'bano de avena'], ['picor', 'pica la piel', 'eccema', 'dermatitis', 'piel seca', 'piel irritada', 'quemadura de sol', 'varicela'], TU,
  'Harina fina de avena en el agua templada del baño. Remueve bien y sécate sin frotar. Cuidado: resbala mucho.', '60 g de harina de avena para un baño de 150 a 200 litros. En niños, la mitad.',
  'For a bath of 150 to 200 litres: 60 g oat flour; for children 50% of this dose is used.', [('60 g', 'de harina de avena por baño'), ('150–200 l', 'de agua templada')], 'Si a la semana sigue igual, médico.',
  ['Alergia a la avena.', 'Heridas abiertas o infectadas.'], ('A cualquier edad: en niños, la mitad.', 0), PIEL, 'Europa', 'En cualquier despensa: copos molidos finos. Se cultiva en Bélgica.',
  deb('En niños con eccema leve o moderado, una crema con 1 % de avena fue tan buena como la crema protectora de receta.', 37592879), emb='No hay datos que preocupen en la piel.', apto=True)
f('nogal_piel', 'Hoja de nogal', ['Juglans regia'], 'juglandis-folium', 'Juglans regia L., folium', 'Piel inflamada leve; manos y pies que sudan mucho (adultos)', ['nogal', 'hoja de nogal'], ['piel irritada', 'eccema', 'dermatitis', 'sudor de pies', 'sudan los pies'], TU,
  'Hervida unos minutos y colada. Paño empapado, templado. Mancha la piel de marrón unos días.', '4 a 6 g de hoja en 200 ml de agua hirviendo, en paños de 2 a 4 veces al día.',
  '4-6 g of the comminuted herbal substance in 200 ml of boiling water. Apply as a impregnated dressing to the affected areas of the skin 2 - 4 times daily.', [('4–6 g', 'de hoja en 200 ml de agua'), ('2–4', 'veces al día')], 'No más de 1 semana.',
  ['Heridas abiertas.', 'Alergia al nogal.'], A18, PIEL, 'Europa y Asia', 'Común en Bélgica. Hoja verde de junio, seca.', sin('No hay ensayos en personas.'))

# ---------------------------------------------------------------- dormir
f('lupulo_dormir', 'Lúpulo', ['Humulus lupulus'], 'lupuli-flos', 'Humulus lupulus L., flos', 'Estrés leve y ayuda para dormir (12 años o más)', ['lupulo'], ['dormir', 'insomnio', 'no puedo dormir', 'nervios', 'estres', 'desvelo'], TU,
  'Conos secos en infusión, media hora o una hora antes de acostarte.', '500 a 1000 mg de conos en 150 a 200 ml de agua hirviendo, 30 a 60 minutos antes de dormir.',
  'To aid sleep Single dose: a) Herbal tea: 500-1000 mg of comminuted herbal substance in 150-200 ml of boiling water as an herbal infusion 30 - 60 min before bedtime.', [('500–1000 mg', 'de conos en 150 a 200 ml de agua'), ('30–60 min', 'antes de dormir')], 'Si a las 2 semanas sigue igual, médico.',
  ['Después de tomarlo no conduzcas ni uses máquinas.', 'Con alcohol o pastillas para dormir.', 'Alergia al lúpulo.'], A12, 'Más de un mes durmiendo mal, tristeza que no se va o ideas de hacerte daño: médico.', 'Europa; Bélgica es tierra de lúpulo', 'Silvestre y cultivado en Bélgica (Poperinge). Trepa por cualquier valla. Conos en septiembre.',
  deb('Junto con valeriana acorta el tiempo hasta dormirse; solo, apenas se ha estudiado.', 17486686, 40462685))
f('amapola_california_dormir', 'Amapola de California', ['Eschscholzia californica'], 'eschscholziae-herba', 'Eschscholzia californica Cham., herba', 'Nervios leves y ayuda para dormir (adultos)', ['amapola de california'], ['dormir', 'insomnio', 'no puedo dormir', 'nervios', 'estres'], TU,
  'Planta seca en polvo, en cápsulas.', '480 a 600 mg por toma. Para dormir, una con la cena y otra 30 a 60 minutos antes de acostarte.',
  'Single dose: 480-600 mg Daily dose: 960–1500 mg One single dose with dinner and another single dose 30-60 min before bedtime.', [('480–600 mg', 'de polvo por toma'), ('30–60 min', 'antes de dormir la segunda')], 'Si a las 2 semanas sigue igual, médico.',
  ['Después de tomarla no conduzcas ni uses máquinas.', 'Con alcohol o pastillas para dormir.', 'Alergia a la planta.'], A18, 'Más de un mes durmiendo mal, tristeza que no se va o ideas de hacerte daño: médico.', 'California', 'Se siembra sola en jardines. Para la dosis, mejor cápsulas.', sin('No hay ensayos buenos con la planta sola.'))
