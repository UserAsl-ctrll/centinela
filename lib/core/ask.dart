/// Preguntar a la biblioteca: responde con lo que hay en el móvil (plantas de
/// Saber y libros ZIM descargados), sin conexión y sin inventar nada.
///
/// Es un buscador de respuestas, no un modelo de lenguaje: trocea los textos
/// en párrafos, los puntúa con BM25 (el método clásico de los buscadores,
/// el mismo de Lucene y Kiwix con índice) y devuelve los mejores párrafos tal
/// cual, cada uno con su libro y su artículo para comprobarlo. Si la biblioteca
/// no dice nada, lo dice.
///
/// Antes de nada pasa la pregunta por la seguridad de Saber ([Safety]): si
/// suena a urgencia (no respira, sangra mucho, se ha comido una seta…) la
/// respuesta empieza por la tarjeta de primeros auxilios y a quién llamar,
/// porque ningún libro sustituye a eso; y las plantas de la lista negra
/// (cólquico, dedalera…) llevan su aviso fijo y no enseñan usos medicinales.
library;

import 'dart:convert';
import 'dart:math';

import 'plants.dart';
import 'remedies.dart';
import 'safety.dart';
import 'zim.dart';

/// Un trozo de texto que puede responder, con su procedencia.
class AskPassage {
  const AskPassage({
    required this.text,
    required this.title,
    required this.source,
    this.book,
    this.path,
    this.scientific,
  });

  final String text;

  /// Artículo o planta.
  final String title;

  /// Nombre del libro ("Manual de supervivencia…", "Fichas de plantas").
  final String source;

  /// Para abrir el artículo en el lector (null en las plantas).
  final String? book;
  final String? path;

  /// Nombre científico, en las plantas.
  final String? scientific;
}

class AskHit {
  const AskHit(this.passage, this.score, this.matched);
  final AskPassage passage;
  final double score;

  /// Palabras de la pregunta que aparecen en el párrafo.
  final int matched;
}

class AskAnswer {
  const AskAnswer({
    required this.question,
    required this.terms,
    required this.hits,
    this.safety = SafetyCheck.none,
    this.remedies = const [],
    this.remediesNote,
    this.warnings = const [],
  });

  final String question;

  /// Palabras con las que se ha buscado (sin "cómo", "de", "la"…).
  final List<String> terms;
  final List<AskHit> hits;

  /// Urgencias, lista negra, confusiones y grupos de riesgo: va antes que los párrafos.
  final SafetyCheck safety;

  /// Suena a emergencia: lo primero, llamar.
  bool get urgent => safety.urgent;

  /// Fichas de remedios con evidencia (después de la seguridad, antes de los párrafos).
  final List<Remedy> remedies;

  /// "Se ocultan 2 fichas que no son para niños pequeños…"; null si no se oculta ninguna.
  final String? remediesNote;

  /// Plantas tóxicas que salen en la respuesta, con la frase de su ficha.
  final List<String> warnings;

  bool get empty => hits.isEmpty && remedies.isEmpty;
}

/// Un libro donde buscar. [ZimAskBook] es el de verdad; los tests usan otros.
abstract interface class AskBook {
  String get id;
  String get title;

  /// Rutas de los artículos que pueden tratar de estas palabras.
  Future<List<String>> candidates(List<String> words, int limit);

  /// Título y texto de un artículo (null si no existe o no es texto).
  Future<({String title, String text})?> article(String path);
}

/// Un libro ZIM. Con pocos artículos (un manual) se lee entero; con muchos
/// (una enciclopedia) solo los que tienen las palabras en el título.
class ZimAskBook implements AskBook {
  ZimAskBook({required this.id, required this.title, required this.zim, required this.index});

  @override
  final String id;
  @override
  final String title;
  final ZimArchive zim;
  final ZimTitleIndex index;

  /// Hasta aquí se lee el libro entero.
  static const smallBook = 150;

  @override
  Future<List<String>> candidates(List<String> words, int limit) async {
    final articles = [
      for (var i = 0; i < index.length; i++)
        if (!index.redirects[i]) i,
    ];
    if (articles.length <= smallBook) return [for (final i in articles) index.paths[i]];
    // Cuenta en cuántas búsquedas por palabra sale cada artículo.
    final votes = <String, int>{};
    for (final w in words) {
      for (final r in index.search(w, limit: limit)) {
        votes[r.path] = (votes[r.path] ?? 0) + 1;
      }
    }
    final ranked = votes.keys.toList()..sort((a, b) => votes[b]! - votes[a]!);
    return ranked.take(limit).toList();
  }

  @override
  Future<({String title, String text})?> article(String path) async {
    final e = await zim.find(zim.newNamespaceScheme ? 'C' : 'A', path);
    if (e == null) return null;
    final r = await zim.resolve(e);
    if (!(r.mime?.startsWith('text/html') ?? false)) return null;
    return (title: r.title, text: utf8.decode(await zim.content(r), allowMalformed: true));
  }
}

