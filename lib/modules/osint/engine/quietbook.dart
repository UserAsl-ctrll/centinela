import 'dart:convert';

import '../../../core/events.dart';
import 'casebook.dart';

/// Falsas alarmas y épocas de miedo que no acabaron en nada, con fecha y
/// fuente. Sin ellas solo se sabría cuántas crisis se pillan, no cuántas
/// veces se avisa de más.
///
/// Se dio por «no pasó» si en los 90 días siguientes no empezó en ese país
/// una guerra, no cayó la capital y no triunfó un golpe. Es un criterio
/// estricto y a la vista: en `how` se dice qué hubo.
///
/// Las últimas no tienen señal ninguna: hubo mucho ruido, pero ninguna de las
/// fuentes que Centinela lee habría dicho nada. Cuentan como silencio
/// correcto.
///
/// Cómo se eligieron: salidas ordenadas de embajadas de EE. UU. que
/// encontramos con fecha entre 2012 y 2025. No están las que llegaron con la
/// crisis ya empezada ni las que son parte de una crisis del otro libro
/// (Bielorrusia en 2022, Chipre y Pakistán en marzo de 2026). No es una lista
/// completa ni una muestra al azar.
const quietbookJson = r'''
[
  {
    "id": "tunisia-2012",
    "title": "Salida ordenada en Túnez (2012)",
    "country": "TN",
    "date": "2012-09-15",
    "how": "Protestas por una película; no hubo guerra ni golpe.",
    "signals": [
      {"date": "2012-09-15", "feed": "state", "id": "state:TN:od", "level": "high", "title": "Salida ordenada en Túnez (2012)", "source": "ITV News", "url": "https://www.itv.com/news/update/2012-09-15/us-orders-non-essential-staff-to-leave-tunis-and-khartoum-embassies/"}
    ]
  },
  {
    "id": "sudan-2012",
    "title": "Salida ordenada en Jartum (2012)",
    "country": "SD",
    "date": "2012-09-15",
    "how": "Las mismas protestas; tampoco hubo guerra ni golpe.",
    "signals": [
      {"date": "2012-09-15", "feed": "state", "id": "state:SD:od", "level": "high", "title": "Salida ordenada en Jartum (2012)", "source": "ITV News", "url": "https://www.itv.com/news/update/2012-09-15/us-orders-non-essential-staff-to-leave-tunis-and-khartoum-embassies/"}
    ]
  },
  {
    "id": "lahore-2013",
    "title": "Salida ordenada en Lahore (2013)",
    "country": "PK",
    "date": "2013-08-08",
    "how": "Amenaza concreta contra el consulado; no hubo ataque.",
    "signals": [
      {"date": "2013-08-08", "feed": "state", "id": "state:PK:od", "level": "high", "title": "Salida ordenada en Lahore (2013)", "source": "Dawn", "url": "https://www.dawn.com/news/1035163"}
    ]
  },
  {
    "id": "beirut-2013",
    "title": "Salida ordenada en Beirut (2013)",
    "country": "LB",
    "date": "2013-09-06",
    "how": "Se esperaba un ataque de EE. UU. a Siria que al final no llegó.",
    "signals": [
      {"date": "2013-09-06", "feed": "state", "id": "state:LB:od", "level": "high", "title": "Salida ordenada en Beirut (2013)", "source": "NPR", "url": "https://www.npr.org/sections/thetwo-way/2013/09/06/219604639/u-s-embassy-in-lebanon-tells-non-essential-staff-to-leave"}
    ]
  },
  {
    "id": "liberia-2014",
    "title": "Salida de familias en Liberia (2014)",
    "country": "LR",
    "date": "2014-08-07",
    "how": "Era por el ébola, no por un conflicto: la regla no distingue el motivo.",
    "signals": [
      {"date": "2014-08-07", "feed": "state", "id": "state:LR:od", "level": "high", "title": "Salida de familias en Liberia (2014)", "source": "Diplopundit", "url": "https://diplopundit.net/2014/08/07/u-s-embassy-liberia-now-on-ordered-departure-for-family-members-new-travel-warning-issues/"}
    ]
  },
  {
    "id": "sierraleone-2014",
    "title": "Salida de familias en Sierra Leona (2014)",
    "country": "SL",
    "date": "2014-08-14",
    "how": "También por el ébola.",
    "signals": [
      {"date": "2014-08-14", "feed": "state", "id": "state:SL:od", "level": "high", "title": "Salida de familias en Sierra Leona (2014)", "source": "The Washington Post", "url": "https://www.washingtonpost.com/national/health-science/ebola-crisis-prompts-evacuation-order-of-us-embassy-family-members-in-freetown/2014/08/14/7e6aa49e-23d4-11e4-8593-da634b334390_story.html"}
    ]
  },
  {
    "id": "burundi-2015",
    "title": "Salida ordenada en Burundi (2015)",
    "country": "BI",
    "date": "2015-12-13",
    "how": "Hubo casi 90 muertos en Buyumbura esos días, pero no guerra civil ni golpe.",
    "signals": [
      {"date": "2015-12-13", "feed": "state", "id": "state:BI:od", "level": "high", "title": "Salida ordenada en Burundi (2015)", "source": "Gulf Times", "url": "https://www.gulf-times.com/story/466400/us-warns-americans-to-leave-violence-torn-burundi"}
    ]
  },
  {
    "id": "adana-2016",
    "title": "Salida de familias en el sur de Turquía (2016)",
    "country": "TR",
    "date": "2016-03-29",
    "how": "Amenaza terrorista. El golpe fallido de julio llegó 108 días después y por otra causa.",
    "signals": [
      {"date": "2016-03-29", "feed": "state", "id": "state:TR:od", "level": "high", "title": "Salida de familias en el sur de Turquía (2016)", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/world/u-s-orders-diplomatic-military-families-out-of-south-turkey"}
    ]
  },
  {
    "id": "kinshasa-2016",
    "title": "Salida de familias en Kinsasa (2016)",
    "country": "CD",
    "date": "2016-09-29",
    "how": "Miedo a disturbios por las elecciones; no hubo guerra nueva ni golpe.",
    "signals": [
      {"date": "2016-09-29", "feed": "state", "id": "state:CD:od", "level": "high", "title": "Salida de familias en Kinsasa (2016)", "source": "TIME", "url": "https://time.com/4514140/democratic-republic-congo-us-families"}
    ]
  },
  {
    "id": "istanbul-2016",
    "title": "Salida de familias en Estambul (2016)",
    "country": "TR",
    "date": "2016-10-29",
    "how": "Hubo un atentado grave en Nochevieja, pero no una escalada armada.",
    "signals": [
      {"date": "2016-10-29", "feed": "state", "id": "state:TR:od", "level": "high", "title": "Salida de familias en Estambul (2016)", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/world/consulate-workers-istanbul-leave"}
    ]
  },
  {
    "id": "havana-2017",
    "title": "Salida ordenada en La Habana (2017)",
    "country": "CU",
    "date": "2017-09-29",
    "how": "Dolencias sin explicar del personal; nada que ver con un conflicto.",
    "signals": [
      {"date": "2017-09-29", "feed": "state", "id": "state:CU:od", "level": "high", "title": "Salida ordenada en La Habana (2017)", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/nation/ap-report-u-s-urges-no-travel-cuba-cuts-embassy-staff"}
    ]
  },
  {
    "id": "nicaragua-2018",
    "title": "Salida ordenada en Nicaragua (2018)",
    "country": "NI",
    "date": "2018-07-06",
    "how": "La represión ya estaba en marcha; no hubo guerra ni golpe.",
    "signals": [
      {"date": "2018-07-06", "feed": "state", "id": "state:NI:od", "level": "high", "title": "Salida ordenada en Nicaragua (2018)", "source": "CBS News", "url": "https://www.cbsnews.com/news/nicaragua-us-advisory-today-non-emergency-government-personnel-to-leave-2018-07-06/"}
    ]
  },
  {
    "id": "kinshasa-2018",
    "title": "Salida ordenada en Kinsasa (2018)",
    "country": "CD",
    "date": "2018-12-15",
    "how": "Hubo elecciones y relevo sin guerra nueva.",
    "signals": [
      {"date": "2018-12-15", "feed": "state", "id": "state:CD:od", "level": "high", "title": "Salida ordenada en Kinsasa (2018)", "source": "Al Jazeera", "url": "https://www.aljazeera.com/news/2018/12/16/us-orders-non-emergency-staff-out-of-dr-congo-before-vote"}
    ]
  },
  {
    "id": "caracas-2019",
    "title": "Salida ordenada en Caracas (2019)",
    "country": "VE",
    "date": "2019-01-24",
    "how": "Mucha tensión y ningún cambio de poder: Maduro siguió.",
    "signals": [
      {"date": "2019-01-24", "feed": "state", "id": "state:VE:od", "level": "high", "title": "Salida ordenada en Caracas (2019)", "source": "PBS NewsHour", "url": "https://www.pbs.org/newshour/world/u-s-orders-its-embassy-staff-to-leave-venezuela"}
    ]
  },
  {
    "id": "baghdad-2019",
    "title": "Salida ordenada en Bagdad (2019)",
    "country": "IQ",
    "date": "2019-05-15",
    "how": "Tensión con Irán que bajó sin guerra.",
    "signals": [
      {"date": "2019-05-15", "feed": "state", "id": "state:IQ:od", "level": "high", "title": "Salida ordenada en Bagdad (2019)", "source": "RFE/RL", "url": "https://www.rferl.org/a/u-s-orders-nonemergency-government-employees-to-leave-iraq/29941738.html"},
      {"date": "chronic", "feed": "easa", "id": "easa:czib-2017-04", "level": "elevated", "title": "EASA: Irak en conflicto (vigente desde 2017)", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "addis-2021",
    "title": "Salida ordenada en Adís Abeba (2021)",
    "country": "ET",
    "date": "2021-11-06",
    "how": "La guerra ya existía; se temía la caída de la capital y no cayó.",
    "signals": [
      {"date": "2021-11-06", "feed": "state", "id": "state:ET:od", "level": "high", "title": "Salida ordenada en Adís Abeba (2021)", "source": "Al Jazeera", "url": "https://www.aljazeera.com/news/2021/11/6/ethiopias-abiy-urges-sacrifices-as-us-orders-staff-withdrawal"}
    ]
  },
  {
    "id": "shanghai-2022",
    "title": "Salida ordenada en Shanghái (2022)",
    "country": "CN",
    "date": "2022-04-11",
    "how": "Era por el confinamiento de la covid.",
    "signals": [
      {"date": "2022-04-11", "feed": "state", "id": "state:CN:od", "level": "high", "title": "Salida ordenada en Shanghái (2022)", "source": "CNBC", "url": "https://www.cnbc.com/amp/2022/04/11/us-state-department-orders-all-non-emergency-government-staff-in-shanghai-to-leave-as-covid-surges.html"}
    ]
  },
  {
    "id": "abuja-2022",
    "title": "Salida ordenada en Abuya (2022)",
    "country": "NG",
    "date": "2022-10-27",
    "how": "Aviso de atentado en la capital que no se cumplió.",
    "signals": [
      {"date": "2022-10-27", "feed": "state", "id": "state:NG:od", "level": "high", "title": "Salida ordenada en Abuya (2022)", "source": "Al Jazeera", "url": "https://www.aljazeera.com/news/2022/10/28/nigeria-ups-security-us-orders-diplomats-families-to-leave"}
    ]
  },
  {
    "id": "haiti-2023",
    "title": "Salida ordenada en Haití (2023)",
    "country": "HT",
    "date": "2023-07-27",
    "how": "Las bandas siguieron igual; el gran asalto a la capital llegó siete meses después.",
    "signals": [
      {"date": "2023-07-27", "feed": "state", "id": "state:HT:od", "level": "high", "title": "Salida ordenada en Haití (2023)", "source": "CNN", "url": "https://www.cnn.com/2023/07/28/politics/us-advisory-non-emergency-departure-haiti/index.html"}
    ]
  },
  {
    "id": "juba-2025",
    "title": "Salida ordenada en Yuba (2025)",
    "country": "SS",
    "date": "2025-03-08",
    "how": "Hubo combates en el norte, pero no volvió la guerra a la capital. Con un criterio más amplio contaría como acierto.",
    "signals": [
      {"date": "2025-03-08", "feed": "state", "id": "state:SS:od", "level": "high", "title": "Salida ordenada en Yuba (2025)", "source": "OSAC (Departamento de Estado)", "url": "https://www.osac.gov/Country/SouthSudan/Content/Detail/Report/8f45726c-6a11-494c-8fd3-26afe9eb48c1"}
    ]
  },
  {
    "id": "bamako-2025",
    "title": "Salida ordenada en Bamako (2025)",
    "country": "ML",
    "date": "2025-10-30",
    "how": "Bloqueo de combustible; en 90 días ni cayó la ciudad ni hubo golpe. La gran ofensiva llegó en abril, casi seis meses después.",
    "signals": [
      {"date": "2025-10-30", "feed": "state", "id": "state:ML:od", "level": "high", "title": "Salida ordenada en Bamako (2025)", "source": "BSS (AFP)", "url": "https://www.bssnews.net/international/326957"},
      {"date": "chronic", "feed": "easa", "id": "easa:czib-2017-01", "level": "elevated", "title": "EASA: Mali en conflicto (vigente desde 2017)", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "russia-easa-2025",
    "title": "EASA sobre el cielo de Rusia (2025)",
    "country": "RU",
    "date": "2025-01-09",
    "how": "Tras el derribo de un avión civil. Rusia ya estaba en guerra y no empezó otra.",
    "signals": [
      {"date": "chronic", "feed": "state", "id": "state:RU", "level": "elevated", "title": "EE. UU.: no viajar a Rusia (aviso vigente desde hace años)", "source": "Departamento de Estado de EE. UU.", "url": "https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html"},
      {"date": "2025-01-09", "feed": "easa", "id": "easa:2025-01", "level": "high", "title": "EASA: espacio aéreo de Rusia", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "iran-easa-2025",
    "title": "EASA sobre Irán tras la tregua (2025)",
    "country": "IR",
    "date": "2025-07-07",
    "how": "Se retiró a las tres semanas sin nuevos ataques en 90 días.",
    "signals": [
      {"date": "chronic", "feed": "state", "id": "state:IR", "level": "elevated", "title": "EE. UU.: no viajar a Irán (aviso vigente desde hace años)", "source": "Departamento de Estado de EE. UU.", "url": "https://travel.state.gov/content/travel/en/traveladvisories/traveladvisories.html"},
      {"date": "2025-07-07", "feed": "easa", "id": "easa:2025-03", "level": "high", "title": "EASA: espacio aéreo de Irán", "source": "EASA", "url": "https://www.easa.europa.eu/en/domains/air-operations/czibs"}
    ]
  },
  {
    "id": "korea-2017",
    "title": "«Fuego y furia» con Corea del Norte (2017)",
    "country": "KP",
    "date": "2017-08-08",
    "how": "Amenazas de guerra nuclear durante semanas; Corea del Norte aparcó su plan sobre Guam.",
    "url": "https://www.brookings.edu/articles/as-fire-and-fury-subsides-what-are-the-lessons-learned",
    "source": "Brookings",
    "signals": []
  },
  {
    "id": "ukraine-spring-2021",
    "title": "Tropas rusas junto a Ucrania (primavera de 2021)",
    "country": "UA",
    "date": "2021-04-01",
    "how": "Rusia ordenó volver a las tropas el 22 de abril. La invasión llegó diez meses después.",
    "url": "https://www.npr.org/2021/04/22/989859549/russia-to-pull-troops-from-ukraine-border-defusing-crisis",
    "source": "NPR",
    "signals": []
  },
  {
    "id": "taiwan-2022",
    "title": "Maniobras chinas alrededor de Taiwán (2022)",
    "country": "TW",
    "date": "2022-08-04",
    "how": "China las dio por terminadas el 10 de agosto.",
    "url": "https://www.nbcnews.com/news/world/china-completes-military-drills-taiwan-rcna42354",
    "source": "NBC News",
    "signals": []
  },
  {
    "id": "zapad-2025",
    "title": "Maniobras Zapad-2025 (Rusia y Bielorrusia)",
    "country": "BY",
    "date": "2025-09-12",
    "how": "Acabaron el día 16 y las tropas se fueron, sin ataque a nadie.",
    "url": "https://www.kyivpost.com/amp/post/60346",
    "source": "Kyiv Post",
    "signals": []
  }
]
''';

