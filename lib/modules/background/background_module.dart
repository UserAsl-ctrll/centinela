import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/events.dart';
import '../../core/module.dart';
import '../../core/situation.dart';

/// Por dónde sale una notificación. Cada uno es un canal de Android, y la
/// persona puede ajustarlo por separado.
enum NoticeChannel {
  /// «Actuar y emergencias»: tono de alarma y vibración.
  act,

  /// Importante y confirmado, sin prisa: sonido normal.
  important,

  /// Todo lo demás: aparece sin sonar.
  quiet,

  /// Mensajes del grupo.
  messages;

  static NoticeChannel of(AlertDelivery d) => d.loud
      ? act
      : d.sound
      ? important
      : quiet;
}

/// Puente con el servicio nativo que mantiene la app viva.
abstract class KeepAlive {
  Future<void> start(String status);
  Future<void> update(String status);

  /// Con el mismo [id], la nueva sustituye a la que hubiera.
  Future<void> notify(String title, String body, {required String id, required NoticeChannel channel, String? opens});
  Future<void> stop();
  Future<bool> requestNotificationPermission();

  /// Android despierta a la app cada cierto rato: [onTick] mira si toca algo.
  void onTick(void Function()? listener);

  /// Que el móvil no se duerma a mitad de una vuelta. Lo nativo lo suelta solo
  /// a los 10 minutos aunque nadie llame a [release].
  Future<void> hold();
  Future<void> release();
}

class _AndroidKeepAlive implements KeepAlive {
  static const _service = MethodChannel('centinela/keepalive');
  static const _activity = MethodChannel('centinela/activity');

  @override
  Future<void> start(String status) => _service.invokeMethod('start', {'status': status});
  @override
  Future<void> update(String status) => _service.invokeMethod('update', {'status': status});
  @override
  Future<void> notify(String title, String body, {required String id, required NoticeChannel channel, String? opens}) =>
      _service.invokeMethod('notify', {'title': title, 'body': body, 'id': id, 'channel': channel.name, 'opens': opens});
  @override
  Future<void> stop() => _service.invokeMethod('stop');
  @override
  Future<bool> requestNotificationPermission() async {
    try {
      return await _activity.invokeMethod<bool>('requestNotificationPermission') ?? false;
    } on MissingPluginException {
      // Arrancada por el sistema (tras reiniciar el móvil), sin pantalla: no
      // hay a quién preguntar, y no es motivo para no vigilar.
      return false;
    }
  }

  @override
  void onTick(void Function()? listener) => _service.setMethodCallHandler(
    listener == null
        ? null
        : (call) async {
            if (call.method == 'tick') listener();
          },
  );

  @override
  Future<void> hold() => _service.invokeMethod('hold');
  @override
  Future<void> release() => _service.invokeMethod('release');
}

/// Mantiene los módulos funcionando con la pantalla apagada (servicio en
/// primer plano de Android) y pone las notificaciones: lo que decide el
/// mostrador ([AlertDelivery]) y los mensajes del grupo. Nada más: ningún otro
/// módulo puede hacer sonar el móvil por su cuenta.
class BackgroundModule implements SurvivalModule {
  BackgroundModule({KeepAlive? keepAlive, bool? isAndroid})
    : _keepAlive = keepAlive ?? _AndroidKeepAlive(),
      _isAndroid = isAndroid ?? Platform.isAndroid;

  final KeepAlive _keepAlive;
  final bool _isAndroid;
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _statusTimer;

  /// Entregas ya puestas (id y hora), por si el módulo se reinicia.
  final _shown = <String>{};

  /// Quién está en mitad de una vuelta.
  final _working = <String>{};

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
    // Primero a escuchar: aunque Android no deje arrancar el servicio ahora,
    // mientras la app viva los avisos tienen que salir.
    _subs
      ..add(ctx.bus.on<AlertDelivery>().listen((d) => unawaited(_show(ctx, d))))
      ..add(
        ctx.bus
            .on<MeshMessage>()
            .where((m) => !m.outgoing && !m.historic)
            .listen(
              (m) => _keepAlive
                  .notify(
                    m.isPrivate ? '${m.fromName} (privado)' : m.fromName,
                    m.text,
                    id: 'mensaje:${m.id}',
                    channel: NoticeChannel.messages,
                  )
                  .ignore(),
            ),
      )
      ..add(ctx.bus.on<VigilWork>().listen(_onWork))
      ..add(ctx.bus.on<CoverageBoard>().listen((_) => _refresh(ctx)));
    // Lo que el mostrador decidió antes de que este módulo (el último en
    // arrancar) estuviera escuchando.
    for (final d in ctx.blackboard.recent<AlertDelivery>().reversed) {
      unawaited(_show(ctx, d));
    }
    _keepAlive.onTick(() => ctx.bus.publish(VigilTick(source: id, at: ctx.now())));
    _statusTimer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh(ctx));
    try {
      await _keepAlive.start('Vigilando');
    } on PlatformException catch (e) {
      throw ModuleFailure(e.message ?? 'No se pudo arrancar el servicio en segundo plano.');
    }
  }

  Future<void> _show(ModuleContext ctx, AlertDelivery d) async {
    if (!_shown.add('${d.id}@${d.at.microsecondsSinceEpoch}@${d.sound}')) return;
    if (_shown.length > 500) _shown.remove(_shown.first);
    try {
      await _keepAlive.notify(d.title, d.body, id: d.id, channel: NoticeChannel.of(d), opens: d.situationId);
      ctx.bus.publish(DeliveryShown(source: id, at: ctx.now(), id: d.id, deliveredAt: d.at));
    } catch (_) {
      // No consta como enseñada: el mostrador la guarda y la repite al volver.
    }
  }

  void _onWork(VigilWork w) {
    final was = _working.isNotEmpty;
    w.busy ? _working.add(w.source) : _working.remove(w.source);
    if (_working.isNotEmpty == was) return;
    (was ? _keepAlive.release() : _keepAlive.hold()).ignore();
  }

  void _refresh(ModuleContext ctx) => _keepAlive.update(statusLine(ctx)).ignore();

  /// Resumen para la notificación permanente. Público para tests.
  static String statusLine(ModuleContext ctx) {
    final b = ctx.blackboard;
    final near = {for (final p in b.recent<ProximityDetected>(since: const Duration(seconds: 60))) p.key}.length;
    final peers = b.latest<MeshPeers>()?.count ?? 0;
    final battery = b.latest<BatteryStatus>()?.level;
    final mode = ctx.energyMode.value == EnergyMode.patrol ? 'Patrulla' : 'Ahorro';
    return [
      // Lo primero, si no se ve algo: el silencio no puede parecer calma.
      ?b.latest<CoverageBoard>()?.line,
      mode,
      '$near cerca',
      '$peers en el grupo',
      if (battery != null) 'batería $battery %',
    ].join(' · ');
  }

  @override
  Future<void> stop() async {
    _statusTimer?.cancel();
    _keepAlive.onTick(null);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    if (_working.isNotEmpty) _keepAlive.release().ignore();
    _working.clear();
    await _keepAlive.stop();
  }
}