abstract final class Ask {
  /// Párrafos que se devuelven como mucho, y de un mismo artículo.
  static const maxHits = 5;
  static const maxPerArticle = 2;

  /// Artículos que se leen por libro en cada pregunta.
  static const articlesPerBook = 8;

  /// Un párrafo más largo se corta (para leerlo de un vistazo).
  static const maxPassageChars = 700;

  static const _stop = {
    'a', 'al', 'algo', 'alguien', 'algun', 'alguna', 'ante', 'aqui', 'asi', 'bien', 'cada', 'como', 'con',
    'contra', 'cual', 'cuales', 'cuando', 'cuanto', 'de', 'debo', 'del', 'desde', 'donde', 'el', 'ella',
    'ellos', 'en', 'entre', 'era', 'es', 'esa', 'ese', 'eso', 'esta', 'estan', 'estar', 'este', 'esto',
    'estoy', 'fue', 'ha', 'hace', 'hacer', 'hago', 'hay', 'la', 'las', 'le', 'les', 'lo', 'los', 'mas',
    'me', 'mejor', 'mi', 'mis', 'mucho', 'muy', 'nada', 'ni', 'no', 'nos', 'o', 'otra', 'otro', 'para',
    'pero', 'poco', 'por', 'porque', 'puede', 'pueden', 'puedo', 'que', 'quiero', 'se', 'sea', 'ser', 'si',
    'sin', 'sobre', 'son', 'su', 'sus', 'tambien', 'tan', 'te', 'tengo', 'tiene', 'todo', 'tu', 'un', 'una',
    'unas', 'uno', 'unos', 'y', 'ya', 'yo', 'saber', 'sirve', 'usar', 'hacerlo', 'necesito', 'tener',
    'cosa', 'cosas', 'manera', 'forma', 'mediante', 'segun', 'tras', 'durante', 'the', 'of', 'and', 'to',
    'is', 'in', 'how', 'what', 'do', 'i',
  };

  /// Palabras de la pregunta que sirven para buscar: sin tildes, sin las
  /// vacías y sin repetir.
  static List<String> terms(String question) {
    final out = <String>[];
    for (final w in _words(question)) {
      if (w.length < 3 || _stop.contains(w) || out.contains(w)) continue;
      out.add(w);
    }
    return out;
  }

  static Iterable<String> _words(String s) =>
      fold(s).split(RegExp(r'[^a-z0-9ñ]+')).where((w) => w.isNotEmpty);

  /// Raíz muy simple: "hongos" y "hongo", "raíces" y "raíz" cuentan igual.
  static String stem(String w) {
    if (w.length > 5 && w.endsWith('ces')) return '${w.substring(0, w.length - 3)}z';
    if (w.length > 5 && w.endsWith('es')) return w.substring(0, w.length - 2);
    if (w.length > 4 && w.endsWith('s')) return w.substring(0, w.length - 1);
    return w;
  }

  /// HTML a párrafos de texto: fuera scripts, estilos y etiquetas; los
  /// bloques (p, li, títulos, filas…) separan párrafos.
  static List<String> paragraphs(String html) {
    var s = html
        .replaceAll(RegExp(r'<(script|style|head|nav|footer)\b[\s\S]*?</\1>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
        .replaceAll(
          RegExp(r'</?(p|li|ul|ol|h[1-6]|tr|table|div|section|article|blockquote|dd|dt|br)\b[^>]*>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]*>'), ' ');
    s = _entities(s);
    return [
      for (final p in s.split('\n'))
        if (p.replaceAll(RegExp(r'\s+'), ' ').trim() case final t when t.length >= 40) t,
    ];
  }

  static String _entities(String s) => s
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
        final code = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
        return code == null || code > 0x10FFFF ? ' ' : String.fromCharCode(code);
      })
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');

  /// Pasajes de las plantas que salen al buscar estas palabras. De las plantas
  /// de la lista negra no salen sus usos medicinales tradicionales.
  static List<AskPassage> plantPassages(PlantBook plants, List<String> words, {int perWord = 4, Safety? safety}) {
    final found = <Plant>{};
    for (final w in words) {
      found.addAll(plants.search(w).take(perWord));
    }
    const source = 'Fichas de plantas';
    return [
      for (final p in found) ...[
        for (final t in [p.general, p.description, p.habitat, p.warning].whereType<String>())
          AskPassage(text: t, title: p.name, source: source, scientific: p.scientific),
        for (final part in [
          ...p.food,
          ...p.poison,
          if (!(safety?.bannedFor(p.scientific)?.hideUses ?? false)) ...p.medicine,
          ...p.uses,
        ])
          AskPassage(text: '${part.title}: ${part.text}', title: p.name, source: source, scientific: p.scientific),
        for (final c in p.confusions) AskPassage(text: c, title: p.name, source: source, scientific: p.scientific),
      ],
    ];
  }

