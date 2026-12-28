import 'dart:io';

import 'package:flutter/services.dart';

/// La notificación que se acaba de tocar: qué situación abre.
abstract final class TappedNotice {
  static const _ch = MethodChannel('centinela/activity');

  /// La recoge una sola vez. Null si no se vino de una notificación, o si el
  /// aviso no tiene ficha (entonces basta con Hoy).
  static Future<String?> take() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('takeOpens').timeout(const Duration(seconds: 3));
    } catch (_) {
      return null;
    }
  }
}
