import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/brain.dart';
import '../../core/events.dart';
import '../../core/module.dart';
import 'sos_bridge.dart';

export 'sos_bridge.dart';

/// Botón de emergencia, lado de la app: cuenta a los demás cómo va la alarma
/// ([SosState]), acepta órdenes ([SosCommand]) y deja al servicio nativo lo que
/// necesita para no depender de la app: el número del país y la última posición.
///
/// La alarma en sí (cuenta atrás, SMS, GPS, reintentos) es nativa y sigue
/// aunque la app se cierre: android/…/sos/SosService.kt.
class SosModule implements SurvivalModule {
  SosModule({SosBridge? bridge, bool? isAndroid})
    : _bridge = bridge ?? ChannelSosBridge(),
      supported = isAndroid ?? Platform.isAndroid;

  final SosBridge _bridge;

  /// Solo Android deja mandar un SMS sin que la persona toque «enviar».
  final bool supported;

  /// Lo último que se sabe de la alarma y de sus ajustes.
  final snapshot = ValueNotifier<SosSnapshot>(const SosSnapshot());
  final _subs = <StreamSubscription<dynamic>>[];
  ModuleContext? _ctx;
  DateTime? _rememberedAt;

  static const rememberEvery = Duration(minutes: 5);

  @override
  String get id => 'sos';
  @override
  String get name => 'Botón de emergencia';
  @override
  String get description => 'Avisa por SMS a tus contactos con tu ubicación y abre el teléfono con el número de emergencia.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => supported
      ? const Availability.ok()
      : const Availability.unavailable('Solo en Android: los demás sistemas no dejan enviar un SMS sin tocar «enviar».');

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    _bridge.onState(_seen);
    _subs
      ..add(ctx.bus.on<EmergencyInfo>().listen(_country))
      ..add(ctx.bus.on<LocationFix>().listen(_remember))
      ..add(
        ctx.bus.on<SosCommand>().listen(
          (c) => unawaited(c.start ? begin(drill: c.drill) : stopAlarm(tellOk: c.tellOk)),
        ),
      );
    final known = ctx.blackboard.latest<EmergencyInfo>();
    if (known != null) _country(known);
    await refresh();
    await _quietly(_bridge.resume);
  }

  @override
  Future<void> stop() async {
    // Parar el módulo no para la alarma: eso solo lo hace la persona.
    _bridge.onState(null);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _ctx = null;
  }

  void _seen(SosSnapshot s) {
    snapshot.value = s;
    final ctx = _ctx;
    if (ctx != null) ctx.bus.publish(s.toState(ctx.now()));
  }

  void _country(EmergencyInfo e) {
    final c = e.contact;
    if (!c.known) return;
    unawaited(
      _quietly(() => _bridge.setEmergency(number: c.number, country: c.countryCode, live: !e.fromMemory)),
    );
  }

  void _remember(LocationFix f) {
    final last = _rememberedAt;
    if (last != null && f.at.difference(last) < rememberEvery) return;
    _rememberedAt = f.at;
    unawaited(
      _quietly(
        () => _bridge.rememberFix(lat: f.point.lat, lon: f.point.lon, accuracyM: f.accuracyM, at: f.at),
      ),
    );
  }

  /// Vuelve a mirar permisos y estado (al volver de los ajustes de Android).
  Future<void> refresh() async => _seen(await _bridge.get());

  Future<void> save(SosSettings s) async => _seen(await _bridge.save(s));

  /// Para la copia de seguridad. Null si no hay nada puesto.
  Future<String?> exported() async {
    final s = (await _bridge.get()).settings;
    return s.contacts.isEmpty && s.name.isEmpty ? null : jsonEncode(s.toJson());
  }

  /// Suma los contactos de una copia a los que ya haya; lo de ahora manda.
  Future<void> imported(String saved) async {
    final old = SosSettings.fromJson((jsonDecode(saved) as Map).cast<String, dynamic>());
    final now = (await _bridge.get()).settings;
    var next = now.contacts.isEmpty && now.name.isEmpty ? old.copyWith(contacts: const []) : now;
    if (next.name.isEmpty) next = next.copyWith(name: old.name);
    for (final c in old.contacts) {
      if (next.contacts.length >= SosSettings.maxContacts) break;
      if (next.contacts.every((x) => x.phone != c.phone)) next = next.withContact(c);
    }
    await _bridge.save(next);
  }

  /// Añade un contacto a lo que haya guardado en el móvil.
  Future<void> addContact(SosContact c) async => save((await _bridge.get()).settings.withContact(c));

  /// Empieza la cuenta atrás. Devuelve por qué no se ha podido, o null.
  Future<String?> begin({bool drill = false}) => _order(() => _bridge.begin(drill: drill));

  /// Para la alarma. Devuelve por qué no se ha podido, o null.
  Future<String?> stopAlarm({bool tellOk = false}) => _order(() => _bridge.stop(tellOk: tellOk));

  Future<String?> _order(Future<void> Function() f) async {
    String problem;
    try {
      await f();
      return null;
    } on PlatformException catch (e) {
      problem = e.message ?? 'Android no lo ha permitido.';
    } on MissingPluginException {
      problem = 'Este móvil no puede poner la alarma en marcha.';
    } on TimeoutException {
      problem = 'El móvil no ha contestado.';
    }
    final ctx = _ctx;
    if (ctx != null) ctx.bus.publish(snapshot.value.toState(ctx.now(), problem: problem));
    return problem;
  }

  Future<String?> normalize(String phone) => _bridge.normalize(phone);
  Future<PickedContact?> pickContact() => _bridge.pickContact();

  Future<bool> ask(SosPermission p) async {
    var ok = false;
    await _quietly(() async => ok = await _bridge.ask(p));
    await _quietly(refresh);
    return ok;
  }

  Future<void> open(SosOpen what) => _quietly(() => _bridge.open(what));

  /// Lo accesorio no puede tumbar al resto.
  static Future<void> _quietly(Future<void> Function() f) async {
    try {
      await f();
    } on PlatformException {
      // Android no lo permite ahora.
    } on MissingPluginException {
      // Sin pantalla o sin la parte nativa.
    } on TimeoutException {
      // No ha contestado.
    }
  }
}
