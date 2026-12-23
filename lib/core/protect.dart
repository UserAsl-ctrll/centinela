/// Qué hacer ante un accidente nuclear, una nube química o un brote, según
/// las autoridades belgas. Resumido con nuestras palabras; manda siempre la
/// página oficial y lo que digan las autoridades en ese momento.
///
/// Nunca lleva dosis de medicamentos: el yodo es cosa de las autoridades y de
/// su prospecto.
library;

import 'cbrn.dart';

/// Una página oficial y el día que la consultamos.
class ProtectSource {
  const ProtectSource({required this.name, required this.url, required this.checked});
  final String name;
  final String url;

  /// Día de consulta (AAAA-MM-DD).
  final String checked;

  String get line => '$name. Consultado el ${checked.split('-').reversed.map(int.parse).join('/')}.';
}

class ProtectGuide {
  const ProtectGuide({
    required this.kind,
    required this.title,
    required this.first,
    required this.steps,
    required this.avoid,
    required this.sources,
    this.before = const [],
  });
  final CbrnKind kind;
  final String title;

  /// Lo primero, en una frase.
  final String first;

  /// Durante, en orden.
  final List<String> steps;
  final List<String> avoid;

  /// Para dejar hecho con calma.
  final List<String> before;
  final List<ProtectSource> sources;
}

abstract final class Protect {
  static const checked = '2026-12-23';

  static const nuclear = ProtectGuide(
    kind: CbrnKind.nuclear,
    title: 'Accidente nuclear',
    first: 'Entra en el edificio más cercano y quédate dentro.',
    steps: [
      'Cierra puertas y ventanas. Apaga la ventilación, la calefacción de aire y el aire acondicionado.',
      'Ponte en una habitación interior de la planta baja, lejos de las ventanas.',
      'Sigue la radio, la televisión, BE-Alert y las webs oficiales. Sal solo cuando digan que es seguro.',
      'Si estabas fuera: quítate la ropa, métela en una bolsa cerrada fuera de casa, dúchate con jabón y ponte '
          'ropa limpia.',
      'Yodo: solo si las autoridades lo dicen, y cuando lo digan. Solo protege del yodo radiactivo; refugiarse va antes.',
    ],
    avoid: [
      'No tomes yodo por tu cuenta.',
      'No evacúes por tu cuenta: espera las instrucciones.',
      'No vayas a buscar a los niños al colegio: allí siguen las mismas medidas.',
      'No llames si no es urgente: la red hace falta para las emergencias.',
    ],
    before: [
      'Apúntate a BE-Alert y mira si vives en una zona de planificación nuclear.',
      'Pregunta en tu farmacia belga por las pastillas de yodo gratuitas y guárdalas con su prospecto.',
    ],
    sources: [
      ProtectSource(
        name: 'Riesgo nuclear, Centro de Crisis Nacional de Bélgica',
        url: 'https://nuclearrisk.be/en/what-can-you-do',
        checked: checked,
      ),
      ProtectSource(
        name: 'Cuándo tomar yodo, Centro de Crisis Nacional de Bélgica',
        url: 'https://nuclearrisk.be/en/iodine-tablets/when-should-you-take-them',
        checked: checked,
      ),
    ],
  );

  static const chemical = ProtectGuide(
    kind: CbrnKind.chemical,
    title: 'Nube química o humo tóxico',
    first: 'Aléjate del incidente y entra en el edificio más cercano.',
    steps: [
      'Al aire libre, muévete en perpendicular al viento, no a favor ni en contra.',
      'Dentro, cierra puertas y ventanas y apaga la ventilación y el aire acondicionado.',
      'Ponte en una habitación interior de la planta baja y espera el aviso de que ha pasado.',
      'Si te ha tocado una sustancia sospechosa: quítate la ropa, ciérrala en una bolsa y dúchate.',
      'Si te cuesta respirar o tienes vómitos, temblores o desorientación, llama al 112.',
    ],
    avoid: [
      'No te acerques a mirar.',
      'No salgas ni evacúes por tu cuenta: sigue a los servicios de emergencia.',
      'No vayas a por los niños al colegio: allí también se refugian.',
    ],
    before: ['Mira si vives cerca de una empresa Seveso y apúntate a BE-Alert.'],
    sources: [
      ProtectSource(
        name: 'Escape de sustancias químicas, Centro de Crisis Nacional de Bélgica',
        url: 'https://crisiscenter.be/en/risks-belgium/technological-risks/release-chemical-substances',
        checked: checked,
      ),
      ProtectSource(
        name: 'Riesgo Seveso, Centro de Crisis Nacional de Bélgica',
        url: 'https://www.seveso.be/en/what-can-you-do',
        checked: checked,
      ),
    ],
  );

  static const biological = ProtectGuide(
    kind: CbrnKind.biological,
    title: 'Brote o agente biológico',
    first: 'Sigue lo que diga la autoridad sanitaria de tu zona.',
    steps: [
      'Lávate las manos a menudo y ventila las habitaciones comunes.',
      'Evita el contacto cercano con personas enfermas; si convives con una, no compartáis vaso ni plato.',
      'Si estás enfermo, quédate en casa, tápate al toser, usa mascarilla con otras personas y consulta a tu médico.',
      'Ante un escape en un sitio concreto: aléjate, mantén distancia con los demás y llama al 112.',
    ],
    avoid: [
      'No vayas al trabajo, al colegio ni a sitios públicos si estás enfermo.',
    ],
    before: ['Ten al día las vacunas que te recomiende tu médico.'],
    sources: [
      ProtectSource(
        name: 'Enfermedades infecciosas, Centro de Crisis Nacional de Bélgica',
        url: 'https://crisiscenter.be/en/risks-belgium/health-risks/infectious-diseases',
        checked: checked,
      ),
      ProtectSource(
        name: 'Escape de sustancias biológicas, Centro de Crisis Nacional de Bélgica',
        url: 'https://crisiscenter.be/en/risks-belgium/technological-risks/release-biological-substances',
        checked: checked,
      ),
    ],
  );

  static const all = [nuclear, chemical, biological];

  /// La guía de una clase de aviso (null: no hay una propia).
  static ProtectGuide? of(CbrnKind kind) => switch (kind) {
    CbrnKind.nuclear => nuclear,
    CbrnKind.chemical || CbrnKind.smoke => chemical,
    CbrnKind.biological => biological,
    CbrnKind.other => null,
  };
}
