/// Las dolencias más comunes: cómo reconocerlas, qué hacer y qué plantas
/// ayudan, con lo que ninguna planta puede hacer (assets/saber/dolencias.json).
library;

import 'dart:convert';

import '../remedies.dart';
import 'guides.dart' show GuideSource;

/// Para quién se mira: cambia qué plantas se enseñan.
enum Person {
  adult('Adulto'),
  teen('12 a 17 años'),
  child('Niño'),
  pregnant('Embarazo o lactancia');

  const Person(this.label);
  final String label;

  /// ¿La fuente admite este remedio para esta persona?
  bool allows(Remedy r) => switch (this) {
    adult => true,
    teen => (r.minAge ?? 18) <= 12,
    child => (r.minAge ?? 18) < 12,
    pregnant => r.pregnancyOk,
  };
}

/// Una planta de la lista, con para qué va bien aquí.
typedef Helper = ({String remedy, String? note});

/// Una señal y lo que puede ser en realidad.
typedef Lookalike = ({String sign, String what});

class Ailment {
  const Ailment({
    required this.id,
    required this.group,
    required this.name,
    required this.about,
    required this.signs,
    required this.lasts,
    this.contagion,
    required this.lookalikes,
    required this.callNow,
    required this.doctor,
    required this.steps,
    required this.helpers,
    required this.limit,
    required this.avoid,
    required this.kit,
    required this.words,
    required this.guides,
    required this.sources,
  });

  final String id, group, name;

  /// Qué es, en una o dos frases.
  final String about;
  final List<String> signs;
  final String lasts;

  /// Si se pega y qué hacer; null si no tiene sentido decirlo.
  final String? contagion;
  final List<Lookalike> lookalikes;

  /// Llamar al 112. Vacío si nunca es tan urgente.
  final List<String> callNow;

  /// Que lo vea un médico.
  final List<String> doctor;
  final List<String> steps;
  final List<Helper> helpers;

  /// Lo que ninguna planta puede hacer aquí.
  final String limit;
  final List<String> avoid;

  /// Qué tener en casa antes de que haga falta.
  final List<String> kit;
  final List<String> words;

  /// Ids de guías relacionadas.
  final List<String> guides;
  final List<GuideSource> sources;

  /// Todo el texto, para buscar y para dárselo a la IA. Lo que se hace, antes.
  String get text => [
    about,
    'Qué hacer:',
    for (final (i, s) in steps.indexed) '${i + 1}. $s',
    if (callNow.isNotEmpty) 'Llama al 112 si: ${callNow.join(' ')}',
    'Médico si: ${doctor.join(' ')}',
    limit,
    'Cómo se reconoce: ${signs.join(' ')}',
    'No hagas: ${avoid.join(' ')}',
  ].join('\n');
}

class AilmentBook {
  AilmentBook({required this.groups, required this.ailments, required this.notice, required this.reviewed});
  final List<({String id, String title})> groups;
  final List<Ailment> ailments;
  final String notice, reviewed;

  late final Map<String, Ailment> _byId = {for (final a in ailments) a.id: a};
  Ailment? operator [](String id) => _byId[id];

  factory AilmentBook.parse(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    List<String> strings(Object? l) => [...?(l as List?)?.cast<String>()];
    return AilmentBook(
      notice: j['aviso'] as String,
      reviewed: j['revisado'] as String,
      groups: [
        for (final g in (j['grupos'] as List).cast<Map<String, dynamic>>())
          (id: g['id'] as String, title: g['titulo'] as String),
      ],
      ailments: [
        for (final a in (j['dolencias'] as List).cast<Map<String, dynamic>>())
          Ailment(
            id: a['id'] as String,
            group: a['grupo'] as String,
            name: a['nombre'] as String,
            about: a['que'] as String,
            signs: strings(a['reconocer']),
            lasts: a['dura'] as String,
            contagion: a['contagio'] as String?,
            lookalikes: [
              for (final l in (a['distinguir'] as List).cast<List<dynamic>>()) (sign: l[0] as String, what: l[1] as String),
            ],
            callNow: strings(a['llama']),
            doctor: strings(a['medico']),
            steps: strings(a['hacer']),
            helpers: [
              for (final l in (a['plantas'] as List).cast<List<dynamic>>())
                (remedy: l[0] as String, note: l.length > 1 ? l[1] as String : null),
            ],
            limit: a['limite'] as String,
            avoid: strings(a['evitar']),
            kit: strings(a['casa']),
            words: strings(a['palabras']),
            guides: strings(a['guias']),
            sources: [
              for (final l in (a['fuentes'] as List).cast<List<dynamic>>())
                GuideSource(label: l[0] as String, url: Uri.parse(l[1] as String)),
            ],
          ),
      ],
    );
  }
}
