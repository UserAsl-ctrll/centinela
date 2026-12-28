/// Base de plantas silvestres de España (assets/saber/plantas.json, generada por
/// tool/saber/build_plantas.py a partir del Inventario Español de los Conocimientos
/// Tradicionales relativos a la Biodiversidad, MITECO/CSIC), más las especies muy tóxicas
/// que el inventario no recoge (assets/saber/venenosas.json, fichas de Centinela).
///
/// Lógica pura: leer, buscar y filtrar. Sin Flutter, para poder probarla sola.
library;

import 'dart:convert';

/// Un apartado de la ficha con su título ("Comestibles-Verduras y hortalizas") y su texto.
typedef PlantPart = ({String title, String text});

/// Otra especie descrita en la misma ficha («Especies relacionadas» del inventario): se parece o
/// se usa igual. Con su aviso si la ficha la da por tóxica.
typedef RelatedPlant = ({String scientific, List<String> names, String description, int danger, String? warning});

class Plant {
  Plant({
    required this.scientific,
    required this.family,
    required this.names,
    required this.group,
    required this.edible,
    required this.toxic,
    required this.danger,
    required this.source,
    this.synonyms = const [],
    this.otherNames = const [],
    this.description,
    this.habitat,
    this.general,
    this.food = const [],
    this.poison = const [],
    this.medicine = const [],
    this.uses = const [],
    this.warning,
    this.confusions = const [],
    this.links = const [],
    this.recognize = const [],
    this.related = const [],
  });

  final String scientific;
  final String family;
  final List<String> synonyms;

  /// Nombres en castellano, el más usado primero.
  final List<String> names;

  /// Nombres destacados en la ficha, también en catalán, gallego o euskera.
  final List<String> otherNames;

  /// planta, hongo o liquen.
  final String group;

  final String? description;
  final String? habitat;

  /// Fichas cortas, sin apartados: todo el saber en un texto.
  final String? general;
  final List<PlantPart> food;
  final List<PlantPart> poison;
  final List<PlantPart> medicine;
  final List<PlantPart> uses;

  /// Tiene un apartado de alimentación (verdura, fruto, condimento…).
  final bool edible;

  /// La ficha la da por tóxica, irritante o alérgena, o lo menciona.
  final bool toxic;

  /// 0 nada dicho, 1 tóxica, 2 la ficha habla de muy tóxica, mortal o letal.
  final int danger;

  /// La frase de la ficha que lo dice, tal cual.
  final String? warning;

  /// Frases de la ficha sobre con qué se confunde.
  final List<String> confusions;

  /// Obra, página y autores de la ficha. Página 0 = no es de un libro (fichas de Centinela).
  final ({String work, int page, String authors}) source;

  /// Dónde comprobar lo que dice la ficha (fichas de Centinela).
  final List<String> links;

  /// Cómo reconocerla, del rasgo más útil («Clave») al sitio donde vive («Dónde»):
  /// assets/saber/reconocer.json, redactado solo con la descripción y el hábitat de la ficha.
  final List<PlantPart> recognize;

  /// Especies parecidas que la misma ficha describe aparte.
  final List<RelatedPlant> related;

  /// Ficha sacada de Wikipedia (las más vistas en Bélgica): no se sabe si es
  /// segura, y se dice.
  bool get fromWiki => source.work.startsWith('Wiki');

  /// Con remedios populares documentados, y sin ser muy tóxica: que la ficha recoja remedios de
  /// una planta mortal (la cicuta, el acónito) no la hace medicinal.
  bool get medicinal => medicine.isNotEmpty && danger < 2;
  String get name => names.isEmpty ? scientific : names.first;

  /// Clave de su foto en el libro de fotos: "sambucus_nigra" (igual que en
  /// tool/saber/build_fotos.py).
  String get photoKey => shortScientific.toLowerCase().replaceAll(' ', '_');

  /// Género y especie, sin autor: "Sambucus nigra L." → "Sambucus nigra".
  String get shortScientific {
    final w = scientific.split(' ');
    if (w.length >= 2 && w[1].isNotEmpty && w[1][0] == w[1][0].toLowerCase() && !w[1].endsWith('.')) {
      return '${w[0]} ${w[1]}';
    }
    return w.first;
  }

  late final String _names = fold([...names, ...otherNames, scientific, ...synonyms].join(' · '));
  late final String _text = fold(
    [
      description,
      habitat,
      general,
      warning,
      ...confusions,
      for (final p in [...food, ...poison, ...medicine, ...uses, ...recognize]) '${p.title} ${p.text}',
      for (final r in related) '${r.scientific} ${r.names.join(' ')}',
    ].whereType<String>().join(' '),
  );

  static List<PlantPart> _parts(Object? raw) => [
    for (final p in (raw as List?) ?? const []) (title: (p as Map)['t'] as String? ?? '', text: p['x'] as String),
  ];

  static List<RelatedPlant> _related(Object? raw) => [
    for (final r in (raw as List?) ?? const [])
      (
        scientific: (r as Map)['cientifico'] as String,
        names: [...?(r['nombres'] as List?)?.cast<String>()],
        description: r['descripcion'] as String? ?? '',
        danger: r['peligro'] as int? ?? 0,
        warning: r['aviso'] as String?,
      ),
  ];

