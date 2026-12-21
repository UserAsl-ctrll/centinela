import '../../../core/watch.dart';
import '../common/chain.dart';
import '../common/feed.dart';
import '../common/gdelt.dart';
import '../common/routes.dart';
import 'classify.dart';

/// Ministerios de Defensa, la OTAN y fuentes oficiales del flanco que no
/// tienen un RSS que funcione: se leen POR OTRAS VÍAS (mapa del sitio,
/// página de noticias, canal oficial de Telegram) con GDELT como último
/// respaldo. Cada fuente prueba sus vías en orden (ver [ChainCollector]).
///
/// Comprobado el 21-12-2026 (respuesta y fechas de diciembre de 2026):
/// - Defensa de Polonia (gov.pl, página), Letonia (mod.gov.lv/en, página),
///   Noruega (regjeringen.no, página), Moldavia (army.md, RSS), Suecia
///   (Försvarsmakten, mapa del sitio), Fuerza Aérea de Ucrania, Defensa de
///   Rusia y de Bielorrusia (Telegram).
/// - OTAN (nato.int, SHAPE, AIRCOM, MARCOM): webs que se pintan con
///   JavaScript, sin enlaces en el HTML; su RSS sirve una copia de 2022 y su
///   sitemap (2,5 MB) no ordena por fecha. Se leen por GDELT.
/// - ISW: su web rechaza a los lectores automáticos; RSS de WordPress por
///   confirmar y GDELT.
/// - Defensa de Finlandia y Guardia de Fronteras, Bulgaria: sus webs no
///   respondieron a la comprobación; vías probables y GDELT. La salud de
///   la fuente dirá cuál funciona.
/// - sahasec.org/tracker: se pinta con JavaScript, sin datos públicos (ni
///   en su API de WordPress) ni licencia; no se usa.
/// - Mando Operativo polaco (wojsko-polskie.pl/dorsz) y mil.ru: la
///   comprobación quedó pendiente de permiso; solo GDELT (y mil.ru suele
///   bloquear desde la UE).
///
/// Fiabilidad (Admiralty), con el criterio de las demás fuentes:
/// - Ministerios de la UE/OTAN y la OTAN: B (normalmente fiables sobre sus
///   propios hechos: incursiones, maniobras, detenciones).
/// - Fuerza Aérea de Ucrania: B (sus avisos de drones hacia Moldavia,
///   Rumanía o Polonia suelen confirmarlos esos países; es parte en guerra).
/// - Defensa de Rusia y de Bielorrusia: C (fiables para saber qué dicen;
///   sobre incidentes con la OTAN tienen un historial de negaciones y cifras
///   que otros desmienten).
/// - ISW: B (centro de análisis con método público y fuentes citadas).
abstract final class Ministries {
  // ── Fuentes ────────────────────────────────────────────────────────────

  static IntelSource _official(String id, String name, String url, String? country, String lang, {Bloc bloc = Bloc.euNato, Reliability r = Reliability.b}) =>
      IntelSource(
        id: id,
        name: name,
        bloc: bloc,
        kind: WatchSourceKind.official,
        reliability: r,
        url: url,
        country: country,
        lang: lang,
      );

