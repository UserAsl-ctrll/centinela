/// Reconocer una planta por su foto, dentro del móvil, con Iris 9 (Bruno
/// Paiva, CC BY 4.0): 1.569 especies, 9 MB.
///
/// Un clasificador siempre contesta algo, también delante de un gato, y a la
/// primera acierta 2 de cada 3. Por eso aquí nunca hay «es esta»: hay
/// candidatas, con lo que las distingue y con sus dobles peligrosos. Y no
/// conoce ni las setas ni varias de las más venenosas ([PlantEye.unknownDeadly]):
/// eso se dice siempre, porque una cicuta saldría con el nombre de otra.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../plants.dart';
import '../safety.dart';

/// Las especies que el modelo sabe nombrar, en el orden de su salida.
class PlantLabels {
  const PlantLabels(this.species, this.indoor);
  final List<String> species;

  /// Las que solo viven en casas e invernaderos: fuera, pesan menos.
  final Set<int> indoor;

  factory PlantLabels.parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return PlantLabels((j['especies'] as List).cast<String>(), {...(j['solo_interior'] as List).cast<int>()});
  }
}

/// Una candidata.
class PlantGuess {
  const PlantGuess({required this.scientific, required this.score, this.plant, this.banned, this.confusions = const []});
  final String scientific;

  /// De 0 a 1, según el modelo.
  final double score;

  /// Su ficha, si la hay.
  final Plant? plant;
  final BannedPlant? banned;
  final List<Confusion> confusions;

  String get name => plant?.name ?? scientific;
  bool get dangerous => banned != null || (plant?.danger ?? 0) >= 2;
  bool get toxic => dangerous || (plant?.toxic ?? false);

  /// Con palabras: los porcentajes de un clasificador parecen más seguros de
  /// lo que son.
  String get likeness => score >= .7
      ? 'Se parece mucho'
      : score >= .35
      ? 'Se parece'
      : 'Podría ser';
}

enum PlantVerdict {
  /// Una destaca con claridad.
  clear,

  /// Hay varias posibles.
  several,

  /// No la reconoce: mejor decirlo.
  none,
}

class PlantSight {
  const PlantSight(this.verdict, this.guesses);
  final PlantVerdict verdict;
  final List<PlantGuess> guesses;

  /// Alguna es de la familia de la cicuta: el aviso va delante.
  bool get hemlockKin => guesses.any((g) => PlantEye._hemlockKin.contains(g.scientific.split(' ').first));
}

abstract final class PlantEye {
  static const input = 320, load = 366, source = 448;

  /// Se mira la foto entera y otra vez el centro de cerca. Medido con 145
  /// fotos de iNaturalist de especies de aquí que conoce: a la primera, 67 % en
  /// vez de 63 %; y cuando una destaca, 92 % en vez de 83 %.
  static const zooms = [1.0, .62];

  /// Una destaca si pasa de [sure] y le saca [margin] a la segunda.
  static const sure = .70, margin = .25;

  /// Por debajo no se enseña.
  static const least = .08;

  /// Mortales que el modelo no conoce. Comprobado con su lista de especies.
  static const unknownDeadly = ['la cicuta', 'el nabo del diablo', 'la mandrágora'];

  /// La familia de la cicuta: hojas de perejil y flores en paraguas. Las hay
  /// de cocina y las hay que matan, y en una foto son iguales.
  static const _hemlockKin = {
    'Aegopodium', 'Anethum', 'Anthriscus', 'Apium', 'Bunium', 'Carum', 'Coriandrum', 'Crithmum', 'Daucus', 'Ferula', 'Foeniculum', //
    'Heracleum', 'Levisticum', 'Myrrhis', 'Oenanthe', 'Petroselinum', 'Scandix', 'Tordylium',
  };

