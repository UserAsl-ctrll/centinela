import 'dart:convert';

import 'package:flutter/services.dart';

import '../../core/brain.dart';

/// Ajustes de la alarma. Viven en un fichero que lee el servicio nativo, para
/// que funcione aunque esta parte de la app no esté en marcha.
class SosSettings {
  const SosSettings({
    this.name = '',
    this.lang = 'es',
    this.countdown = 5,
    this.dailyCap = 60,
    this.discreet = false,
    this.contacts = const [],
  });

  factory SosSettings.fromJson(Map<String, dynamic> j) => SosSettings(
    name: j['name'] as String? ?? '',
    lang: j['lang'] as String? ?? 'es',
    countdown: (j['countdown'] as num?)?.toInt() ?? 5,
    dailyCap: (j['cap'] as num?)?.toInt() ?? 60,
    discreet: j['discreet'] as bool? ?? false,
    contacts: [
      for (final c in (j['contacts'] as List?) ?? const [])
        if (c is Map)
          SosContact(
            name: c['name'] as String? ?? '',
            phone: c['phone'] as String? ?? '',
            sms: c['sms'] as bool? ?? true,
            whatsapp: c['whatsapp'] as bool? ?? true,
          ),
    ],
  );

  /// Cómo te llamas, tal y como lo leerán tus contactos.
  final String name;

  /// Idioma de los mensajes (el de quien los recibe).
  final String lang;
  final int countdown;

  /// SMS al día que pueden gastar las actualizaciones.
  final int dailyCap;
  final bool discreet;
  final List<SosContact> contacts;

  static const countdowns = [0, 3, 5, 10];
  static const caps = [20, 60, 120];
  static const maxContacts = 8;
  static const languages = {
    'es': 'Español',
    'en': 'English',
    'fr': 'Français',
    'nl': 'Nederlands',
    'de': 'Deutsch',
  };

  List<SosContact> get texted => [
    for (final c in contacts)
      if (c.sms) c,
  ];

  SosSettings copyWith({
    String? name,
    String? lang,
    int? countdown,
    int? dailyCap,
    bool? discreet,
    List<SosContact>? contacts,
  }) => SosSettings(
    name: name ?? this.name,
    lang: lang ?? this.lang,
    countdown: countdown ?? this.countdown,
    dailyCap: dailyCap ?? this.dailyCap,
    discreet: discreet ?? this.discreet,
    contacts: contacts ?? this.contacts,
  );

  /// Con [c] al final; si su teléfono ya estaba, lo sustituye.
  SosSettings withContact(SosContact c) => copyWith(
    contacts: [
      for (final x in contacts)
        if (x.phone != c.phone) x,
      c,
    ],
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'lang': lang,
    'countdown': countdown,
    'cap': dailyCap,
    'discreet': discreet,
    'contacts': [
      for (final c in contacts) {'name': c.name, 'phone': c.phone, 'sms': c.sms, 'whatsapp': c.whatsapp},
    ],
  };
}

/// Lo que el móvil deja hacer ahora mismo.
class SosReadiness {
  const SosReadiness({
    this.sms = false,
    this.location = false,
    this.background = false,
    this.notifications = false,
    this.telephony = true,
    this.sim = true,
    this.locationOn = true,
    this.battery = true,
    this.whatsapp = false,
    this.widget = false,
    this.number = '112',
  });

  factory SosReadiness.fromJson(Map<String, dynamic> j) => SosReadiness(
    sms: j['sms'] == true,
    location: j['fine'] == true,
    background: j['background'] == true,
    notifications: j['notifications'] == true,
    telephony: j['telephony'] != false,
    sim: j['sim'] != false,
    locationOn: j['locationOn'] != false,
    battery: j['battery'] == true,
    whatsapp: j['whatsapp'] == true,
    widget: j['widget'] == true,
    number: j['number'] as String? ?? '112',
  );

  final bool sms;

  /// Ubicación precisa.
  final bool location;

  /// Ubicación «siempre»: solo hace falta para seguir tras reiniciar el móvil.
  final bool background;
  final bool notifications;
  final bool telephony;
  final bool sim;

  /// La ubicación del móvil está encendida en los ajustes.
  final bool locationOn;

  /// Android no recorta a Centinela para ahorrar batería.
  final bool battery;
  final bool whatsapp;
  final bool widget;

  /// Número de emergencia que se abriría ahora.
  final String number;
}

/// Un contacto dentro de una alarma en marcha.
class SosLine {
  const SosLine({
    required this.name,
    required this.phone,
    this.sentAt,
    this.deliveredAt,
    this.error = '',
    this.sending = false,
  });
  final String name;
  final String phone;
  final DateTime? sentAt;
  final DateTime? deliveredAt;

  /// Por qué no salió el último; vacío si salió.
  final String error;
  final bool sending;
}

/// Foto completa de la alarma, tal y como la guarda el servicio.
class SosSnapshot {
  const SosSnapshot({
    this.settings = const SosSettings(),
    this.can = const SosReadiness(),
    this.phase = SosPhase.idle,
    this.drill = false,
    this.startedAt,
    this.lat,
    this.lon,
    this.accuracyM,
    this.fixAt,
    this.lines = const [],
    this.log = const [],
  });

