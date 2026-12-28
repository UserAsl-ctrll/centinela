import 'dart:convert';

import '../common/feed.dart' show LooseDate;
import '../dims/feed.dart' as rss show FeedReader;

typedef FeedItem = ({String title, String link, String summary, DateTime? at});

/// Lector rápido y tolerante de RSS, RDF, Atom y mapas de Google News.
///
/// Con cientos de fuentes, montar el árbol XML entero de cada una (algunas
/// pasan de medio mega porque llevan el artículo completo) atasca el móvil.
/// Aquí se busca entrada por entrada y se para al llegar al tope; el texto del
/// artículo ni se mira. También lee feeds con el XML mal cerrado.
abstract final class FeedScan {
  static const maxTitle = 220;
  static const maxSummary = 240;

  /// Con [whole] solo cuentan las entradas que han llegado enteras.
  static List<FeedItem> parse(String text, {int max = 40, bool whole = false}) {
    final map = text.substring(0, text.length < 3000 ? text.length : 3000).contains('<urlset');
    final names = map ? const ['url'] : const ['item', 'entry'];
    final out = <FeedItem>[];
    var i = 0;
    while (out.length < max) {
      final open = _next(text, names, i);
      if (open == null) break;
      final close = '</${open.name}>';
      var end = text.indexOf(close, open.end);
      if (end < 0) {
        if (whole) break;
        end = text.length;
      }
      final item = _item(text.substring(open.end, end), map: map);
      if (item != null) out.add(item);
      i = end + close.length;
      if (i >= text.length) break;
    }
    return out;
  }

  /// La próxima etiqueta de apertura con uno de esos nombres.
  static ({String name, int end})? _next(String s, List<String> names, int from) {
    var at = -1;
    var found = '';
    for (final n in names) {
      var i = from;
      while (true) {
        i = s.indexOf('<$n', i);
        if (i < 0) break;
        final c = i + n.length + 1 < s.length ? s.codeUnitAt(i + n.length + 1) : 0x3e;
        if (c == 0x3e || c <= 0x20) {
          if (at < 0 || i < at) {
            at = i;
            found = n;
          }
          break;
        }
        i++;
      }
    }
    if (at < 0) return null;
    final end = s.indexOf('>', at);
    return end < 0 ? null : (name: found, end: end + 1);
  }

  /// Quita el artículo entero, que algunas webs mandan dentro de la entrada.
  static String _light(String b) {
    if (b.length < 4000) return b;
    for (final n in const ['content:encoded', 'content']) {
      final i = b.indexOf('<$n');
      if (i < 0) continue;
      final j = b.indexOf('</$n>', i);
      return j < 0 ? b.substring(0, i) : b.substring(0, i) + b.substring(j);
    }
    return b;
  }

  static FeedItem? _item(String whole, {required bool map}) {
    final b = _light(whole);
    final title = clean(_tag(b, const ['title']), max: maxTitle);
    if (title.isEmpty) return null;
    if (map) {
      return (title: title, link: clean(_tag(b, const ['loc']), max: 2000), summary: '', at: date(_tag(b, const ['publication_date'])));
    }
    var link = clean(_tag(b, const ['link']), max: 2000);
    if (link.isEmpty) {
      final a = _alternate.firstMatch(b) ?? _href.firstMatch(b);
      link = a == null ? '' : clean(a.group(1)!, max: 2000);
    }
    if (link.isEmpty) {
      final g = clean(_tag(b, const ['guid']), max: 2000);
      if (g.startsWith('http')) link = g;
    }
    return (
      title: title,
      link: link,
      summary: clean(_tag(b, const ['description', 'summary']), max: maxSummary),
      at: date(clean(_tag(b, const ['pubDate', 'pubdate', 'published', 'updated', 'date']), max: 80)),
    );
  }

  static final _alternate = RegExp(r'''<link[^>]*rel=["']alternate["'][^>]*href=["']([^"']+)''');
  static final _href = RegExp(r'''<link[^>]*href=["']([^"']+)''');
  static final _tags = <String, (RegExp, RegExp)>{};

  static String _tag(String b, List<String> names) {
    for (final n in names) {
      final (plain, spaced) = _tags[n] ??= (RegExp('<$n(?:\\s[^>]*)?>'), RegExp('<\\w+:$n(?:\\s[^>]*)?>'));
      for (final (re, mark) in [(plain, '<$n'), (spaced, ':$n')]) {
        final from = b.indexOf(mark);
        if (from < 0) continue;
        final m = re.firstMatch(b);
        if (m == null || m.group(0)!.endsWith('/>')) continue;
        final name = RegExp(r'^<([\w:]+)').firstMatch(m.group(0)!)!.group(1)!;
        final end = b.indexOf('</$name', m.end);
        // Un campo muy largo es el artículo: con el principio basta.
        final stop = end < 0 || end - m.end > 4000 ? (m.end + 4000 > b.length ? b.length : m.end + 4000) : end;
        final t = b.substring(m.end, stop);
        if (t.trim().isNotEmpty) return t;
      }
    }
    return '';
  }

