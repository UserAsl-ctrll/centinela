/// Funciones en pausa hasta la siguiente fase. Su código y sus tests siguen en el
/// repositorio; con `false` no salen en la app y sus módulos no arrancan (no gastan
/// batería ni piden permiso de Bluetooth). Para volver a activarlas, poner `true`.
abstract final class Features {
  /// Radar Bluetooth: distancia a los dispositivos cercanos (tarjeta «Cerca» del
  /// Panel y pantalla Radar). Módulo `radar_ble`.
  static const radar = false;

  /// Grupo: mensajes, SOS, pase de lista y plan familiar por la malla (Bluetooth
  /// y LoRa). Pestaña Grupo y módulo `mesh`.
  static const group = false;

  /// Pestaña Mapa: mapa sin conexión con capas, zonas descargadas, puntos, camino
  /// de vuelta y brújula. El mapa de la pestaña Intel sigue. Quitada a petición
  /// (22-12-2026); el módulo `navigation` sigue guardando posición y camino.
  static const map = false;
}
