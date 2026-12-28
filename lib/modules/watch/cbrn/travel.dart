import '../../../core/cbrn.dart';
import '../../../core/countries.dart';
import '../../../core/watch.dart';
import '../common/routes.dart';
import '../net.dart';
import '../part.dart';
import '../store.dart';
import 'sources.dart';

/// Consejo de viaje de un gobierno para un país, en una escala común:
/// 1 normal, 2 más precaución, 3 solo lo imprescindible, 4 no viajar.
/// [whole] es para todo el país; [part], lo peor en alguna de sus zonas.
class TravelLevel {
  const TravelLevel(this.whole, [int? part]) : part = part == null || part < whole ? whole : part;
  final int whole;
  final int part;

  int get code => whole * 10 + part;
  static TravelLevel? of(Object? code) =>
      code is num && code >= 11 && code <= 44 ? TravelLevel(code ~/ 10, code.toInt() % 10) : null;

  static const names = {
    1: 'precaución normal',
    2: 'más precaución',
    3: 'solo viajes imprescindibles',
    4: 'no viajar',
  };

  String get label => part > whole ? '${names[whole]}; en algunas zonas, ${names[part]}' : names[whole]!;

  /// 1 sube, −1 baja, 0 igual. Primero el país entero; luego las zonas.
  int compare(TravelLevel old) => whole != old.whole ? whole.compareTo(old.whole) : part.compareTo(old.part);

  @override
  bool operator ==(Object other) => other is TravelLevel && other.code == code;
  @override
  int get hashCode => code;
  @override
  String toString() => '$whole/$part';
}

/// Un gobierno que da consejos.
enum TravelIssuer {
  uk('El Reino Unido', CbrnSources.travelUk),
  nl('Países Bajos', CbrnSources.travelNl),
  us('Estados Unidos', CbrnSources.travelUs),
  de('Alemania', CbrnSources.travelDe),
  be('Bélgica', CbrnSources.travelBe);

  const TravelIssuer(this.label, this.source);
  final String label;
  final IntelSource source;
}

/// Lo que dice cada gobierno, leído de su respuesta.
abstract final class TravelParse {
  /// Estados Unidos: «Ukraine - Level 4: Do Not Travel».
  static Map<String, TravelLevel> us(Object? j) {
    final out = <String, TravelLevel>{};
    for (final e in j is List ? j : const []) {
      if (e is! Map) continue;
      final title = '${e['Title'] ?? ''}';
      final m = RegExp(r'^(.*?)\s*[-–]\s*Level ([1-4])\b').firstMatch(title);
      if (m == null) continue;
      final iso3 = RegExp(r'destination\.([a-z]{3})\.html').firstMatch('${e['Link'] ?? ''}')?.group(1);
      final cc = iso3To2[iso3?.toUpperCase()] ?? Countries.byEnglishName(m.group(1)!)?.code;
      if (cc != null) out[cc] = TravelLevel(int.parse(m.group(2)!));
    }
    return out;
  }

  /// Alemania: banderas de aviso formal («Reisewarnung»).
  static Map<String, TravelLevel> de(Object? j) {
    final r = j is Map ? j['response'] : null;
    final out = <String, TravelLevel>{};
    for (final v in r is Map ? r.values : const []) {
      if (v is! Map) continue;
      final cc = '${v['countryCode'] ?? ''}';
      if (cc.length != 2) continue;
      final whole = v['warning'] == true || v['situationWarning'] == true;
      final part = v['partialWarning'] == true || v['situationPartWarning'] == true;
      out[cc] = whole ? const TravelLevel(4) : TravelLevel(1, part ? 4 : null);
    }
    return out;
  }

  static const _colours = {'groen': 1, 'geel': 2, 'oranje': 3, 'rood': 4};

  /// Países Bajos: el color está en el texto («De kleurcode … is rood»; «Voor
  /// de rest van … geldt kleurcode oranje»).
  static TravelLevel? nlText(String introduction) {
    final text = PageText.clean(introduction, max: 6000);
    int? lowest, rest, worst;
    for (final s in text.split(RegExp(r'(?<=\.)\s+'))) {
      if (!s.toLowerCase().contains('kleurcode')) continue;
      for (final m in RegExp(r'\b(groen|geel|oranje|rood)\b', caseSensitive: false).allMatches(s)) {
        final l = _colours[m.group(1)!.toLowerCase()]!;
        if (worst == null || l > worst) worst = l;
        if (RegExp(r'\b(de|het) rest\b|overige|rest van', caseSensitive: false).hasMatch(s)) rest = l;
        if (lowest == null || l < lowest) lowest = l;
      }
    }
    if (worst == null) return null;
    return TravelLevel(rest ?? lowest!, worst);
  }

