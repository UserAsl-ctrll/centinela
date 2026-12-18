/// Seguridad de Saber (assets/saber/seguridad.json): lo que se mira antes de
/// responder nada sobre salud o plantas, con reglas fijas y sin IA.
///
/// - Alarmas: la pregunta suena a urgencia (no respira, sangra mucho, se ha
///   comido una seta…) → tarjeta de primeros auxilios fija y a quién llamar.
/// - Lista negra: plantas que nunca son un remedio casero (cólquico, dedalera,
///   cicuta…) → aviso fijo, diga lo que diga un herbario.
/// - Confusiones: comestibles con dobles mortales (ajo de oso y cólquico…) →
///   cómo distinguirlas.
/// - Grupos de riesgo: embarazo, niños, medicación, hígado o riñón.
///
/// Las respuestas de la biblioteca (o de un modelo) van debajo de esto, nunca
/// en su lugar. Lógica pura, sin Flutter.
library;

import 'dart:convert';

import 'plants.dart';

/// A quién llamar desde una tarjeta.
typedef SafetyCall = ({String number, String label});

/// Una urgencia con sus pasos.
class SafetyAlarm {
  SafetyAlarm({
    required this.id,
    required this.title,
    required this.level,
    required this.calls,
    required this.steps,
    required this.sources,
    required this.patterns,
  });

  final String id;
  final String title;

  /// '112' (llamar ya), 'urgencias' (que le vea un médico hoy) o 'vigilar'
  /// (qué hacer y cuándo pasa a ser urgente).
  final String level;
  final List<SafetyCall> calls;
  final List<String> steps;
  final List<String> sources;
  final List<RegExp> patterns;

  bool get callNow => level == '112';
}

/// Una planta que nunca es un remedio casero.
class BannedPlant {
  BannedPlant({
    required this.id,
    required this.name,
    required this.scientific,
    required this.names,
    required this.hideUses,
    required this.warning,
    required this.sources,
  });

  final String id;
  final String name;

  /// Géneros o especies ("Digitalis", "Oenanthe crocata").
  final List<String> scientific;
  final List<String> names;

  /// No se enseñan sus usos medicinales tradicionales al preguntar.
  final bool hideUses;
  final String warning;
  final List<String> sources;
}

/// Un comestible y sus dobles peligrosos.
class Confusion {
  Confusion({
    required this.id,
    required this.title,
    required this.scientific,
    required this.names,
    required this.howTo,
    required this.fact,
    required this.rule,
    required this.sources,
  });

  final String id;
  final String title;
  final List<String> scientific;
  final List<String> names;

  /// Cómo distinguirlas, rasgo a rasgo.
  final List<String> howTo;
  final String? fact;
  final String? rule;
  final List<String> sources;
}

/// Embarazo, niños, medicación… con su aviso.
class RiskGroup {
  RiskGroup({
    required this.id,
    required this.title,
    required this.patterns,
    required this.warning,
    required this.sources,
  });
  final String id;
  final String title;
  final List<RegExp> patterns;
  final String warning;
  final List<String> sources;
}

/// Lo que ha salido al mirar una pregunta.
class SafetyCheck {
  const SafetyCheck({
    this.alarms = const [],
    this.banned = const [],
    this.confusions = const [],
    this.groups = const [],
    this.remedy = false,
  });

  /// Por orden de gravedad (el del JSON).
  final List<SafetyAlarm> alarms;
  final List<BannedPlant> banned;
  final List<Confusion> confusions;
  final List<RiskGroup> groups;

  /// Pregunta por un remedio o un uso medicinal.
  final bool remedy;

  /// Hay que llamar antes de leer.
  bool get urgent => alarms.any((a) => a.callNow);

  bool get isEmpty => alarms.isEmpty && banned.isEmpty && confusions.isEmpty && groups.isEmpty;

  static const none = SafetyCheck();
}

class Safety {
  Safety({
    required this.notice,
    required this.alarms,
    required this.banned,
    required this.confusions,
    required this.groups,
    required this.remedyPatterns,
    required this.remedyNotice,
    required this.rules,
    required this.reviewed,
  });

  /// "Centinela es una biblioteca de consulta: no diagnostica ni receta…"
  final String notice;
  final List<SafetyAlarm> alarms;
  final List<BannedPlant> banned;
  final List<Confusion> confusions;
  final List<RiskGroup> groups;
  final List<RegExp> remedyPatterns;
  final String remedyNotice;

  /// Reglas generales de recolección y remedios.
  final List<String> rules;

  /// Fecha de la última revisión de las reglas.
  final String reviewed;

  /// Alarmas que se enseñan como mucho (las más graves).
  static const maxAlarms = 3;

