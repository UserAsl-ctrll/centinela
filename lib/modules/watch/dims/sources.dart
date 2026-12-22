import '../../../core/watch.dart';

/// Las fuentes de las dimensiones nuevas, con su bloque y fiabilidad
/// Admiralty razonada.
abstract final class DimSources {
  static const arxiv = IntelSource(
    id: 'dims:arxiv',
    name: 'arXiv (robótica e IA)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.b,
    url: 'https://arxiv.org',
    license: 'Metadatos abiertos (título, resumen y enlace)',
  );
  static const hn = IntelSource(
    id: 'dims:hn',
    name: 'Hacker News (búsqueda Algolia)',
    bloc: Bloc.us,
    kind: WatchSourceKind.osint,
    reliability: Reliability.c,
    url: 'https://news.ycombinator.com',
  );
  static const openai = IntelSource(
    id: 'dims:openai',
    name: 'OpenAI (noticias)',
    bloc: Bloc.us,
    kind: WatchSourceKind.media,
    reliability: Reliability.c,
    url: 'https://openai.com/news',
    license: 'Titular y enlace · afirmación corporativa',
  );
  static const deepmind = IntelSource(
    id: 'dims:deepmind',
    name: 'Google DeepMind (blog)',
    bloc: Bloc.us,
    kind: WatchSourceKind.media,
    reliability: Reliability.c,
    url: 'https://deepmind.google/blog',
    license: 'Titular y enlace · afirmación corporativa',
  );
  static const huggingface = IntelSource(
    id: 'dims:hf',
    name: 'Hugging Face (blog)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.media,
    reliability: Reliability.c,
    url: 'https://huggingface.co/blog',
    license: 'Titular y enlace · afirmación corporativa',
  );
  static const energyCharts = IntelSource(
    id: 'dims:energycharts',
    name: 'Energy-Charts (Fraunhofer ISE)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.a,
    url: 'https://energy-charts.info',
    country: 'DE',
    license: 'Precios de BE: uso privado e interno; atribución energy-charts.info',
  );
  static const agsi = IntelSource(
    id: 'dims:agsi',
    name: 'GIE AGSI (gas almacenado)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.a,
    url: 'https://agsi.gie.eu',
    license: 'Datos abiertos con clave gratuita',
  );
  static const kev = IntelSource(
    id: 'dims:kev',
    name: 'CISA KEV (vulnerabilidades explotadas)',
    bloc: Bloc.us,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.cisa.gov/known-exploited-vulnerabilities-catalog',
    country: 'US',
    license: 'Dominio público (EE. UU.)',
  );
  // Prensa especializada en ciberseguridad: hackeos masivos, ransomware,
  // filtraciones y DDoS el mismo día (los CERT tardan más y no lo cuentan todo).
  static const theRecord = IntelSource(
    id: 'dims:cyber-record',
    name: 'The Record (Recorded Future News)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.media,
    reliability: Reliability.b,
    url: 'https://therecord.media',
  );
  static const bleeping = IntelSource(
    id: 'dims:cyber-bleeping',
    name: 'BleepingComputer',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.media,
    reliability: Reliability.b,
    url: 'https://www.bleepingcomputer.com',
  );
  static const securityWeek = IntelSource(
    id: 'dims:cyber-securityweek',
    name: 'SecurityWeek',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.media,
    reliability: Reliability.b,
    url: 'https://www.securityweek.com',
  );
  static const hackerNews = IntelSource(
    id: 'dims:cyber-thn',
    name: 'The Hacker News',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.media,
    reliability: Reliability.c,
    url: 'https://thehackernews.com',
  );
  static const certEu = IntelSource(
    id: 'dims:certeu',
    name: 'CERT-EU (avisos de seguridad)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://cert.europa.eu/publications/security-advisories/',
  );
  static const ccb = IntelSource(
    id: 'dims:ccb',
    name: 'CCB Bélgica (avisos)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://ccb.belgium.be/advisories',
    country: 'BE',
  );
  static const ransomware = IntelSource(
    id: 'dims:ransomware',
    name: 'Ransomware.live (reivindicaciones)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.osint,
    reliability: Reliability.c,
    url: 'https://www.ransomware.live',
    license: 'Solo recuentos (sin nombres de víctimas)',
  );
  static const cloudflare = IntelSource(
    id: 'dims:cloudflare',
    name: 'Cloudflare Radar (cortes)',
    bloc: Bloc.us,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.b,
    url: 'https://radar.cloudflare.com',
    license: 'CC BY-NC 4.0 · clave gratuita opcional',
  );
  static const launches = IntelSource(
    id: 'dims:ll2',
    name: 'Launch Library 2 (lanzamientos)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.b,
    url: 'https://thespacedevs.com/llapi',
  );
  static const swpc = IntelSource(
    id: 'dims:swpc',
    name: 'NOAA SWPC (clima espacial)',
    bloc: Bloc.us,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.swpc.noaa.gov',
    country: 'US',
    license: 'Dominio público (EE. UU.)',
  );
  static const polymarket = IntelSource(
    id: 'dims:polymarket',
    name: 'Polymarket (mercado de predicción)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.market,
    reliability: Reliability.d,
    url: 'https://polymarket.com',
    license: 'Solo lectura',
  );
  static const manifold = IntelSource(
    id: 'dims:manifold',
    name: 'Manifold (mercado de predicción, dinero ficticio)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.market,
    reliability: Reliability.e,
    url: 'https://manifold.markets',
    license: 'Solo lectura',
  );
}
