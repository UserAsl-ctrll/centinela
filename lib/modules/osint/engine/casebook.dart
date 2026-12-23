import 'dart:convert';

import '../../../core/countries.dart';
import '../../../core/events.dart';
import '../foresight.dart';
import 'impact.dart';

/// Crisis pasadas con las señales que Centinela habría visto, en sus fechas
/// reales y con su fuente. Sirven para calibrar el motor y como pruebas
/// permanentes: ningún cambio futuro debe empeorar estos resultados sin que
/// se note.
///
/// Solo se ponen señales de tipos que Centinela vigila de verdad. Lo que no
/// vigila (cancelaciones de vuelos, ataques a barcos) queda en `lesson` como
/// lo que falta. Añadir un caso = añadir un bloque.
///
/// `target`: "country" = ¿avisaba de una escalada en ese país?;
/// "home:<ámbito>" = ¿marcaba impacto medio o alto en ese ámbito de tu país?
/// `chronic`: la señal llevaba años vigente (se fecha tres años antes).
///
/// Las falsas alarmas y las épocas tranquilas están en quietbook.dart, y la
/// cuenta de aciertos y fallos de cada regla, en retro.dart.
const casebookJson = r'''
[
  {
    "id": "ukraine-2022",
    "title": "Invasión de Ucrania (2022)",
    "country": "UA",
    "target": "country",
    "eventDate": "2022-02-24",
    "event": "Rusia invade Ucrania.",
    "lesson": "Avisaba un mes antes, con una sola señal: EE. UU. ordenó salir a las familias de su embajada el 23 de enero. Antes de esta calibración el motor exigía dos tipos de señal y no habría avisado hasta el día de la invasión: por eso una evacuación ya basta. Las aerolíneas dejaron de volar a Kiev el 12 de febrero (KLM) y Centinela todavía no vigila cancelaciones de vuelos.",
    "signals": [
      {"date": "2022-01-23", "feed": "state", "id": "state:UA:od", "level": "high", "title": "EE. UU. ordena salir a las familias de su embajada en Kiev", "source": "NPR", "url": "https://www.npr.org/2022/01/23/1075224256/ukraine-russia-border-us-embassy"},
      {"date": "2022-02-24", "feed": "easa", "id": "easa:czib-2022-01", "level": "high", "title": "EASA: zona de conflicto en Ucrania, Rusia, Bielorrusia y Moldavia", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs/czib-2022-01"}
    ]
  },
  {
    "id": "afghanistan-2021",
    "title": "Caída de Kabul (2021)",
    "country": "AF",
    "target": "country",
    "eventDate": "2021-08-15",
    "event": "Los talibanes entran en Kabul y cae el Gobierno afgano.",
    "lesson": "Avisaba casi cuatro meses antes: el 27 de abril EE. UU. ordenó salir de su embajada a todo el personal cuyo trabajo pudiera hacerse fuera. Las palabras oficiales decían lo contrario ('no es una reducción de nuestro compromiso'): los hechos mandan.",
    "signals": [
      {"date": "2021-04-27", "feed": "state", "id": "state:AF:od", "level": "high", "title": "EE. UU. ordena salir de su embajada en Kabul al personal no imprescindible", "source": "NPR", "url": "https://www.npr.org/2021/04/27/991260914/state-department-orders-departure-of-nonessential-personnel-from-kabul-embassy"},
      {"date": "chronic", "feed": "easa", "id": "easa:czib-2017-08", "level": "elevated", "title": "EASA: Afganistán en conflicto (vigente desde 2017)", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "iran-2025",
    "title": "Ataques israelíes contra Irán (2025)",
    "country": "IR",
    "countries": ["IR", "IQ", "IL", "BH", "KW"],
    "target": "country",
    "eventDate": "2025-06-13",
    "event": "Israel ataca instalaciones nucleares y militares en Irán.",
    "lesson": "Avisaba dos días antes, pero no en Irán: en Irak, donde EE. UU. ordenó salir al personal no imprescindible de su embajada en Bagdad el 11 de junio (y autorizó la salida en Baréin y Kuwait). Quien se protege lo hace donde espera la represalia, no donde cae el primer golpe: por eso este caso se mira por región.",
    "signals": [
      {"date": "2025-06-11", "feed": "state", "id": "state:IQ:od", "level": "high", "country": "IQ", "title": "EE. UU. ordena salir de su embajada en Bagdad al personal no imprescindible", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/world/u-s-prepares-to-move-nonessential-personnel-from-baghdad-embassy-due-to-potential-regional-unrest"}
    ]
  },
  {
    "id": "niger-2023",
    "title": "Golpe de Estado en Níger (2023)",
    "country": "NE",
    "target": "country",
    "eventDate": "2023-07-26",
    "event": "La guardia presidencial detiene al presidente Bazoum y toma el poder.",
    "lesson": "No avisó antes: la salida ordenada de la embajada llegó una semana después. Igual que en Sudán, un golpe desde dentro no deja rastro en estas señales.",
    "signals": [
      {"date": "2023-08-02", "feed": "state", "id": "state:NE:od", "level": "high", "title": "EE. UU. ordena salir de Níger al personal no imprescindible y a sus familias", "source": "OSAC (Departamento de Estado)", "url": "https://www.osac.gov/Country/Niger/Content/Detail/Report/525b1764-4edf-4dd3-b1ff-2208a865e27e"}
    ]
  },
  {
    "id": "yomkippur-1973",
    "title": "Guerra de Yom Kipur (1973)",
    "country": "IL",
    "countries": ["IL", "EG", "SY"],
    "target": "country",
    "historical": true,
    "eventDate": "1973-10-06",
    "event": "Egipto y Siria atacan a Israel por sorpresa.",
    "lesson": "Señal reconstruida: Centinela no existía. La URSS empezó a evacuar a las familias de sus asesores de Egipto y Siria el 4 de octubre; Israel vio el indicio y no lo creyó. Es el mismo indicador que en Ucrania 2022 o Irán 2025, cincuenta años antes: quien sabe lo que viene, saca a los suyos.",
    "signals": [
      {"date": "1973-10-04", "feed": "state", "id": "state:SY:od", "level": "high", "country": "SY", "title": "La URSS evacúa a las familias de sus asesores en Egipto y Siria", "source": "CIA, memorando del 16 de octubre de 1973", "url": "https://www.cia.gov/readingroom/docs/1973-10-16B-CIA.pdf"}
    ]
  },
  {
    "id": "sudan-2023",
    "title": "Guerra en Sudán (2023)",
    "country": "SD",
    "target": "country",
    "eventDate": "2023-04-15",
    "event": "Estallan los combates entre el ejército y las RSF en Jartum.",
    "lesson": "No avisó antes: la evacuación de la embajada llegó una semana después del estallido. Un golpe interno repentino no deja rastro en señales caras como evacuaciones o cierres aéreos; para eso harían falta prensa local y fuentes de conflicto (ACLED), que están pendientes.",
    "signals": [
      {"date": "2023-04-22", "feed": "state", "id": "state:SD:od", "level": "critical", "title": "EE. UU. evacúa a su personal y cierra la embajada en Jartum", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/world/special-forces-evacuate-u-s-embassy-staff-from-sudans-capital"}
    ]
  },
  {
    "id": "redsea-2023",
    "title": "Crisis del mar Rojo (2023)",
    "country": "YE",
    "target": "country",
    "eventDate": "2023-12-15",
    "event": "Maersk y Hapag-Lloyd dejan de cruzar el mar Rojo tras los ataques hutíes a barcos.",
    "lesson": "No lo trató como algo nuevo, y es correcto con lo que veía: los avisos sobre Yemen llevaban años igual. El salto vino de ataques a barcos (el primero, el secuestro del Galaxy Leader el 19 de noviembre) y Centinela aún no vigila el tráfico marítimo. Es la siguiente fuente que más falta hace.",
    "signals": [
      {"date": "chronic", "feed": "state", "id": "state:YE", "level": "elevated", "title": "EE. UU.: no viajar a Yemen (aviso vigente desde hace años)", "source": "Departamento de Estado de EE. UU.", "url": "https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html"},
      {"date": "chronic", "feed": "easa", "id": "easa:yemen", "level": "elevated", "title": "EASA: espacio aéreo de Yemen en conflicto (vigente desde hace años)", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "energy-2022",
    "title": "Crisis de la energía y la inflación en Bélgica (2022)",
    "country": "BE",
    "target": "home:prices",
    "eventDate": "2022-10-31",
    "event": "La inflación en Bélgica toca techo: 13,1 % en octubre de 2022.",
    "lesson": "El mapa de causas marcaba impacto medio en energía y precios en Bélgica desde el día de la invasión (Rusia es proveedor de energía y de cereales), ocho meses antes del pico. Acertó la dirección, no el tamaño: la inflación ya venía subiendo por el gas desde 2021, y el gas europeo batió su récord en agosto de 2022 (Centinela aún no vigila el precio del gas).",
    "signals": [
      {"date": "2022-02-24", "feed": "easa", "id": "easa:czib-2022-01", "level": "high", "country": "RU", "title": "EASA: zona de conflicto en Ucrania, Rusia, Bielorrusia y Moldavia", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs/czib-2022-01"},
      {"date": "2022-09-01", "feed": "eurostat", "id": "eurostat:BE:hicp", "level": "high", "country": "BE", "title": "Inflación en Bélgica: 10,5 % (agosto de 2022)", "source": "Statbel", "url": "https://statbel.fgov.be/en/news/harmonised-index-consumer-prices-august-2022"}
    ]
  },
  {
    "id": "iran-2026",
    "title": "Guerra contra Irán (2026)",
    "country": "IR",
    "countries": [
      "IR",
      "IQ",
      "IL",
      "LB",
      "BH",
      "KW",
      "QA",
      "AE",
      "SA",
      "JO"
    ],
    "target": "country",
    "eventDate": "2026-02-28",
    "event": "EE. UU. e Israel atacan Irán y empieza la guerra.",
    "eventUrl": "https://en.wikipedia.org/wiki/Evacuations_during_the_2026_Iran_war",
    "lesson": "Avisaba seis semanas antes: EASA pidió evitar el cielo de Irán el 16 de enero, y el 23 de febrero EE. UU. ordenó salir de su embajada en Beirut. Otra vez la salida fue donde se esperaba la represalia, no donde cayó el golpe.",
    "signals": [
      {"date": "chronic", "feed": "state", "id": "state:IR", "level": "elevated", "title": "EE. UU.: no viajar a Irán (aviso vigente desde hace años)", "source": "Departamento de Estado de EE. UU.", "url": "https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html"},
      {"date": "2026-01-16", "feed": "easa", "id": "easa:czib-2026-02", "level": "high", "title": "EASA: riesgo en el espacio aéreo de Irán y alrededores", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"},
      {"date": "2026-02-23", "feed": "state", "id": "state:LB:od", "level": "high", "country": "LB", "title": "EE. UU. ordena salir de su embajada en Beirut al personal no imprescindible", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/world/state-department-orders-nonessential-u-s-diplomats-to-leave-lebanon-as-tensions-with-iran-rise"}
    ]
  },
  {
    "id": "lebanon-2024",
    "title": "Invasión israelí de Líbano (2024)",
    "country": "LB",
    "target": "country",
    "eventDate": "2024-10-01",
    "event": "Israel entra por tierra en el sur de Líbano.",
    "eventUrl": "https://www.npr.org/2024/10/01/g-s1-25657/israel-ground-offensive-lebanon",
    "lesson": "Avisaba tres días antes, con dos hechos el mismo 28 de septiembre: la salida ordenada de familias de la embajada y el boletín de EASA. Pero los bombardeos ya habían empezado: llegó con la escalada en marcha.",
    "signals": [
      {"date": "2024-09-28", "feed": "state", "id": "state:LB:od", "level": "high", "title": "EE. UU. ordena salir de Beirut a familias de su embajada", "source": "ABC News (AP)", "url": "https://abcnews.go.com/US/wireStory/state-department-orders-families-us-diplomats-leave-lebanon-114317960"},
      {"date": "2024-09-28", "feed": "easa", "id": "easa:2024-01", "level": "high", "title": "EASA: espacio aéreo de Líbano", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "chad-2021",
    "title": "Muerte de Déby en Chad (2021)",
    "country": "TD",
    "target": "country",
    "eventDate": "2021-04-20",
    "event": "Muere el presidente Déby en el frente y una junta militar toma el poder.",
    "eventUrl": "https://en.wikipedia.org/wiki/List_of_coups_and_coup_attempts_since_2010",
    "lesson": "Avisaba dos días antes: EE. UU. ordenó salir a su personal con los rebeldes camino de la capital. El desenlace (una junta, no la caída de la ciudad) no lo decía ninguna señal.",
    "signals": [
      {"date": "2021-04-18", "feed": "state", "id": "state:TD:od", "level": "high", "title": "EE. UU. ordena salir de Chad a su personal no imprescindible", "source": "Al Jazeera", "url": "https://www.aljazeera.com/news/2021/4/18/chads-deby-takes-early-election-lead-as-rebels-near"}
    ]
  },
  {
    "id": "car-2013",
    "title": "Caída de Bangui (2013)",
    "country": "CF",
    "target": "country",
    "eventDate": "2013-03-24",
    "event": "Los rebeldes de Séléka toman Bangui y huye el presidente Bozizé.",
    "eventUrl": "https://www.globalsecurity.org/military/library/news/2013/03/mil-130324-voa01.htm",
    "lesson": "Avisaba casi tres meses antes, cuando EE. UU. cerró su embajada con los rebeldes a las puertas. Entre medias hubo un acuerdo de paz: una señal puede acertar mucho después de parecer una falsa alarma.",
    "signals": [
      {"date": "2012-12-27", "feed": "state", "id": "state:CF:od", "level": "high", "title": "EE. UU. evacúa su embajada en Bangui", "source": "NBC News", "url": "https://www.nbcnews.com/news/world/us-evacuates-americans-central-african-republic-capital-rebels-close-flna1C7754075"}
    ]
  },
  {
    "id": "venezuela-2026",
    "title": "Captura de Maduro en Venezuela (2026)",
    "country": "VE",
    "target": "country",
    "eventDate": "2026-01-03",
    "event": "EE. UU. captura a Maduro en una operación militar en Caracas.",
    "eventUrl": "https://en.wikipedia.org/wiki/List_of_coups_and_coup_attempts_since_2010",
    "lesson": "No avisó antes: la embajada estaba cerrada desde 2019 y el boletín de EASA salió el mismo día. Sin embajada que evacuar, la señal que más se adelanta no existe.",
    "signals": [
      {"date": "chronic", "feed": "state", "id": "state:VE", "level": "elevated", "title": "EE. UU.: no viajar a Venezuela (aviso vigente desde hace años)", "source": "Departamento de Estado de EE. UU.", "url": "https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html"},
      {"date": "2026-01-03", "feed": "easa", "id": "easa:czib-2026-01", "level": "high", "title": "EASA: espacio aéreo de Venezuela y alrededores", "source": "EASA", "url": "https://www.easa.europa.eu/en/newsroom-and-events/news/easa-issues-czib-airspace-venezuela"}
    ]
  },
  {
    "id": "india-pakistan-2025",
    "title": "Choque entre India y Pakistán (2025)",
    "country": "IN",
    "countries": [
      "IN",
      "PK"
    ],
    "target": "country",
    "eventDate": "2025-05-07",
    "event": "India ataca objetivos en Pakistán y empiezan cuatro días de combates.",
    "eventUrl": "https://en.wikipedia.org/wiki/List_of_interstate_wars_since_1945",
    "lesson": "No avisó: el aviso de EASA sobre el oeste de Pakistán llevaba siete años igual y nadie evacuó. Un choque que nace de un atentado y dura días no da tiempo a las señales caras.",
    "signals": [
      {"date": "chronic", "feed": "easa", "id": "easa:czib-2018-02", "level": "elevated", "country": "PK", "title": "EASA: oeste de Pakistán en conflicto (vigente desde 2018)", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "syria-2024",
    "title": "Caída de Asad en Siria (2024)",
    "country": "SY",
    "target": "country",
    "eventDate": "2024-12-08",
    "event": "Los rebeldes entran en Damasco y huye Bashar al Asad.",
    "eventUrl": "https://www.aljazeera.com/news/2024/12/8/what-happened-in-syria-has-al-assad-really-fallen",
    "lesson": "No avisó, y es el fallo más serio: todos los avisos sobre Siria llevaban años encendidos, y lo que siempre está encendido no puede avisar de nada. La ofensiva duró once días.",
    "signals": [
      {"date": "chronic", "feed": "state", "id": "state:SY", "level": "elevated", "title": "EE. UU.: no viajar a Siria (aviso vigente desde hace años)", "source": "Departamento de Estado de EE. UU.", "url": "https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html"},
      {"date": "chronic", "feed": "easa", "id": "easa:czib-2017-03", "level": "elevated", "title": "EASA: Siria en conflicto (vigente desde 2017)", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  }
]
''';

