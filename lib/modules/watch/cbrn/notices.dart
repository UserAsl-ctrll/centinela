import 'package:xml/xml.dart';

import '../../../core/cbrn.dart';
import '../../../core/countries.dart';
import '../../../core/geo.dart';
import '../../../core/watch.dart';
import '../common/feed.dart';
import '../net.dart';
import '../part.dart';
import 'sources.dart';

/// Etiquetas de las observaciones de esta parte.
abstract final class CbrnTag {
  static const notice = 'cbrn';

  /// Alerta que pide protegerse (NL-Alert, BE-Alert…), no un comunicado.
  static const warning = 'cbrn:warning';

  /// La autoridad dice que ya pasó.
  static const clear = 'cbrn:clear';
  static String kind(CbrnKind k) => 'cbrn:${k.name}';

  static CbrnKind kindOf(Set<String> tags) =>
      CbrnKind.values.where((k) => tags.contains(kind(k))).firstOrNull ?? CbrnKind.other;
}

/// De qué va un aviso, en neerlandés, francés, alemán e inglés.
abstract final class CbrnText {
  static final _nuclear = RegExp(
    r'radioact|radiolog|\bnucl[eé]|kerncentrale|kernreactor|kernkraft|\bstraling|strahlung|zaporizh|zaporozh|ch[oe]rnobyl|'
    r'jodium|\biod(e|ine)\b',
    caseSensitive: false,
  );
  static final _chemical = RegExp(
    r'\bchemi[ceks]|\bchimi|\btoxi|\bgiftig|giftgas|gefahrstoff|gevaarlijke (stof|gas)|(substance|produit)s? dangereu|'
    r'hazardous|ammonia[ck]?|\bchloor|\bchlore\b|\bchlorine|gaslek|gaswolk|fuite de gaz|gasaustritt|gas leak|asbest|amiant|'
    r'brandgase|nerve agent|novichok|sarin\b',
    caseSensitive: false,
  );
  static final _smoke = RegExp(r'\brook\b|rookontwikkeling|\bfumées?\b|\brauch|\bsmoke\b', caseSensitive: false);
  static final _bio = RegExp(
    r'outbreak|epidemi|pandemi|\bvirus|bacteri|bakteri|ebola|cholera|influenza|infecti|\bpest\b|\bplague\b',
    caseSensitive: false,
  );

  static CbrnKind kind(String text) {
    if (_nuclear.hasMatch(text)) return CbrnKind.nuclear;
    if (_chemical.hasMatch(text)) return CbrnKind.chemical;
    if (_smoke.hasMatch(text)) return CbrnKind.smoke;
    if (_bio.hasMatch(text)) return CbrnKind.biological;
    return CbrnKind.other;
  }

  /// Frases enteras: «test» suelto aparece también en avisos de verdad.
  static final _test = RegExp(
    r'is een test|testbericht|testalarm|proefbericht|proefalarm|\boefening|this is a test|testing emergency alerts|'
    r'ceci est un (test|exercice)|exercice d.(alerte|évacuation)|ist (ein|nur ein) test|probe(alarm|warnung)|warntag|\bübung\b',
    caseSensitive: false,
  );
  static bool isTest(String text) => _test.hasMatch(text);

  static final _clear = RegExp(
    r'weer veilig|eindbericht|final message|entwarnung|fin (de l.|d.)alerte|all clear|is voorbij|is safe again|est lev[ée]e',
    caseSensitive: false,
  );
  static bool isClear(String text) => _clear.hasMatch(text);

  /// Titulares del OIEA que tratan de seguridad, no de medicina o agricultura.
  static final _iaea = RegExp(
    r'ukraine|zaporizh|ch[oe]rnobyl|nuclear (safety|security|emergency|accident|incident|plant|facilit)|radiation (level|release|emergency)|'
    r'radiological|reactor|safeguards|\biran\b|north korea|dprk|strike|shelling|off-site power',
    caseSensitive: false,
  );
  static bool iaeaRelevant(String title) => _iaea.hasMatch(title);

