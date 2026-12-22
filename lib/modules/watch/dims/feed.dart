import 'package:xml/xml.dart';

/// Una entrada de RSS o Atom.
class FeedEntry {
  const FeedEntry({required this.title, required this.link, this.summary = '', this.at, this.guid});
  final String title;
  final String link;
  final String summary;
  final DateTime? at;
  final String? guid;
}

/// Lee RSS 2.0 y Atom sin depender de un formato exacto.
abstract final class FeedReader {
  static List<FeedEntry> parse(String text) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on XmlException {
      return const [];
    }
    final out = <FeedEntry>[];
    for (final e in doc.findAllElements('item')) {
      final title = _text(e, 'title');
      if (title.isEmpty) continue;
      out.add(
        FeedEntry(
          title: title,
          link: _text(e, 'link'),
          summary: clean(_text(e, 'description')),
          at: date(_text(e, 'pubDate')) ?? date(_text(e, 'dc:date')),
          guid: _text(e, 'guid').isEmpty ? null : _text(e, 'guid'),
        ),
      );
    }
    for (final e in doc.findAllElements('entry')) {
      final title = _text(e, 'title');
      if (title.isEmpty) continue;
      final links = e.findElements('link').toList();
      final alt = links.where((l) => (l.getAttribute('rel') ?? 'alternate') == 'alternate').firstOrNull ?? links.firstOrNull;
      out.add(
        FeedEntry(
          title: title,
          link: alt?.getAttribute('href') ?? alt?.innerText.trim() ?? '',
          summary: clean(_text(e, 'summary').isEmpty ? _text(e, 'content') : _text(e, 'summary')),
          at: date(_text(e, 'published')) ?? date(_text(e, 'updated')),
          guid: _text(e, 'id').isEmpty ? null : _text(e, 'id'),
        ),
      );
    }
    return out;
  }

  /// Mapa del sitio para Google News: titular, enlace y fecha.
  static List<FeedEntry> newsSitemap(String text) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on XmlException {
      return const [];
    }
    return [
      for (final u in doc.findAllElements('url'))
        if (u.findElements('news:news').firstOrNull case final n? when _text(n, 'news:title').isNotEmpty)
          FeedEntry(title: _text(n, 'news:title'), link: _text(u, 'loc'), at: date(_text(n, 'news:publication_date'))),
    ];
  }

  static String _text(XmlElement e, String name) =>
      e.findElements(name).firstOrNull?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';

  /// Quita etiquetas HTML y recorta (nunca el texto completo de un artículo).
  static String clean(String html, {int max = 280}) {
    final t = html
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t.length <= max ? t : '${t.substring(0, max).trimRight()}…';
  }

  /// RFC 822 (RSS) o ISO 8601 (Atom).
  static DateTime? date(String s) {
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso.toUtc();
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?').firstMatch(s);
    if (m == null) return null;
    const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
    final mon = months.indexOf(m.group(2)!.toLowerCase()) + 1;
    if (mon == 0) return null;
    var t = DateTime.utc(
      int.parse(m.group(3)!),
      mon,
      int.parse(m.group(1)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6) ?? '0'),
    );
    final z = m.group(7);
    final offset = switch (z) {
      null || 'GMT' || 'UT' || 'UTC' || 'Z' => 0,
      'CET' => 60,
      'CEST' => 120,
      'EST' => -300,
      'EDT' => -240,
      'PST' => -480,
      'PDT' => -420,
      final String n when n.length == 5 =>
        (int.parse(n.substring(1, 3)) * 60 + int.parse(n.substring(3, 5))) * (n.startsWith('-') ? -1 : 1),
      _ => 0,
    };
    t = t.subtract(Duration(minutes: offset));
    return t;
  }
}
