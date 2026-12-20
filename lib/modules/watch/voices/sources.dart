import '../../../core/watch.dart';

enum FeedFormat { rss, telegram }

/// Una fuente que se escucha y dónde se lee.
class VoiceFeed {
  const VoiceFeed(this.source, this.url, {this.format = FeedFormat.rss});
  final IntelSource source;
  final String url;
  final FeedFormat format;
}

/// Quién se escucha, por bloques. Solo fuentes cuya dirección de feed está
/// documentada (directorios Feedspot/Feeder o la propia fuente); ninguna de
/// las sancionadas en la UE.
///
/// Fiabilidad (Admiralty), con el mismo criterio para todos:
/// - Gobiernos: B. Fiable para saber qué dice ese gobierno, no para saber
///   si es verdad (lo dice la etiqueta en pantalla).
/// - Medios públicos con independencia editorial reconocida: B.
/// - Agencias y medios estatales o alineados con un gobierno: C.
/// - Medios independientes y centros de análisis: C.
/// - Fuentes con dirección documentada solo indirectamente: D hasta que
///   respondan bien.
abstract final class VoiceSources {
  static IntelSource _s(
    String id,
    String name,
    Bloc bloc,
    WatchSourceKind kind,
    Reliability r,
    String url, {
    String? country,
    String lang = 'en',
  }) => IntelSource(id: id, name: name, bloc: bloc, kind: kind, reliability: r, url: url, country: country, lang: lang);

