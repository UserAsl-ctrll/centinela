/// El buscador de Centinela: una sola caja para todo lo que hay en el móvil
/// (plantas, remedios y libros de Saber; avisos y titulares del vigía; la
/// tensión social; los precedentes históricos).
///
/// Funciona en dos capas:
///  1. Por palabras (BM25, como Lucene o Kiwix): siempre, sin modelo y al
///     instante.
///  2. Por significado: si está instalado el modelo de búsqueda (vectores de
///     EmbeddingGemma), encuentra también lo que dice lo mismo con otras
///     palabras ("me arde la garganta" → la ficha de la tos). Las dos listas
///     se funden por puestos (Reciprocal Rank Fusion), sin pesos mágicos.
///
/// Encima, el modelo de inteligencia puede contestar con lo encontrado,
/// citando cada fragmento [E1]… Y [Correlate] cruza lo que vigila Centinela
/// con la biblioteca: si hay calor extremo o protestas, propone qué leer.
library;

import 'dart:math';

import 'ai.dart';
import 'ask.dart';
import 'events.dart';
import 'plants.dart';
import 'precedents.dart';
import 'remedies.dart';
import 'saber/ailments.dart';
import 'saber/guides.dart';
import 'safety.dart';
import 'tension.dart';
import 'warning.dart';

/// De qué parte de Centinela sale un resultado.
enum SearchSection {
  saber('Supervivencia'),
  mundo('Mundo'),
  tension('Tensión social'),
  historia('Historia');

  const SearchSection(this.label);
  final String label;
}

/// Qué tipo de cosa es, para el icono y para saber cómo abrirla.
enum SearchKind {
  plant('Planta'),
  ailment('Dolencia'),
  remedy('Remedio'),
  book('Libro'),
  guide('Guía'),
  manual('Manual'),
  alert('Aviso'),
  headline('Titular'),
  tension('Tensión'),
  post('Aviso en redes'),
  precedent('Precedente');

  const SearchKind(this.label);
  final String label;
}

/// Algo que se puede encontrar.
class SearchDoc {
  const SearchDoc({
    required this.id,
    required this.section,
    required this.kind,
    required this.title,
    required this.text,
    this.url,
    this.ref,
    this.danger = 0,
  });

  /// Único y estable (`plant:Sambucus nigra`, `world:gdacs:EQ:1`).
  final String id;
  final SearchSection section;
  final SearchKind kind;
  final String title;
  final String text;
  final String? url;

  /// Lo que hace falta para abrirlo: nombre científico, id del remedio,
  /// `libro|ruta`…
  final String? ref;

  /// Plantas: 0 nada, 1 tóxica, 2 muy tóxica (se marca en rojo).
  final int danger;

  /// Lo que se convierte en vector: título y el principio del texto.
  String get embedText {
    final t = '$title. $text';
    return t.length <= Search.embedChars ? t : t.substring(0, Search.embedChars);
  }

  /// Huella del texto (FNV-1a): si cambia el texto, cambia el vector.
  String get key {
    var h = 0x811c9dc5;
    for (final c in embedText.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return '${h.toRadixString(16)}:${embedText.length}';
  }
}

class SearchHit {
  const SearchHit(this.doc, this.score, {this.lexical, this.semantic});
  final SearchDoc doc;
  final double score;

  /// Puesto por palabras y por significado (0 = el primero); null si no salió.
  final int? lexical;
  final int? semantic;

  /// Lo encontró el modelo y las palabras no.
  bool get onlyMeaning => semantic != null && lexical == null;
}

abstract final class Search {
  static const embedChars = 600;
  static const maxHits = 30;

  /// Por debajo de esta similitud un resultado por significado no cuenta.
  static const minSimilarity = 0.35;

  static Iterable<String> _tokens(String s) =>
      fold(s).split(RegExp(r'[^a-z0-9ñ]+')).where((w) => w.length > 1).map(Ask.stem);