  static final nato = _official('east-nato', 'OTAN (sala de prensa)', 'https://www.nato.int/en/news-and-events', null, 'en');
  static final shape = _official('east-shape', 'OTAN: Mando de Operaciones (SHAPE)', 'https://shape.nato.int', null, 'en');
  static final aircom = _official('east-aircom', 'OTAN: Mando Aéreo (AIRCOM)', 'https://ac.nato.int', null, 'en');
  static final marcom = _official('east-marcom', 'OTAN: Mando Marítimo (MARCOM)', 'https://mc.nato.int', null, 'en');
  static const isw = IntelSource(
    id: 'east-isw',
    name: 'Institute for the Study of War (ISW)',
    bloc: Bloc.us,
    kind: WatchSourceKind.thinkTank,
    reliability: Reliability.b,
    url: 'https://understandingwar.org',
    country: 'US',
  );
  static final pl = _official('east-mon-pl', 'Ministerio de Defensa de Polonia', 'https://www.gov.pl/web/obrona-narodowa', 'PL', 'pl');
  static final plOps = _official(
    'east-dorsz-pl',
    'Mando Operativo de las Fuerzas Armadas de Polonia',
    'https://www.wojsko-polskie.pl/dorsz/',
    'PL',
    'pl',
  );
  static final lv = _official('east-mod-lv', 'Ministerio de Defensa de Letonia', 'https://www.mod.gov.lv/en', 'LV', 'en');
  static final fi = _official('east-defmin-fi', 'Ministerio de Defensa de Finlandia', 'https://www.defmin.fi/en', 'FI', 'en');
  static final fiBorder = _official('east-raja-fi', 'Guardia de Fronteras de Finlandia', 'https://raja.fi/en', 'FI', 'en');
  static final se = _official('east-fm-se', 'Fuerzas Armadas de Suecia (Försvarsmakten)', 'https://www.forsvarsmakten.se', 'SE', 'sv');
  static final no = _official('east-fd-no', 'Ministerio de Defensa de Noruega', 'https://www.regjeringen.no/en/dep/fd/id380/', 'NO', 'en');
  static final md = _official('east-army-md', 'Ministerio de Defensa de Moldavia', 'https://www.army.md', 'MD', 'ro', bloc: Bloc.intl);
  static final bg = _official('east-mod-bg', 'Ministerio de Defensa de Bulgaria', 'https://www.mod.bg/en/', 'BG', 'en');
  static final uaAir = _official(
    'east-kpszsu',
    'Fuerza Aérea de Ucrania (canal oficial)',
    'https://t.me/s/kpszsu',
    null,
    'uk',
    bloc: Bloc.intl,
  );
  static final ruMod = _official(
    'east-mod-ru',
    'Ministerio de Defensa de Rusia (canal oficial)',
    'https://t.me/s/mod_russia',
    'RU',
    'ru',
    bloc: Bloc.russia,
    r: Reliability.c,
  );
  static final byMod = _official(
    'east-mod-by',
    'Ministerio de Defensa de Bielorrusia (canal oficial)',
    'https://t.me/s/modmilby',
    'BY',
    'ru',
    bloc: Bloc.russia,
    r: Reliability.c,
  );

  // ── Filtros ────────────────────────────────────────────────────────────

  /// De lo que no es del flanco (agencias, partes de guerra), solo lo que el
  /// clasificador reconoce.
  static bool flank(SourceItem i, {Set<String> countries = const {}, bool official = false}) =>
      EastClassifier.read(i.title, summary: i.summary, countries: countries, official: official) != null;

  /// Fuerza Aérea de Ucrania: solo los avisos que tocan las fronteras con
  /// la OTAN y Moldavia (drones hacia Polonia, Rumanía, Moldavia…), no la
  /// guerra dentro de Ucrania.
  static final _uaBorder = RegExp(
    r'польщ|румун|молдов|угорщ|словаччин|білорус|кордон\S* з|повітрян\S* прост\S* (польщ|румун|молдов)|'
    r'poland|romania|moldova|hungary|slovakia',
    caseSensitive: false,
  );
  static bool uaBorder(String text) => _uaBorder.hasMatch(text);

  /// Defensa rusa: lo que mira hacia la OTAN y el Báltico (maniobras,
  /// avisos, Kaliningrado), no los partes del frente.
  static final _ruFlank = RegExp(
    r'нато|балтий|калининград|ленинградск\S* военн|московск\S* военн|учени|ядерн|финлянд|польш|эстони|латви|литв|'
    r'норвег|швеци|румын|молдав|nato|baltic',
    caseSensitive: false,
  );
  static bool ruFlank(String text) => _ruFlank.hasMatch(text);

  /// De dominios con todos los ministerios (regjeringen.no), solo lo de
  /// defensa o del flanco.
  static final _defence = RegExp(r'defen[cs]e|forsvar|military|armed forces|nato|security', caseSensitive: false);

  // ── Cadenas ────────────────────────────────────────────────────────────