  static final _markup = RegExp(r'<[^>]*>');
  static final _cutMarkup = RegExp(r'<[^>]*$');
  static final _spaces = RegExp(r'\s+');
  static final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#\d+|\w+);');
  static const _named = {
    'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': ' ', 'ndash': '–', 'mdash': '—', 'lsquo': '‘', //
    'rsquo': '’', 'ldquo': '“', 'rdquo': '”', 'laquo': '«', 'raquo': '»', 'hellip': '…', 'euro': '€', 'pound': '£', 'deg': '°',
    'eacute': 'é', 'egrave': 'è', 'ecirc': 'ê', 'euml': 'ë', 'agrave': 'à', 'aacute': 'á', 'acirc': 'â', 'auml': 'ä', 'aring': 'å',
    'ccedil': 'ç', 'iacute': 'í', 'icirc': 'î', 'iuml': 'ï', 'ntilde': 'ñ', 'oacute': 'ó', 'ocirc': 'ô', 'ouml': 'ö', 'oslash': 'ø',
    'uacute': 'ú', 'ugrave': 'ù', 'ucirc': 'û', 'uuml': 'ü', 'szlig': 'ß', 'atilde': 'ã', 'otilde': 'õ', 'Eacute': 'É', 'iexcl': '¡',
    'iquest': '¿', 'bull': '·', 'middot': '·', 'shy': '', 'zwnj': '', 'zwj': '',
  };

  static String _entities(String s) => !s.contains('&')
      ? s
      : s.replaceAllMapped(_entity, (m) {
          final e = m.group(1)!;
          if (!e.startsWith('#')) return _named[e] ?? m.group(0)!;
          final n = e.startsWith('#x') ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
          return n == null || n < 32 || n > 0x10ffff || (n >= 0xd800 && n < 0xe000) ? ' ' : String.fromCharCode(n);
        });

  /// Sin CDATA, etiquetas, entidades (a veces dobles) ni espacios de más.
  static String clean(String raw, {required int max}) {
    if (raw.isEmpty) return '';
    var s = raw.replaceAll('<![CDATA[', '').replaceAll(']]>', '');
    s = _entities(_entities(s)).replaceAll(_markup, ' ').replaceAll(_cutMarkup, ' ').replaceAll(_spaces, ' ').trim();
    return s.length <= max ? s : '${s.substring(0, max - 1).trimRight()}…';
  }

  static DateTime? date(String s) {
    final t = clean(s, max: 80).replaceFirstMapped(_shortYear, (m) => '${m.group(1)} 20${m.group(2)} ');
    if (t.isEmpty) return null;
    return (rss.FeedReader.date(t) ?? LooseDate.parse(t))?.toUtc();
  }

  /// «23 Dec 26 12:00»: el año con dos cifras.
  static final _shortYear = RegExp(r'(\b\d{1,2} [A-Za-z]{3}) (\d{2}) (?=\d{1,2}:)');

  static final _encoding = RegExp(r'''encoding=["']([\w-]+)''');

  /// Texto de la respuesta con su codificación (casi todas UTF-8).
  static String decode(List<int> body) {
    final head = latin1.decode(body.length > 200 ? body.sublist(0, 200) : body);
    final enc = _encoding.firstMatch(head)?.group(1)?.toLowerCase() ?? 'utf-8';
    if (enc.startsWith('iso-8859-1') || enc == 'windows-1252' || enc == 'latin1') return latin1.decode(body);
    if (enc == 'windows-1251') return _cp1251(body);
    return utf8.decode(body, allowMalformed: true);
  }

  static String _cp1251(List<int> b) => String.fromCharCodes([
    for (final c in b)
      if (c < 0x80)
        c
      else if (c >= 0xc0)
        0x410 + c - 0xc0
      else
        switch (c) {
          0xa8 => 0x401,
          0xb8 => 0x451,
          0xab => 0xab,
          0xbb => 0xbb,
          0x96 => 0x2013,
          0x97 => 0x2014,
          0xb9 => 0x2116,
          0xb2 => 0x406,
          0xb3 => 0x456,
          0xaa => 0x404,
          0xba => 0x454,
          0xaf => 0x407,
          0xbf => 0x457,
          0x85 => 0x2026,
          _ => 0x20,
        },
  ]);
}