  factory SosSnapshot.parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final run = (j['run'] as Map?)?.cast<String, dynamic>() ?? const {};
    final fix = (run['fix'] as Map?)?.cast<String, dynamic>();
    DateTime? at(Object? ms) => ms is num && ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;
    return SosSnapshot(
      settings: SosSettings.fromJson((j['config'] as Map?)?.cast<String, dynamic>() ?? const {}),
      can: SosReadiness.fromJson((j['can'] as Map?)?.cast<String, dynamic>() ?? const {}),
      phase: SosPhase.values.asNameMap()[run['phase']] ?? SosPhase.idle,
      drill: run['drill'] == true,
      startedAt: at(run['startedAt']),
      lat: (fix?['lat'] as num?)?.toDouble(),
      lon: (fix?['lon'] as num?)?.toDouble(),
      accuracyM: (fix?['acc'] as num?)?.toDouble(),
      fixAt: at(fix?['at']),
      lines: [
        for (final l in (run['lines'] as List?) ?? const [])
          if (l is Map)
            SosLine(
              name: l['name'] as String? ?? '',
              phone: l['phone'] as String? ?? '',
              sentAt: at(l['sentAt']),
              deliveredAt: at(l['deliveredAt']),
              error: l['error'] as String? ?? '',
              sending: ((l['flyingId'] as num?) ?? 0) != 0,
            ),
      ],
      log: [
        for (final l in (run['log'] as List?) ?? const [])
          if (l is Map && at(l['at']) != null) (at(l['at'])!, l['text'] as String? ?? ''),
      ],
    );
  }

  final SosSettings settings;
  final SosReadiness can;
  final SosPhase phase;
  final bool drill;
  final DateTime? startedAt;
  final double? lat;
  final double? lon;
  final double? accuracyM;
  final DateTime? fixAt;
  final List<SosLine> lines;

  /// Lo que ha ido pasando, de lo más viejo a lo más nuevo.
  final List<(DateTime, String)> log;

  bool get running => phase == SosPhase.countdown || phase == SosPhase.active;

  SosState toState(DateTime now, {String problem = ''}) => SosState(
    source: 'sos',
    at: now,
    phase: phase,
    startedAt: startedAt,
    lat: lat,
    lon: lon,
    accuracyM: accuracyM,
    fixAt: fixAt,
    drill: drill,
    problem: problem,
    names: {for (final l in lines) l.phone: l.name},
    sent: {for (final l in lines) l.phone: ?l.sentAt},
    delivered: {for (final l in lines) l.phone: ?l.deliveredAt},
    failed: {
      for (final l in lines)
        if (l.error.isNotEmpty) l.phone: l.error,
    },
  );
}

enum SosPermission { sms, location, background, notifications }

/// Pantallas del sistema que se abren desde la configuración.
enum SosOpen { app, location, settings, screen, widget, tile }

/// Contacto elegido en la agenda. Sin [phone], el número no se entiende.
typedef PickedContact = ({String name, String? phone, String raw});

/// Puente con el servicio nativo. En las pruebas es falso: no sale nada.
abstract class SosBridge {
  Future<SosSnapshot> get();
  Future<SosSnapshot> save(SosSettings s);
  Future<void> begin({required bool drill});
  Future<void> stop({required bool tellOk});

  /// Si el servicio se quedó a medias, que siga.
  Future<void> resume();
  Future<void> setEmergency({required String number, required String country, required bool live});
  Future<void> rememberFix({required double lat, required double lon, required double accuracyM, required DateTime at});

  /// Con prefijo de país, o null si no se entiende.
  Future<String?> normalize(String phone);
  Future<PickedContact?> pickContact();
  Future<bool> ask(SosPermission p);
  Future<void> open(SosOpen what);

  /// Cada cambio que apunta el servicio.
  void onState(void Function(SosSnapshot)? listener);
}

class ChannelSosBridge implements SosBridge {
  static const _service = MethodChannel('centinela/sos');
  static const _activity = MethodChannel('centinela/activity');

  /// Android contesta en milisegundos; si no lo hace, mejor decirlo que esperar.
  static const _patience = Duration(seconds: 6);

  Future<T?> _call<T>(String method, [Object? args]) => _service.invokeMethod<T>(method, args).timeout(_patience);

  @override
  Future<SosSnapshot> get() async => SosSnapshot.parse(await _call<String>('get') ?? '{}');
  @override
  Future<SosSnapshot> save(SosSettings s) async =>
      SosSnapshot.parse(await _call<String>('setConfig', jsonEncode(s.toJson())) ?? '{}');
  @override
  Future<void> begin({required bool drill}) => _call<void>('begin', {'drill': drill});
  @override
  Future<void> stop({required bool tellOk}) => _call<void>('stop', {'tellOk': tellOk});
  @override
  Future<void> resume() => _call<void>('resume');
  @override
  Future<void> setEmergency({required String number, required String country, required bool live}) =>
      _call<void>('setEmergency', {'number': number, 'country': country, 'live': live});
  @override
  Future<void> rememberFix({
    required double lat,
    required double lon,
    required double accuracyM,
    required DateTime at,
  }) => _call<void>('rememberFix', {'lat': lat, 'lon': lon, 'acc': accuracyM, 'at': at.millisecondsSinceEpoch});
  @override
  Future<String?> normalize(String phone) => _call<String>('normalize', phone);

  // Estos dos esperan a la persona: sin tope de tiempo.
  @override
  Future<PickedContact?> pickContact() async {
    final m = await _activity.invokeMapMethod<String, String?>('sosPickContact');
    return m == null ? null : (name: m['name'] ?? '', phone: m['phone'], raw: m['raw'] ?? '');
  }

  @override
  Future<bool> ask(SosPermission p) async =>
      await (p == SosPermission.notifications
          ? _activity.invokeMethod<bool>('requestNotificationPermission')
          : _activity.invokeMethod<bool>('sosPermission', p.name)) ??
      false;

  @override
  Future<void> open(SosOpen what) => _call<void>('open', what.name);

  @override
  void onState(void Function(SosSnapshot)? listener) => _service.setMethodCallHandler(
    listener == null
        ? null
        : (call) async {
            if (call.method == 'state') listener(SosSnapshot.parse(call.arguments as String));
          },
  );
}
