import 'package:xml/xml.dart';

typedef FeedEntry = ({String title, String link, DateTime? at, String summary});

/// Lector de RSS 2.0 y Atom, tolerante: etiquetas en minúsculas o no
/// (`pubdate`), fechas RFC 822 con zona numérica, ISO 8601 o las de Drupal
/// ("Vin, 12/18/2026 - 14:06", como el Ministerio de Defensa de Moldavia).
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

  /// RFC 822 ("Mon, 09 Mar 2026 12:08:42 +0300" o "GMT"), ISO 8601 o, si
  /// no, una fecha numérica ([LooseDate], mes primero como en Drupal).
  static DateTime? parseDate(String s) {
    final iso = DateTime.tryParse(s.trim());
    if (iso != null) return iso.toUtc();
    final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{4})\s+(\d{1,2}):(\d{2})(?::(\d{2}))?\s*([+-]\d{4}|[A-Z]{1,4})?')
        .firstMatch(s);
    if (m == null) return LooseDate.parse(s, order: DateOrder.mdy);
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

/// Orden de día y mes en las fechas con barras (19/12/2026 o 12/19/2026).
enum DateOrder { dmy, mdy }

/// Fechas como las escriben las webs de los ministerios: ISO, "18.12.2026",
/// "18/12/2026", "12/18/2026 - 14:06", "18 December 2026", con hora o sin.
/// Sin zona: se toma como UTC (el error es de horas, no de días).
abstract final class LooseDate {
  static const _names = <String, int>{
    // Inglés y, por raíces, las lenguas de las fuentes del flanco.
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6, 'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10,
    'nov': 11, 'dec': 12,
    'sty': 1, 'lut': 2, 'kwi': 4, 'maj': 5, 'cze': 6, 'lip': 7, 'sie': 8, 'wrz': 9, 'paź': 10, 'paz': 10,
    'lis': 11, 'gru': 12, // polaco
    'ian': 1, 'iun': 6, 'iul': 7, 'noi': 11, // rumano
    'des': 12, 'mai': 5, 'okt': 10, 'dez': 12, 'mär': 3, // alemán, sueco, noruego, rumano
    'янв': 1, 'фев': 2, 'мар': 3, 'апр': 4, 'мая': 5, 'май': 5, 'июн': 6, 'июл': 7, 'авг': 8, 'сен': 9, 'окт': 10,
    'ноя': 11, 'дек': 12, // ruso
  };

  static DateTime? parse(String raw, {DateOrder order = DateOrder.dmy}) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final iso = DateTime.tryParse(s);
    if (iso != null) return iso.isUtc ? iso : DateTime.utc(iso.year, iso.month, iso.day, iso.hour, iso.minute);
    final isoIn = RegExp(r'(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?').firstMatch(s);
    if (isoIn != null) {
      return _make(
        int.parse(isoIn.group(1)!),
        int.parse(isoIn.group(2)!),
        int.parse(isoIn.group(3)!),
        isoIn.group(4),
        isoIn.group(5),
      );
    }
    final num = RegExp(r'(\d{1,2})[./](\d{1,2})[./](\d{4})(?:\D{1,5}(\d{1,2}):(\d{2}))?').firstMatch(s);
    if (num != null) {
      var a = int.parse(num.group(1)!), b = int.parse(num.group(2)!);
      // Con puntos siempre es día.mes (Europa); con barras, según la web,
      // salvo que no pueda ser.
      final dotted = s.substring(num.start, num.end).contains('.');
      var mdy = !dotted && order == DateOrder.mdy;
      if (mdy && a > 12) mdy = false;
      if (!mdy && b > 12 && a <= 12) mdy = true;
      if (mdy) (a, b) = (b, a);
      return _make(int.parse(num.group(3)!), b, a, num.group(4), num.group(5));
    }
    final words = RegExp(r'(\d{1,2})\s+([\p{L}.]{3,})\s+(\d{4})(?:\D{1,5}(\d{1,2}):(\d{2}))?', unicode: true).firstMatch(s);
    if (words != null) {
      final month = _month(words.group(2)!);
      if (month != null) return _make(int.parse(words.group(3)!), month, int.parse(words.group(1)!), words.group(4), words.group(5));
    }
    final us = RegExp(r'([\p{L}]{3,})\.?\s+(\d{1,2}),?\s+(\d{4})', unicode: true).firstMatch(s);
    if (us != null) {
      final month = _month(us.group(1)!);
      if (month != null) return _make(int.parse(us.group(3)!), month, int.parse(us.group(2)!), null, null);
    }
    return null;
  }

  static int? _month(String w) {
    final k = w.toLowerCase();
    for (final e in _names.entries) {
      if (k.startsWith(e.key)) return e.value;
    }
    return null;
  }

  static DateTime? _make(int y, int m, int d, String? hh, String? mm) {
    if (m < 1 || m > 12 || d < 1 || d > 31 || y < 1990 || y > 2100) return null;
    return DateTime.utc(y, m, d, int.tryParse(hh ?? '') ?? 0, int.tryParse(mm ?? '') ?? 0);
  }
}