  /// [recognize]: los rasgos de reconocer.json para esta especie, si los hay.
  factory Plant.fromJson(Map<String, dynamic> j, {List<PlantPart> recognize = const []}) {
    final src = j['fuente'] as Map<String, dynamic>;
    return Plant(
      scientific: j['cientifico'] as String,
      family: j['familia'] as String? ?? '',
      synonyms: [...?(j['sinonimos'] as List?)?.cast<String>()],
      names: [...?(j['nombres'] as List?)?.cast<String>()],
      otherNames: [...?(j['comunes'] as List?)?.cast<String>()],
      group: j['grupo'] as String? ?? 'planta',
      description: j['descripcion'] as String?,
      habitat: j['habitat'] as String?,
      general: j['general'] as String?,
      food: _parts(j['comer']),
      poison: _parts(j['toxico']),
      medicine: _parts(j['medicina']),
      uses: _parts(j['usos']),
      edible: j['comestible'] as bool? ?? false,
      toxic: j['toxica'] as bool? ?? false,
      danger: j['peligro'] as int? ?? 0,
      warning: j['aviso'] as String?,
      confusions: [...?(j['confusiones'] as List?)?.cast<String>()],
      links: [...?(j['enlaces'] as List?)?.cast<String>()],
      recognize: recognize,
      related: _related(j['relacionadas']),
      source: (work: src['obra'] as String, page: src['pagina'] as int, authors: src['autores'] as String? ?? ''),
    );
  }
}

enum PlantFilter {
  all('Todas'),
  edible('Se comen'),
  toxic('Tóxicas'),
  medicinal('Medicinales');

  const PlantFilter(this.label);
  final String label;

  bool test(Plant p) => switch (this) {
    all => true,
    edible => p.edible,
    toxic => p.toxic,
    medicinal => p.medicinal,
  };
}

class PlantBook {
  PlantBook(this.plants, {this.source = ''});

  final List<Plant> plants;

  /// Cita de la obra de la que salen las fichas.
  final String source;

  /// [keys]: los rasgos para reconocer cada especie, por nombre científico ([parseKeys]).
  factory PlantBook.parse(String json, {Map<String, List<PlantPart>> keys = const {}}) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return PlantBook([
      for (final p in (j['especies'] as List).cast<Map<String, dynamic>>())
        Plant.fromJson(p, recognize: keys[p['cientifico']] ?? const []),
    ], source: j['fuente'] as String? ?? '');
  }

  /// assets/saber/reconocer.json: {"especies": {"Sambucus nigra L.": [{"t": "Clave", "x": "…"}, …]}}.
  static Map<String, List<PlantPart>> parseKeys(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return {for (final e in (j['especies'] as Map<String, dynamic>).entries) e.key: Plant._parts(e.value)};
  }

  /// Las tres bases de assets/saber juntas: inventario, venenosas y cómo reconocerlas.
  /// [belgium]: las más vistas en Bélgica que no están en las otras dos.
  factory PlantBook.fromAssets({required String plants, required String poisons, required String keys, String? belgium}) {
    final k = parseKeys(keys);
    final base = PlantBook.merge(PlantBook.parse(plants, keys: k), PlantBook.parse(poisons, keys: k));
    if (belgium == null) return base;
    final have = {for (final p in base.plants) p.shortScientific};
    final more = PlantBook.parse(belgium);
    return PlantBook.merge(base, PlantBook([for (final p in more.plants) if (!have.contains(p.shortScientific)) p]));
  }

  /// Junta dos bases (la del inventario y la de venenosas), en orden alfabético.
  factory PlantBook.merge(PlantBook a, PlantBook b) => PlantBook(
    [...a.plants, ...b.plants]..sort((x, y) => fold(x.name).compareTo(fold(y.name))),
    source: a.source,
  );

  int count(PlantFilter f) => plants.where(f.test).length;

  /// Primero las que lo tienen en el nombre (al principio, mejor), luego las que lo nombran en el texto:
  /// "ensalada", "mermelada", "cuerdas"… Sin distinguir tildes ni mayúsculas.
  List<Plant> search(String query, {PlantFilter filter = PlantFilter.all}) {
    final pool = plants.where(filter.test);
    final words = fold(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return pool.toList();
    final byName = <(int, Plant)>[];
    final byText = <Plant>[];
    for (final p in pool) {
      if (words.every(p._names.contains)) {
        final starts = words.every((w) => p._names.startsWith(w) || p._names.contains(' $w'));
        byName.add((starts ? 0 : 1, p));
      } else if (words.every((w) => p._names.contains(w) || p._text.contains(w))) {
        byText.add(p);
      }
    }
    byName.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, p) in byName) p, ...byText];
  }
}

const _from = 'áàäâéèëêíìïîóòöôúùüûñç';
const _to = 'aaaaeeeeiiiioooouuuunc';

/// Minúsculas y sin tildes, para buscar como se escribe con prisa.
String fold(String s) {
  final b = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = _from.indexOf(c);
    b.write(i < 0 ? c : _to[i]);
  }
  return b.toString();
}
