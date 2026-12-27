/// Los tableros donde se juega la partida: zonas y asuntos que se leen juntos,
/// crucen las fronteras que crucen. Son la razón de que Centinela enseñe
/// «Presión sobre el flanco este» y no «noticias de Polonia».
library;

import 'situation.dart';
import 'situation_signals.dart';

class Theatre {
  const Theatre({
    required this.id,
    required this.title,
    required this.stakes,
    required this.couldMean,
    this.core = const {},
    this.side = const {},
    this.organizations = const {},
    this.chokepoints = const {},
    this.reach = 0,
    this.severity = 2,
  });
  final String id;
  final String title;

  /// Qué se juega ahí, en una frase.
  final String stakes;

  /// Cómo podría llegar a tu casa si va a más. Es una posibilidad, no un
  /// pronóstico: se enseña siempre con su «si».
  final String couldMean;

  /// Los países del tablero, y los que juegan en él sin estar en el sitio.
  final Set<String> core;
  final Set<String> side;
  final Set<String> organizations;
  final Set<String> chokepoints;

  /// Lo cerca que toca a Europa aunque pase lejos (1: energía, comercio).
  final int reach;

  /// Cuánto daño te haría si se tuerce del todo (1 a 3).
  final int severity;

  int fit(SignalPiece p) =>
      2 * p.states.where(core.contains).length +
      p.states.where(side.contains).length +
      p.organizations.where(organizations.contains).length +
      3 * p.chokepoints.where(chokepoints.contains).length;
}

abstract final class Theatres {
  /// Capas que en un mismo tablero se leen juntas. La salud, la economía de
  /// cada día o el tiempo, no: ahí dos hechos son dos.
  static const hard = {
    SituationDomain.military,
    SituationDomain.hybrid,
    SituationDomain.cyber,
    SituationDomain.political,
    SituationDomain.energy,
  };