  /// BM25 sobre título y texto; el título cuenta doble. Primero los que
  /// tienen más palabras de la pregunta.
  static List<SearchHit> lexical(List<SearchDoc> docs, String query, {int limit = maxHits}) {
    final q = {for (final w in Ask.terms(query)) Ask.stem(w)};
    if (docs.isEmpty || q.isEmpty) return const [];
    final bags = [
      for (final d in docs) [..._tokens(d.title), ..._tokens(d.title), ..._tokens(d.text)],
    ];
    final avg = max(1, bags.fold<int>(0, (s, b) => s + b.length) / bags.length);
    final n = bags.length;
    final df = {for (final t in q) t: bags.where((b) => b.contains(t)).length};
    const k1 = 1.2, b = 0.75;
    final scored = <(int, int, double)>[];
    for (var i = 0; i < n; i++) {
      final bag = bags[i];
      var score = 0.0;
      var matched = 0;
      for (final t in q) {
        final tf = bag.where((w) => w == t).length;
        if (tf == 0) continue;
        matched++;
        final idf = log(1 + (n - df[t]! + 0.5) / (df[t]! + 0.5));
        score += idf * tf * (k1 + 1) / (tf + k1 * (1 - b + b * bag.length / avg));
      }
      if (matched > 0) scored.add((i, matched, score));
    }
    scored.sort((x, y) => x.$2 != y.$2 ? y.$2 - x.$2 : y.$3.compareTo(x.$3));
    final best = scored.isEmpty ? 0 : scored.first.$2;
    return [
      for (final (i, (d, m, s)) in scored.where((e) => best < 2 || e.$2 >= (best / 2).ceil()).take(limit).indexed)
        SearchHit(docs[d], s * m, lexical: i),
    ];
  }

  static double cosine(List<double> a, List<double> b) {
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < min(a.length, b.length); i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    return na == 0 || nb == 0 ? 0 : dot / (sqrt(na) * sqrt(nb));
  }

  /// Los más parecidos a [query] entre los que tienen vector.
  static List<({String id, double similarity})> semantic(
    List<double> query,
    Map<String, List<double>> vectors, {
    int limit = maxHits,
  }) {
    final out = [
      for (final e in vectors.entries)
        if (cosine(query, e.value) case final s when s >= minSimilarity) (id: e.key, similarity: s),
    ]..sort((a, b) => b.similarity.compareTo(a.similarity));
    return out.take(limit).toList();
  }

  /// Funde los puestos por palabras y por significado (RRF, k = 60).
  static List<SearchHit> fuse(
    List<SearchDoc> docs,
    List<SearchHit> lexical,
    List<String> semanticIds, {
    int limit = maxHits,
  }) {
    const k = 60.0;
    final byId = {for (final d in docs) d.id: d};
    final lex = {for (final h in lexical) h.doc.id: h.lexical ?? 0};
    final sem = <String, int>{
      for (final (i, id) in semanticIds.indexed)
        if (byId.containsKey(id)) id: i,
    };
    final ids = {...lex.keys, ...sem.keys};
    final out = [
      for (final id in ids)
        SearchHit(
          byId[id] ?? lexical.firstWhere((h) => h.doc.id == id).doc,
          (lex[id] == null ? 0 : 1 / (k + lex[id]!)) + (sem[id] == null ? 0 : 1 / (k + sem[id]!)),
          lexical: lex[id],
          semantic: sem[id],
        ),
    ]..sort((a, b) => b.score.compareTo(a.score));
    return out.take(limit).toList();
  }

  // ── De dónde salen los documentos ─────────────────────────────────────

  /// Las plantas. De las de la lista negra no se indexan los usos
  /// medicinales (igual que en "Pregunta a la biblioteca").
  static List<SearchDoc> plants(PlantBook book, {Safety? safety}) => [
    for (final p in book.plants)
      SearchDoc(
        id: 'plant:${p.scientific}',
        section: SearchSection.saber,
        kind: SearchKind.plant,
        title: p.name,
        ref: p.scientific,
        danger: p.danger,
        text: [
          p.scientific,
          ...p.names.skip(1),
          ...p.otherNames,
          ?p.warning,
          ?p.description,
          ?p.general,
          ?p.habitat,
          for (final part in [
            ...p.food,
            ...p.poison,
            if (!(safety?.bannedFor(p.scientific)?.hideUses ?? false)) ...p.medicine,
            ...p.uses,
          ])
            '${part.title}: ${part.text}',
          ...p.confusions,
        ].join(' · '),
      ),
  ];

