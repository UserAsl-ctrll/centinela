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
}

abstract final class Casebook {
  static List<CaseSpec>? _cases;
  static List<CaseSpec> get cases => _cases ??= parse(casebookJson);

  static List<CaseSpec> parse(String raw) => [
    for (final c in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) _case(c),
  ];

  static CaseSignal _signal(Map<String, dynamic> s, DateTime event, String country) {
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
      id: c['id'] as String,
      title: c['title'] as String,
      country: country,
      target: c['target'] as String,
      eventDate: event,
      event: c['event'] as String,
      lesson: c['lesson'] as String,
      signals: [for (final s in (c['signals'] as List).cast<Map<String, dynamic>>()) _signal(s, event, country)],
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
        (s) => s.country == c.country && s.top.id != 'routine' && s.top.likelihood.index >= Likelihood.evenChance.index,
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
        if (s.country == c.country && s.top.id != 'routine' && (peak == null || s.top.likelihood.index > peak.index)) {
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
    );
  }

  static List<CaseResult> runAll({String home = 'BE'}) => [for (final c in Casebook.cases) run(c, home: home)];
}
