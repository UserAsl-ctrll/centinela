import '../../core/channels.dart';

/// Los canales que sigue el centro de serie: públicos, activos (comprobado el
/// 22-12-2026) y de todas las partes, para contrastar. La etiqueta de lado sale
/// de cómo se presenta cada canal, no de un juicio nuestro. El usuario quita los
/// que no quiera y añade los suyos.
///
/// Fuera a propósito: medios con emisión prohibida en la UE (ver
/// `EuSanctions`), canales que suplantan a otros, los que llevan meses sin
/// publicar y los de propaganda racista declarada.
abstract final class ChannelCatalog {
  static const all = <ChannelInfo>[
    // ── Ucrania y Rusia ──
    ChannelInfo(
      id: 'DeepStateUA',
      title: 'DeepState',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      note: 'Analistas ucranianos; publican el mapa del frente',
    ),
    ChannelInfo(
      id: 'kpszsu',
      title: 'Fuerza Aérea de Ucrania',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      official: true,
      note: 'Alertas de misiles y drones, derribos',
    ),
    ChannelInfo(
      id: 'operativnoZSU',
      title: 'Operativo ZSU',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      note: 'Noticias del frente, lado ucraniano',
    ),
    ChannelInfo(
      id: 'Tsaplienko',
      title: 'Tsaplienko',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      note: 'Periodista de guerra ucraniano',
    ),
    ChannelInfo(
      id: 'UkraineNow',
      title: 'Ukraine NOW',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      note: 'Última hora de Ucrania',
    ),
    ChannelInfo(
      id: 'kyivindependent_official',
      title: 'The Kyiv Independent',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      note: 'Diario ucraniano en inglés',
    ),
    ChannelInfo(
      id: 'ukrinform_news',
      title: 'Ukrinform',
      side: ChannelSide.ukraine,
      area: ChannelArea.ukraine,
      official: true,
      note: 'Agencia estatal de noticias de Ucrania',
    ),
    ChannelInfo(
      id: 'mod_russia_en',
      title: 'Ministerio de Defensa de Rusia',
      side: ChannelSide.russia,
      area: ChannelArea.ukraine,
      official: true,
      note: 'Partes oficiales rusos, en inglés',
    ),
    ChannelInfo(
      id: 'rybar',
      title: 'Rybar',
      side: ChannelSide.russia,
      area: ChannelArea.ukraine,
      note: 'Bloguero militar ruso; mapas y análisis',
    ),
    ChannelInfo(
      id: 'dva_majors',
      title: 'Dva Mayora',
      side: ChannelSide.russia,
      area: ChannelArea.ukraine,
      note: 'Blogueros militares rusos',
    ),
    ChannelInfo(
      id: 'wargonzo',
      title: 'WarGonzo',
      side: ChannelSide.russia,
      area: ChannelArea.ukraine,
      note: 'Corresponsal de guerra ruso',
    ),
    ChannelInfo(
      id: 'meduzalive',
      title: 'Meduza',
      side: ChannelSide.russianIndependent,
      area: ChannelArea.ukraine,
      note: 'Medio ruso independiente, en el exilio',
    ),
    ChannelInfo(
      id: 'bbcrussian',
      title: 'BBC en ruso',
      side: ChannelSide.russianIndependent,
      area: ChannelArea.ukraine,
      note: 'Servicio ruso de la BBC',
    ),
    ChannelInfo(
      id: 'militarysummary',
      title: 'Military Summary',
      side: ChannelSide.aggregator,
      area: ChannelArea.ukraine,
      note: 'Resúmenes del frente de las dos partes',
    ),
    ChannelInfo(
      id: 'wartranslated',
      title: 'WarTranslated',
      side: ChannelSide.aggregator,
      area: ChannelArea.ukraine,
      note: 'Traduce y archiva vídeos de las dos partes',
    ),
    ChannelInfo(
      id: 'liveuamap',
      title: 'Liveuamap',
      side: ChannelSide.aggregator,
      area: ChannelArea.ukraine,
      note: 'Sucesos con sitio en el mapa',
    ),
    ChannelInfo(
      id: 'intelslava',
      title: 'Intel Slava',
      side: ChannelSide.proRussia,
      area: ChannelArea.world,
      note: 'Agregador ruso de conflictos',
    ),
    // ── Oriente Medio ──
    ChannelInfo(
      id: 'idfofficial',
      title: 'Ejército de Israel',
      side: ChannelSide.israel,
      area: ChannelArea.middleEast,
      official: true,
      note: 'Canal oficial de las FDI',
    ),
    ChannelInfo(
      id: 'englishabuali',
      title: 'Abu Ali Express',
      side: ChannelSide.israel,
      area: ChannelArea.middleEast,
      note: 'Analista israelí sobre el mundo árabe, en inglés',
    ),
    ChannelInfo(
      id: 'QudsNen',
      title: 'Quds News Network',
      side: ChannelSide.palestine,
      area: ChannelArea.middleEast,
      note: 'Red de noticias palestina, en inglés',
    ),
    ChannelInfo(
      id: 'LebUpdate',
      title: 'Lebanese News and Updates',
      side: ChannelSide.lebanon,
      area: ChannelArea.middleEast,
      note: 'Líbano y los conflictos de la región',
    ),
    ChannelInfo(
      id: 'Middle_East_Spectator',
      title: 'Middle East Spectator',
      side: ChannelSide.multipolar,
      area: ChannelArea.middleEast,
      note: '«Independiente, pero no imparcial», dice de sí mismo',
    ),
    // ── Mundo ──
    ChannelInfo(
      id: 'ClashReport',
      title: 'Clash Report',
      side: ChannelSide.aggregator,
      area: ChannelArea.world,
      note: 'Última hora de los conflictos del mundo',
    ),
    ChannelInfo(
      id: 'BellumActaNews',
      title: 'Bellum Acta',
      side: ChannelSide.aggregator,
      area: ChannelArea.world,
      note: 'Agregador de crisis; se define de derechas',
    ),
    ChannelInfo(
      id: 'osintdefender',
      title: 'OSINTdefender',
      side: ChannelSide.aggregator,
      area: ChannelArea.world,
      note: 'Última hora y OSINT',
    ),
    ChannelInfo(
      id: 'DDGeopolitics',
      title: 'DD Geopolitics',
      side: ChannelSide.multipolar,
      area: ChannelArea.world,
      note: 'Geopolítica «multipolar»',
    ),
  ];

  /// Nombre de canal válido en t.me: 5-32 letras, cifras o «_».
  static final _name = RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$');

  /// «@canal», «t.me/canal», «https://t.me/s/canal/123» → «canal»; null si no vale.
  static String? parseName(String input) {
    var s = input.trim();
    s = s.replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'^(www\.)?(t|telegram)\.me/'), '');
    s = s.replaceFirst(RegExp(r'^s/'), '').replaceFirst('@', '').split(RegExp(r'[/?#]')).first;
    return _name.hasMatch(s) ? s : null;
  }
}
