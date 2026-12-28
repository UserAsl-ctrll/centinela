import 'package:material_ui/material_ui.dart';

import '../core/brain.dart';

/// Los huecos de la portada que rellenan otras partes de la app. Se pasan una
/// vez, al crear la página. Lo que falte tiene una salida segura o no sale.
class HomeSlots {
  const HomeSlots({this.sos, this.saveContact, this.saveBackup, this.restoreBackup});

  /// Abre la pantalla de emergencia. Si falta, el botón enseña a quién llamar.
  final Future<void> Function(BuildContext context)? sos;

  /// Guarda a quién avisar en una emergencia. Si falta, va al plan familiar.
  final Future<void> Function(SosContact contact)? saveContact;

  /// Copia de seguridad de los pronósticos: guardar un archivo y recuperarlo.
  /// Devuelven lo que ha pasado, en una frase, para enseñarla.
  final Future<String> Function(BuildContext context)? saveBackup;
  final Future<String> Function(BuildContext context)? restoreBackup;
}
