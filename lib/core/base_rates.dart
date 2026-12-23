/// Pronósticos con frecuencia de base para cada situación.
///
/// Esqueleto: la lógica llega con la fase de pronósticos. Mientras tanto no
/// se da ningún porcentaje y se dice por qué.
library;

import 'situation.dart';

abstract final class BaseRates {
  /// La probabilidad, solo si hay con qué calcularla. Null: no se puede dar.
  static SituationOutlook? outlookFor(Situation s, DateTime now) => null;

  /// Por qué no se da un porcentaje.
  static String? reasonWithout(Situation s) =>
      'No podemos estimar una probabilidad: aún no tenemos una frecuencia de base comprobada para algo así.';
}
