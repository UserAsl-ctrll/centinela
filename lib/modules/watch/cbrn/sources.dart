import '../../../core/watch.dart';

/// Fuentes de la parte de radiación, química y biológica. Todas se vieron
/// responder con datos recientes (ver docs/FUENTES_NRBQ.md).
abstract final class CbrnSources {
  static const telerad = IntelSource(
    id: 'cbrn-telerad',
    name: 'Telerad (FANC, Bélgica)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.a,
    url: 'https://www.telerad.be',
    country: 'BE',
    lang: 'nl',
    license: 'Gratis, citando la fuente y solo para uso personal. Para distribuir o cobrar, pedir permiso a la FANC',
  );
  static const bfs = IntelSource(
    id: 'cbrn-bfs',
    name: 'Red ODL (BfS, Alemania)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.a,
    url: 'https://odlinfo.bfs.de/ODL/EN/home/home_node.html',
    country: 'DE',
    lang: 'de',
    license: 'Datos abiertos del BfS (dl-de/by-2-0, citar)',
  );
  static const stuk = IntelSource(
    id: 'cbrn-stuk',
    name: 'STUK (Finlandia)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.a,
    url: 'https://stuk.fi/en/radiation-today',
    country: 'FI',
    license: 'CC BY 4.0 (FMI y STUK)',
  );
  /// Solo se consulta cuando hay una subida que comprobar, así que casi siempre
  /// «responde» sin tocar la red. Por eso su id no empieza por `cbrn`: no debe
  /// contar como que la capa se ve ni como que hay internet.
  static const rain = IntelSource(
    id: 'aux-rain',
    name: 'Lluvia reciente (Open-Meteo)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.sensor,
    reliability: Reliability.b,
    url: 'https://open-meteo.com',
    license: 'CC BY 4.0; el servicio gratuito es solo para uso no comercial',
  );
  static const cap = IntelSource(
    id: 'cbrn-cap',
    name: 'BE-Alert y avisos oficiales alrededor de Bélgica (servidor de KDE)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.be-alert.be',
    country: 'BE',
    lang: 'nl',
    license: 'Avisos públicos CAP; la licencia depende de cada emisor',
  );
  static const nlAlert = IntelSource(
    id: 'cbrn-nlalert',
    name: 'NL-Alert (Países Bajos)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://actueel.nl-alert.nl',
    country: 'NL',
    lang: 'nl',
    license: 'CC0 en la web de NL-Alert',
  );
  static const ukAlert = IntelSource(
    id: 'cbrn-ukalert',
    name: 'Emergency Alerts (Reino Unido)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.gov.uk/alerts',
    country: 'GB',
    license: 'Open Government Licence',
  );
  static const iaea = IntelSource(
    id: 'cbrn-iaea',
    name: 'Organismo Internacional de Energía Atómica (OIEA)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.iaea.org',
  );
  static const opcw = IntelSource(
    id: 'cbrn-opcw',
    name: 'Organización para la Prohibición de las Armas Químicas (OPAQ)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.opcw.org',
  );
  static const who = IntelSource(
    id: 'cbrn-who',
    name: 'Brotes (Organización Mundial de la Salud)',
    bloc: Bloc.intl,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.who.int/emergencies/disease-outbreak-news',
    license: 'CC BY-NC-SA 3.0 IGO: no comercial; aquí, titular y enlace',
  );
  static const ecdc = IntelSource(
    id: 'cbrn-ecdc',
    name: 'Centro Europeo para el Control de Enfermedades (ECDC)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.ecdc.europa.eu/en',
  );
  static const travelUk = IntelSource(
    id: 'cbrn-travel-uk',
    name: 'Consejos de viaje del Reino Unido (FCDO)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.gov.uk/foreign-travel-advice',
    country: 'GB',
    license: 'Open Government Licence v3.0',
  );
  static const travelNl = IntelSource(
    id: 'cbrn-travel-nl',
    name: 'Consejos de viaje de Países Bajos',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.nederlandwereldwijd.nl/reisadvies',
    country: 'NL',
    lang: 'nl',
    license: 'Datos abiertos del Gobierno; condiciones no leídas',
  );
  static const travelUs = IntelSource(
    id: 'cbrn-travel-us',
    name: 'Consejos de viaje de Estados Unidos',
    bloc: Bloc.us,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://travel.state.gov',
    country: 'US',
    license: 'Obra del Gobierno de EE. UU.; condiciones no leídas',
  );
  static const travelDe = IntelSource(
    id: 'cbrn-travel-de',
    name: 'Avisos de viaje de Alemania',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.auswaertiges-amt.de/de/ReiseUndSicherheit',
    country: 'DE',
    lang: 'de',
    license: 'Datos abiertos del ministerio; condiciones no leídas',
  );
  static const travelBe = IntelSource(
    id: 'cbrn-travel-be',
    name: 'Consejos de viaje de Bélgica',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://diplomatie.belgium.be/nl/reisadviezen',
    country: 'BE',
    lang: 'nl',
    license: 'CC0',
  );
  static const easa = IntelSource(
    id: 'cbrn-easa',
    name: 'Zonas de conflicto para la aviación (EASA)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.a,
    url: 'https://www.easa.europa.eu/en/domains/air-operations/czibs',
  );
  static const jwc = IntelSource(
    id: 'cbrn-jwc',
    name: 'Zonas de riesgo de guerra para barcos (Joint War Committee, Londres)',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://lmalloyds.com/specialist-areas/underwriting/listed-areas/',
    country: 'GB',
    license: 'Documento público; solo citamos su número y enlazamos',
  );
}
