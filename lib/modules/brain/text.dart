import 'dart:convert';

import '../../core/watch_ai.dart';

/// Comprobaciones de texto que hace el código, no el modelo: leer el JSON,
/// citas literales, cifras, palabras que toman partido e idioma.
abstract final class BrainText {
  // ── Lo que entra ─────────────────────────────────────────────────────

  /// Frases de un texto.
  static List<String> sentences(String t) => [
    for (final s in t.replaceAll(RegExp(r'\s+'), ' ').split(RegExp(r'(?<=[.!?…])\s+(?=[\p{Lu}¿¡«"“\d])', unicode: true)))
      if (s.trim().isNotEmpty) s.trim(),
  ];

  /// Texto de fuera listo para el modelo: limpio, recortado y sin las frases
  /// que parecen órdenes para una máquina.
  static ({String text, int dropped}) safe(String raw, {int max = 700}) {
    final out = StringBuffer();
    var dropped = 0;
    for (final s in sentences(raw)) {
      if (AiGuard.suspicious(s)) {
        dropped++;
        continue;
      }
      final c = AiGuard.clean(s);
      if (c.isEmpty) continue;
      if (out.length + c.length + 1 > max) {
        if (out.isEmpty) out.write(c.substring(0, max));
        break;
      }
      if (out.isNotEmpty) out.write(' ');
      out.write(c);
    }
    return (text: out.toString(), dropped: dropped);
  }

  // ── Lo que sale ──────────────────────────────────────────────────────

  /// El primer objeto JSON de la respuesta. Si se quedó a medias (tope de
  /// palabras), se cierra lo que falte.
  static Map<String, Object?>? json(String raw) {
    final t = raw.replaceAll(RegExp(r'<think>.*?</think>', dotAll: true), '');
    final start = t.indexOf('{');
    if (start < 0) return null;
    final stack = <String>[];
    var inString = false, escape = false;
    var end = t.length;
    for (var i = start; i < t.length; i++) {
      final c = t[i];
      if (inString) {
        if (escape) {
          escape = false;
        } else if (c == r'\') {
          escape = true;
        } else if (c == '"') {
          inString = false;
        }
        continue;
      }
      if (c == '"') inString = true;
      if (c == '{') stack.add('}');
      if (c == '[') stack.add(']');
      if ((c == '}' || c == ']') && stack.isNotEmpty) {
        stack.removeLast();
        if (stack.isEmpty) {
          end = i + 1;
          break;
        }
      }
    }
    var body = t.substring(start, end);
    if (stack.isNotEmpty) {
      if (escape) body = body.substring(0, body.length - 1);
      if (inString) body = '$body"';
      body = body.replaceAll(RegExp(r'[,:]\s*$'), '') + stack.reversed.join();
    }
    for (final b in [body, body.replaceAll(RegExp(r',\s*(?=[}\]])'), '')]) {
      try {
        final j = jsonDecode(b);
        if (j is Map) return {for (final e in j.entries) '${e.key}': e.value};
      } catch (_) {}
    }
    return null;
  }