  static List<SearchDoc> guides(GuideBook b) => [
    for (final g in b.guides)
      SearchDoc(
        id: 'guide:${g.id}',
        section: SearchSection.saber,
        kind: SearchKind.guide,
        title: g.title,
        ref: g.id,
        text: [...g.words, g.text].join(' · '),
      ),
  ];

  static List<SearchDoc> ailments(AilmentBook b) => [
    for (final a in b.ailments)
      SearchDoc(
        id: 'ailment:${a.id}',
        section: SearchSection.saber,
        kind: SearchKind.ailment,
        title: a.name,
        ref: a.id,
        text: [...a.words, a.text].join(' · '),
      ),
  ];

  static List<SearchDoc> remedies(Remedies r) => [
    for (final m in r.remedies)
      SearchDoc(
        id: 'remedy:${m.id}',
        section: SearchSection.saber,
        kind: SearchKind.remedy,
        title: '${m.name}: ${m.problem}',
        ref: m.id,
        text: [...m.problems, ...m.names, m.how, m.notEnough].join(' · '),
      ),
  ];

  static List<SearchDoc> world(WorldSnapshot w) => [
    for (final i in w.items)
      SearchDoc(
        id: 'world:${i.id}',
        section: SearchSection.mundo,
        kind: SearchKind.alert,
        title: i.title,
        text: [i.detail, ?i.place].join(' · '),
        url: i.url,
        ref: i.id,
      ),
    for (final h in w.headlines)
      SearchDoc(
        id: 'news:${h.url}',
        section: SearchSection.mundo,
        kind: SearchKind.headline,
        title: h.title,
        text: [?h.domain, ?h.country].join(' · '),
        url: h.url,
      ),
  ];

  static List<SearchDoc> tension(TensionReport t) => [
    SearchDoc(
      id: 'tension:${t.country}',
      section: SearchSection.tension,
      kind: SearchKind.tension,
      title: 'Tensión social en ${t.countryName}: ${t.stage.label}',
      text: [t.headline, for (final f in t.factors) '${f.label}: ${f.detail}'].join(' · '),
    ),
    for (final p in t.posts)
      SearchDoc(
        id: 'post:${p.url}',
        section: SearchSection.tension,
        kind: SearchKind.post,
        title: p.source,
        text: p.text,
        url: p.url,
      ),
    for (final p in t.precedents)
      SearchDoc(
        id: 'tprec:${p.url}',
        section: SearchSection.historia,
        kind: SearchKind.precedent,
        title: '${p.when} · ${p.title}',
        text: [p.trigger, p.happened, p.lesson, ...p.keywords].join(' · '),
        url: p.url,
      ),
  ];

  /// Señales previas a una guerra: un documento por país con convergencia.
  static List<SearchDoc> warnings(WarningBoard b) => [
    for (final c in b.countries.where((c) => c.dims.length >= 2))
      SearchDoc(
        id: 'warn:${c.code}',
        section: SearchSection.mundo,
        kind: SearchKind.alert,
        title: 'Señales previas a una guerra en ${c.name}: ${c.level.label}',
        text: [
          '${c.dims.length} de 10 dimensiones',
          for (final i in c.indicators) '${i.dim.label}: ${i.label}${i.detail == null ? '' : ' (${i.detail})'}',
          if (c.views case final v?) 'VIEWS ${(v.probability * 100).round()} % de conflicto armado el próximo mes',
        ].join(' · '),
        url: c.indicators.map((i) => i.url).nonNulls.firstOrNull,
      ),
  ];

