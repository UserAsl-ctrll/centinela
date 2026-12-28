/// La documentación de Supervivencia, junta y con un solo buscador: guías,
/// manuales y fichas de plantas. Es lo único que lee la IA para contestar.
library;

import 'dart:math';

import '../plants.dart';
import '../safety.dart';
import 'ailments.dart';
import 'guides.dart';
import 'manuals.dart';
import 'words.dart';

enum DocKind { guide, ailment, manual, plant }

/// Un trozo de la documentación, con lo que hace falta para abrirlo.
class Doc {
  const Doc({
    required this.kind,
    required this.title,
    required this.text,
    required this.source,
    this.guide,
    this.ailment,
    this.manual,
    this.passage,
    this.plant,
    this.extra = '',
  });
  final DocKind kind;
  final String title, text, source;

  /// Palabras que ayudan a encontrarlo y no se enseñan.
  final String extra;
  final Guide? guide;
  final Ailment? ailment;

  /// Escrito por Centinela para una pregunta: una guía o una dolencia.
  bool get written => kind == DocKind.guide || kind == DocKind.ailment;

  /// De salud: lo único que sale en una urgencia.
  bool get health => ailment != null || DocsIndex.healthTopics.contains(guide?.topic);
  final Manual? manual;
  final int? passage;
  final Plant? plant;

  String get id => switch (kind) {
    DocKind.guide => 'guide:${guide!.id}',
    DocKind.ailment => 'ailment:${ailment!.id}',
    DocKind.manual => 'manual:${manual!.id}:$passage',
    DocKind.plant => 'plant:${plant!.scientific}:${text.hashCode}',
  };
}

class DocHit {
  const DocHit(this.doc, this.score, this.coverage);
  final Doc doc;
  final double score;

  /// Cuánto de la pregunta sale en el documento (0 a 1, contando más las
  /// palabras raras).
  final double coverage;
}

class DocsIndex {
  DocsIndex._(this.docs, this._post, this._len, this._avg, this._titles);

  final List<Doc> docs;

  /// Por raíz: pares documento, veces.
  final Map<String, List<int>> _post;
  final List<int> _len;
  final double _avg;

  /// Raíces del título y de las palabras de cada guía.
  final Map<int, Set<String>> _titles;

  /// Por debajo de esto la documentación no habla de lo preguntado. Una guía
  /// está escrita para una pregunta: con menos basta. Un pasaje suelto tiene
  /// que nombrar casi todo.
  static const guideCoverage = 0.42, passageCoverage = 0.68;

  /// Si se pregunta por un dolor, solo guías de salud que lleven en el título
  /// o en sus palabras lo que duele.
  static const healthTopics = {'salud', 'frio', 'higiene'};

  /// Lo que suma que lo preguntado salga en el título de una guía.
  static const titleBonus = 0.12;

  static DocsIndex build({
    GuideBook? guides,
    AilmentBook? ailments,
    List<Manual> manuals = const [],
    PlantBook? plants,
    Safety? safety,
  }) {
    final docs = <Doc>[
      for (final g in guides?.guides ?? const <Guide>[])
        Doc(kind: DocKind.guide, title: g.title, text: g.text, extra: g.words.join(' '), source: 'Guía de Centinela', guide: g),
      for (final a in ailments?.ailments ?? const <Ailment>[])
        Doc(
          kind: DocKind.ailment,
          title: a.name,
          text: a.text,
          extra: '${a.words.join(' ')} plantas hierbas remedio curar',
          source: 'Curar con plantas',
          ailment: a,
        ),
      for (final m in manuals)
        for (final (i, p) in m.passages.indexed)
          if (p.usable)
            Doc(kind: DocKind.manual, title: p.heading, text: p.text, source: '${m.ref}, pág. ${p.page}', manual: m, passage: i),
      for (final p in plants?.plants ?? const <Plant>[])
        for (final t in [
          p.general,
          p.description,
          p.habitat,
          for (final x in p.poison) '${x.title}: ${x.text}',
          ...p.confusions,
          if (!(safety?.bannedFor(p.scientific)?.hideUses ?? false))
            for (final x in p.uses) '${x.title}: ${x.text}',
        ].whereType<String>())
          Doc(kind: DocKind.plant, title: p.name, text: t, extra: p.scientific, source: 'Ficha de ${p.name}', plant: p),
    ];
    final post = <String, List<int>>{};
    final len = List<int>.filled(docs.length, 0);
    final titles = <int, Set<String>>{};
    for (final (i, d) in docs.indexed) {
      final tf = <String, int>{};
      void add(String text, int w) {
        for (final s in Words.stems(text)) {
          tf[s] = (tf[s] ?? 0) + w;
          len[i] += w;
        }
      }

      titles[i] = {...Words.stems(d.title), ...Words.stems(d.extra)};
      add(d.title, 3);
      if (d.extra.isNotEmpty) add(d.extra, 3);
      add(d.text, 1);
      tf.forEach((s, n) => (post[s] ??= [])..add(i)..add(n));
    }
    final avg = docs.isEmpty ? 1.0 : max(1, len.fold<int>(0, (a, b) => a + b) / docs.length).toDouble();
    return DocsIndex._(docs, post, len, avg, titles);
  }

