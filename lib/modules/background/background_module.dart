import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/events.dart';
import '../../core/module.dart';

/// Puente con el servicio nativo que mantiene la app viva.
abstract class KeepAlive {
  Future<void> start(String status);
  Future<void> update(String status);
  Future<void> notify(String title, String body, {required bool urgent});
  Future<void> stop();
  Future<bool> requestNotificationPermission();
}

class _AndroidKeepAlive implements KeepAlive {
  static const _service = MethodChannel('centinela/keepalive');
  static const _activity = MethodChannel('centinela/activity');

  @override
  Future<void> start(String status) => _service.invokeMethod('start', {'status': status});
  @override
  Future<void> update(String status) => _service.invokeMethod('update', {'status': status});
  @override
  Future<void> notify(String title, String body, {required bool urgent}) =>
      _service.invokeMethod('notify', {'title': title, 'body': body, 'urgent': urgent});
  @override
  Future<void> stop() => _service.invokeMethod('stop');
  @override
  Future<bool> requestNotificationPermission() async =>
      await _activity.invokeMethod<bool>('requestNotificationPermission') ?? false;
}

/// Mantiene los módulos funcionando con la pantalla apagada (servicio en
/// primer plano de Android) y convierte alertas y mensajes en notificaciones.
class BackgroundModule implements SurvivalModule {
  BackgroundModule({KeepAlive? keepAlive, bool? isAndroid})
    : _keepAlive = keepAlive ?? _AndroidKeepAlive(),
      _isAndroid = isAndroid ?? Platform.isAndroid;

  final KeepAlive _keepAlive;
  final bool _isAndroid;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _statusTimer;

  @override
  String get id => 'background';
  @override
  String get name => 'Segundo plano';
  @override
  String get description => 'Sigue vigilando con la pantalla apagada y avisa con notificaciones.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async {
    if (!_isAndroid) {
      return const Availability.unavailable(
        'En iOS el sistema mantiene el Bluetooth en segundo plano; las notificaciones llegarán en otra versión.',
      );
    }
    await _keepAlive.requestNotificationPermission(); // sin permiso funciona, pero sin avisos visibles
    return const Availability.ok();
  }

  @override
  Future<void> start(ModuleContext ctx) async {
    try {
      await _keepAlive.start('Vigilando');
    } on PlatformException catch (e) {
      throw ModuleFailure(e.message ?? 'No se pudo arrancar el servicio en segundo plano.');
    }
    _subs
      ..add(
        ctx.bus
            .on<Alert>()
            // Las informativas no suenan, salvo el briefing del día.
            .where((a) => a.level != AlertLevel.info || a.ruleId.startsWith('watch:brief'))
            .listen((a) => _keepAlive.notify(a.title, a.body, urgent: a.level == AlertLevel.critical).ignore()),
      )
      ..add(
        ctx.bus
            .on<MeshMessage>()
            .where((m) => !m.outgoing && !m.historic)
            .listen(
              (m) => _keepAlive.notify(m.isPrivate ? '${m.fromName} (privado)' : m.fromName, m.text, urgent: false).ignore(),
            ),
      );
    _statusTimer = Timer.periodic(const Duration(seconds: 30), (_) => _keepAlive.update(statusLine(ctx)).ignore());
  }

  /// Resumen para la notificación permanente. Público para tests.
  static String statusLine(ModuleContext ctx) {
    final b = ctx.blackboard;
    final near = {for (final p in b.recent<ProximityDetected>(since: const Duration(seconds: 60))) p.key}.length;
    final peers = b.latest<MeshPeers>()?.count ?? 0;
    final battery = b.latest<BatteryStatus>()?.level;
    final mode = ctx.energyMode.value == EnergyMode.patrol ? 'Patrulla' : 'Ahorro';
    return [mode, '$near cerca', '$peers en el grupo', if (battery != null) 'batería $battery %'].join(' · ');
  }

  @override
  Future<void> stop() async {
    _statusTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _keepAlive.stop();
  }
}
