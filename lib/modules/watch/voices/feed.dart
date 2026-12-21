import 'package:xml/xml.dart';

/// Una entrada de un feed (RSS 2.0, RSS 1.0/RDF o Atom) o de un canal
/// público de Telegram.
class FeedEntry {
  const FeedEntry({required this.title, this.link, this.summary = '', this.at});
  final String title;
  final String? link;
  final String summary;
  final DateTime? at;
}

/// Lector tolerante de RSS 2.0, RSS 1.0 (RDF) y Atom.
abstract final class FeedReader {
  /// Resumen máximo que se guarda (nunca el artículo).
  static const maxSummary = 280;

  static List<FeedEntry> parse(String xml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xml.trim());
    } on XmlException {
      return const [];
    }
    final out = <FeedEntry>[];
    for (final e in [
      ...doc.findAllElements('item', namespaceUri: '*'),
      ...doc.findAllElements('entry', namespaceUri: '*'),
    ]) {
      final title = clean(_text(e, 'title'));
      if (title.isEmpty) continue;
      out.add(
        FeedEntry(
          title: title,
          link: _link(e),
          summary: shorten(clean(_first(e, const ['description', 'summary', 'content', 'encoded']))),
          at: date(_first(e, const ['pubDate', 'date', 'updated', 'published', 'issued'])),
        ),
      );
    }
    return out;
  }

  static String _text(XmlElement e, String name) =>
      e.findElements(name, namespaceUri: '*').firstOrNull?.innerText ?? '';

  static String _first(XmlElement e, List<String> names) {
    for (final n in names) {
      final t = _text(e, n);
      if (t.trim().isNotEmpty) return t;
    }
    return '';
  }

  static String? _link(XmlElement e) {
    final links = e.findElements('link', namespaceUri: '*').toList();
    // Atom: <link rel="alternate" href="…"/>; RSS: <link>…</link>.
    for (final l in links) {
      final href = l.getAttribute('href');
      final rel = l.getAttribute('rel');
      if (href != null && href.isNotEmpty && (rel == null || rel == 'alternate')) return href.trim();
    }
    for (final l in links) {
      final t = l.innerText.trim();
      if (t.startsWith('http')) return t;
    }
    final guid = _text(e, 'guid').trim();
    if (guid.startsWith('http')) return guid;
    final about = e.getAttribute('rdf:about') ?? e.getAttribute('about');
    return about != null && about.startsWith('http') ? about : null;
  }

  /// Quita etiquetas HTML, entidades frecuentes y espacios de más.
  static String clean(String s) => s
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '‹')
      .replaceAll('&gt;', '›')
      .replaceAll(RegExp(r'&#(\d+);'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String shorten(String s) => s.length <= maxSummary ? s : '${s.substring(0, maxSummary - 1).trimRight()}…';

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };

  /// ISO 8601 o RFC 822 ("Sat, 20 Dec 2026 10:42:00 +0300", "GMT", "Z").
  static DateTime? date(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso.toUtc();
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{2,4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Za-z]{1,4})?')
        .firstMatch(s);
    if (m == null) return null;
    final month = _months[m.group(2)!.toLowerCase()];
    if (month == null) return null;
    var year = int.parse(m.group(3)!);
    if (year < 100) year += 2000;
    final t = DateTime.utc(
      year,
      month,
      int.parse(m.group(1)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6) ?? '0'),
    );
    final z = m.group(7) ?? 'GMT';
    final off = RegExp(r'^([+-])(\d{2})(\d{2})$').firstMatch(z);
    if (off != null) {
      final minutes = int.parse(off.group(2)!) * 60 + int.parse(off.group(3)!);
      return t.subtract(Duration(minutes: off.group(1) == '+' ? minutes : -minutes));
    }
    const named = {'EST': -5, 'EDT': -4, 'CST': -6, 'CDT': -5, 'PST': -8, 'PDT': -7, 'MSK': 3, 'CET': 1, 'CEST': 2};
    final h = named[z.toUpperCase()];
    return h == null ? t : t.subtract(Duration(hours: h));
  }
}

/// La vista pública de un canal de Telegram (t.me/s/…): mensajes con texto,
/// enlace y hora. Es lo que cualquiera ve sin cuenta.
abstract final class TelegramPreview {
  static List<FeedEntry> parse(String html) {
    final out = <FeedEntry>[];
    final blocks = html.split('tgme_widget_message_wrap');
    for (final b in blocks.skip(1)) {
      final post = RegExp(r'data-post="([^"]+)"').firstMatch(b)?.group(1);
      final textHtml = RegExp(
        r'<div class="tgme_widget_message_text[^"]*"[^>]*>(.*?)</div>',
        dotAll: true,
      ).firstMatch(b)?.group(1);
      final time = RegExp(r'<time[^>]*datetime="([^"]+)"').firstMatch(b)?.group(1);
      if (textHtml == null) continue;
      final text = FeedReader.clean(textHtml.replaceAll(RegExp(r'<br\s*/?>'), ' '));
      if (text.isEmpty) continue;
      final firstSentence = RegExp(r'^(.{20,200}?[.!?])(\s|$)').firstMatch(text)?.group(1) ?? text;
      out.add(
        FeedEntry(
          title: firstSentence.length > 200 ? '${firstSentence.substring(0, 199)}…' : firstSentence,
          link: post == null ? null : 'https://t.me/$post',
          summary: FeedReader.shorten(text),
          at: time == null ? null : DateTime.tryParse(time)?.toUtc(),
        ),
      );
    }
    return out;
  }
}