  static final _opcw = RegExp(
    r'alleged|use of (toxic|chemical)|chemical (attack|incident)|toxic chemical|fact-finding|identification|investigat|ukraine|syria|'
    r'assistance request|nerve agent|riot control',
    caseSensitive: false,
  );
  static bool opcwRelevant(String title) => _opcw.hasMatch(title);

  static final _ecdc = RegExp(
    r'outbreak|epidemiological update|risk assessment|threat assessment|imported case|cluster|detected|risk to general',
    caseSensitive: false,
  );
  static bool ecdcRelevant(String title) => _ecdc.hasMatch(title);
}

/// Solo se miran los últimos días: lo viejo no es un aviso.
const cbrnWindow = Duration(days: 7);

/// El RSS del OIEA pone la fecha como «26-12-18  10:57».
DateTime? iaeaDate(String s) {
  final m = RegExp(r'^\s*(\d{2})-(\d{2})-(\d{2})\s+(\d{1,2}):(\d{2})\s*$').firstMatch(s);
  if (m == null) return FeedReader.parseDate(s.trim());
  int g(int i) => int.parse(m.group(i)!);
  return DateTime.utc(2000 + g(1), g(2), g(3), g(4), g(5));
}

/// Titulares de un organismo (OIEA, OPAQ, ECDC): informan, no alertan.
class BulletinCollector implements Collector {
  BulletinCollector({
    required this.source,
    required this.feeds,
    required this.keep,
    required this.dimension,
    this.kind,
    this.window = cbrnWindow,
  });
  final IntelSource source;
  final List<Uri> feeds;
  final bool Function(String title) keep;

  /// Si el organismo trata siempre de lo mismo (null: por el texto).
  final CbrnKind? kind;
  final Dimension dimension;
  final Duration window;

  @override
  String get id => source.id;
  @override
  List<IntelSource> get sources => [source];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  static List<({String title, String link, String summary, DateTime? at})> read(String text) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on XmlException {
      throw const WatchNetError('Respuesta no es RSS');
    }
    String t(XmlElement e, String n) =>
        e.findElements(n).firstOrNull?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    return [
      for (final e in doc.findAllElements('item'))
        if (t(e, 'title').isNotEmpty)
          (
            title: FeedReader.clean(t(e, 'title'), max: 220),
            link: t(e, 'link'),
            summary: FeedReader.clean(t(e, 'description')),
            at: iaeaDate(e.findElements('pubDate').firstOrNull?.innerText ?? ''),
          ),
    ];
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final out = <String, Observation>{};
    var read0 = 0;
    for (final f in feeds) {
      final items = read(await c.net.text(f, accept: 'application/rss+xml, application/xml, */*'));
      read0 += items.length;
      for (final i in items) {
        final at = i.at;
        if (at == null || c.now.difference(at) > window || !keep(i.title)) continue;
        final id = stableId('cbrn', i.link.isEmpty ? i.title : i.link);
        out[id] = Observation(
          id: id,
          sourceId: source.id,
          at: at.isAfter(c.now) ? c.now : at,
          title: i.title,
          summary: i.summary,
          url: i.link.isEmpty ? null : i.link.replaceFirst('http://', 'https://'),
          lang: source.lang,
          dimension: dimension,
          countries: {for (final p in Countries.mentionedIn(i.title)) p.code},
          tags: {CbrnTag.notice, CbrnTag.kind(kind ?? CbrnText.kind(i.title))},
        );
      }
    }
    if (read0 == 0) throw const WatchNetError('Sin titulares');
    return out.values.toList();
  }
}

/// Brotes de la OMS (Disease Outbreak News).
class WhoCollector implements Collector {
  static final uri = Uri.parse(
    'https://www.who.int/api/news/diseaseoutbreaknews'
    r'?$orderby=PublicationDateAndTime%20desc&$top=8&$select=Title,PublicationDateAndTime,ItemDefaultUrl,DonId,Summary',
  );