  /// El orden decide los empates.
  static const all = [
    Theatre(
      id: 'ucrania',
      severity: 3,
      title: 'Guerra de Rusia contra Ucrania',
      stakes: 'Decide la seguridad de Europa: frentes, ayuda militar, treguas y sanciones.',
      couldMean: 'Más gasto en defensa, energía más cara y ciberataques a empresas y servicios europeos. Una tregua lo aliviaría.',
      core: {'UA'},
      side: {'RU', 'BY'},
      organizations: {'EU'},
      chokepoints: {'blacksea'},
      reach: 1,
    ),
    Theatre(
      id: 'flanco-este',
      severity: 3,
      title: 'Presión sobre el flanco este de Europa',
      stakes: 'La frontera de la OTAN con Rusia y Bielorrusia: cables, GPS, drones, sabotajes y tropas.',
      couldMean: 'Vuelos desviados, cortes de internet o de luz en la zona y sabotajes a transportes. Bélgica está obligada a ayudar si atacan a un aliado.',
      core: {'EE', 'LV', 'LT', 'PL', 'FI', 'MD'},
      side: {'RU', 'BY', 'SE', 'NO', 'DK', 'DE', 'RO', 'SK', 'CZ', 'HU', 'BG'},
      organizations: {'NATO'},
      chokepoints: {'baltic', 'eastflank'},
      reach: 1,
    ),
    Theatre(
      id: 'golfo',
      title: 'Irán y el golfo Pérsico',
      stakes: 'Por Ormuz pasa buena parte del petróleo y del gas licuado: si se cierra, sube la energía en Europa.',
      couldMean: 'Gasolina, calefacción y vuelos más caros en pocas semanas.',
      core: {'IR', 'IQ', 'KW', 'SA', 'AE', 'QA', 'BH', 'OM'},
      side: {'US', 'IL'},
      chokepoints: {'hormuz'},
      reach: 1,
    ),
    Theatre(
      id: 'levante',
      title: 'Israel y sus fronteras',
      stakes: 'Gaza, Líbano y Siria: riesgo de que se extienda y de que llegue tensión a Europa.',
      couldMean: 'Vuelos cancelados hacia la región, petróleo más caro y más vigilancia policial en ciudades europeas.',
      core: {'IL', 'PS', 'LB', 'SY'},
      side: {'JO', 'EG', 'US'},
    ),
    Theatre(
      id: 'mar-rojo',
      title: 'Mar Rojo y canal de Suez',
      stakes: 'La ruta corta entre Asia y Europa: si los barcos la evitan, todo tarda más y cuesta más.',
      couldMean: 'Productos de Asia más caros o con retraso: ropa, electrónica, piezas.',
      core: {'YE', 'DJ'},
      side: {'EG', 'ER'},
      chokepoints: {'redsea'},
      reach: 1,
    ),
    Theatre(
      id: 'taiwan',
      severity: 3,
      title: 'China, Taiwán y el mar de China Meridional',
      stakes: 'De ahí salen casi todos los chips avanzados y pasa gran parte del comercio mundial.',
      couldMean: 'Escasez y precios altos de móviles, coches y aparatos con chips, y problemas en el puerto de Amberes.',
      core: {'TW'},
      side: {'CN', 'PH', 'JP', 'US'},
      chokepoints: {'scs'},
    ),
    Theatre(
      id: 'corea',
      title: 'Península de Corea',
      stakes: 'Una potencia nuclear frente a dos aliados de Estados Unidos.',
      couldMean: 'Bolsas a la baja y retrasos en electrónica. Para ti, sobre todo precios.',
      core: {'KP', 'KR'},
      side: {'JP', 'US', 'CN', 'RU'},
    ),
    Theatre(
      id: 'balcanes',
      title: 'Balcanes occidentales',
      stakes: 'Serbia, Kosovo y Bosnia: disputas abiertas a las puertas de la UE.',
      couldMean: 'Viajes por tierra complicados en la zona y más tropas europeas desplegadas.',
      core: {'RS', 'XK', 'BA', 'ME', 'MK'},
      side: {'AL', 'HR'},
      reach: 1,
    ),
    Theatre(
      id: 'caucaso',
      title: 'Cáucaso sur',
      stakes: 'Armenia, Azerbaiyán y Georgia, entre Rusia, Turquía e Irán: paso de gas hacia Europa.',
      couldMean: 'Rutas aéreas y de gas hacia Europa alteradas.',
      core: {'AM', 'AZ', 'GE'},
      side: {'TR', 'RU'},
    ),
    Theatre(
      id: 'caribe',
      title: 'Estados Unidos en el Caribe',
      stakes: 'Cuba, Venezuela y Guyana: presión militar y petróleo.',
      couldMean: 'Vuelos cancelados a la zona y petróleo algo más caro.',
      core: {'CU', 'VE', 'GY'},
      side: {'US'},
    ),
    Theatre(
      id: 'artico',
      title: 'Ártico y Groenlandia',
      stakes: 'Rutas nuevas, minerales y bases: roces también entre aliados.',
      couldMean: 'Roces entre aliados que debilitan a la OTAN. En tu día a día, poco por ahora.',
      core: {'GL', 'IS'},
      side: {'DK', 'US', 'NO', 'RU'},
      chokepoints: {'arctic'},
      reach: 1,
    ),
    Theatre(
      id: 'sahel',
      title: 'Sahel',
      stakes: 'Golpes, yihadismo y cambio de aliados: migración y materias primas.',
      couldMean: 'Más riesgo para quien viaje allí y presión migratoria a medio plazo.',
      core: {'ML', 'NE', 'BF', 'TD'},
      side: {'DZ', 'NG', 'FR'},
    ),
    Theatre(
      id: 'cuerno',
      title: 'Sudán y el Cuerno de África',
      stakes: 'Guerra y hambre junto a la entrada del mar Rojo.',
      couldMean: 'Otra amenaza para la ruta del mar Rojo, y con ella para los precios.',
      core: {'SD', 'SS', 'ET', 'ER', 'SO'},
      side: {'EG', 'KE'},
    ),
    Theatre(
      id: 'india-pakistan',
      title: 'India, Pakistán y Afganistán',
      stakes: 'Dos potencias nucleares con una frontera en disputa.',
      couldMean: 'Vuelos a Asia más largos y, si escala, una crisis mundial.',
      core: {'PK', 'AF'},
      side: {'IN', 'CN'},
    ),
  ];

