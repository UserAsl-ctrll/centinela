import 'events.dart';

/// Un precedente histórico: qué hecho se vio, cuánto antes de qué.
class Precedent {
  const Precedent({required this.year, required this.title, required this.text, required this.url});
  final int year;
  final String title;
  final String text;
  final String url;
}

/// Lo que la historia enseña de cada tipo de señal. Solo hechos comprobables,
/// con fuente; el texto es nuestro. Sirve para leer una señal de hoy con los
/// ojos de quien ya vio esa película.
///
/// La regla que atraviesa todos: los actos van antes que las palabras, y a
/// menudo en contra de ellas.
abstract final class Precedents {
  static const byKind = <SignalKind, List<Precedent>>{
    SignalKind.evacuation: [
      Precedent(
        year: 1973,
        title: 'Yom Kipur',
        text: 'La URSS empezó a sacar a las familias de sus asesores de Egipto y Siria el 4 de octubre; el ataque llegó el 6. Israel vio el indicio y no lo creyó.',
        url: 'https://www.cia.gov/readingroom/docs/1973-10-16B-CIA.pdf',
      ),
      Precedent(
        year: 2021,
        title: 'Kabul',
        text: 'EE. UU. ordenó salir al personal no imprescindible el 27 de abril, diciendo que no era una retirada. Kabul cayó el 15 de agosto.',
        url: 'https://www.npr.org/2021/04/27/991260914/state-department-orders-departure-of-nonessential-personnel-from-kabul-embassy',
      ),
      Precedent(
        year: 2022,
        title: 'Ucrania',
        text: 'Salida ordenada de las familias de la embajada en Kiev el 23 de enero; invasión el 24 de febrero.',
        url: 'https://www.npr.org/2022/01/23/1075224256/ukraine-russia-border-us-embassy',
      ),
      Precedent(
        year: 2025,
        title: 'Irán',
        text: 'Salida parcial de la embajada en Bagdad el 11 de junio; Israel atacó Irán el 13. La evacuación fue donde se esperaba la represalia.',
        url: 'https://www.pbs.org/newshour/world/u-s-prepares-to-move-nonessential-personnel-from-baghdad-embassy-due-to-potential-regional-unrest',
      ),
    ],
    SignalKind.airspace: [
      Precedent(
        year: 2022,
        title: 'Ucrania',
        text: 'KLM dejó de volar a Ucrania el 12 de febrero tras un análisis de seguridad, doce días antes de la invasión y del aviso oficial de la EASA.',
        url: 'https://www.travelpulse.com/news/airlines-airports/dutch-carrier-klm-suspends-flights-to-ukraine',
      ),
    ],
    SignalKind.shipping: [
      Precedent(
        year: 2023,
        title: 'Mar Rojo',
        text: 'Tras el secuestro del Galaxy Leader el 19 de noviembre y una escalada de ataques, Maersk y Hapag-Lloyd dejaron de cruzar el mar Rojo el 15 de diciembre.',
        url: 'https://www.janes.com/defence-news/troubled-waters-impact-of-the-red-sea-crisis-on-the-economies-of-egypt-israel-and-jordan',
      ),
    ],
    SignalKind.currency: [
      Precedent(
        year: 1914,
        title: 'Primera Guerra Mundial',
        text: 'El dinero huyó antes que los ejércitos: la Bolsa de Londres cerró el 31 de julio, un día antes de que Alemania declarase la guerra a Rusia.',
        url: 'https://en.wikipedia.org/wiki/July_Crisis',
      ),
    ],
    SignalKind.travelBan: [
      Precedent(
        year: 1939,
        title: 'Segunda Guerra Mundial',
        text: 'El pacto germano-soviético del 23 de agosto se presentó como un acuerdo de no agresión; nueve días después Alemania invadió Polonia. Un acuerdo diplomático puede ser el preparativo, no la paz.',
        url: 'https://en.wikipedia.org/wiki/Molotov%E2%80%93Ribbentrop_Pact',
      ),
    ],
    SignalKind.militaryAir: [
      Precedent(
        year: 1990,
        title: 'Kuwait',
        text: 'Irak concentró tropas en la frontera durante las semanas previas mientras negociaba; invadió Kuwait el 2 de agosto. Las concentraciones militares son actos; las negociaciones, palabras.',
        url: 'https://en.wikipedia.org/wiki/Iraqi_invasion_of_Kuwait',
      ),
    ],
    SignalKind.forecast: [
      Precedent(
        year: 1941,
        title: 'Pearl Harbor',
        text: 'El embargo de petróleo de EE. UU. a Japón (verano de 1941) dejó a Japón con reservas limitadas: el ataque llegó el 7 de diciembre. Cortar el recurso del que depende un rival es un acto de alto riesgo.',
        url: 'https://en.wikipedia.org/wiki/Attack_on_Pearl_Harbor',
      ),
    ],
  };

  /// Lecciones de fondo para leer el mundo (no son señales).
  static const lessons = <({String title, String text, String url})>[
    (
      title: 'Ciclos largos',
      text: 'Ray Dalio, a partir de 500 años de historia, describe imperios que duran en torno a 250 años (con mucha variación) y ciclos de deuda y política de 50 a 100 años dentro. Las señales que mira: deuda, pérdida de peso económico, divisiones internas y un rival que asciende. Es un marco para ordenar datos, no un calendario.',
      url: 'https://www.goodreads.com/quotes/11094627-from-examining-all-these-cases-across-empires-and-across-time',
    ),
    (
      title: 'Cañones o mantequilla',
      text: 'Antes de las grandes guerras el gasto militar sube durante años (el rearme de los años 30) y presiona el resto del presupuesto. Gasto militar al alza con gasto social a la baja es una señal lenta pero seria.',
      url: 'https://en.wikipedia.org/wiki/Guns_versus_butter_model',
    ),
    (
      title: 'Disuasión nuclear',
      text: 'Desde 1945 nadie ha usado el arma nuclear en guerra y no ha habido guerra abierta entre potencias nucleares. Pero la disuasión no ha impedido guerras indirectas ni choques limitados entre ellas (Kargil 1999, India y Pakistán) ni incursiones en territorio de una potencia nuclear (Kursk 2024).',
      url: 'https://en.wikipedia.org/wiki/Nuclear_deterrence',
    ),
    (
      title: 'Dichos y hechos',
      text: 'En varios de los casos que Centinela tiene registrados (Kabul, Ucrania, Yom Kipur), lo oficial decía calma mientras los actos (evacuar, cerrar el cielo, mover barcos y aviones) decían otra cosa. Por eso el motor pesa los actos y casi ignora las declaraciones.',
      url: 'https://www.npr.org/2021/04/27/991260914/state-department-orders-departure-of-nonessential-personnel-from-kabul-embassy',
    ),
  ];

  static List<Precedent> forKinds(Iterable<SignalKind> kinds) => [
    for (final k in kinds) ...?byKind[k],
  ]..sort((a, b) => a.year.compareTo(b.year));
}
