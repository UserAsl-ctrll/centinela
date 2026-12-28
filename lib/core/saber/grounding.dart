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
  static final _nothing = RegExp(r'(la documentacion|los documentos|los fragmentos|la biblioteca) no (lo )?(dice|menciona|explica|habla)');

  static const _written = {
    'uno': '1', 'una': '1', 'un': '1', 'dos': '2', 'tres': '3', 'cuatro': '4', 'cinco': '5', 'seis': '6', //
    'siete': '7', 'ocho': '8', 'nueve': '9', 'diez': '10', 'doce': '12', 'quince': '15', 'veinte': '20',
    'treinta': '30', 'media': '0,5', 'medio': '0,5',
  };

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

  static Set<String> _numbers(String s, {bool words = false}) => {
    for (final m in _num.allMatches(s)) _n(m[0]!),
    if (words)
      for (final w in fold(s).split(RegExp(r'[^a-zñ]+'))) ?_written[w],
  };

  /// ¿Dice el modelo que los documentos no contestan?
  static bool saysNothing(String answer) => _nothing.hasMatch(fold(answer));

  static Grounded check(String answer, List<String> docs) {
    final lines = <GroundedLine>[];
    final dropped = <({String text, String why})>[];
    final bags = [for (final d in docs) Words.stems(d).toSet()];
    final nums = [for (final d in docs) _numbers(d, words: true)];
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
      if (_numbers(clean).difference(allowed) case final extra when extra.isNotEmpty) {
        drop('una cifra no está en lo citado: ${extra.join(', ')}');
        continue;
      }
      final mine = {
        for (final t in Words.query(clean)) t,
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
    return [
      for (final l in t.split('\n'))
        for (final p in l.split(RegExp(r'(?<=[.!?])\s+(?=[A-ZÁÉÍÓÚÑ¿¡\d])')))
          if (p.trim().isNotEmpty) p.trim(),
    ];
  }
}
