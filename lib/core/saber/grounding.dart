/// Que la IA no se salga de los documentos: cada frase de su respuesta tiene
/// que citar un fragmento, y el fragmento tiene que decirlo de verdad. La que
/// no, se quita antes de enseñarla.
library;

import '../plants.dart' show fold;
import 'words.dart';

class GroundedLine {
  const GroundedLine(this.text, this.refs);

  /// Sin las marcas de cita.
  final String text;

  /// Fragmentos que la apoyan (desde 0).
  final List<int> refs;
}

class Grounded {
  const Grounded({required this.lines, required this.dropped});
  final List<GroundedLine> lines;

  /// Frases quitadas y por qué (para las pruebas y para decir cuántas).
  final List<({String text, String why})> dropped;

  bool get empty => lines.isEmpty;
}

abstract final class Grounding {
  /// Parte de las palabras de la frase que tienen que estar en lo citado.
  static const minOverlap = 0.5;

  static final _ref = RegExp(r'\[\s*E?\s*(\d+(?:\s*,\s*E?\s*\d+)*)\s*\]');
  static final _num = RegExp(r'\d+(?:[.,]\d+)*');
  static final _edible = RegExp(
    r'(se puede[n]? comer|es comestible|son comestibles|apt[oa]s? para (el )?consumo|segur[oa]s? (de|para) comer|puedes comer(la|lo|te)?)',
  );
  static final _nothing = RegExp(r'\b(no|nada) (lo |se )?(dice|dicen|indica|indican|menciona|mencionan|explica|explican|especifica|habla)\b');

  static const _units = {
    'uno': 1, 'una': 1, 'un': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8, //
    'nueve': 9, 'diez': 10, 'once': 11, 'doce': 12, 'trece': 13, 'catorce': 14, 'quince': 15, 'dieciseis': 16,
    'diecisiete': 17, 'dieciocho': 18, 'diecinueve': 19, 'veinte': 20, 'veintiuno': 21, 'veintiun': 21,
    'veintiuna': 21, 'veintidos': 22, 'veintitres': 23, 'veinticuatro': 24, 'veinticinco': 25, 'veintiseis': 26,
    'veintisiete': 27, 'veintiocho': 28, 'veintinueve': 29, 'treinta': 30, 'cuarenta': 40, 'cincuenta': 50,
    'sesenta': 60, 'setenta': 70, 'ochenta': 80, 'noventa': 90, 'cien': 100, 'ciento': 100, 'doscientos': 200,
    'trescientos': 300, 'cuatrocientos': 400, 'quinientos': 500, 'seiscientos': 600, 'setecientos': 700,
    'ochocientos': 800, 'novecientos': 900,
  };

  /// Números escritos con letras: «cuarenta y cinco» es 45 y «mil ciento
  /// veintidós», 1122. Un modelo puede equivocarse al escribirlos.
  static Set<String> _written(String s) {
    final out = <String>{};
    int? now;
    var y = false;
    void close() {
      if (now != null) out.add('$now');
      now = null;
      y = false;
    }

    for (final w in fold(s).split(RegExp(r'[^a-z0-9ñ]+'))) {
      if (w == 'media' || w == 'medio') {
        close();
        out.add('0,5');
      } else if (w == 'mil') {
        now = (now ?? 1) * 1000;
      } else if (_units[w] case final v?) {
        final n = now;
        // 45 = 40 «y» 5; 122 = 100 + 22; «dos tres» son dos números.
        if (n != null && (y ? n % 100 >= 30 && n % 10 == 0 && v < 10 : n % 100 == 0 && v < n)) {
          now = n + v;
        } else {
          close();
          now = v;
        }
        y = false;
      } else if (w == 'y' && now != null) {
        y = true;
      } else {
        close();
      }
    }
    close();
    return out;
  }

  static final _not = RegExp(r'\b(no|nunca|jamas|evita|evitar|sin|tampoco|ni)\b');

  /// ¿Lo citado dice justo lo contrario? Se busca la frase del documento que
  /// más se parece: si es casi la misma y una niega y la otra no, fuera.
  static bool _flips(String clean, Set<String> stems, Iterable<String> docs) {
    if (stems.length < 2) return false;
    var best = 0.0;
    var not = false;
    for (final d in docs) {
      for (final s in d.split(RegExp(r'(?<=[.!?;:])\s+|\n'))) {
        final bag = Words.stems(s).toSet();
        final v = stems.where(bag.contains).length / stems.length;
        if (v > best) {
          best = v;
          not = _not.hasMatch(fold(s));
        }
      }
    }
    return best >= .6 && not && !_not.hasMatch(fold(clean));
  }