  /// Lo que la historia enseña de cada señal (Yom Kipur, Kabul…).
  static List<SearchDoc> history() => [
    for (final e in Precedents.byKind.entries)
      for (final p in e.value)
        SearchDoc(
          id: 'prec:${p.url}',
          section: SearchSection.historia,
          kind: SearchKind.precedent,
          title: '${p.year} · ${p.title}',
          text: '${e.key.label}. ${p.text}',
          url: p.url,
        ),
  ];

  /// Un párrafo de un libro ZIM que salió en la búsqueda por palabras.
  static SearchDoc passage(AskPassage p) => SearchDoc(
    id: 'book:${p.book}|${p.path}|${p.text.hashCode}',
    section: SearchSection.saber,
    kind: SearchKind.book,
    title: '${p.source} · ${p.title}',
    text: p.text,
    ref: p.book == null ? null : '${p.book}|${p.path}',
  );

  /// Quita repetidos (el mismo titular en dos vueltas).
  static List<SearchDoc> unique(Iterable<SearchDoc> docs) {
    final seen = <String>{};
    return [
      for (final d in docs)
        if (seen.add(d.id)) d,
    ];
  }
}

/// Un tema que Centinela está vigilando ahora y qué buscar sobre él.
class SearchTopic {
  const SearchTopic({required this.label, required this.why, required this.query});
  final String label;

  /// Por qué sale: el aviso o la medida que lo provoca.
  final String why;
  final String query;
}

/// Cruza lo que vigila Centinela con la biblioteca: de cada riesgo activo,
/// qué conviene leer. Solo riesgos que te tocan (cerca, tu país o nivel
/// alto), para no llenar la pantalla.
abstract final class Correlate {
  static const maxTopics = 4;

  /// Qué leer para cada tipo de suceso.
  static const queries = <WorldHazard, ({String label, String query})>{
    WorldHazard.earthquake: (label: 'Terremoto', query: 'terremoto refugio escombros heridas agua potable'),
    WorldHazard.tsunami: (label: 'Tsunami', query: 'tsunami evacuar altura agua'),
    WorldHazard.cyclone: (label: 'Ciclón', query: 'huracán viento refugio agua'),
    WorldHazard.flood: (label: 'Inundación', query: 'inundación agua potable desinfectar'),
    WorldHazard.volcano: (label: 'Volcán', query: 'ceniza volcán respirar mascarilla'),
    WorldHazard.wildfire: (label: 'Incendio', query: 'incendio humo quemadura'),
    WorldHazard.drought: (label: 'Sequía', query: 'agua potable purificar sequía'),
    WorldHazard.storm: (label: 'Tormenta', query: 'tormenta rayo refugio'),
    WorldHazard.space: (label: 'Tormenta solar', query: 'apagón radio comunicación'),
    WorldHazard.unrest: (label: 'Disturbios', query: 'manifestación gas lacrimógeno ojos herida'),
    WorldHazard.heat: (label: 'Calor', query: 'golpe de calor deshidratación'),
    WorldHazard.cold: (label: 'Frío', query: 'hipotermia frío congelación'),
    WorldHazard.snow: (label: 'Nieve', query: 'hipotermia nieve frío'),
    WorldHazard.wind: (label: 'Viento', query: 'viento refugio heridas'),
  };