  @override
  String get id => CbrnSources.who.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.who];
  @override
  Speed get speed => Speed.heavy;
  @override
  bool get heavy => false;

  static List<Observation> parse(Object? j, DateTime now) {
    final v = j is Map ? j['value'] : null;
    if (v is! List || v.isEmpty) throw const WatchNetError('Sin avisos en la respuesta');
    final out = <Observation>[];
    for (final e in v) {
      if (e is! Map) continue;
      final title = '${e['Title'] ?? ''}'.trim();
      final at = DateTime.tryParse('${e['PublicationDateAndTime']}');
      if (title.isEmpty || at == null || now.difference(at) > const Duration(days: 7)) continue;
      final don = '${e['DonId'] ?? ''}';
      out.add(
        Observation(
          id: stableId('cbrn', 'who:${don.isEmpty ? title : don}'),
          sourceId: CbrnSources.who.id,
          at: at.isAfter(now) ? now : at,
          title: title,
          summary: FeedReader.clean('${e['Summary'] ?? ''}'),
          url: don.isEmpty
              ? CbrnSources.who.url
              : 'https://www.who.int/emergencies/disease-outbreak-news/item/$don',
          dimension: Dimension.world,
          countries: {for (final p in Countries.mentionedIn(title)) p.code},
          tags: {CbrnTag.notice, CbrnTag.kind(CbrnKind.biological)},
        ),
      );
    }
    return out;
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);
}

/// NL-Alert: los mensajes que reciben los móviles en Países Bajos, con su
/// zona. Muchos son humos tóxicos de incendios cerca de la frontera belga.
class NlAlertCollector implements Collector {
  static final uri = Uri.parse('https://api.public-warning.app/api/v1/providers/nl-alert/alerts');

  @override
  String get id => CbrnSources.nlAlert.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.nlAlert];
  @override
  Speed get speed => Speed.fast;
  @override
  bool get heavy => false;

  /// «52.49,6.27 52.50,6.32 …» (latitud primero): el centro.
  static GeoPoint? center(Object? area) {
    final pts = <GeoPoint>[
      if (area is List)
        for (final ring in area)
          for (final p in '$ring'.split(' '))
            if (p.split(',') case [final a, final b])
              if ((double.tryParse(a), double.tryParse(b)) case (final la?, final lo?)) GeoPoint(la, lo),
    ];
    if (pts.isEmpty) return null;
    return GeoPoint(
      pts.map((p) => p.lat).reduce((a, b) => a + b) / pts.length,
      pts.map((p) => p.lon).reduce((a, b) => a + b) / pts.length,
    );
  }

  static List<Observation> parse(Object? j, DateTime now) {
    final v = j is Map ? j['data'] : null;
    if (v is! List) throw const WatchNetError('Respuesta sin avisos');
    final out = <Observation>[];
    for (final e in v) {
      if (e is! Map) continue;
      // El mensaje viene en neerlandés y, tras «***», en inglés.
      final nl = '${e['message'] ?? ''}'.split('***').first.replaceAll(RegExp(r'\s+'), ' ').trim();
      final at = DateTime.tryParse('${e['start_at']}');
      if (nl.isEmpty || at == null || now.difference(at) > cbrnWindow || CbrnText.isTest(nl)) continue;
      final until = DateTime.tryParse('${e['stop_at']}');
      final clear = CbrnText.isClear(nl);
      final p = center(e['area']);
      final dot = RegExp(r'(?<=[.!?])\s').firstMatch(nl)?.start ?? nl.length;
      out.add(
        Observation(
          id: 'cbrn:nl:${e['id']}',
          sourceId: CbrnSources.nlAlert.id,
          at: at,
          title: FeedReader.clean(nl.substring(0, dot), max: 160),
          summary: FeedReader.clean(nl.substring(dot)),
          url: CbrnSources.nlAlert.url,
          lang: 'nl',
          dimension: Dimension.belgium,
          countries: const {'NL'},
          tags: {
            CbrnTag.notice,
            CbrnTag.kind(CbrnText.kind(nl)),
            if (clear) CbrnTag.clear else CbrnTag.warning,
          },
          values: {if (until != null) 'until': until.millisecondsSinceEpoch},
          lat: p?.lat,
          lon: p?.lon,
        ),
      );
    }
    return out;
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.json(uri), c.now);
}

