import 'dart:convert';

import 'package:centinela/modules/sos/sos_bridge.dart';
import 'package:flutter/services.dart';

/// Lado nativo de mentira: apunta lo que se le pide y no envía nada.
class FakeSosBridge implements SosBridge {
  FakeSosBridge({SosSettings settings = const SosSettings(), Map<String, Object?> can = ready})
    : config = settings.toJson(),
      can = {...can};

  static const ready = <String, Object?>{
    'sms': true,
    'fine': true,
    'background': true,
    'notifications': true,
    'telephony': true,
    'sim': true,
    'locationOn': true,
    'battery': true,
    'whatsapp': true,
    'widget': false,
    'number': '112',
  };

  Map<String, dynamic> config;
  Map<String, Object?> can;
  Map<String, Object?> run = {};
  final calls = <String>[];
  final opened = <SosOpen>[];
  PickedContact? picked;
  bool grants = true;
  String? refuse;
  void Function(SosSnapshot)? listener;

  SosSnapshot get now => SosSnapshot.parse(jsonEncode({'config': config, 'run': run, 'can': can}));

  /// El servicio cambia algo y lo cuenta.
  void push(Map<String, Object?> state) {
    run = state;
    listener?.call(now);
  }

  @override
  Future<SosSnapshot> get() async => now;
  @override
  Future<SosSnapshot> save(SosSettings s) async {
    config = s.toJson();
    calls.add('save');
    return now;
  }

  @override
  Future<void> begin({required bool drill}) async {
    if (refuse != null) throw PlatformException(code: 'sos', message: refuse);
    calls.add(drill ? 'begin:drill' : 'begin');
  }

  @override
  Future<void> stop({required bool tellOk}) async => calls.add(tellOk ? 'stop:ok' : 'stop');
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<void> setEmergency({required String number, required String country, required bool live}) async =>
      calls.add('emergency:$number:$country:$live');
  @override
  Future<void> rememberFix({
    required double lat,
    required double lon,
    required double accuracyM,
    required DateTime at,
  }) async => calls.add('fix:$lat,$lon');
  @override
  Future<String?> normalize(String phone) async =>
      RegExp(r'^\+\d{7,15}$').hasMatch(phone.replaceAll(' ', '')) ? phone.replaceAll(' ', '') : null;
  @override
  Future<PickedContact?> pickContact() async => picked;
  @override
  Future<bool> ask(SosPermission p) async {
    calls.add('ask:${p.name}');
    if (grants) can[p == SosPermission.location ? 'fine' : p.name] = true;
    return grants;
  }

  @override
  Future<void> open(SosOpen what) async => opened.add(what);
  @override
  void onState(void Function(SosSnapshot)? l) => listener = l;
}