  static List<SearchTopic> topics({WorldSnapshot? world, TensionReport? tension}) {
    final out = <SearchTopic>[];
    final seen = <WorldHazard>{};
    void add(WorldHazard h, String why) {
      final q = queries[h];
      if (q == null || !seen.add(h) || out.length >= maxTopics) return;
      out.add(SearchTopic(label: q.label, why: why, query: q.query));
    }

    if (tension != null && tension.level >= 2) {
      add(WorldHazard.unrest, 'Tensión social en ${tension.countryName}: ${tension.stage.label.toLowerCase()}');
    }
    final items = [...?world?.items]
      ..sort((a, b) {
        int rank(WorldItem i) => (i.affectsYou ? 4 : 0) + (i.isNear ? 2 : 0) + i.level.index;
        return rank(b) - rank(a);
      });
    final home = world?.home?.code;
    for (final i in items) {
      final mine = i.affectsYou || i.isNear || (home != null && i.country == home);
      if (!mine && i.level.index < WorldLevel.high.index) continue;
      add(i.hazard, i.title);
    }
    // Gripe y virus respiratorios (ECDC/ERVISS): no son un "suceso" con tipo.
    for (final i in items) {
      if (out.length >= maxTopics) break;
      final t = fold('${i.title} ${i.detail}');
      if (RegExp(r'gripe|influenza|respirator|covid|vrs|virus').hasMatch(t) &&
          (home == null || i.country == null || i.country == home)) {
        out.add(SearchTopic(label: 'Virus respiratorios', why: i.title, query: 'fiebre tos gripe deshidratación'));
        break;
      }
    }
    return out;
  }
}

// ── Lo que se pide al módulo de IA y lo que contesta ─────────────────────

/// Ordena [docs] por parecido con [query] usando el modelo de búsqueda.
class AiSearchRequest extends AppEvent {
  const AiSearchRequest({required super.source, required super.at, required this.query, required this.docs});
  final String query;
  final List<SearchDoc> docs;
}

class AiSearchResult extends AppEvent {
  const AiSearchResult({required super.source, required super.at, required this.query, this.ids = const [], this.failed});
  final String query;

  /// Ids de los documentos, del más parecido al menos (solo los que ya
  /// tienen vector: lo demás lo cubre la búsqueda por palabras).
  final List<String> ids;
  final String? failed;

  @override
  bool get keepHistory => false;
}

/// Lo que la app sabe y no cambia con cada vuelta (plantas, remedios): se
/// publica al arrancar para que la IA prepare la biblioteca por detrás, sin
/// que nadie tenga que abrir el buscador.
class SearchCorpus extends AppEvent {
  const SearchCorpus({required super.source, required super.at, required this.name, required this.docs});
  final String name;
  final List<SearchDoc> docs;

  @override
  bool get keepHistory => false;
}

/// Cómo va la biblioteca por significado.
class SearchIndexState extends AppEvent {
  const SearchIndexState({
    required super.source,
    required super.at,
    required this.modelId,
    required this.indexed,
    required this.total,
    this.building = false,
    this.paused,
    this.msPerDoc,
    this.backend,
  });
  final String? modelId;
  final int indexed;
  final int total;
  final bool building;

  /// Por qué espera (modo ahorro), si espera.
  final String? paused;

  /// Lo que tarda cada ficha en este móvil, medido.
  final int? msPerDoc;

  /// Dónde corre: cpu, gpu o npu.
  final String? backend;

  bool get ready => modelId != null && total > 0 && indexed >= total;

  @override
  bool get keepHistory => false;
}

/// Se va a necesitar el modelo de [task] enseguida (se abrió el buscador):
/// que se cargue ya, para que la primera búsqueda no espere.
class AiWarmUp extends AppEvent {
  const AiWarmUp({required super.source, required super.at, required this.task});
  final AiTask task;
}

/// Contesta a [query] con estos fragmentos (los mejores de la búsqueda).
class AiAnswerRequest extends AppEvent {
  const AiAnswerRequest({
    required super.source,
    required super.at,
    required this.query,
    required this.docs,
    this.strict = false,
    this.before,
  });
  final String query;
  final List<SearchDoc> docs;

  /// Conversación de Supervivencia: menos fragmentos y más largos, y pasos en
  /// orden. Quien lo pide comprueba luego frase a frase.
  final bool strict;

  /// La pregunta anterior, si esta sigue el hilo.
  final String? before;
}

class AiAnswer extends AppEvent {
  const AiAnswer({
    required super.source,
    required super.at,
    required this.query,
    this.text = '',
    this.docs = const [],
    this.unverified = const [],
    this.working = false,
    this.queued = false,
    this.failed,
  });
  final String query;
  final String text;

  /// Esperando turno (la IA termina otra cosa).
  final bool queued;

  /// Los fragmentos que vio, en orden: [E1] es el primero.
  final List<SearchDoc> docs;
  final List<String> unverified;

  /// Aún escribiendo ([text] crece).
  final bool working;
  final String? failed;

  @override
  bool get keepHistory => false;
}