class CaseSignal {
  const CaseSignal(this.item, this.source);
  final WorldItem item;
  final SourceRef source;
}

class CaseSpec {
  const CaseSpec({
    this.countries = const {},
    this.historical = false,
    this.eventUrl,
    required this.id,
    required this.title,
    required this.country,
    required this.target,
    required this.eventDate,
    required this.event,
    required this.lesson,
    required this.signals,
  });
  final String id;
  final String title;
  final String country;
  final String target;
  final DateTime eventDate;
  final String event;
  final String lesson;
  final List<CaseSignal> signals;

  /// Dónde se comprueba lo que pasó ese día.
  final String? eventUrl;

  /// Países que cuentan como acierto (la región del conflicto). Vacío = solo [country].
  final Set<String> countries;

  /// Señales reconstruidas de fuentes históricas, no de las fuentes de Centinela.
  final bool historical;

  Set<String> get region => countries.isEmpty ? {country} : countries;
}

abstract final class Casebook {
  static List<CaseSpec>? _cases;
  static List<CaseSpec> get cases => _cases ??= parse(casebookJson);

  static List<CaseSpec> parse(String raw) => [
    for (final c in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) _case(c),
  ];

  static CaseSignal signal(Map<String, dynamic> s, DateTime event, String country) {
    final at = s['date'] == 'chronic'
        ? event.subtract(const Duration(days: 3 * 365))
        : DateTime.parse('${s['date']}T12:00:00Z');
    final cc = s['country'] as String? ?? country;
    return CaseSignal(
      WorldItem(
        id: s['id'] as String,
        feed: s['feed'] as String,
        hazard: WorldHazard.unrest,
        level: WorldLevel.values.byName(s['level'] as String),
        title: s['title'] as String,
        at: at,
        url: s['url'] as String?,
        country: cc,
        point: Countries.byCode(cc)?.center,
      ),
      SourceRef(name: s['source'] as String, url: s['url'] as String?, at: at),
    );
  }

