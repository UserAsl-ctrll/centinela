import 'dart:async';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'battery_exemption.dart';

/// Si hay que enseñar los primeros pasos.
enum FirstRunState {
  /// Ya se hicieron (o se saltaron).
  done,

  /// La app ya se usaba antes de que existieran: se enseñan, pero la
  /// vigilancia no espera a que se terminen.
  upgraded,

  /// Recién instalada: la vigilancia arranca al terminar, para que los permisos
  /// se pidan con su motivo y no de golpe.
  fresh,
}

abstract final class FirstRun {
  static const _key = 'primeros.pasos.v1';

  /// Hay una instalación nueva a mitad de los primeros pasos: el arranque
  /// automático de `main` tiene que esperar.
  static bool waiting = false;

  static Future<FirstRunState> check() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool(_key) ?? false) return FirstRunState.done;
      return p.getKeys().isEmpty ? FirstRunState.fresh : FirstRunState.upgraded;
    } catch (_) {
      return FirstRunState.done; // sin almacenamiento no se podría recordar
    }
  }

  static Future<void> finish() async {
    waiting = false;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, true);
    } catch (_) {
      // Volverán a salir en el próximo arranque.
    }
  }
}

/// Los permisos que se piden al empezar. Todos los contesta la persona en el
/// diálogo del sistema; aquí solo se abre.
class Permissions {
  const Permissions({this.notices = _notices, this.location = _location, this.battery = BatteryExemption.request});
  final Future<bool> Function() notices;
  final Future<bool> Function() location;
  final Future<bool> Function() battery;

  /// El diálogo espera a la persona; pasado esto se da por no contestado.
  static const patience = Duration(minutes: 2);

  static Future<bool> _notices() async {
    try {
      return await const MethodChannel(
            'centinela/activity',
          ).invokeMethod<bool>('requestNotificationPermission').timeout(patience) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _location() async {
    try {
      var p = await Geolocator.checkPermission().timeout(patience);
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission().timeout(patience);
      return p == LocationPermission.always || p == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }
}
