import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import '../../../core/sanctions.dart';
import '../net.dart';
import '../part.dart';
import 'feed.dart';

/// Un comunicado tal como sale de una vía (RSS, sitemap, web, Telegram,
/// GDELT): titular, enlace, fecha si la hay y un resumen corto.
class SourceItem {
  const SourceItem({required this.title, required this.url, this.at, this.summary = ''});
  final String title;
  final String url;
  final DateTime? at;
  final String summary;

  @override
  String toString() => '$at $title <$url>';
}

/// La vía no ha dado nada útil (página cambiada, selector vacío, sin datos
/// aún). Cuenta como fallo de esa vía: la cadena prueba la siguiente.
class RouteEmpty extends WatchNetError {
  const RouteEmpty(super.message);
}

/// Una manera de leer una fuente. La cadena ([ChainCollector]) las prueba
/// en orden y se queda con la primera que trae algo reciente.
abstract class SourceRoute {
  const SourceRoute();

  /// Corto y estable: rss, sitemap, web, telegram, gdelt.
  String get kind;

  /// Para la pantalla: "RSS", "mapa del sitio", "página de noticias"…
  String get label;

  /// Dirección que se consulta (para "ver la fuente" y para el informe).
  String get where;

  Future<List<SourceItem>> fetch(CollectContext c);
}

/// Textos de página: sin etiquetas, entidades ni espacios de más.
abstract final class PageText {
  static String clean(String s, {int max = 280}) => FeedReader.clean(s, max: max);

  /// "nya-specialistofficerare-starker-formagan" → "Nya specialistofficerare
  /// starker formagan". Sin números de identificador al final.
  static String fromSlug(String url) {
    final u = Uri.tryParse(url);
    final segs = [for (final s in u?.pathSegments ?? const <String>[]) if (s.isNotEmpty) s];
    var slug = '';
    for (final s in segs.reversed) {
      final t = s.replaceAll(RegExp(r'\.(html?|aspx|php)$'), '');
      if (RegExp(r'^(id)?\d+$').hasMatch(t)) continue;
      slug = t;
      break;
    }
    var t = _decode(slug).replaceAll(RegExp(r'[-_+]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceAll(RegExp(r'\s\d{5,}$'), '');
    if (t.isEmpty) return '';
    return '${t[0].toUpperCase()}${t.substring(1)}';
  }

  static String _decode(String s) {
    try {
      return Uri.decodeComponent(s);
    } on ArgumentError {
      return s;
    }
  }

  /// El título de una página: og:title, luego `<title>`, luego el primer h1.
  static String? titleOf(String html) {
    final doc = html_parser.parse(html);
    for (final m in doc.querySelectorAll('meta')) {
      final p = (m.attributes['property'] ?? m.attributes['name'] ?? '').toLowerCase();
      if (p == 'og:title' || p == 'twitter:title') {
        final v = clean(m.attributes['content'] ?? '', max: 220);
        if (v.length >= 8) return v;
      }
    }
    final t = clean(doc.querySelector('title')?.text ?? '', max: 220);
    if (t.length >= 8) return t;
    final h = clean(doc.querySelector('h1')?.text ?? '', max: 220);
    return h.length >= 8 ? h : null;
  }
}

/// RSS o Atom de toda la vida.
class RssRoute extends SourceRoute {
  const RssRoute(this.feed);
  final Uri feed;

  @override
  String get kind => 'rss';
  @override
  String get label => 'RSS';
  @override
  String get where => '$feed';

  @override
  Future<List<SourceItem>> fetch(CollectContext c) async {
    final body = await c.net.text(feed, accept: 'application/rss+xml, application/atom+xml, application/xml, */*');
    final entries = FeedReader.parse(body);
    if (entries.isEmpty) throw const RouteEmpty('El RSS no trae entradas');
    return [
      for (final e in entries)
        if (e.link.isNotEmpty) SourceItem(title: e.title, url: e.link, at: e.at, summary: e.summary),
    ];
  }
}

/// El mapa del sitio (sitemap.xml, news-sitemap o índice de sitemaps): las
/// direcciones con su fecha (lastmod o la de Google News). El titular sale
/// de Google News, del propio enlace o, para los pocos más nuevos, de la
/// página (og:title), y se guarda para no volver a pedirla.
class SitemapRoute extends SourceRoute {
  const SitemapRoute(
    this.sitemap, {
    this.include,
    this.childInclude,
    this.maxChildren = 2,
    this.take = 25,
    this.titles = 4,
  });
  final Uri sitemap;

  /// Solo las direcciones que encajan (p. ej. `/nyheter/`).
  final RegExp? include;

  /// En un índice, qué sitemaps hijos leer (p. ej. `news|2026`).
  final RegExp? childInclude;
  final int maxChildren;
  final int take;

  /// Cuántas páginas nuevas se abren como mucho para leer su titular.
  final int titles;

  static const titleCacheKey = 'route-titles';

  @override
  String get kind => 'sitemap';
  @override
  String get label => 'mapa del sitio';
  @override
  String get where => '$sitemap';

  /// Lee un sitemap: o hijos (índice) o direcciones.
  static ({List<({String loc, DateTime? at})> children, List<SourceItem> urls}) read(String body) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } on XmlException {
      throw const RouteEmpty('El mapa del sitio no es XML');
    }
    String? child(XmlElement e, String name) {
      final c = e.childElements.where((x) => x.name.local.toLowerCase() == name).firstOrNull;
      final t = c?.innerText.trim();
      return t == null || t.isEmpty ? null : t;
    }

    final children = <({String loc, DateTime? at})>[];
    final urls = <SourceItem>[];
    for (final e in doc.descendants.whereType<XmlElement>()) {
      final n = e.name.local.toLowerCase();
      if (n == 'sitemap') {
        final loc = child(e, 'loc');
        if (loc != null) children.add((loc: loc, at: _date(child(e, 'lastmod'))));
      } else if (n == 'url') {
        final loc = child(e, 'loc');
        if (loc == null) continue;
        final news = e.childElements.where((x) => x.name.local.toLowerCase() == 'news').firstOrNull;
        final title = news == null ? null : child(news, 'title');
        final pub = news == null ? null : child(news, 'publication_date');
        urls.add(
          SourceItem(
            title: title == null ? PageText.fromSlug(loc) : PageText.clean(title, max: 220),
            url: loc,
            at: _date(pub) ?? _date(child(e, 'lastmod')),
            summary: title == null ? '' : 'news',
          ),
        );
      }
    }
    return (children: children, urls: urls);
  }