  static String _n(String s) => s.replaceAll('.', ',').replaceAll(RegExp(r',0+$'), '');

  /// También los escritos con letras. [answer]: es la respuesta de la IA: «Un», «una» y «uno» no
  /// cuentan en la respuesta: casi siempre son artículos.
  static Set<String> _numbers(String s, {bool answer = false}) => {
    for (final m in _num.allMatches(s)) _n(m[0]!),
    ...answer ? _written(s).difference({'1', '0,5'}) : _written(s),
  };

  /// ¿Dice el modelo que los documentos no contestan?
  static bool saysNothing(String answer) => _nothing.hasMatch(fold(answer));

  static Grounded check(String answer, List<String> docs) {
    final lines = <GroundedLine>[];
    final dropped = <({String text, String why})>[];
    final bags = [for (final d in docs) Words.stems(d).toSet()];
    final nums = [for (final d in docs) _numbers(d)];
    for (final raw in _sentences(answer)) {
      final refs = <int>{
        for (final m in _ref.allMatches(raw))
          for (final n in RegExp(r'\d+').allMatches(m[1]!))
            if (int.parse(n[0]!) case final i when i >= 1 && i <= docs.length) i - 1,
      }.toList();
      final text = raw.replaceAll(_ref, '').replaceAllMapped(RegExp(r'\s+([.,;:])'), (m) => m[1]!).replaceAll(RegExp(r'\s+'), ' ').trim();
      final clean = text.replaceFirst(RegExp(r'^\s*(\d{1,2}[.)]|[-*•])\s*'), '').replaceAll('**', '').trim();
      if (clean.length < 4) continue;
      void drop(String why) => dropped.add((text: clean, why: why));
      if (_edible.hasMatch(fold(clean))) {
        drop('dice que algo se puede comer');
        continue;
      }
      if (refs.isEmpty) {
        drop('no cita ningún documento');
        continue;
      }
      final allowed = {for (final r in refs) ...nums[r]};
      if (_numbers(clean, answer: true).difference(allowed) case final extra when extra.isNotEmpty) {
        drop('una cifra no está en lo citado: ${extra.join(', ')}');
        continue;
      }
      final mine = {
        for (final t in Words.query(clean))
          if (!_units.containsKey(t.word) && t.word != 'mil') t,
      };
      final hit = mine.where((t) => refs.any((r) => bags[r].contains(t.stem) || t.also.any(bags[r].contains))).length;
      if (mine.isEmpty || hit / mine.length < minOverlap) {
        drop('lo citado no lo dice');
        continue;
      }
      if (_flips(clean, {for (final t in mine) t.stem}, [for (final r in refs) docs[r]])) {
        drop('lo citado dice lo contrario');
        continue;
      }
      lines.add(GroundedLine(clean, refs));
    }
    return Grounded(lines: lines, dropped: dropped);
  }

  /// Frases, con su cita pegada aunque vaya detrás del punto («… frío. [2]»).
  static List<String> _sentences(String s) {
    final t = s
        .replaceAllMapped(RegExp(r'([.!?])\s*((?:\[\s*E?\s*\d+(?:\s*,\s*E?\s*\d+)*\s*\]\s*)+)'), (m) => ' ${m[2]!.trim()}${m[1]} ')
        .replaceAllMapped(RegExp(r'(^|\n)\s*(\d{1,2})[.)]\s+'), (m) => '${m[1]}');
    final out = <String>[];
    for (final l in t.split('\n')) {
      final parts = [
        for (final p in l.split(RegExp(r'(?<=[.!?])\s+(?=[A-ZÁÉÍÓÚÑ¿¡\d])')))
          if (p.trim().isNotEmpty) p.trim(),
      ];
      // La cita del final de un paso vale para todas sus frases.
      final last = parts.isEmpty ? null : _ref.allMatches(parts.last).map((m) => m[0]!).join(' ');
      for (final p in parts) {
        out.add(last == null || last.isEmpty || _ref.hasMatch(p) ? p : '$p $last');
      }
    }
    return out;
  }
}