  static CaseSpec _case(Map<String, dynamic> c) {
    final event = DateTime.parse('${c['eventDate']}T12:00:00Z');
    final country = c['country'] as String;
    return CaseSpec(
      countries: {for (final x in (c['countries'] as List? ?? const [])) '$x'},
      historical: c['historical'] == true,
      eventUrl: c['eventUrl'] as String?,
      id: c['id'] as String,
      title: c['title'] as String,
      country: country,
      target: c['target'] as String,
      eventDate: event,
      event: c['event'] as String,
      lesson: c['lesson'] as String,
      signals: [for (final s in (c['signals'] as List).cast<Map<String, dynamic>>()) signal(s, event, country)],
    );
  }
}

/// Reproduce un caso día a día con el motor actual.
abstract final class Backtest {
  /// Días antes del evento desde los que se mira, como mucho (o desde la
  /// primera señal, si es más tarde).
  static const lookback = 300;

  /// Días después del evento que se siguen mirando.
  static const after = 14;

  static bool _warns(CaseSpec c, List<WorldItem> items, DateTime day, String home) {
    final sets = Foresight.evaluate(items, day);
    if (c.target == 'country') {
      return sets.any(
        (s) => c.region.contains(s.country) && s.top.id != 'routine' && s.top.likelihood.index >= Likelihood.evenChance.index,
      );
    }
    final domain = ImpactDomain.values.byName(c.target.substring(5));
    final impacts = Impact.evaluate(items, sets, home, day);
    return impacts.any((i) => i.domain == domain && i.level >= 2);
  }