  static List<ChainCollector> collectors(GdeltDomainPool pool) => [
    ChainCollector(
      source: nato,
      routes: [
        // El RSS antiguo: si vuelve a estar al día, se usa; si no, la cadena lo ve viejo.
        RssRoute(Uri.parse('https://www.nato.int/cps/rss/en/natohq/rssFeed.xsl/rssFeed.xml')),
        GdeltRoute(pool, 'nato.int', only: RegExp(r'^https?://(www\.)?nato\.int/')),
      ],
    ),
    ChainCollector(source: shape, routes: [GdeltRoute(pool, 'nato.int', only: RegExp(r'//shape\.nato\.int/'))]),
    ChainCollector(source: aircom, routes: [GdeltRoute(pool, 'nato.int', only: RegExp(r'//ac\.nato\.int/'))]),
    ChainCollector(source: marcom, routes: [GdeltRoute(pool, 'nato.int', only: RegExp(r'//mc\.nato\.int/'))]),
    ChainCollector(
      source: isw,
      speed: Speed.heavy,
      stale: const Duration(days: 3),
      routes: [
        RssRoute(Uri.parse('https://understandingwar.org/feed/')),
        GdeltRoute(pool, 'understandingwar.org'),
      ],
      keep: (i) => flank(i) || RegExp(r'russia|belarus|nato|baltic|hybrid|sabotage', caseSensitive: false).hasMatch(i.title),
    ),
    ChainCollector(
      source: pl,
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.gov.pl/web/obrona-narodowa'),
          link: RegExp(r'^https://www\.gov\.pl/web/obrona-narodowa/[a-z0-9]+(?:-[a-z0-9]+){3,}$'),
          needDate: true,
        ),
        HtmlListRoute(
          Uri.parse('https://www.gov.pl/web/obrona-narodowa/wiadomosci'),
          link: RegExp(r'^https://www\.gov\.pl/web/obrona-narodowa/[a-z0-9]+(?:-[a-z0-9]+){3,}$'),
          needDate: true,
        ),
      ],
    ),
    ChainCollector(
      source: plOps,
      routes: [GdeltRoute(pool, 'wojsko-polskie.pl', only: RegExp(r'/dorsz/'))],
    ),
    ChainCollector(
      source: lv,
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.mod.gov.lv/en'),
          link: RegExp(r'^https://www\.mod\.gov\.lv/en/news/[a-z0-9-]{12,}$'),
          order: DateOrder.mdy,
        ),
        HtmlListRoute(
          Uri.parse('https://www.mod.gov.lv/en/news'),
          link: RegExp(r'^https://www\.mod\.gov\.lv/en/news/[a-z0-9-]{12,}$'),
          order: DateOrder.mdy,
        ),
        GdeltRoute(pool, 'mod.gov.lv'),
      ],
    ),
    ChainCollector(
      source: fi,
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.defmin.fi/en'),
          link: RegExp(r'^https://(www\.)?defmin\.fi/(en/)?-/(\d+/)?[a-z0-9-]{12,}'),
          order: DateOrder.dmy,
        ),
        GdeltRoute(pool, 'defmin.fi'),
      ],
    ),
    ChainCollector(
      source: fiBorder,
      routes: [
        HtmlListRoute(
          Uri.parse('https://raja.fi/en/press-releases'),
          link: RegExp(r'^https://(www\.)?raja\.fi/(en/)?-/(\d+/)?[a-z0-9-]{12,}'),
          order: DateOrder.dmy,
        ),
        GdeltRoute(pool, 'raja.fi'),
      ],
    ),
    ChainCollector(
      source: se,
      speed: Speed.heavy, // el mapa del sitio pesa medio megabyte
      routes: [
        SitemapRoute(
          Uri.parse('https://www.forsvarsmakten.se/sv/sitemap.xml'),
          include: RegExp(r'/nyheter/[a-z0-9-]{8,}/?$'),
          titles: 5,
        ),
        HtmlListRoute(
          Uri.parse('https://www.forsvarsmakten.se/sv/aktuellt/'),
          link: RegExp(r'^https://www\.forsvarsmakten\.se/.*/nyheter/[a-z0-9-]{8,}/?$'),
        ),
        GdeltRoute(pool, 'forsvarsmakten.se'),
      ],
    ),
    ChainCollector(
      source: no,
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.regjeringen.no/en/dep/fd/id380/'),
          link: RegExp(r'^https://www\.regjeringen\.no/en/whats-new/[a-z0-9-]+/id\d+/?$'),
          order: DateOrder.dmy,
        ),
        GdeltRoute(
          pool,
          'regjeringen.no',
          keep: (i) => _defence.hasMatch(i.title) || flank(i, countries: const {'NO'}, official: true),
        ),
      ],
    ),
    ChainCollector(
      source: md,
      routes: [
        RssRoute(Uri.parse('https://www.army.md/ro/rss.xml')),
        HtmlListRoute(
          Uri.parse('https://www.army.md/'),
          link: RegExp(r'^https://(www\.)?army\.md/ro/comunicate-de-presa/[a-z0-9-]{8,}$'),
        ),
        GdeltRoute(pool, 'army.md'),
      ],
    ),
    ChainCollector(
      source: bg,
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.mod.bg/en/news.php'),
          link: RegExp(r'^https://(www\.)?mod\.bg/en/news\.php\?.*fn_id=\d+'),
        ),
        GdeltRoute(pool, 'mod.bg'),
      ],
    ),
    ChainCollector(
      source: uaAir,
      speed: Speed.fast, // los drones cruzan en minutos
      stale: const Duration(days: 2),
      routes: [TelegramRoute('kpszsu', keep: uaBorder)],
    ),
    ChainCollector(
      source: ruMod,
      stale: const Duration(days: 3),
      routes: [
        TelegramRoute('mod_russia', keep: ruFlank),
        GdeltRoute(pool, 'mil.ru', keep: (i) => ruFlank(i.title)),
      ],
    ),
    ChainCollector(
      source: byMod,
      stale: const Duration(days: 4),
      routes: [TelegramRoute('modmilby')],
      keep: (i) => flank(i, countries: const {'BY'}, official: true),
    ),
  ];
}