  static Map<String, TravelLevel> nl(Object? j) => {
    for (final e in j is List ? j : const [])
      if (e is Map)
        if ((iso3To2['${e['isocode']}'], nlText('${e['introduction'] ?? ''}')) case (final cc?, final l?)) cc: l,
  };

  /// Reino Unido: lista de avisos («avoid_all_travel_to_whole_country»…).
  static TravelLevel? uk(Object? j) {
    final d = j is Map ? j['details'] : null;
    final a = d is Map ? d['alert_status'] : null;
    if (a is! List) return null;
    final s = {for (final x in a) '$x'};
    final whole = s.contains('avoid_all_travel_to_whole_country')
        ? 4
        : s.contains('avoid_all_but_essential_travel_to_whole_country')
        ? 3
        : 1;
    final part = s.contains('avoid_all_travel_to_parts')
        ? 4
        : s.contains('avoid_all_but_essential_travel_to_parts')
        ? 3
        : null;
    return TravelLevel(whole, part);
  }

  /// Bélgica no publica un nivel: se lee de la frase oficial. Solo se
  /// distingue «no viajar» (4), «solo lo imprescindible» (3) y lo demás (1).
  static TravelLevel? be(String html, String countryNl) {
    final text = PageText.clean(html.replaceAll(RegExp(r'<(script|style)[\s\S]*?</\1>'), ' '), max: 200000);
    final i = text.indexOf('Laatst bijgewerkt op');
    if (i < 0) return null;
    final body = text.substring(i, i + 2500 > text.length ? text.length : i + 2500).split('Travellers Online Op reis').first;
    final name = RegExp.escape(countryNl);
    int whole = 1, part = 1;
    for (final s in body.split(RegExp(r'(?<=\.)\s+'))) {
      if (!s.contains('afgeraden')) continue;
      final essential = RegExp(r'niet[- ]essenti[eë]le', caseSensitive: false).hasMatch(s);
      final level = essential ? 3 : 4;
      final all = RegExp(
        'alle (niet[- ]essenti[eë]le )?reizen naar (het gehele grondgebied|$name)(?![\\w-])',
        caseSensitive: false,
      ).hasMatch(s);
      if (all) {
        if (level > whole) whole = level;
      } else if (level > part) {
        part = level;
      }
    }
    return TravelLevel(whole, part);
  }

  /// ISO de tres letras a dos (lista del ministerio alemán, más Alemania y
  /// algunos territorios).
  static final iso3To2 = {
    for (final p
        in ('VCT:VC SWE:SE IRL:IE RWA:RW STP:ST COM:KM MWI:MW LSO:LS LBY:LY MAC:MO COK:CK GRD:GD HTI:HT GUY:GY MNG:MN '
                'MLI:ML MMR:MM SOM:SO ZWE:ZW KNA:KN LTU:LT MLT:MT LUX:LU VAT:VA MCO:MC HUN:HU BTN:BT BHS:BS ATG:AG HRV:HR '
                'SVK:SK SMR:SM GNQ:GQ DMA:DM SSD:SS SUR:SR LCA:LC TLS:TL URY:UY GIN:GN NRU:NR LIE:LI SLB:SB PNG:PG MNE:ME '
                'ROU:RO BIH:BA COG:CG GAB:GA GNB:GW CAF:CF MDA:MD PRK:KP NPL:NP JAM:JM SDN:SD SRB:RS NAM:NA KAZ:KZ SYC:SC '
                'PLW:PW FSM:FM PRT:PT SLV:SV BRB:BB CPV:CV FIN:FI DOM:DO ALB:AL BRN:BN SEN:SN MAR:MA UZB:UZ BLR:BY SGP:SG '
                'BLZ:BZ BRA:BR MYS:MY TZA:TZ SWZ:SZ KOR:KR NIU:NU WSM:WS KIR:KI TUV:TV CAN:CA XKX:XK ESP:ES TKM:TM ZMB:ZM '
                'USA:US BGR:BG IRQ:IQ BHR:BH ARE:AE BEL:BE EST:EE NIC:NI CYP:CY VUT:VU MHL:MH BEN:BJ BOL:BO GEO:GE TTO:TT '
                'VNM:VN NZL:NZ FJI:FJ PAN:PA ITA:IT CZE:CZ MKD:MK TGO:TG EGY:EG KHM:KH THA:TH ARM:AM IND:IN JPN:JP CIV:CI '
                'BFA:BF MRT:MR CMR:CM TCD:TD AZE:AZ PHL:PH TON:TO ERI:ER MEX:MX OMN:OM GBR:GB ZAF:ZA AUS:AU POL:PL BGD:BD '
                'AGO:AO UKR:UA HND:HN BDI:BI COL:CO SVN:SI GRC:GR LBN:LB SAU:SA LAO:LA CHL:CL TJK:TJ MOZ:MZ NER:NE ETH:ET '
                'KEN:KE MDG:MG CUB:CU COD:CD LVA:LV TUR:TR RUS:RU IRN:IR HKG:HK JOR:JO TUN:TN NOR:NO QAT:QA SYR:SY ARG:AR '
                'AFG:AF MUS:MU DJI:DJ CHE:CH YEM:YE NLD:NL DNK:DK CRI:CR ECU:EC ISL:IS SLE:SL LBR:LR KWT:KW GHA:GH UGA:UG '
                'PSE:PS ISR:IL TWN:TW PAK:PK FRA:FR AND:AD AUT:AT CHN:CN IDN:ID PER:PE VEN:VE NGA:NG GTM:GT KGZ:KG MDV:MV '
                'PRY:PY BWA:BW LKA:LK DZA:DZ GMB:GM DEU:DE GRL:GL')
            .split(' '))
      p.substring(0, 3): p.substring(4),
  };
}

