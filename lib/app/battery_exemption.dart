import 'dart:io';

import 'package:flutter/services.dart';

/// Que Android no recorte los barridos en segundo plano (optimización de
/// batería). Abre el diálogo del sistema; el usuario decide.
///
/// Es lo que más ayuda a que la vigilancia no se pare: sin la optimización,
/// Android deja que la comprobación de cada cuarto de hora vuelva a levantar
/// el servicio ella sola si el sistema lo cerró. Con ella puesta solo puede
/// dejar el aviso «Toca para que Centinela vuelva a vigilar».
///
/// Uso desde la pantalla de Salud: enseñar el botón si [granted] es false, y al
/// tocarlo llamar a [request]. El diálogo no espera: hay que volver a mirar
/// [granted] cuando la app vuelva a primer plano.
abstract final class BatteryExemption {
  static const _ch = MethodChannel('centinela/activity');

  static Future<bool> granted() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('batteryExempt') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> request() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('requestBatteryExemption') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
