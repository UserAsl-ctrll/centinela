import 'package:xml/xml.dart';

import '../../../core/watch.dart';
import '../part.dart';
import 'classify.dart';

typedef FeedEntry = ({String title, String link, DateTime? at, String summary});

/// Lector de RSS 2.0 y Atom, tolerante: etiquetas en minúsculas o no
/// (`pubdate`), fechas RFC 822 con zona numérica o ISO 8601.
abstract final class FeedReader {
  static List<FeedEntry> parse(String body) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } on XmlException {
      return const [];
    }
    String? text(XmlElement e, List<String> names) {
      for (final n in names) {
        final c = e.childElements.where((x) => x.name.local.toLowerCase() == n).firstOrNull;
        if (c != null && c.innerText.trim().isNotEmpty) return c.innerText.trim();
      }
      return null;
    }

    final out = <FeedEntry>[];
    for (final e in doc.descendants.whereType<XmlElement>()) {
      final n = e.name.local.toLowerCase();
      if (n != 'item' && n != 'entry') continue;
      final title = text(e, const ['title']);
      if (title == null) continue;
      var link = text(e, const ['link']) ?? '';
      if (link.isEmpty) {
        final l = e.childElements.where((x) => x.name.local == 'link').firstOrNull;
        link = l?.getAttribute('href') ?? '';
      }
      final date = text(e, const ['pubdate', 'published', 'updated', 'date']);
      out.add((
        title: clean(title),
        link: link.trim(),
        at: date == null ? null : parseDate(date),
        summary: clean(text(e, const ['description', 'summary', 'content']) ?? ''),
      ));
    }
    return out;
  }

  /// Sin etiquetas HTML ni espacios de más, y corto (nunca el artículo).
  static String clean(String s, {int max = 280}) {
    final t = s
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t.length <= max ? t : '${t.substring(0, max - 1)}…';
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// RFC 822 ("Mon, 09 Mar 2026 12:08:42 +0300" o "GMT") o ISO 8601.
  static DateTime? parseDate(String s) {
    final iso = DateTime.tryParse(s.trim());
    if (iso != null) return iso.toUtc();
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?')
        .firstMatch(s);
    if (m == null) return null;
    final month = _months[m.group(2)!.toLowerCase()];
    if (month == null) return null;
    var t = DateTime.utc(
      int.parse(m.group(3)!),
      month,
      int.parse(m.group(1)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6) ?? '0'),
    );
    final z = m.group(7);
    if (z != null && (z.startsWith('+') || z.startsWith('-'))) {
      final sign = z.startsWith('-') ? -1 : 1;
      final off = Duration(hours: int.parse(z.substring(1, 3)), minutes: int.parse(z.substring(3, 5)));
      t = sign > 0 ? t.subtract(off) : t.add(off);
    }
    return t;
  }
}

/// Una fuente RSS/Atom del flanco. Las oficiales (ministerios de defensa)
/// se guardan enteras; las demás (agencias), solo lo que trata del flanco.
class EastFeedCollector implements Collector {
  EastFeedCollector({required this.source, required this.feed, this.speed = Speed.medium, this.keepAll = false});

  final IntelSource source;
  final Uri feed;
  @override
  final Speed speed;

  /// Guardar todo (fuentes del flanco) o solo lo clasificado.
  final bool keepAll;

  @override
  String get id => source.id;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => [source];

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final entries = FeedReader.parse(await c.net.text(feed, accept: 'application/rss+xml, application/atom+xml, */*'));
    final official = source.kind == WatchSourceKind.official;
    return [
      for (final e in entries.take(60))
        if (keepAll || EastClassifier.read(e.title, summary: e.summary, official: official) != null)
          Observation(
            id: stableId('east', e.link.isNotEmpty ? e.link : '${source.id}|${e.title}'),
            sourceId: source.id,
            at: (e.at ?? c.now).isAfter(c.now) ? c.now : (e.at ?? c.now),
            title: e.title,
            summary: e.summary,
            url: e.link.isEmpty ? null : e.link,
            lang: source.lang,
            dimension: Dimension.eastFlank,
            countries: {?source.country},
            tags: {'east', if (official) 'official'},
          ),
    ];
  }
}

/// Comunicados del Ministerio de Defensa de Rumanía: no tiene RSS; se leen
/// los enlaces de su lista (`/cpresa/<id>_<título>`).
class MapnCollector implements Collector {
  MapnCollector(this.source);
  final IntelSource source;

  static final page = Uri.parse('https://english.mapn.ro/cpresa/index.php');
  static final _link = RegExp(r'''href=["'](?:https?://english\.mapn\.ro)?/?cpresa/(\d+)_([^"'#?]+)["']''');

  @override
  String get id => source.id;
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;
  @override
  List<IntelSource> get sources => [source];

  static List<({int n, String title, String url})> links(String html) {
    final seen = <int>{};
    return [
      for (final m in _link.allMatches(html))
        if (seen.add(int.parse(m.group(1)!)))
          (
            n: int.parse(m.group(1)!),
            title: _decode(m.group(2)!.replaceAll('.aspx', '')).replaceAll(RegExp(r'[-_]+'), ' ').trim(),
            url: 'https://english.mapn.ro/cpresa/${m.group(1)}_${m.group(2)}',
          ),
    ]..sort((a, b) => b.n.compareTo(a.n));
  }

  static String _decode(String s) {
    try {
      return Uri.decodeComponent(s);
    } on ArgumentError {
      return s;
    }
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final html = await c.net.text(page, accept: 'text/html');
    return [
      for (final l in links(html).take(25))
        Observation(
          id: stableId('east', l.url),
          sourceId: source.id,
          at: c.now,
          title: l.title,
          url: l.url,
          lang: 'en',
          dimension: Dimension.eastFlank,
          countries: const {'RO'},
          tags: const {'east', 'official'},
        ),
    ];
  }
}