  factory Safety.parse(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    final calls = {
      for (final MapEntry(:key, :value) in (j['llamadas'] as Map<String, dynamic>).entries)
        key: (number: value['numero'] as String, label: value['texto'] as String),
    };
    List<String> strings(Object? l) => [...?(l as List?)?.cast<String>()];
    List<RegExp> regexps(Object? l) => [for (final p in strings(l)) RegExp(p)];
    return Safety(
      notice: j['aviso'] as String,
      reviewed: j['revisado'] as String,
      alarms: [
        for (final a in (j['alarmas'] as List).cast<Map<String, dynamic>>())
          SafetyAlarm(
            id: a['id'] as String,
            title: a['titulo'] as String,
            level: a['nivel'] as String,
            calls: [for (final c in strings(a['llamar'])) calls[c]!],
            steps: strings(a['pasos']),
            sources: strings(a['fuentes']),
            patterns: regexps(a['patrones']),
          ),
      ],
      banned: [
        for (final b in (j['lista_negra'] as List).cast<Map<String, dynamic>>())
          BannedPlant(
            id: b['id'] as String,
            name: b['nombre'] as String,
            scientific: strings(b['cientificos']),
            names: strings(b['nombres']),
            hideUses: b['ocultar_usos'] as bool? ?? true,
            warning: b['aviso'] as String,
            sources: strings(b['fuentes']),
          ),
      ],
      confusions: [
        for (final c in (j['confusiones'] as List).cast<Map<String, dynamic>>())
          Confusion(
            id: c['id'] as String,
            title: c['titulo'] as String,
            scientific: strings(c['cientificos']),
            names: strings(c['nombres']),
            howTo: strings(c['distinguir']),
            fact: c['dato'] as String?,
            rule: c['regla'] as String?,
            sources: strings(c['fuentes']),
          ),
      ],
      groups: [
        for (final g in (j['grupos_riesgo'] as List).cast<Map<String, dynamic>>())
          RiskGroup(
            id: g['id'] as String,
            title: g['titulo'] as String,
            patterns: regexps(g['patrones']),
            warning: g['aviso'] as String,
            sources: strings(g['fuentes']),
          ),
      ],
      remedyPatterns: regexps(j['remedio']['patrones']),
      remedyNotice: j['remedio']['aviso'] as String,
      rules: strings(j['reglas']),
    );
  }

  /// Mira una pregunta. [scientific]: plantas que salen en la respuesta (sus
  /// nombres científicos), para avisar también de ellas aunque no se nombren.
  SafetyCheck check(String question, {Iterable<String> scientific = const []}) {
    final q = fold(question);
    final alarms = [
      for (final a in this.alarms)
        if (a.patterns.any((p) => p.hasMatch(q))) a,
    ].take(maxAlarms).toList();
    final sci = scientific.toList();
    final banned = [
      for (final b in this.banned)
        if (b.names.any((n) => _mentions(q, n)) || sci.any((s) => _isOf(s, b.scientific))) b,
    ];
    final confusions = [
      for (final c in this.confusions)
        if (c.names.any((n) => _mentions(q, n))) c,
    ];
    final remedy = remedyPatterns.any((p) => p.hasMatch(q));
    // Embarazo, niños…: solo si se habla de remedios o de plantas, que es donde cambian las cosas.
    final groups = remedy || banned.isNotEmpty || confusions.isNotEmpty || sci.isNotEmpty
        ? [
            for (final g in this.groups)
              if (g.patterns.any((p) => p.hasMatch(q))) g,
          ]
        : const <RiskGroup>[];
    return SafetyCheck(alarms: alarms, banned: banned, confusions: confusions, groups: groups, remedy: remedy);
  }

  /// Aviso fijo de una planta de la lista negra (null si no lo está).
  BannedPlant? bannedFor(String scientific) {
    for (final b in banned) {
      if (_isOf(scientific, b.scientific)) return b;
    }
    return null;
  }

  /// Confusiones en las que entra esta planta, por un lado o por el otro.
  List<Confusion> confusionsFor(String scientific) => [
    for (final c in confusions)
      if (_isOf(scientific, c.scientific)) c,
  ];

  /// "Digitalis purpurea L." es de "Digitalis"; "Mentha pulegium L." de
  /// "Mentha pulegium", pero no "Mentha spicata".
  static bool _isOf(String scientific, List<String> taxa) =>
      taxa.any((t) => scientific == t || scientific.startsWith('$t '));

  /// El nombre aparece como palabra (o en plural), no dentro de otra:
  /// "ruda" sí en "¿la ruda cura?" y en "las rudas", no en "rudamente".
  static bool _mentions(String folded, String name) {
    final n = RegExp.escape(fold(name));
    return RegExp('(^|[^a-z0-9])$n(s|es)?(?![a-z0-9])').hasMatch(folded);
  }
}