  /// La foto, como la quiere el modelo: el cuadrado del centro, reducido en
  /// dos pasos iguales a los de su entrenamiento (saltárselos cuesta aciertos),
  /// en colores de 0 a 255. [rgba] sin comprimir. [zoom] se queda con esa parte
  /// del centro.
  static Float32List tensor(Uint8List rgba, int width, int height, {double zoom = 1}) {
    final side = (min(width, height) * zoom).round();
    final left = (width - side) ~/ 2, top = (height - side) ~/ 2;
    var img = Float32List(side * side * 3);
    var o = 0;
    for (var y = 0; y < side; y++) {
      var p = ((top + y) * width + left) * 4;
      for (var x = 0; x < side; x++, p += 4) {
        img[o++] = rgba[p].toDouble();
        img[o++] = rgba[p + 1].toDouble();
        img[o++] = rgba[p + 2].toDouble();
      }
    }
    var size = side;
    if (size > source) {
      img = _resize(img, size, source, box: true);
      size = source;
    }
    img = _resize(img, size, load);
    const off = (load - input) ~/ 2;
    final out = Float32List(input * input * 3);
    for (var y = 0; y < input; y++) {
      final from = ((y + off) * load + off) * 3;
      out.setRange(y * input * 3, (y + 1) * input * 3, img, from);
    }
    return out;
  }

  /// Como la de Pillow, con la que se entrenó: media de los píxeles que caen
  /// dentro ([box]) o triángulo.
  static Float32List _resize(Float32List src, int from, int to, {bool box = false}) {
    if (from == to) return src;
    final scale = from / to, f = max(scale, 1.0), support = (box ? .5 : 1.0) * f;
    final starts = Int32List(to);
    final weights = <Float64List>[];
    for (var i = 0; i < to; i++) {
      final center = (i + .5) * scale;
      final a = max(0, (center - support + .5).toInt()), b = min(from, (center + support + .5).toInt());
      final w = Float64List(b - a);
      var sum = 0.0;
      for (var k = 0; k < w.length; k++) {
        final d = ((a + k - center + .5) / f).abs();
        w[k] = box ? (d <= .5 ? 1 : 0) : max(0, 1 - d);
        sum += w[k];
      }
      for (var k = 0; k < w.length; k++) {
        w[k] /= sum;
      }
      starts[i] = a;
      weights.add(w);
    }
    final mid = Float32List(from * to * 3);
    for (var y = 0; y < from; y++) {
      for (var x = 0; x < to; x++) {
        final w = weights[x];
        var r = 0.0, g = 0.0, b = 0.0;
        var p = (y * from + starts[x]) * 3;
        for (final v in w) {
          r += src[p++] * v;
          g += src[p++] * v;
          b += src[p++] * v;
        }
        final o = (y * to + x) * 3;
        mid[o] = r;
        mid[o + 1] = g;
        mid[o + 2] = b;
      }
    }
    final out = Float32List(to * to * 3);
    for (var y = 0; y < to; y++) {
      final w = weights[y];
      for (var x = 0; x < to * 3; x++) {
        var s = 0.0;
        for (var k = 0; k < w.length; k++) {
          s += mid[(starts[y] + k) * to * 3 + x] * w[k];
        }
        out[y * to * 3 + x] = s;
      }
    }
    return out;
  }

  /// «Atropa bella-donna» y «Atropa belladonna» son la misma.
  static String _key(String scientific) => scientific.toLowerCase().replaceAll(RegExp('[^a-z ]'), '');

  /// Junta lo que dice el modelo de una o varias fotos de la misma planta
  /// (dos fotos aciertan bastante más que una) y lo cruza con las fichas.
  static PlantSight read(List<List<double>> photos, PlantLabels labels, {PlantBook? book, Safety? safety, int limit = 4}) {
    final n = labels.species.length;
    final p = Float64List(n);
    for (final scores in photos) {
      if (scores.length != n) continue;
      for (var i = 0; i < n; i++) {
        p[i] += scores[i] * (labels.indoor.contains(i) ? .4 : 1);
      }
    }
    final sum = p.fold(0.0, (a, b) => a + b);
    if (sum <= 0) return const PlantSight(PlantVerdict.none, []);
    final order = [for (var i = 0; i < n; i++) i]..sort((a, b) => p[b].compareTo(p[a]));
    final first = p[order[0]] / sum, second = p[order[1]] / sum;
    if (first < .2) return const PlantSight(PlantVerdict.none, []);
    final cards = {for (final c in book?.plants ?? const <Plant>[]) _key(c.shortScientific): c};
    final guesses = [
      for (final i in order.take(limit))
        if (p[i] / sum >= least)
          PlantGuess(
            scientific: labels.species[i],
            score: p[i] / sum,
            plant: cards[_key(labels.species[i])],
            banned: safety?.bannedFor(labels.species[i]),
            confusions: safety?.confusionsFor(labels.species[i]) ?? const [],
          ),
    ];
    return PlantSight(first >= sure && first - second >= margin ? PlantVerdict.clear : PlantVerdict.several, guesses);
  }
}
