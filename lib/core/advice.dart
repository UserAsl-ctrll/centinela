/// La biblioteca de consejos. Esqueleto: lo sustituye quien la escribe; la
/// inteligencia solo elige y ordena lo que hay aquí, nunca inventa medidas.
library;

import 'brain.dart';
import 'personal.dart';
import 'situation.dart';

abstract final class AdviceBook {
  /// Consejos que encajan con [s] para quien tiene el perfil [p], ahora.
  static List<Advice> forSituation(Situation s, PersonalProfile p, DateTime now) => const [];
}