  /// El tablero de una situación, por su id (`sit:ucrania:2026-12-22`).
  static Theatre? ofSituation(String id) {
    final p = id.split(':');
    return p.length >= 3 && p.first == 'sit' ? byId(p[1]) : null;
  }

  static Theatre? byId(String id) => all.where((t) => t.id == id).firstOrNull;

  /// El tablero de una pieza, si juega en alguno.
  static Theatre? of(SignalPiece p) {
    final economicByTrade = p.domain == SituationDomain.economic && p.ideas.contains('trade');
    if (economicByTrade && p.chokepoints.isEmpty) return null;
    if (!hard.contains(p.domain) && p.chokepoints.isEmpty && !p.also.any(hard.contains)) return null;
    Theatre? best;
    var top = 1;
    for (final t in all) {
      final s = t.fit(p);
      if (s > top) {
        top = s;
        best = t;
      }
    }
    if (best == null && p.states.length == 1 && p.states.contains('RU') && !p.ideas.contains('nucpost')) {
      // Solo se nombra a Rusia: lo que es de la guerra va a la guerra; el
      // resto (tropas, espías, leyes) es su postura frente a Europa.
      return byId(p.ideas.any(_war.contains) ? 'ucrania' : 'flanco-este');
    }
    return best;
  }

  static const _war = {'kinetic', 'weapon', 'battle', 'truce', 'sanction'};

  /// Asuntos que no tienen un sitio: se juegan en todo el mundo a la vez.
  static const themes = <String, ({String title, String stakes, String couldMean, Set<String> ideas})>{
    'comercio': (
      title: 'Guerra comercial y control de exportaciones',
      stakes: 'Aranceles, chips y minerales: decide qué se puede comprar, a quién y a qué precio.',
      couldMean: 'Precios más altos en coches, electrónica y medicinas, y empleos en riesgo en empresas que exportan.',
      ideas: {'trade'},
    ),
    'nuclear': (
      title: 'Las potencias nucleares cambian de postura',
      stakes: 'Arsenales, ensayos y tratados: lo que frena, o deja de frenar, a las grandes potencias.',
      couldMean: 'Nada en tu día a día: sube el riesgo de un error grave entre potencias.',
      ideas: {'nucpost'},
    ),
    'fallos': (
      title: 'Fallos graves en programas que usa medio mundo',
      stakes: 'Alguien los está usando para entrar: importa actualizar antes de que llegue a empresas y hospitales.',
      couldMean: 'Webs, bancos u hospitales caídos, o datos tuyos robados.',
      ideas: {'vuln'},
    ),
    'sol': (
      title: 'Tormenta solar',
      stakes: 'Puede estropear el GPS, la radio y, si es muy fuerte, la red eléctrica.',
      couldMean: 'GPS y vuelos con fallos y, si es extrema, cortes de luz.',
      ideas: {'spacewx'},
    ),
    'sanciones': (
      title: 'Sanciones entre bloques',
      stakes: 'Corta dinero, energía y tecnología, y provoca respuestas.',
      couldMean: 'Energía y algunos productos más caros, y represalias contra empresas europeas.',
      ideas: {'sanction'},
    ),
  };

  static String? themeOf(SignalPiece p) {
    for (final e in themes.entries) {
      if (p.ideas.any(e.value.ideas.contains)) return e.key;
    }
    return null;
  }
}
