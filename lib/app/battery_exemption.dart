import 'dart:io';

import 'package:flutter/services.dart';

/// Que Android no recorte los barridos en segundo plano (optimización de
/// batería). Abre el diálogo del sistema; el usuario decide.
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