/// Ministerios de Exteriores para Voces (lo que dice cada gobierno), con
/// las mismas cadenas. Preparado para enchufarlo en la parte de Voces.
abstract final class ForeignMinistries {
  static const ruMfa = IntelSource(
    id: 'voice-mid-ru',
    name: 'Ministerio de Exteriores de Rusia (canal oficial)',
    bloc: Bloc.russia,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://t.me/s/MID_Russia',
    country: 'RU',
    lang: 'ru',
  );
  static const byMfa = IntelSource(
    id: 'voice-mfa-by',
    name: 'Ministerio de Exteriores de Bielorrusia (canal oficial)',
    bloc: Bloc.russia,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://t.me/s/BelarusMFA',
    country: 'BY',
    lang: 'ru',
  );
  static const plMfa = IntelSource(
    id: 'voice-msz-pl',
    name: 'Ministerio de Exteriores de Polonia',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://www.gov.pl/web/dyplomacja',
    country: 'PL',
    lang: 'pl',
  );

  static List<ChainCollector> collectors() => [
    ChainCollector(
      source: ruMfa,
      dimension: Dimension.voices,
      tags: const {'voices'},
      idPrefix: 'voice',
      routes: [TelegramRoute('MID_Russia')],
    ),
    ChainCollector(
      source: byMfa,
      dimension: Dimension.voices,
      tags: const {'voices'},
      idPrefix: 'voice',
      routes: [TelegramRoute('BelarusMFA')],
    ),
    ChainCollector(
      source: plMfa,
      dimension: Dimension.voices,
      tags: const {'voices'},
      idPrefix: 'voice',
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.gov.pl/web/dyplomacja'),
          link: RegExp(r'^https://www\.gov\.pl/web/dyplomacja/[a-z0-9]+(?:-[a-z0-9]+){2,}$'),
          needDate: true,
        ),
      ],
    ),
  ];
}