/// Alertas de emergencia del Reino Unido (pocas al año; el canal se renueva
/// a diario aunque no haya ninguna).
class UkAlertCollector implements Collector {
  static final uri = Uri.parse('https://www.gov.uk/alerts/feed.atom');

  @override
  String get id => CbrnSources.ukAlert.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.ukAlert];
  @override
  Speed get speed => Speed.medium;
  @override
  bool get heavy => false;

  static List<Observation> parse(String text, DateTime now) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } on XmlException {
      throw const WatchNetError('Respuesta no es Atom');
    }
    final out = <Observation>[];
    for (final e in doc.findAllElements('entry')) {
      final at = DateTime.tryParse(e.findElements('updated').firstOrNull?.innerText.trim() ?? '');
      if (at == null || now.difference(at) > cbrnWindow) continue;
      final body = FeedReader.clean(e.findElements('content').firstOrNull?.innerText ?? '', max: 400);
      if (CbrnText.isTest(body)) continue;
      final area = e.findElements('title').firstOrNull?.innerText.trim() ?? '';
      final link = e.findElements('link').firstOrNull?.getAttribute('href') ?? CbrnSources.ukAlert.url;
      final stopped = body.contains('Stopped sending');
      out.add(
        Observation(
          id: stableId('cbrn', link),
          sourceId: CbrnSources.ukAlert.id,
          at: at.toUtc(),
          title: 'Emergency alert: $area',
          summary: body,
          url: link,
          dimension: Dimension.world,
          countries: const {'GB'},
          tags: {CbrnTag.notice, CbrnTag.kind(CbrnText.kind(body)), if (stopped) CbrnTag.clear else CbrnTag.warning},
        ),
      );
    }
    return out;
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async => parse(await c.net.text(uri), c.now);
}

/// Avisos de protección civil (CAP 1.2) en Bélgica y su borde: BE-Alert,
/// MoWaS y KatWarn (Alemania), LU-Alert. Los junta el servidor público de
/// KDE, el mismo que ya usa la parte regional. Los del tiempo se dejan a ella.
class CapCollector implements Collector {
  /// Bélgica con unos 40 km de margen.
  static final uri = Uri.parse(
    'https://alerts.kde.org/alert/area?min_lat=49.2&max_lat=51.9&min_lon=2.1&max_lon=6.9',
  );
  static const liveKey = 'cbrn:cap:live';
  static const seenKey = 'cbrn:cap:seen';
  static const perRound = 12;

