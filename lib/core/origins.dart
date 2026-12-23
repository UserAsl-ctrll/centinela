/// Contar orígenes, no medios: diez medios que copian una agencia son uno.
library;

import 'news.dart';

abstract final class Origins {
  static final _agencies = <String, RegExp>{
    'reuters': RegExp(r'\breuters\b'),
    'afp': RegExp(r'\bafp\b|france presse'),
    'ap': RegExp(r'associated press|\(ap\)'),
    'efe': RegExp(r'\bagencia efe\b|\(efe\)'),
    'belga': RegExp(r'\(belga\)|agence belga|persbureau belga|belga news'),
    'dpa': RegExp(r'\bdpa\b'),
    'ansa': RegExp(r'\bansa\b'),
    'tass': RegExp(r'\btass\b'),
    'xinhua': RegExp(r'\bxinhua\b'),
    'interfax': RegExp(r'\binterfax\b'),
    'anadolu': RegExp(r'\banadolu\b'),
    'bloomberg': RegExp(r'\bbloomberg\b'),
  };

  /// De quién sale un titular. Si cita una agencia, de ella. Si no, los medios
  /// del mismo bloque e idioma cuentan como uno solo: suelen beber de la misma
  /// agencia sin decirlo. Es a propósito corto: para sonar hacen falta voces
  /// de verdad distintas.
  static String keyOf(NewsRef r) {
    final t = NewsDesk.fold('${r.title} ${r.summary}');
    for (final e in _agencies.entries) {
      if (e.value.hasMatch(t)) return 'agencia:${e.key}';
    }
    return 'prensa:${r.bloc.name}:${r.lang}';
  }

  static Set<String> ofNews(Iterable<NewsRef> refs) => {for (final r in refs) keyOf(r)};

  static bool isPress(String key) => key.startsWith('prensa:') || key.startsWith('agencia:');

  /// Los que de verdad son independientes. GDELT solo cuenta lo que dice la
  /// prensa: al lado de la prensa no añade nada, y él solo es uno.
  static Set<String> independent(Set<String> keys) =>
      keys.any(isPress) ? {for (final k in keys) if (k != 'gdelt') k} : keys;
}