  static final all = <VoiceFeed>[
    // Rusia (no sancionadas: gobierno, Kremlin por su canal público, TASS, un centro de análisis)
    VoiceFeed(
      _s('kremlin', 'Kremlin (canal oficial en inglés)', Bloc.russia, WatchSourceKind.official, Reliability.b,
          'https://t.me/s/news_kremlin_eng', country: 'RU'),
      'https://t.me/s/news_kremlin_eng',
      format: FeedFormat.telegram,
    ),
    VoiceFeed(
      _s('ru-gov', 'Gobierno de Rusia', Bloc.russia, WatchSourceKind.official, Reliability.b, 'http://government.ru/en/',
          country: 'RU'),
      'http://government.ru/en/all/rss/',
    ),
    VoiceFeed(
      _s('tass', 'TASS', Bloc.russia, WatchSourceKind.agency, Reliability.c, 'https://tass.com', country: 'RU'),
      'https://tass.com/rss/v2.xml',
    ),
    VoiceFeed(
      _s('rga', 'Russia in Global Affairs', Bloc.russia, WatchSourceKind.thinkTank, Reliability.c,
          'https://eng.globalaffairs.ru', country: 'RU'),
      'https://eng.globalaffairs.ru/feed/',
    ),
    // China
    VoiceFeed(
      _s('cgtn', 'CGTN', Bloc.china, WatchSourceKind.media, Reliability.c, 'https://www.cgtn.com', country: 'CN'),
      'https://www.cgtn.com/subscribe/rss/section/world.xml',
    ),
    VoiceFeed(
      _s('china-org', 'China.org.cn', Bloc.china, WatchSourceKind.media, Reliability.c, 'http://www.china.org.cn',
          country: 'CN'),
      'http://www.china.org.cn/rss/1201719.xml',
    ),
    VoiceFeed(
      _s('ecns', 'China News Service (ECNS)', Bloc.china, WatchSourceKind.agency, Reliability.c, 'http://www.ecns.cn',
          country: 'CN'),
      'http://www.ecns.cn/rss/rss.xml',
    ),
    // Irán
    VoiceFeed(
      _s('mehr', 'Mehr News', Bloc.iran, WatchSourceKind.agency, Reliability.c, 'https://en.mehrnews.com', country: 'IR'),
      'https://en.mehrnews.com/rss',
    ),
    VoiceFeed(
      _s('tehrantimes', 'Tehran Times', Bloc.iran, WatchSourceKind.media, Reliability.c, 'https://www.tehrantimes.com',
          country: 'IR'),
      'https://www.tehrantimes.com/rss',
    ),
    // Turquía
    VoiceFeed(
      _s('tr-mfa', 'Ministerio de Exteriores de Turquía', Bloc.turkey, WatchSourceKind.official, Reliability.b,
          'https://www.mfa.gov.tr', country: 'TR'),
      'https://mfa.gov.tr/rss.en.mfa',
    ),
    VoiceFeed(
      _s('duvar', 'Duvar English', Bloc.turkey, WatchSourceKind.media, Reliability.c, 'https://www.duvarenglish.com',
          country: 'TR'),
      'https://www.duvarenglish.com/export/rss',
    ),
    // India
    VoiceFeed(
      _s('thehindu', 'The Hindu', Bloc.india, WatchSourceKind.media, Reliability.c, 'https://www.thehindu.com',
          country: 'IN'),
      'https://www.thehindu.com/news/international/feeder/default.rss',
    ),
    // Mundo árabe
    VoiceFeed(
      _s('aljazeera', 'Al Jazeera', Bloc.arab, WatchSourceKind.media, Reliability.c, 'https://www.aljazeera.com',
          country: 'QA'),
      'https://www.aljazeera.com/xml/rss/all.xml',
    ),
    VoiceFeed(
      _s('arabnews', 'Arab News', Bloc.arab, WatchSourceKind.media, Reliability.c, 'https://www.arabnews.com',
          country: 'SA'),
      'https://www.arabnews.com/rss.xml',
    ),
    // UE y OTAN (incluye a los medios públicos europeos)
    VoiceFeed(
      _s('eu-council', 'Consejo de la UE', Bloc.euNato, WatchSourceKind.official, Reliability.b,
          'https://www.consilium.europa.eu'),
      'https://www.consilium.europa.eu/en/about-site/rss/rss-press-releases/',
    ),
    VoiceFeed(
      _s('bbc', 'BBC News', Bloc.euNato, WatchSourceKind.media, Reliability.b, 'https://www.bbc.com/news', country: 'GB'),
      'https://feeds.bbci.co.uk/news/world/rss.xml',
    ),
    VoiceFeed(
      _s('dw', 'Deutsche Welle', Bloc.euNato, WatchSourceKind.media, Reliability.b, 'https://www.dw.com', country: 'DE'),
      'https://rss.dw.com/rdf/rss-en-top',
    ),
    VoiceFeed(
      _s('france24', 'France 24', Bloc.euNato, WatchSourceKind.media, Reliability.b, 'https://www.france24.com',
          country: 'FR'),
      'https://www.france24.com/en/rss',
    ),
    VoiceFeed(
      _s('euronews', 'Euronews', Bloc.euNato, WatchSourceKind.media, Reliability.c, 'https://www.euronews.com'),
      'https://www.euronews.com/rss',
    ),
    VoiceFeed(
      _s('lemonde', 'Le Monde (en inglés)', Bloc.euNato, WatchSourceKind.media, Reliability.c,
          'https://www.lemonde.fr/en/', country: 'FR'),
      'https://www.lemonde.fr/en/international/rss_full.xml',
    ),
    // EE. UU.
    VoiceFeed(
      _s('us-state', 'Departamento de Estado de EE. UU.', Bloc.us, WatchSourceKind.official, Reliability.b,
          'https://www.state.gov', country: 'US'),
      'https://www.state.gov/rss-feed/press-releases/feed/',
    ),
    // América Latina
    VoiceFeed(
      _s('mercopress', 'MercoPress', Bloc.latam, WatchSourceKind.media, Reliability.c, 'https://en.mercopress.com',
          country: 'UY'),
      'https://en.mercopress.com/rss/',
    ),
    // África
    VoiceFeed(
      _s('africanews', 'Africanews', Bloc.africa, WatchSourceKind.media, Reliability.d, 'https://www.africanews.com'),
      'https://www.africanews.com/feed/rss',
    ),
    // Asia-Pacífico
    VoiceFeed(
      _s('asiatimes', 'Asia Times', Bloc.asia, WatchSourceKind.media, Reliability.c, 'https://asiatimes.com',
          country: 'HK'),
      'https://asiatimes.com/feed/',
    ),
  ];

  static final byId = {for (final f in all) f.source.id: f};
}
