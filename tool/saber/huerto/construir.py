#!/usr/bin/env python3
"""assets/saber/huerto.json: calendario belga, marcos, cosecha y calorías.

Meses en quincenas de 0 (1.ª de enero) a 23 (2.ª de diciembre), medidas sobre el
calendario de Cycle en Terre (calendario.json). Cosecha: kilos por metro de fila,
de Cornell (2017, libras por 10 pies). Calorías por 100 g: USDA FoodData Central.
"""
import json, os
H = os.path.dirname(os.path.abspath(__file__)); A = os.path.join(H, '..', '..', '..', 'assets', 'saber')
C = json.load(open(H + '/calendario.json'))
LB = 0.4536 / 3.048
# clave: nombre, grupo de rotación, entre plantas, entre filas (cm), g/10 m2, días, temp, (lb/10 pies), kcal/100 g, guardar, consejo
T = {
 'Patata': ('Patata', 'solanáceas', 35, 70, None, None, None, (20, 30), 77, 'Meses, a oscuras y fresco, sin helarse.', 'Amontona tierra al pie dos veces: lo que ve la luz se vuelve verde y tóxico.'),
 'Haricot': ('Judía', 'legumbres', 10, 80, 120, '5-9', '20-30', (8, 8), 31, 'Las verdes, en salmuera, congeladas o en olla a presión. Déjalas secar en la mata y duran años.', 'No la siembres antes de mediados de mayo: se pudre con frío.'),
 'Feve': ('Haba', 'legumbres', 10, 45, 180, '4-14', '20', None, 88, 'Seca, más de un año.', 'Aguanta heladas: es de lo primero que se siembra. Quien tiene déficit de G6PD (favismo) no puede comerlas.'),
 'Pois': ('Guisante', 'legumbres', 3, 45, 125, '5-8', '20', (10, 10), 81, 'Seco, más de un año.', 'Dale ramas para trepar.'),
 'Courge': ('Calabaza y calabacín', 'cucurbitáceas', 100, 120, 9, '4-8', '20-30', (20, 20), 34, 'La calabaza de invierno, de 3 a 6 meses en seco. El calabacín no se guarda.', 'Si amarga, no la comas: es tóxica.'),
 'Mais': ('Maíz dulce', 'cereales', 15, 30, 180, '4-7', '20-30', None, 86, 'Se come enseguida. El de grano, seco, dura más de un año.', 'Siémbralo en cuadro, no en una fila: lo poliniza el viento.'),
 'Carotte': ('Zanahoria', 'raíces', 5, 25, 4, '7-14', '20-30', (8, 8), 41, 'En la tierra con paja encima, o en arena húmeda todo el invierno.', 'Red fina desde el primer día contra la mosca.'),
 'Panais': ('Chirivía', 'raíces', 10, 30, 2, '6-28', '20-30', (10, 15), 75, 'En la tierra hasta que haga falta: la helada la endulza.', 'Tarda en nacer: marca la fila con rabanitos. La savia con sol quema la piel: guantes.'),
 'Betterave': ('Remolacha', 'raíces', 10, 30, 10, '4-14', '20-30', (12, 12), 43, 'Montículo de paja y tierra, o arena.', 'Las hojas también se comen, cocidas.'),
 'Navet': ('Nabo', 'coles', 10, 25, 4, '5-7', '20-30', (15, 20), 28, 'Montículo de paja y tierra.', 'De los más rápidos: dos meses.'),
 'Oignon': ('Cebolla', 'aliáceas', 5, 30, 5, '6-12', '15-20', None, 40, 'Seca al sol y colgada, 6 meses o más.', 'Plantada de bulbo es más fácil que de semilla.'),
 'Ajo': ('Ajo', 'aliáceas', 10, 25, None, None, None, None, 149, 'Seco y colgado, de 6 a 9 meses.', 'Un diente, punta hacia arriba. No lo riegues en junio.'),
 'Poireau': ('Puerro', 'aliáceas', 10, 35, 1.5, '6-10', '15-20', None, 61, 'En la tierra todo el invierno.', 'Entiérralo hondo para que haga más blanco.'),
 'Kale': ('Col kale', 'coles', 40, 60, 0.3, '5-10', '20-30', None, 35, 'Se coge fresca todo el invierno, con nieve también.', 'Red contra orugas y palomas.'),
 'ChouCabus': ('Repollo', 'coles', 65, 65, 0.4, '5-10', '20-30', (15, 15), 25, 'Meses en fresco, o en chucrut.', 'Red contra orugas.'),
 'ChouBruxelles': ('Col de Bruselas', 'coles', 50, 60, 0.2, '5-10', '20-30', (10, 10), 43, 'En la planta todo el invierno.', 'Aprieta bien la tierra al plantar.'),
 'Brocoli': ('Brócoli', 'coles', 50, 60, 0.4, '5-14', '20-30', (12, 12), 34, 'Congelado o fermentado.', 'Corta el centro y saldrán brotes a los lados.'),
 'ChouFleur': ('Coliflor', 'coles', 50, 70, 0.5, '5-10', '20-30', (12, 12), 25, 'Congelada o en vinagre.', 'Dobla las hojas encima para que quede blanca.'),
 'ChouRave': ('Colinabo', 'coles', 30, 30, 0.8, '5-10', '20-30', None, 27, 'Semanas en fresco.', 'Cógelo pequeño, como una pelota de tenis.'),
 'Tomate': ('Tomate', 'solanáceas', 50, 80, 0.3, '5-14', '20-30', (70, 140), 18, 'En bote con zumo de limón, según la guía del USDA.', 'Un techo de plástico evita casi todo el mildiu.'),
 'Poivron': ('Pimiento', 'solanáceas', 50, 70, 1, '7-14', '21-30', (30, 30), 26, 'Seco o en vinagre.', 'En Bélgica, mejor en invernadero.'),
 'Aubergine': ('Berenjena', 'solanáceas', 40, 75, 0.5, '7-14', '20-30', None, 25, 'No se guarda bien.', 'En Bélgica, en invernadero.'),
 'Concombre': ('Pepino', 'cucurbitáceas', 40, 100, 3, '4-8', '20-30', None, 15, 'Fermentado o en vinagre.', 'Riega constante o amarga.'),
 'Bette': ('Acelga', 'hojas', 30, 40, 15, '4-14', '20-30', (30, 30), 19, 'Fresca hasta que hiela.', 'Corta las hojas de fuera y sigue dando.'),
 'Epinard': ('Espinaca', 'hojas', 5, 30, 40, '7-21', '10-15', (5, 5), 23, 'Congelada.', 'En verano se sube a flor: siembra en primavera y a finales de verano.'),
 'Laitue': ('Lechuga', 'hojas', 30, 30, 1, '4-7', '20', None, 15, 'No se guarda: siembra poca cada tres semanas.', 'Con calor no nace: siembra a la sombra.'),
 'Mache': ('Canónigos', 'hojas', 3, 10, 15, '7-28', '15-20', None, 21, 'Se cogen frescos todo el invierno.', 'Lo que se siembra cuando ya no hay otra cosa.'),
 'Radis': ('Rabanito', 'coles', 3, 25, 55, '4-10', '20-30', None, 16, 'Una semana en fresco.', 'Listo en un mes: anima a empezar.'),
}
EXTRA = {'Patata': dict(planta=[5, 6, 7, 8], cosecha=[12, 13, 14, 15, 16, 17, 18]), 'Ajo': dict(planta=[4, 5, 18, 19, 20, 21], cosecha=[11, 12, 13])}
out = []
for k, (n, grupo, e, f, g, d, t, lb, kc, gu, co) in T.items():
    c = C.get(k) or EXTRA[k]
    x = dict(id=k.lower(), nombre=n, grupo=grupo, entre=e, filas=f, kcal=kc, guardar=gu, consejo=co)
    for a in ('fuera', 'dentro', 'planta', 'cosecha'):
        if c.get(a): x[a] = c[a]
    if g: x['semilla'] = g
    if d: x['nace'] = d
    if t: x['temp'] = t
    if lb: x['kg'] = [round(v * LB, 1) for v in lb]
    out.append(x)
json.dump(dict(cultivos=out, fuentes=[
    ['Cycle en Terre, calendario de siembra para Bélgica', 'https://www.natpro.be/'],
    ['Cornell, cosecha por metro de fila (Reiners, 2017)', None],
    ['Provincia de Lieja, taller de huerto (patata y ajo)', 'https://www.provincedeliege.be/'],
    ['USDA FoodData Central, calorías', 'https://fdc.nal.usda.gov/']]), open(A + '/huerto.json', 'w'), ensure_ascii=False, separators=(',', ':'))
for x in out:
    if 'kg' in x: m = 100 / x['filas']; print(x['nombre'], x['kg'], 'kg/m →', [round(v * m, 1) for v in x['kg']], 'kg/m²', round(x['kg'][0] * m * x['kcal'] * 10), 'kcal/m²')