/// Lo que cada gobierno decía la última vez, y lo que ha cambiado. Se guarda
/// en el almacén del centro.
class TravelBook {
  TravelBook(this.levels, this.pending, this.moves);
  static const partKey = 'cbrn:travel';

  /// Gobierno → país → código de nivel.
  final Map<String, Map<String, int>> levels;

  /// Cambios en masa que esperan a verse una segunda vez.
  final Map<String, Map<String, int>> pending;

  /// Cambios de los últimos 30 días, del más nuevo al más viejo.
  final List<TravelMove> moves;

  /// Más cambios de golpe que esto suele ser que la página ha cambiado de
  /// formato: se espera a verlo dos veces.
  static const massChange = 15;
  static const keep = Duration(days: 30);

  static TravelBook of(WatchStore s) {
    final j = s.part(partKey);
    Map<String, Map<String, int>> read(Object? m) => {
      if (m is Map)
        for (final e in m.entries)
          if (e.value case final Map v)
            '${e.key}': {
              for (final x in v.entries)
                if (x.value is num) '${x.key}': (x.value as num).toInt(),
            },
    };
    return TravelBook(
      read(j is Map ? j['l'] : null),
      read(j is Map ? j['p'] : null),
      [for (final m in (j is Map ? j['m'] as List? : null) ?? const []) ?TravelMove.fromJson(m)],
    );
  }

  void save(WatchStore s) =>
      s.setPart(partKey, {'l': levels, 'p': pending, 'm': [for (final m in moves) m.toJson()]});

  /// Apunta lo que dice [issuer] ahora. La primera vez solo se aprende.
  List<TravelMove> apply(TravelIssuer issuer, Map<String, TravelLevel> current, DateTime now) {
    final known = levels[issuer.name] ??= {};
    final changed = <TravelMove>[
      for (final e in current.entries)
        if (TravelLevel.of(known[e.key]) case final old? when old != e.value)
          TravelMove(issuer: issuer, country: e.key, from: old, to: e.value, at: now),
    ];
    final next = {for (final e in current.entries) e.key: e.value.code};
    if (changed.length > massChange) {
      final p = pending[issuer.name];
      final same = p != null && next.length == p.length && next.entries.every((e) => p[e.key] == e.value);
      if (!same) {
        pending[issuer.name] = next;
        return const [];
      }
    }
    pending.remove(issuer.name);
    known.addAll(next);
    moves
      ..insertAll(0, changed)
      ..removeWhere((m) => now.difference(m.at) > keep);
    if (moves.length > 120) moves.removeRange(120, moves.length);
    return changed;
  }
}

class TravelMove {
  const TravelMove({required this.issuer, required this.country, required this.from, required this.to, required this.at});
  final TravelIssuer issuer;
  final String country;
  final TravelLevel from;
  final TravelLevel to;
  final DateTime at;

  bool get up => to.compare(from) > 0;
  String get countryName => Countries.byCode(country)?.name ?? country;
  String get id => 'cbrn:travel:${issuer.name}:$country';