  static CaseResult run(CaseSpec c, {String home = 'BE'}) {
    final first = c.signals.map((s) => s.item.at).reduce((a, b) => a.isBefore(b) ? a : b);
    var day = DateTime.utc(first.year, first.month, first.day, 23);
    final floor = c.eventDate.subtract(const Duration(days: lookback));
    if (day.isBefore(floor)) day = DateTime.utc(floor.year, floor.month, floor.day, 23);
    final end = c.eventDate.add(const Duration(days: after));
    DateTime? warned;
    Likelihood? peak;
    for (; !day.isAfter(end); day = day.add(const Duration(days: 1))) {
      final items = [
        for (final s in c.signals)
          if (!s.item.at.isAfter(day)) s.item,
      ];
      if (items.isEmpty) continue;
      if (warned == null && _warns(c, items, day, home)) warned = DateTime.utc(day.year, day.month, day.day);
      for (final s in Foresight.evaluate(items, day)) {
        if (c.region.contains(s.country) && s.top.id != 'routine' && (peak == null || s.top.likelihood.index > peak.index)) {
          peak = s.top.likelihood;
        }
      }
    }
    final before = c.eventDate.subtract(const Duration(days: 1));
    final seen = [
      for (final s in c.signals)
        if (!s.item.at.isAfter(before)) s.item,
    ];
    final domains = [
      for (final i in Impact.evaluate(seen, Foresight.evaluate(seen, before), home, before))
        if (i.level >= 1) i.domain,
    ];
    return CaseResult(
      id: c.id,
      title: c.title,
      country: c.country,
      eventDate: c.eventDate,
      event: c.event,
      firstWarning: warned,
      peakLikelihood: peak,
      lesson: c.lesson,
      homeDomains: domains,
      sources: [for (final s in c.signals) s.source],
      historical: c.historical,
    );
  }

  static List<CaseResult> runAll({String home = 'BE'}) => [for (final c in Casebook.cases) run(c, home: home)];
}
