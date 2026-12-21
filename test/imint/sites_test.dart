import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/imint.dart';
import 'package:centinela/core/imint_detect.dart';
import 'package:flutter_test/flutter_test.dart';

/// Límites plausibles de cada zona: (sur, oeste, norte, este) en grados.
const zoneBounds = <ImintZone, (double, double, double, double)>{
  ImintZone.kola: (66, 28, 70.5, 41),
  ImintZone.karelia: (60.5, 29, 66.5, 37.5),
  ImintZone.leningrad: (56, 27, 61.5, 36),
  ImintZone.kaliningrad: (54.2, 19.5, 55.4, 23),
  ImintZone.belarus: (51.2, 23.1, 56.2, 32.8),
  ImintZone.ukraineBorder: (47, 31, 55.5, 42.5),
  ImintZone.natoNorth: (59.5, 14, 71.5, 31.6),
  ImintZone.natoBaltic: (53.8, 20.9, 59.8, 28.3),
  ImintZone.natoPoland: (49, 14, 55, 24.2),
};

void main() {
  final raw = jsonDecode(File(ImintCatalog.asset).readAsStringSync()) as List;
  final sites = ImintCatalog.parse(raw);

  test('el catálogo se lee entero, sin perder entradas', () {
    expect(raw.length, inInclusiveRange(80, 100));
    expect(sites.length, raw.length, reason: 'ImintCatalog.parse descartó entradas');
    for (final s in sites) {
      final j = raw.firstWhere((e) => (e as Map)['id'] == s.id) as Map;
      expect(s.kind.name, j['kind'], reason: '${s.id}: tipo desconocido');
      expect(s.signals.length, (j['signals'] as List).length, reason: '${s.id}: señal desconocida');
    }
  });

  test('los ids son únicos, estables y en minúsculas con guiones', () {
    final ids = [for (final s in sites) s.id];
    expect(ids.toSet().length, ids.length);
    final pattern = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
    for (final id in ids) {
      expect(pattern.hasMatch(id), isTrue, reason: id);
    }
  });

  test('cada zona tiene al menos 3 sitios', () {
    for (final z in ImintZone.values) {
      expect(sites.where((s) => s.zone == z).length, greaterThanOrEqualTo(3), reason: z.label);
    }
  });

  test('las coordenadas caen dentro de su zona', () {
    for (final s in sites) {
      final (south, west, north, east) = zoneBounds[s.zone]!;
      expect(s.lat, inInclusiveRange(south, north), reason: '${s.id}: latitud fuera de ${s.zone.label}');
      expect(s.lon, inInclusiveRange(west, east), reason: '${s.id}: longitud fuera de ${s.zone.label}');
    }
  });

  test('el lado concuerda con la zona', () {
    for (final s in sites) {
      final expected = switch (s.zone) {
        ImintZone.belarus => ImintSide.belarus,
        ImintZone.natoNorth || ImintZone.natoBaltic || ImintZone.natoPoland => ImintSide.nato,
        _ => ImintSide.russia,
      };
      expect(s.side, expected, reason: s.id);
    }
  });

  test('cada sitio tiene motivo, fuentes https, señales y un recuadro de 2 a 5 km', () {
    for (final s in sites) {
      expect(s.why.trim(), isNotEmpty, reason: s.id);
      expect(s.sources, isNotEmpty, reason: s.id);
      for (final u in s.sources) {
        expect(Uri.tryParse(u)?.scheme, 'https', reason: '${s.id}: $u');
      }
      expect(s.signals, isNotEmpty, reason: s.id);
      expect(s.halfKm, inInclusiveRange(2, 5), reason: s.id);
      expect(s.priority, inInclusiveRange(1, 3), reason: s.id);
    }
  });

  test('hay sitios de prioridad 1 en cada lado', () {
    final sides = {for (final s in sites) s.side};
    expect(sides, containsAll([ImintSide.russia, ImintSide.belarus, ImintSide.nato]));
    for (final side in sides) {
      expect(sites.where((s) => s.side == side && s.priority == 1), isNotEmpty, reason: side.label);
    }
  });

  test('están los sitios clave que señalan la prensa y los analistas', () {
    final ids = {for (final s in sites) s.id};
    const key = [
      'ru-kamenka',
      'ru-luga',
      'ru-smuravyevo',
      'ru-petrozavodsk',
      'ru-novaya-vilga',
      'ru-korzunovo',
      'by-asipovichy',
      'ru-yelnya',
    ];
    for (final id in key) {
      expect(ids, contains(id));
      expect(sites.firstWhere((s) => s.id == id).priority, 1, reason: id);
    }
  });
}