  @override
  String get id => CbrnSources.cap.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.cap];
  @override
  Speed get speed => Speed.fast;
  @override
  bool get heavy => false;

  /// null: no interesa (del tiempo, prueba, cancelado o ilegible).
  static Observation? parse(String xml, String id, DateTime now) {
    final XmlElement root;
    try {
      root = XmlDocument.parse(xml).rootElement;
    } on XmlException {
      return null;
    }
    Iterable<XmlElement> kids(XmlElement e, String n) => e.childElements.where((c) => c.localName == n);
    String t(XmlElement e, String n) => kids(e, n).firstOrNull?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    if (root.localName != 'alert' || t(root, 'status') != 'Actual') return null;
    if (t(root, 'msgType') == 'Cancel') return null;
    final infos = kids(root, 'info').toList();
    if (infos.isEmpty) return null;
    // En este orden: español, inglés, y si no lo que haya.
    final info =
        infos.where((i) => t(i, 'language').toLowerCase().startsWith('es')).firstOrNull ??
        infos.where((i) => t(i, 'language').toLowerCase().startsWith('en')).firstOrNull ??
        infos.first;
    final categories = {for (final i in infos) for (final c in kids(i, 'category')) c.innerText.trim()};
    if (categories.isNotEmpty && categories.every((c) => c == 'Met')) return null;
    final all = [for (final i in infos) '${t(i, 'event')} ${t(i, 'headline')} ${t(i, 'description')}'].join(' ');
    if (CbrnText.isTest(all)) return null;
    final expires = DateTime.tryParse(t(info, 'expires'));
    if (expires != null && !expires.isAfter(now)) return null;
    final kind = switch (CbrnText.kind(all)) {
      CbrnKind.other when categories.contains('CBRNE') => CbrnKind.chemical,
      final k => k,
    };
    final headline = t(info, 'headline');
    final areas = kids(info, 'area').toList();
    final lang = t(info, 'language').toLowerCase();
    GeoPoint? p;
    for (final a in areas) {
      for (final poly in kids(a, 'polygon')) {
        p ??= NlAlertCollector.center([poly.innerText.replaceAll(RegExp(r'\s+'), ' ').trim()]);
      }
      for (final circle in kids(a, 'circle')) {
        p ??= NlAlertCollector.center([circle.innerText.trim().split(RegExp(r'\s+')).first]);
      }
    }
    final severe = const {'Extreme', 'Severe'}.contains(t(info, 'severity'));
    final protect = {for (final r in kids(info, 'responseType')) r.innerText.trim()}
        .intersection(const {'Shelter', 'Evacuate', 'Avoid', 'Execute'})
        .isNotEmpty;
    final sender = '${t(root, 'sender')} ${t(info, 'senderName')}';
    return Observation(
      id: 'cbrn:cap:$id',
      sourceId: CbrnSources.cap.id,
      at: (DateTime.tryParse(t(root, 'sent')) ?? now).toUtc(),
      title: FeedReader.clean(headline.isEmpty ? t(info, 'event') : headline, max: 160),
      summary: FeedReader.clean([t(info, 'description'), t(info, 'instruction')].where((s) => s.isNotEmpty).join(' ')),
      url: t(info, 'web').startsWith('http') ? t(info, 'web') : CbrnSources.cap.url,
      lang: lang.length >= 2 ? lang.substring(0, 2) : 'en',
      dimension: Dimension.belgium,
      countries: {?_country(sender)},
      tags: {
        CbrnTag.notice,
        CbrnTag.kind(kind),
        if (CbrnText.isClear(all)) CbrnTag.clear else if (severe || protect) CbrnTag.warning,
      },
      values: {if (expires != null) 'until': expires.millisecondsSinceEpoch},
      lat: p?.lat,
      lon: p?.lon,
    );
  }

  static String? _country(String sender) {
    final s = sender.toLowerCase();
    if (s.contains('be-alert') || s.contains('crisis') || RegExp(r'\.be\b').hasMatch(s)) return 'BE';
    if (s.startsWith('de-') || RegExp(r'\.de\b').hasMatch(s) || s.contains('leitstelle')) return 'DE';
    if (s.contains('lu-alert') || RegExp(r'\.lu\b').hasMatch(s)) return 'LU';
    if (RegExp(r'\.nl\b').hasMatch(s)) return 'NL';
    if (RegExp(r'\.fr\b').hasMatch(s)) return 'FR';
    return null;
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final j = await c.net.json(uri);
    if (j is! List) throw const WatchNetError('Respuesta sin lista de avisos');
    final ids = [
      for (final v in j)
        if (v is String && RegExp(r'^[A-Za-z0-9-]{8,64}$').hasMatch(v)) v,
    ];
    final seen = {for (final x in (c.store.part(seenKey) as List? ?? const [])) '$x'};
    final out = <Observation>[];
    for (final id in ids.where((i) => !seen.contains(i)).take(perRound)) {
      try {
        final o = parse(await c.net.text(Uri.parse('https://alerts.kde.org/alert/$id')), id, c.now);
        seen.add(id);
        if (o != null) out.add(o);
      } on WatchNetError {
        // Se volverá a pedir en la próxima vuelta.
      }
    }
    c.store.setPart(liveKey, ids);
    c.store.setPart(seenKey, [for (final id in ids) if (seen.contains(id)) id]);
    return out;
  }
}