  /// Un campo de texto, limpio y con tope.
  static String field(Object? v, {int max = 400}) {
    if (v is! String) return '';
    var t = v.replaceAll(RegExp(r'[*#`]+'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t == 'null' || t == '...' || t == '…') return '';
    if (t.length > max) {
      final cut = t.substring(0, max);
      final dot = cut.lastIndexOf(RegExp(r'[.;]\s'));
      t = dot > max ~/ 2 ? cut.substring(0, dot + 1) : '${cut.substring(0, cut.lastIndexOf(' ') < 1 ? max : cut.lastIndexOf(' '))}…';
    }
    return t;
  }

  static final _num = RegExp(r'\d+(?:[.,]\d+)*');
  static const _numberWords = {
    'un': 1, 'una': 1, 'uno': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8, //
    'nueve': 9, 'diez': 10, 'once': 11, 'doce': 12, 'veinte': 20, 'treinta': 30, 'cien': 100, //
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
  };
  static String _digits(String s) => s.replaceAll(RegExp(r'[.,]0*$'), '').replaceAll(RegExp('[.,]'), '');

  /// Cifras de [answer] que no salen en [given]. Las del 0 al 10 cuentan solo
  /// si van con un «%» o con «millones».
  static List<String> newNumbers(String answer, Iterable<String> given) {
    final all = given.join(' \n ');
    final ok = {
      for (final m in _num.allMatches(all)) _digits(m.group(0)!),
      for (final w in RegExp(r'\p{L}+', unicode: true).allMatches(all.toLowerCase()))
        if (_numberWords[w.group(0)] case final n?) '$n',
    };
    final out = <String>{};
    for (final m in _num.allMatches(answer.replaceAll(RegExp(r'\[\d+\]'), ''))) {
      final d = _digits(m.group(0)!);
      if (ok.contains(d)) continue;
      final after = answer.substring(m.end, m.end + 12 > answer.length ? answer.length : m.end + 12);
      final v = int.tryParse(d) ?? 99;
      if (v <= 10 && !RegExp(r'^\s*(?:%|por ciento|mill)').hasMatch(after)) continue;
      out.add(m.group(0)!);
    }
    return out.toList();
  }

  /// Palabras que toman partido y tienen un sinónimo neutro. Solo valen
  /// dentro de una cita.
  static final loaded = <RegExp, String>{
    RegExp(r'\brégimen\b', caseSensitive: false): 'gobierno',
    RegExp(r'\bregímenes\b', caseSensitive: false): 'gobiernos',
    RegExp(r'\bgrupo terrorista\b', caseSensitive: false): 'grupo armado',
    RegExp(r'\bgrupos terroristas\b', caseSensitive: false): 'grupos armados',
    RegExp(r'\borganización terrorista\b', caseSensitive: false): 'organización armada',
    RegExp(r'\boperación militar especial\b', caseSensitive: false): 'ofensiva militar',
  };
  static final _judging = RegExp(
    r'\b(?:brutal(?:es|mente)?|bárbar[oa]s?|cobardes?|heroic[oa]s?|héroes?|criminal(?:es)?|cruel(?:es)?|cínic[oa]s?|'
    r'descarad[oa]s?|infam(?:e|es)|asesin[oa]s?|títeres?|marionetas?|propaganda|mentiros[oa]s?|mienten?|vergonzos[oa]s?|'
    r'lamentablemente|afortunadamente|obviamente|por supuesto|justificad[oa]mente|injustificad[oa]s?|agresor(?:es|a)?|'
    r'libertador(?:es|a)?|terroristas?|provocaci(?:ón|ones)|nazis?|matanza|carnicería|horrible|terrible|valientes?|malvad[oa]s?)\b',
    caseSensitive: false,
  );

  /// Quita lo que va entre comillas.
  static String _unquoted(String t) => t.replaceAll(RegExp(r'«[^»]*»|"[^"]*"|“[^”]*”'), ' ');

  /// Adjetivos y palabras que juzgan, fuera de citas.
  static List<String> judging(String t) {
    final u = _unquoted(t);
    return {
      for (final m in _judging.allMatches(u)) m.group(0)!.toLowerCase(),
      for (final r in loaded.keys)
        for (final m in r.allMatches(u)) m.group(0)!.toLowerCase(),
    }.toList();
  }

  /// Cambia las palabras con partido que tienen un sinónimo neutro.
  static String neutral(String t) {
    final parts = t.split(RegExp(r'(?=[«»"“”])'));
    var quoted = false;
    final out = StringBuffer();
    for (var p in parts) {
      final q = p.isEmpty ? '' : p[0];
      if (q == '«' || q == '“') quoted = true;
      if (q == '»' || q == '”') quoted = false;
      if (q == '"') quoted = !quoted;
      if (!quoted) {
        for (final e in loaded.entries) {
          p = p.replaceAll(e.key, e.value);
        }
      }
      out.write(p);
    }
    return out.toString();
  }

  static const _es = {
    'el', 'la', 'los', 'las', 'de', 'del', 'que', 'en', 'un', 'una', 'por', 'con', 'para', 'se', 'su', 'no', 'es', //
    'al', 'lo', 'como', 'más', 'según', 'y', 'ha', 'han', 'fue', 'sus', 'sin', 'está', 'hay', 'o', 'a', 'sobre',
  };
  static const _other = {
    'the', 'of', 'and', 'to', 'is', 'was', 'that', 'for', 'with', 'by', 'le', 'les', 'des', 'et', 'dans', 'est', //
    'het', 'een', 'van', 'der', 'die', 'das', 'und', 'von', 'has', 'have',
  };

  /// ¿Está en español? Para textos de cinco palabras o más.
  static bool spanish(String t) {
    if (RegExp(r'[\u0400-\u04ff\u4e00-\u9fff\u0600-\u06ff]').hasMatch(_unquoted(t))) return false;
    final w = [for (final m in RegExp(r'\p{L}+', unicode: true).allMatches(t.toLowerCase())) m.group(0)!];
    if (w.length < 5) return true;
    final es = w.where(_es.contains).length, other = w.where(_other.contains).length;
    return es > other && es / w.length >= 0.1;
  }

  /// La cita está en el texto y es corta (15 palabras como mucho).
  static String quote(Object? v, String text) {
    final q = field(v, max: 160).replaceAll(RegExp(r'^[«"“‘]+|[»"”’]+$'), '').replaceAll(RegExp(r'…$'), '').trim();
    if (q.length < 8 || !AiGuard.literal(q, text)) return '';
    final words = q.split(' ');
    return words.length <= 15 ? q : words.take(15).join(' ');
  }

  static bool article(String w) => const {'El', 'La', 'Los', 'Las', 'Un', 'Una', 'Su', 'Sus', 'En'}.contains(w);

  static String lowerFirst(String s) {
    if (s.length < 2) return s;
    final first = s.split(' ').first;
    // Nombres propios y siglas se quedan como están: solo artículos y verbos sueltos.
    const small = {'El', 'La', 'Los', 'Las', 'Un', 'Una', 'Hay', 'No', 'Se', 'Su', 'Sus', 'Es', 'Fue', 'Que', 'En', 'Lo'};
    return small.contains(first) ? s[0].toLowerCase() + s.substring(1) : s;
  }

  static String upperFirst(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static String dot(String s) => s.isEmpty || RegExp(r'[.!?…»]$').hasMatch(s) ? s : '$s.';
}
