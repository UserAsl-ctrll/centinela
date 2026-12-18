/// Triaje START (Simple Triage And Rapid Treatment): clasificar a muchos
/// heridos en segundos con cinco preguntas. Es un algoritmo fijo, de los
/// servicios de emergencia, no una opinión de la máquina.
///
/// Referencia: START, Newport Beach (California), 1983; usado por
/// emergencias de medio mundo. Con POCOS heridos y ayuda de sobra no se
/// hace triaje: se atiende a cada uno.
enum TriageColor {
  red('Rojo', 'Inmediato', 'Necesita atención ya. Controla hemorragias, ponlo de lado si vomita y no lo dejes solo.'),
  yellow('Amarillo', 'Puede esperar', 'Grave pero estable por ahora. Vuelve a mirarlo cada pocos minutos.'),
  green('Verde', 'Leve', 'Puede andar. Apártalo del peligro; puede ayudar con otros.'),
  black(
    'Negro',
    'No respira',
    'No respira ni con la vía aérea abierta. En un desastre con muchos heridos se pasa al siguiente. '
        'Si hay pocos heridos o hay ayuda, empieza la reanimación (RCP) y llama al 112.',
  );

  const TriageColor(this.label, this.meaning, this.action);
  final String label;
  final String meaning;
  final String action;
}

/// Un paso del triaje: una pregunta con su ayuda, o un resultado.
class TriageStep {
  const TriageStep.question(this.id, this.text, this.help) : result = null;
  const TriageStep.result(this.id, TriageColor this.result) : text = '', help = '';
  final String id;
  final String text;
  final String help;
  final TriageColor? result;
}

abstract final class Start {
  static const walks = TriageStep.question(
    'walks',
    '¿Puede andar?',
    'Pide en voz alta: "quien pueda andar, que venga aquí".',
  );
  static const breathes = TriageStep.question('breathes', '¿Respira?', 'Mira el pecho, escucha y siente el aire unos segundos.');
  static const airway = TriageStep.question(
    'airway',
    'Abre la vía aérea: ¿respira ahora?',
    'Inclina la cabeza hacia atrás y levanta el mentón (si sospechas lesión de cuello, solo levanta la mandíbula).',
  );
  static const rate = TriageStep.question(
    'rate',
    '¿Más de 30 respiraciones por minuto?',
    'Cuenta las respiraciones durante 15 segundos y multiplica por 4.',
  );
  static const perfusion = TriageStep.question(
    'perfusion',
    '¿Le falta el pulso en la muñeca, o el color tarda más de 2 segundos en volver?',
    'Busca el pulso en la muñeca, por el lado del pulgar. O aprieta una uña 2 segundos y suéltala: debería volver el color enseguida.',
  );
  static const obeys = TriageStep.question(
    'obeys',
    '¿Obedece órdenes sencillas?',
    'Pídele: "aprieta mi mano" o "abre los ojos".',
  );

  static const first = walks;

  /// Siguiente paso según la respuesta.
  static TriageStep next(TriageStep step, bool yes) => switch (step.id) {
    'walks' => yes ? const TriageStep.result('green', TriageColor.green) : breathes,
    'breathes' => yes ? rate : airway,
    'airway' => yes ? const TriageStep.result('red', TriageColor.red) : const TriageStep.result('black', TriageColor.black),
    'rate' => yes ? const TriageStep.result('red', TriageColor.red) : perfusion,
    'perfusion' => yes ? const TriageStep.result('red', TriageColor.red) : obeys,
    'obeys' => yes ? const TriageStep.result('yellow', TriageColor.yellow) : const TriageStep.result('red', TriageColor.red),
    _ => step,
  };

  /// Clasifica de una vez con las respuestas en orden (para pruebas y para
  /// quien prefiera rellenarlo todo).
  static TriageColor classify(List<bool> answers) {
    var s = first;
    for (final a in answers) {
      if (s.result != null) break;
      s = next(s, a);
    }
    if (s.result == null) throw ArgumentError('Faltan respuestas');
    return s.result!;
  }
}