  double _idf(String s) {
    final df = (_post[s]?.length ?? 0) / 2;
    return log(1 + (docs.length - df + 0.5) / (df + 0.5));
  }

  /// Lo que más responde a [question]. [before]: la pregunta anterior; se usa
  /// si esta es corta y sigue el hilo («¿y si llueve?»).
  List<DocHit> search(String question, {String? before, int limit = 12}) {
    var q = Words.query(question);
    if (before != null && _follows(question, q.length)) {
      final have = {for (final t in q) t.stem};
      q = [...q, for (final t in Words.query(before)) if (!have.contains(t.stem)) t];
    }
    if (q.isEmpty || docs.isEmpty) return const [];
    const k1 = 1.2, b = 0.75;
    final score = <int, double>{};
    final covered = <int, double>{};
    final titled = <int>{};
    final named = <int>{}, namedInTitle = <int>{};
    final symptom = q.any((t) => Words.isSymptom(t.stem)) && q.any((t) => !Words.isSymptom(t.stem));
    var total = 0.0;
    for (final t in q) {
      // Una palabra que no sale nunca pesaría muchísimo: si tiene sinónimos
      // que sí salen, pesa como ellos.
      final idf = _post[t.stem] == null && t.also.isNotEmpty ? min(_idf(t.stem), 7.0) : _idf(t.stem);
      // Que duela pesa la mitad que lo que duele.
      final weight = symptom && Words.isSymptom(t.stem) ? idf / 2 : idf;
      total += weight;
      final best = <int, double>{};
      void take(String s, double w) {
        final p = _post[s];
        if (p == null) return;
        for (var i = 0; i < p.length; i += 2) {
          final d = p[i], tf = p[i + 1];
          final v = w * tf * (k1 + 1) / (tf + k1 * (1 - b + b * _len[d] / _avg));
          if (v > (best[d] ?? 0)) best[d] = v;
        }
      }

      take(t.stem, 1);
      for (final s in t.also) {
        take(s, 0.6);
      }
      best.forEach((d, v) {
        score[d] = (score[d] ?? 0) + idf * v;
        covered[d] = (covered[d] ?? 0) + weight;
        if (docs[d].written && (_titles[d]!.contains(t.stem) || t.also.any(_titles[d]!.contains))) titled.add(d);
        if (symptom && !Words.isSymptom(t.stem)) {
          named.add(d);
          if (_titles[d]!.contains(t.stem)) namedInTitle.add(d);
        }
      });
    }
    final hits = <DocHit>[];
    score.forEach((d, s) {
      final guide = docs[d].written;
      final c = min(1, covered[d]! / total + (titled.contains(d) ? titleBonus : 0)).toDouble();
      if (c < (guide ? guideCoverage : passageCoverage)) return;
      if (symptom) {
        // De las plantas para un dolor se encargan las fichas de remedios.
        if (!named.contains(d) || docs[d].kind == DocKind.plant) return;
        if (guide && !(namedInTitle.contains(d) && docs[d].health)) return;
      }
      // Con una sola palabra, que el pasaje trate de ella y no solo la nombre.
      if (!guide && q.length == 1 && !_about(d, {q.first.stem, ...q.first.also})) return;
      final boost = switch (docs[d].kind) {
        DocKind.guide => 1.7,
        DocKind.ailment => 1.75,
        DocKind.manual => 1.0,
        DocKind.plant => 0.8,
      };
      hits.add(DocHit(docs[d], s * boost * c, c));
    });
    hits.sort((x, y) => y.score.compareTo(x.score));
    // Un manual no acapara la respuesta: como mucho tres pasajes suyos.
    final per = <String, int>{};
    return [
      for (final h in hits)
        if ((per[_group(h.doc)] = (per[_group(h.doc)] ?? 0) + 1) <= 3) h,
    ].take(limit).toList();
  }

  bool _about(int d, Set<String> stems) {
    if (stems.any(_titles[d]!.contains)) return true;
    for (final s in stems) {
      final p = _post[s];
      if (p == null) continue;
      for (var i = 0; i < p.length; i += 2) {
        if (p[i] == d && p[i + 1] >= 2) return true;
        if (p[i] > d) break;
      }
    }
    return false;
  }

  static String _group(Doc d) => switch (d.kind) {
    DocKind.guide || DocKind.ailment => d.id,
    DocKind.manual => 'm:${d.manual!.id}',
    DocKind.plant => 'p:${d.plant!.scientific}',
  };

  static final _thread = RegExp(r'^\s*¿?\s*(y|pero|entonces|vale|ok)\b', caseSensitive: false);
  static bool _follows(String q, int terms) => terms <= 1 || (terms <= 3 && _thread.hasMatch(q));
}