  /// Puntúa los pasajes con BM25 (el título del artículo cuenta como parte
  /// del texto) y se queda con los mejores, como mucho [maxPerArticle] por
  /// artículo. Primero los que tienen más palabras de la pregunta.
  static List<AskHit> rank(List<AskPassage> passages, List<String> words, {int limit = maxHits}) {
    if (passages.isEmpty || words.isEmpty) return const [];
    final q = {for (final w in words) stem(w)};
    final docs = [
      for (final p in passages) [for (final w in _words('${p.title} ${p.text}')) stem(w)],
    ];
    final avg = docs.fold<int>(0, (s, d) => s + d.length) / docs.length;
    final df = {for (final t in q) t: docs.where((d) => d.contains(t)).length};
    const k1 = 1.2, b = 0.75;
    final n = docs.length;
    final hits = <AskHit>[];
    for (var i = 0; i < n; i++) {
      final d = docs[i];
      var score = 0.0;
      var matched = 0;
      for (final t in q) {
        final tf = d.where((w) => w == t).length;
        if (tf == 0) continue;
        matched++;
        final idf = log(1 + (n - df[t]! + 0.5) / (df[t]! + 0.5));
        score += idf * tf * (k1 + 1) / (tf + k1 * (1 - b + b * d.length / avg));
      }
      if (matched > 0) hits.add(AskHit(passages[i], score, matched));
    }
    hits.sort((x, y) => x.matched != y.matched ? y.matched - x.matched : y.score.compareTo(x.score));
    // Si hay párrafos con casi todas las palabras, los que tienen una sola sobran.
    final best = hits.isEmpty ? 0 : hits.first.matched;
    final out = <AskHit>[];
    final perArticle = <String, int>{};
    for (final h in hits) {
      if (best >= 2 && h.matched < (best / 2).ceil()) break;
      final key = '${h.passage.source}/${h.passage.title}';
      if ((perArticle[key] ?? 0) >= maxPerArticle) continue;
      perArticle[key] = (perArticle[key] ?? 0) + 1;
      out.add(AskHit(_clip(h.passage), h.score, h.matched));
      if (out.length >= limit) break;
    }
    return out;
  }

  static AskPassage _clip(AskPassage p) {
    if (p.text.length <= maxPassageChars) return p;
    final cut = p.text.lastIndexOf(' ', maxPassageChars);
    return AskPassage(
      text: '${p.text.substring(0, cut < 200 ? maxPassageChars : cut)}…',
      title: p.title,
      source: p.source,
      book: p.book,
      path: p.path,
      scientific: p.scientific,
    );
  }

  /// Responde con lo que hay: plantas y libros, debajo de lo que diga la
  /// seguridad ([safety]). Un libro que falla se salta.
  static Future<AskAnswer> answer(
    String question, {
    PlantBook? plants,
    List<AskBook> books = const [],
    Safety? safety,
    Remedies? remedies,
  }) async {
    final words = terms(question);
    final found = remedies?.findFor(question);
    final fichas = found?.shown ?? const <Remedy>[];
    final note = found?.note;
    if (words.isEmpty) {
      final check = safety?.check(question) ?? SafetyCheck.none;
      return AskAnswer(
        question: question,
        terms: words,
        hits: const [],
        safety: check,
        remedies: fichas,
        remediesNote: note,
      );
    }

    final passages = <AskPassage>[if (plants != null) ...plantPassages(plants, words, safety: safety)];
    for (final book in books) {
      try {
        for (final path in await book.candidates(words, articlesPerBook)) {
          final a = await book.article(path);
          if (a == null) continue;
          for (final t in paragraphs(a.text)) {
            passages.add(AskPassage(text: t, title: a.title, source: book.title, book: book.id, path: path));
          }
        }
      } catch (_) {
        // Un libro dañado no deja sin respuesta.
      }
    }
    final hits = rank(passages, words);

    final shown = {for (final h in hits) ?h.passage.scientific};
    final check = safety?.check(question, scientific: shown) ?? SafetyCheck.none;

    // Tóxicas que salen en la respuesta; las de la lista negra ya llevan su aviso fijo.
    final warnings = <String>[];
    if (plants != null) {
      for (final p in plants.plants) {
        if (p.danger > 0 && shown.contains(p.scientific) && safety?.bannedFor(p.scientific) == null) {
          warnings.add('${p.name}: ${p.warning ?? 'la ficha la da por tóxica.'}');
        }
      }
    }
    return AskAnswer(
      question: question,
      terms: words,
      hits: hits,
      safety: check,
      remedies: fichas,
      remediesNote: note,
      warnings: warnings,
    );
  }
}