  static DateTime? _date(String? s) => s == null ? null : LooseDate.parse(s);

  @override
  Future<List<SourceItem>> fetch(CollectContext c) async {
    final first = read(await c.net.text(sitemap, accept: 'application/xml, text/xml, */*'));
    var urls = first.urls;
    if (first.children.isNotEmpty) {
      final kids = [
        for (final k in first.children)
          if (childInclude == null || childInclude!.hasMatch(k.loc)) k,
      ]..sort((a, b) => (b.at ?? DateTime(1970)).compareTo(a.at ?? DateTime(1970)));
      urls = [];
      for (final k in kids.take(maxChildren)) {
        final u = Uri.tryParse(k.loc);
        if (u == null) continue;
        urls.addAll(read(await c.net.text(u, accept: 'application/xml, text/xml, */*')).urls);
      }
    }
    final picked = [
      for (final u in urls)
        if (include == null || include!.hasMatch(u.url)) u,
    ]..sort((a, b) => (b.at ?? DateTime(1970)).compareTo(a.at ?? DateTime(1970)));
    if (picked.isEmpty) throw const RouteEmpty('El mapa del sitio no tiene direcciones que encajen');
    final top = picked.take(take).toList();

    // Titulares de verdad para los más nuevos (con caché).
    final cache = <String, String>{
      for (final e in ((c.store.part(titleCacheKey) as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    };
    var opened = 0;
    final out = <SourceItem>[];
    for (final u in top) {
      var title = cache[u.url] ?? (u.summary == 'news' ? u.title : null);
      if (title == null && opened < titles) {
        opened++;
        try {
          final page = Uri.parse(u.url);
          title = PageText.titleOf(await c.net.text(page, accept: 'text/html'));
          if (title != null) cache[u.url] = title;
        } on Exception {
          title = null;
        }
      }
      out.add(SourceItem(title: title ?? u.title, url: u.url, at: u.at));
    }
    if (opened > 0) {
      final keep = cache.entries.toList();
      c.store.setPart(titleCacheKey, {for (final e in keep.skip(keep.length > 600 ? keep.length - 600 : 0)) e.key: e.value});
    }
    return out;
  }
}

/// Una lista de comunicados en HTML (la portada de prensa de un ministerio).
/// Lo estable de una web no es su diseño sino sus enlaces: se buscan los
/// que encajan con [link] (opcionalmente dentro de [scope], un selector
/// CSS); el titular es el texto del enlace o el encabezado de su bloque, y
/// la fecha, un `<time datetime>` o una fecha escrita en ese bloque.
class HtmlListRoute extends SourceRoute {
  const HtmlListRoute(
    this.page, {
    required this.link,
    this.scope,
    this.exclude,
    this.order = DateOrder.dmy,
    this.minTitle = 15,
    this.take = 30,
    this.needDate = false,
  });
  final Uri page;
  final RegExp link;
  final String? scope;
  final RegExp? exclude;
  final DateOrder order;
  final int minTitle;
  final int take;

  /// Descartar los enlaces sin fecha en su bloque (menús, avisos fijos).
  final bool needDate;

  @override
  String get kind => 'web';
  @override
  String get label => 'página de noticias';
  @override
  String get where => '$page';

  @override
  Future<List<SourceItem>> fetch(CollectContext c) async {
    final items = read(await c.net.text(page, accept: 'text/html'), page);
    if (items.isEmpty) throw const RouteEmpty('La página ya no tiene comunicados donde se buscaban: ¿ha cambiado su diseño?');
    return items;
  }

  List<SourceItem> read(String body, Uri base) {
    final doc = html_parser.parse(body);
    final roots = scope == null ? <dom.Element>[?doc.documentElement] : doc.querySelectorAll(scope!);
    final found = <String, ({String title, DateTime? at, String summary, int order})>{};
    var n = 0;
    for (final root in roots) {
      for (final a in root.querySelectorAll('a[href]')) {
        final url = _resolve(base, a.attributes['href']);
        if (url == null || !link.hasMatch(url) || (exclude?.hasMatch(url) ?? false)) continue;
        final box = _box(a, url, base);
        var title = _titleIn(a);
        if (title.length < minTitle) title = PageText.clean(a.attributes['title'] ?? a.attributes['aria-label'] ?? '', max: 220);
        if (title.length < minTitle) {
          final h = box.querySelector('h1, h2, h3, h4, h5');
          title = PageText.clean(h?.text ?? '', max: 220);
        }
        if (title.length < minTitle) title = PageText.fromSlug(url);
        if (title.length < minTitle) continue;
        final at = _dateIn(box);
        if (needDate && at == null) continue;
        final p = box.querySelectorAll('p').map((e) => PageText.clean(e.text, max: 240)).where((t) => t.length > 30 && t != title);
        final prev = found[url];
        if (prev == null) {
          found[url] = (title: title, at: at, summary: p.firstOrNull ?? '', order: n++);
        } else if (title.length > prev.title.length || (prev.at == null && at != null)) {
          found[url] = (
            title: title.length > prev.title.length ? title : prev.title,
            at: prev.at ?? at,
            summary: prev.summary.isEmpty ? (p.firstOrNull ?? '') : prev.summary,
            order: prev.order,
          );
        }
      }
    }
    final list = found.entries.toList()..sort((a, b) => a.value.order.compareTo(b.value.order));
    return [
      for (final e in list.take(take)) SourceItem(title: e.value.title, url: e.key, at: e.value.at, summary: e.value.summary),
    ];
  }

  static final _dates = RegExp(
    r'\b\d{1,2}[./]\d{1,2}[./]\d{4}\b|\b\d{4}-\d{2}-\d{2}\b|\b\d{1,2}:\d{2}\b|\s[-–|·]\s',
  );

  /// El titular de un enlace: su encabezado o su `.title` si lo tiene; si
  /// no, su texto sin las fechas y horas que a veces van dentro.
  static String _titleIn(dom.Element a) {
    final h = a.querySelector('h1, h2, h3, h4, h5, .title');
    final own = PageText.clean(h?.text ?? '', max: 220);
    if (own.length >= 12) return own;
    return PageText.clean(a.text.replaceAll(_dates, ' '), max: 220);
  }

  static String? _resolve(Uri base, String? href) {
    final h = href?.trim();
    if (h == null || h.isEmpty || h.startsWith('#') || h.startsWith('javascript:') || h.startsWith('mailto:')) return null;
    try {
      return base.resolve(h).removeFragment().toString();
    } on FormatException {
      return null;
    }
  }

  /// El bloque del enlace: se sube mientras no se metan otros comunicados.
  dom.Element _box(dom.Element a, String url, Uri base) {
    var box = a;
    for (var i = 0; i < 5; i++) {
      final up = box.parent;
      if (up == null || up.localName == 'body' || up.localName == 'html') break;
      final others = up.querySelectorAll('a[href]').any((x) {
        final u = _resolve(base, x.attributes['href']);
        return u != null && u != url && link.hasMatch(u);
      });
      if (others) break;
      box = up;
    }
    return box;
  }

  DateTime? _dateIn(dom.Element box) {
    for (final t in box.querySelectorAll('time')) {
      final d = LooseDate.parse(t.attributes['datetime'] ?? t.text, order: order);
      if (d != null) return d;
    }
    return LooseDate.parse(box.text, order: order);
  }
}

/// La vista pública de un canal de Telegram (t.me/s/canal). Solo canales
/// institucionales; los de medios sancionados en la UE no se leen.
class TelegramRoute extends SourceRoute {
  const TelegramRoute(this.channel, {this.keep});
  final String channel;

  /// Qué mensajes interesan (p. ej. de la Fuerza Aérea ucraniana, solo los
  /// que hablan de las fronteras con la OTAN). Null: todos.
  final bool Function(String text)? keep;

  @override
  String get kind => 'telegram';
  @override
  String get label => 'Telegram';
  @override
  String get where => 'https://t.me/s/$channel';

  @override
  Future<List<SourceItem>> fetch(CollectContext c) async {
    if (EuSanctions.isBlockedTelegram(channel)) throw WatchNetError('Canal sancionado en la UE: $channel');
    final items = parse(await c.net.text(Uri.parse(where), accept: 'text/html'));
    if (items.isEmpty) throw const RouteEmpty('El canal no muestra mensajes públicos');
    return [
      for (final i in items)
        if (keep == null || keep!('${i.title} ${i.summary}')) i,
    ];
  }

  static List<SourceItem> parse(String body) {
    final doc = html_parser.parse(body);
    final out = <SourceItem>[];
    for (final m in doc.querySelectorAll('.tgme_widget_message[data-post]')) {
      final post = m.attributes['data-post']!;
      final textEl = m.querySelector('.js-message_text') ?? m.querySelector('.tgme_widget_message_text');
      if (textEl == null) continue;
      for (final br in textEl.querySelectorAll('br')) {
        br.replaceWith(dom.Text('\n'));
      }
      final full = textEl.text.trim();
      if (full.isEmpty) continue;
      final firstLine = full.split('\n').map((l) => l.trim()).firstWhere((l) => l.length >= 12, orElse: () => full);
      final sentence = RegExp(r'^(.{20,200}?[.!?])(\s|$)').firstMatch(firstLine)?.group(1) ?? firstLine;
      final time = m.querySelector('.tgme_widget_message_date time') ?? m.querySelector('time[datetime]');
      out.add(
        SourceItem(
          title: PageText.clean(sentence, max: 200),
          url: 'https://t.me/$post',
          at: DateTime.tryParse(time?.attributes['datetime'] ?? '')?.toUtc(),
          summary: PageText.clean(full.replaceAll('\n', ' '), max: 280),
        ),
      );
    }
    return out.reversed.toList(); // la vista pone lo más nuevo abajo
  }
}