class QuietSpec {
  const QuietSpec({
    required this.id,
    required this.title,
    required this.country,
    required this.date,
    required this.how,
    required this.signals,
    required this.sources,
  });
  final String id;
  final String title;
  final String country;
  final DateTime date;

  /// Qué pasó de verdad.
  final String how;
  final List<CaseSignal> signals;
  final List<SourceRef> sources;
}

abstract final class Quietbook {
  static List<QuietSpec>? _all;
  static List<QuietSpec> get all => _all ??= [
    for (final c in (jsonDecode(quietbookJson) as List).cast<Map<String, dynamic>>()) _spec(c),
  ];

  static QuietSpec _spec(Map<String, dynamic> c) {
    final at = DateTime.parse('${c['date']}T12:00:00Z');
    final country = c['country'] as String;
    final signals = [
      for (final s in (c['signals'] as List).cast<Map<String, dynamic>>()) Casebook.signal(s, at, country),
    ];
    return QuietSpec(
      id: c['id'] as String,
      title: c['title'] as String,
      country: country,
      date: at,
      how: c['how'] as String,
      signals: signals,
      sources: [
        if (c['url'] is String) SourceRef(name: '${c['source']}', url: c['url'] as String, at: at),
        for (final s in signals) s.source,
      ],
    );
  }
}
