/// El huerto: qué toca hacer cada quincena en Bélgica, a qué distancia va cada
/// planta y cuánto da. Con una cuenta de cuánta comida sale de unos metros.
library;

import 'dart:convert';

enum GardenTask {
  sowInside('Sembrar a cubierto'),
  sowOutside('Sembrar fuera'),
  plantOut('Plantar fuera'),
  harvest('Cosechar');

  const GardenTask(this.label);
  final String label;
}

class Crop {
  const Crop({
    required this.id,
    required this.name,
    required this.family,
    required this.when,
    required this.between,
    required this.rows,
    required this.kcal,
    required this.keep,
    required this.tip,
    this.seedGrams,
    this.sprout,
    this.warmth,
    this.yield,
  });

  final String id, name;

  /// Grupo para rotar: no repetir en el mismo sitio.
  final String family;

  /// Quincenas (0 = primera de enero … 23 = segunda de diciembre) de cada tarea.
  final Map<GardenTask, List<int>> when;

  /// Centímetros entre plantas y entre filas.
  final int between, rows;

  /// Calorías por 100 g.
  final int kcal;
  final String keep, tip;

  /// Gramos de semilla para 10 m².
  final double? seedGrams;

  /// Días que tarda en nacer («5-9») y grados para que nazca («20-30»).
  final String? sprout, warmth;

  /// Kilos por metro de fila, de menos a más, en manos con experiencia.
  final (double, double)? yield;

  /// Kilos por metro cuadrado, siendo prudentes.
  double? get kgPerM2 => switch (yield) {
    (final low, _) => low * 100 / rows,
    null => null,
  };

  bool on(GardenTask t, int half) => when[t]?.contains(half) ?? false;
}

/// La quincena de un día: 0 a 23.
int gardenHalf(DateTime d) => (d.month - 1) * 2 + (d.day > 15 ? 1 : 0);

class GardenBook {
  const GardenBook({required this.crops, required this.sources});
  final List<Crop> crops;
  final List<({String label, Uri? url})> sources;

  /// Lo que se puede hacer en esa quincena, por tarea.
  Map<GardenTask, List<Crop>> now(int half) => {
    for (final t in GardenTask.values)
      if ([
            for (final c in crops)
              if (c.on(t, half)) c,
          ]
          case final l when l.isNotEmpty)
        t: l,
  };

  factory GardenBook.parse(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    List<int> halves(Object? l) => [...?(l as List?)?.cast<int>()];
    return GardenBook(
      sources: [
        for (final s in (j['fuentes'] as List).cast<List<dynamic>>())
          (label: s[0] as String, url: s[1] == null ? null : Uri.parse(s[1] as String)),
      ],
      crops: [
        for (final c in (j['cultivos'] as List).cast<Map<String, dynamic>>())
          Crop(
            id: c['id'] as String,
            name: c['nombre'] as String,
            family: c['grupo'] as String,
            when: {
              GardenTask.sowInside: halves(c['dentro']),
              GardenTask.sowOutside: halves(c['fuera']),
              GardenTask.plantOut: halves(c['planta']),
              GardenTask.harvest: halves(c['cosecha']),
            },
            between: c['entre'] as int,
            rows: c['filas'] as int,
            kcal: c['kcal'] as int,
            keep: c['guardar'] as String,
            tip: c['consejo'] as String,
            seedGrams: (c['semilla'] as num?)?.toDouble(),
            sprout: c['nace'] as String?,
            warmth: c['temp'] as String?,
            yield: switch (c['kg']) {
              [final num a, final num b] => (a.toDouble(), b.toDouble()),
              _ => null,
            },
          ),
      ],
    );
  }
}

/// Cuánta comida sale de un huerto. Reparte el sitio entre patata (la mitad) y
/// otros cultivos que llenan o se guardan, y descuenta que un principiante saca
/// bastante menos que un agricultor.
class GardenPlan {
  const GardenPlan({required this.rows, required this.kcal, required this.people});

  /// Cultivo, metros cuadrados y kilos.
  final List<({Crop crop, double m2, double kg})> rows;

  /// Calorías de toda la cosecha.
  final double kcal;
  final int people;

  /// Un adulto, al día.
  static const daily = 2000;

  /// Lo que saca un principiante de lo que dan los libros.
  static const beginner = 0.6;

  static const _share = {'patata': .5, 'courge': .15, 'haricot': .1, 'panais': .08, 'carotte': .08, 'choucabus': .05, 'betterave': .04};

  /// Días de comida completa para esas personas.
  double get days => kcal / (people * daily);

  factory GardenPlan.of(GardenBook book, {required double m2, required int people, double skill = beginner}) {
    final rows = <({Crop crop, double m2, double kg})>[];
    var kcal = 0.0;
    for (final MapEntry(:key, :value) in _share.entries) {
      final c = book.crops.where((c) => c.id == key).firstOrNull;
      final per = c?.kgPerM2;
      if (c == null || per == null) continue;
      final kg = m2 * value * per * skill;
      rows.add((crop: c, m2: m2 * value, kg: kg));
      kcal += kg * c.kcal * 10;
    }
    return GardenPlan(rows: rows, kcal: kcal, people: people);
  }
}