  String get title => '${issuer.label} ${up ? 'endurece' : 'suaviza'} su consejo de viaje a $countryName: ${to.label}';

  CostlyMove get move => CostlyMove(
    id: id,
    kind: CostlyKind.travel,
    issuer: issuer.label,
    title: title,
    detail: 'Antes: ${from.label}.',
    at: at,
    places: {country},
    url: issuer.source.url,
    up: up,
  );

  Map<String, Object?> toJson() => {
    'i': issuer.name,
    'c': country,
    'f': from.code,
    't': to.code,
    'at': at.toIso8601String(),
  };

  static TravelMove? fromJson(Object? j) {
    if (j is! Map) return null;
    final i = TravelIssuer.values.where((x) => x.name == j['i']).firstOrNull;
    final f = TravelLevel.of(j['f']), t = TravelLevel.of(j['t']);
    final at = DateTime.tryParse('${j['at']}');
    return i == null || f == null || t == null || at == null
        ? null
        : TravelMove(issuer: i, country: '${j['c']}', from: f, to: t, at: at);
  }
}

/// Un gobierno que lo da todo en una o pocas respuestas (EE. UU., Alemania,
/// Países Bajos).
class TravelCollector implements Collector {
  TravelCollector(this.issuer, this.uris, this.parse, {required this.atLeast, this.speed = Speed.heavy});
  final TravelIssuer issuer;
  final List<Uri> uris;
  final Map<String, TravelLevel> Function(Object? json) parse;

  /// Menos países que esto: la respuesta no está entera.
  final int atLeast;
  @override
  final Speed speed;

  static final usa = TravelCollector(
    TravelIssuer.us,
    [Uri.parse('https://cadataapi.state.gov/api/TravelAdvisories')],
    TravelParse.us,
    atLeast: 100,
  );
  static final germany = TravelCollector(
    TravelIssuer.de,
    [Uri.parse('https://www.auswaertiges-amt.de/opendata/travelwarning')],
    TravelParse.de,
    atLeast: 100,
  );

  /// Unos 200 kB en dos páginas: una vez al día.
  static final netherlands = TravelCollector(
    TravelIssuer.nl,
    [
      for (final offset in const [0, 200])
        Uri.parse(
          'https://opendata.nederlandwereldwijd.nl/v2/sources/nederlandwereldwijd/infotypes/traveladvice'
          '?output=json&rows=200&offset=$offset',
        ),
    ],
    TravelParse.nl,
    atLeast: 100,
    speed: Speed.daily,
  );

  @override
  String get id => issuer.source.id;
  @override
  List<IntelSource> get sources => [issuer.source];
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final got = <String, TravelLevel>{};
    for (final u in uris) {
      got.addAll(parse(await c.net.json(u)));
    }
    if (got.length < atLeast) throw WatchNetError('Respuesta incompleta (${got.length} países)');
    TravelBook.of(c.store)
      ..apply(issuer, got, c.now)
      ..save(c.store);
    return const [];
  }
}

/// Países que se siguen de uno en uno donde no hay una lista completa.
abstract final class TravelFocus {
  /// Código → (nombre en gov.uk, nombre en neerlandés, página belga).
  static const pages = <String, (String, String, String)>{
    'UA': ('ukraine', 'Oekraïne', 'oekraine/reizen-naar-oekraine-reisadvies/laatste-update-oekraine'),
    'RU': ('russia', 'Rusland', 'rusland/reizen-naar-rusland-reisadvies/laatste-update-rusland'),
    'BY': ('belarus', 'Belarus', 'belarus/reizen-naar-belarus-reisadvies/laatste-update-belarus'),
    'MD': ('moldova', 'Moldavië', 'moldavie/reizen-naar-moldavie-reisadvies/laatste-update-voor-moldavie'),
    'PL': ('poland', 'Polen', 'polen/reizen-naar-polen-reisadvies/laatste-update-polen'),
    'LT': ('lithuania', 'Litouwen', 'litouwen/reizen-naar-litouwen-reisadvies/laatste-update-litouwen'),
    'LV': ('latvia', 'Letland', 'letland/reizen-naar-letland-reisadvies/laatste-update-letland'),
    'EE': ('estonia', 'Estland', 'estland/reizen-naar-estland-reisadvies/laatste-update-estland'),
    'FI': ('finland', 'Finland', 'finland/reizen-naar-finland-reisadvies/laatste-update-finland'),
    'RO': ('romania', 'Roemenië', 'roemenie/reizen-naar-roemenie-reisadvies/laatste-update-roemenie'),
    'GE': ('georgia', 'Georgië', 'georgie/reizen-naar-georgie-reisadvies/laatste-update-georgie'),
    'RS': ('serbia', 'Servië', 'servie/reizen-naar-servie-reisadvies/laatste-update-servie'),
    'TR': ('turkey', 'Turkije', 'turkije/reizen-naar-turkije-reisadvies/laatste-update-turkije'),
    'IL': ('israel', 'Israël', 'israel/reizen-naar-israel-reisadvies/laatste-update-israel'),
    'LB': ('lebanon', 'Libanon', 'libanon/reizen-naar-libanon-reisadvies/laatste-update-libanon'),
    'IR': ('iran', 'Iran', 'iran/reizen-naar-iran-reisadvies/laatste-update-iran'),
    'TW': ('taiwan', 'Taiwan', 'taiwan/reizen-naar-taiwan-reisadvies/laatste-update-taiwan'),
  };
}

