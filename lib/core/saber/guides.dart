/// Guías paso a paso de Supervivencia: qué hacer, en orden, con la página del
/// manual de donde sale cada cosa. Van dentro de la app.
library;

import 'dart:convert';

/// De dónde sale: un manual de la estantería y su página, o una fuente suelta.
class GuideSource {
  const GuideSource({required this.label, this.manual, this.page, this.pdf = 0, this.url});
  final String label;

  /// Id en [ManualShelf] y página del PDF (empieza en 1).
  final String? manual;
  final int? page;

  /// Algunos manuales vienen en varios PDF.
  final int pdf;
  final Uri? url;
}

class Guide {
  const Guide({
    required this.id,
    required this.topic,
    required this.title,
    required this.when,
    required this.steps,
    this.needs = const [],
    this.avoid = const [],
    this.tips = const [],
    this.sources = const [],
    this.videos = const [],
    this.words = const [],
    this.see = const [],
  });

  final String id, topic, title;

  /// Para qué sirve, en una frase.
  final String when;
  final List<String> needs;
  final List<String> steps;

  /// Lo que puede hacer daño: se enseña antes que los pasos.
  final List<String> avoid;
  final List<String> tips;
  final List<GuideSource> sources;

  /// Ids de vídeos que lo enseñan.
  final List<String> videos;

  /// Otras palabras con las que se pregunta por esto.
  final List<String> words;

  /// Guías relacionadas.
  final List<String> see;

  /// Todo el texto, para buscar y para dárselo a la IA.
  String get text => [
    when,
    if (needs.isNotEmpty) 'Necesitas: ${needs.join('; ')}.',
    if (avoid.isNotEmpty) 'Cuidado: ${avoid.join(' ')}',
    for (final (i, s) in steps.indexed) '${i + 1}. $s',
    ...tips,
  ].join('\n');
}

class GuideTopic {
  const GuideTopic({required this.id, required this.title, required this.about});
  final String id, title, about;
}

class GuideBook {
  GuideBook({required this.topics, required this.guides, required this.reviewed});
  final List<GuideTopic> topics;
  final List<Guide> guides;
  final String reviewed;

  late final Map<String, Guide> _byId = {for (final g in guides) g.id: g};
  Guide? operator [](String id) => _byId[id];
  List<Guide> of(String topic) => [
    for (final g in guides)
      if (g.topic == topic) g,
  ];

  /// [manualRef]: nombre corto de un manual por su id («FM 3-05.70»).
  factory GuideBook.parse(String source, {String Function(String id)? manualRef}) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    List<String> strings(Object? l) => [...?(l as List?)?.cast<String>()];
    GuideSource src(Object? o) {
      final l = o as List;
      final id = l[0] as String;
      return switch (l.length > 1 ? l[1] : null) {
        final int page => GuideSource(label: '${manualRef?.call(id) ?? id}, pág. $page', manual: id, page: page, pdf: l.length > 2 ? l[2] as int : 0),
        final String url => GuideSource(label: id, url: Uri.parse(url)),
        _ => GuideSource(label: id),
      };
    }

    return GuideBook(
      reviewed: j['revisado'] as String,
      topics: [
        for (final t in (j['temas'] as List).cast<Map<String, dynamic>>())
          GuideTopic(id: t['id'] as String, title: t['titulo'] as String, about: t['de'] as String),
      ],
      guides: [
        for (final g in (j['guias'] as List).cast<Map<String, dynamic>>())
          Guide(
            id: g['id'] as String,
            topic: g['tema'] as String,
            title: g['titulo'] as String,
            when: g['para'] as String,
            needs: strings(g['necesitas']),
            steps: strings(g['pasos']),
            avoid: strings(g['ojo']),
            tips: strings(g['trucos']),
            videos: strings(g['videos']),
            words: strings(g['palabras']),
            see: strings(g['ver']),
            sources: [for (final s in (g['fuentes'] as List? ?? const [])) src(s)],
          ),
      ],
    );
  }
}