/// Reino Unido: la lista dice qué páginas han cambiado; solo se leen esas.
class UkTravelCollector implements Collector {
  static final index = Uri.parse('https://www.gov.uk/api/content/foreign-travel-advice');
  static const seenKey = 'cbrn:travel:uk';
  static const perRound = 6;

  @override
  String get id => CbrnSources.travelUk.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.travelUk];
  @override
  Speed get speed => Speed.heavy;
  @override
  bool get heavy => false;

  /// Nombre de la página → cuándo cambió.
  static Map<String, String> updates(Object? j) {
    final l = j is Map ? j['links'] : null;
    return {
      for (final e in (l is Map ? l['children'] as List? : null) ?? const [])
        if (e is Map && e['base_path'] is String) '${e['base_path']}'.split('/').last: '${e['public_updated_at']}',
    };
  }

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final up = updates(await c.net.json(index));
    if (up.length < 100) throw const WatchNetError('Lista de países incompleta');
    final j = c.store.part(seenKey);
    final seen = <String, Object?>{if (j is Map) for (final e in j.entries) '${e.key}': e.value};
    final book = TravelBook.of(c.store);
    final got = <String, TravelLevel>{};
    WatchNetError? failed;
    final due = [
      for (final e in TravelFocus.pages.entries)
        if (up[e.value.$1] case final at? when seen[e.key] != at) (cc: e.key, slug: e.value.$1, at: at),
    ];
    for (final d in due.take(perRound)) {
      try {
        final l = TravelParse.uk(await c.net.json(Uri.parse('$index/${d.slug}')));
        if (l == null) continue;
        got[d.cc] = l;
        seen[d.cc] = d.at;
      } on WatchNetError catch (e) {
        failed = e;
      }
    }
    if (got.isEmpty && failed != null) throw failed;
    if (got.isNotEmpty) {
      book
        ..apply(TravelIssuer.uk, got, c.now)
        ..save(c.store);
      c.store.setPart(seenKey, seen);
    }
    return const [];
  }
}

/// Bélgica: una página por país, unas pocas por vuelta y por turno.
class BeTravelCollector implements Collector {
  static const turnKey = 'cbrn:travel:be';
  static const perRound = 4;
  static Uri page(String path) => Uri.parse('https://diplomatie.belgium.be/nl/landen/$path');

  @override
  String get id => CbrnSources.travelBe.id;
  @override
  List<IntelSource> get sources => const [CbrnSources.travelBe];
  @override
  Speed get speed => Speed.heavy;
  @override
  bool get heavy => false;

  @override
  Future<List<Observation>> collect(CollectContext c) async {
    final all = TravelFocus.pages.entries.toList();
    final turn = ((c.store.part(turnKey) as num?)?.toInt() ?? 0) % all.length;
    final got = <String, TravelLevel>{};
    WatchNetError? failed;
    for (var i = 0; i < perRound; i++) {
      final e = all[(turn + i) % all.length];
      try {
        final l = TravelParse.be(await c.net.text(page(e.value.$3), accept: 'text/html'), e.value.$2);
        if (l != null) got[e.key] = l;
      } on WatchNetError catch (x) {
        failed = x;
      }
    }
    c.store.setPart(turnKey, (turn + perRound) % all.length);
    if (got.isEmpty) throw failed ?? const WatchNetError('Página sin consejo legible');
    TravelBook.of(c.store)
      ..apply(TravelIssuer.be, got, c.now)
      ..save(c.store);
    return const [];
  }
}
