import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../vhr/vhr_service.dart';
import '../vhr/wayback/wayback.dart';

// Lo común de las pantallas de alta resolución: fechas en UTC, resolución,
// colores discretos de cada clase, la ficha de una imagen y las reglas de
// qué se puede enseñar a un cliente.

const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'];

String _two(int v) => v.toString().padLeft(2, '0');

/// «12 dic 2026» (fecha UTC).
String vhrDay(DateTime t) {
  final u = t.toUtc();
  return '${u.day}\u00A0${_months[u.month - 1]}\u00A0${u.year}';
}

/// «12 dic» (fecha UTC, sin año).
String vhrDayShort(DateTime t) {
  final u = t.toUtc();
  return '${u.day}\u00A0${_months[u.month - 1]}';
}

/// «12 dic 2026 · 09:14 UTC».
String vhrStamp(DateTime t) {
  final u = t.toUtc();
  return '${vhrDay(u)} · ${_two(u.hour)}:${_two(u.minute)}\u00A0UTC';
}

/// «30 cm», «1,2 m».
String vhrGsd(double m) {
  if (m <= 0) return '?';
  if (m < 1) return '${(m * 100).round()}\u00A0cm';
  return '${m.toStringAsFixed(1).replaceAll('.', ',')}\u00A0m';
}

/// «12,50 USD».
String vhrMoney(double v) => VhrService.money(v);

/// «1», «2,5».
String vhrNum(num v) {
  if (v == v.roundToDouble()) return '${v.round()}';
  final s = v.toStringAsFixed(v.abs() < 10 ? 2 : 1);
  return s.replaceFirst(RegExp(r'0+$'), '').replaceAll('.', ',');
}

/// Óptico o radar.
String vhrKind({required bool sar}) => sar ? 'radar' : 'óptico';

/// Color discreto de la etiqueta de cada clase (los recuadros son blancos).
Color vhrClassColor(VhrClass c) => switch (c) {
  VhrClass.fighter => const Color(0xFFE58A7E),
  VhrClass.largeAircraft => const Color(0xFFE3B865),
  VhrClass.helicopter => const Color(0xFFB09BDB),
  VhrClass.vehicle => const Color(0xFF7DB3E3),
  VhrClass.armored => const Color(0xFF97C485),
  VhrClass.ship => const Color(0xFF74C9C3),
  VhrClass.other => const Color(0xFFBDBDBD),
};

/// «1 caza», «3 aviones grandes».
String vhrCount(VhrClass c, int n) {
  final one = n == 1;
  final word = switch (c) {
    VhrClass.fighter => one ? 'caza' : 'cazas',
    VhrClass.largeAircraft => one ? 'avión grande' : 'aviones grandes',
    VhrClass.helicopter => one ? 'helicóptero' : 'helicópteros',
    VhrClass.vehicle => one ? 'vehículo' : 'vehículos',
    VhrClass.armored => one ? 'blindado' : 'blindados',
    VhrClass.ship => one ? 'barco' : 'barcos',
    VhrClass.other => one ? 'otro' : 'otros',
  };
  return '$n $word';
}

/// «+3», «−2», «0».
String vhrDelta(int d) => d > 0 ? '+$d' : (d < 0 ? '\u2212${-d}' : '0');

/// Sitio propio (lo añadió el usuario).
bool imintUserSite(String id) => id.startsWith('user-');

/// Alta resolución permitida: lado ruso o bielorruso, y nunca en sitios propios.
bool vhrAllowed(ImintSite s) => VhrService.allowed(s) && !imintUserSite(s.id);

/// El recuadro que se pide de un sitio (1 × 1 km alrededor del centro).
VhrAoi vhrAoiOf(ImintSite s, {double km = 1}) => VhrAoi.around(s.lat, s.lon, km);

/// Licencia no comercial (EOX cloudless es CC BY-NC-SA) o de uso personal.
bool vhrNonCommercial(String text) =>
    RegExp(r'\bNC\b|no comercial|non-?commercial|uso personal|EOX|cloudless', caseSensitive: false).hasMatch(text);

/// Una imagen que nunca va a un cliente: Esri Wayback o licencia no comercial.
bool vhrPersonalOnly(VhrImage i) =>
    Wayback.isWayback(i) || vhrNonCommercial(i.license) || vhrNonCommercial(i.credit) || vhrNonCommercial(i.provider);

/// ¿Cubren dos imágenes el mismo recuadro? (se solapan al 85 % o más).
bool vhrSameAoi(VhrAoi a, VhrAoi b) {
  final w = math.min(a.east, b.east) - math.max(a.west, b.west);
  final h = math.min(a.north, b.north) - math.max(a.south, b.south);
  if (w <= 0 || h <= 0) return false;
  final inter = w * h;
  final union = (a.east - a.west) * (a.north - a.south) + (b.east - b.west) * (b.north - b.south) - inter;
  return union > 0 && inter / union >= 0.85;
}

/// La imagen anterior del mismo sitio (del mismo tipo de sensor si la hay).
VhrImage? vhrPrevious(List<VhrImage> images, VhrImage of) {
  final older = [
    for (final i in images)
      if (i.siteId == of.siteId && i.id != of.id && i.capturedAt.isBefore(of.capturedAt)) i,
  ]..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
  return older.where((i) => i.sar == of.sar).firstOrNull ?? older.firstOrNull;
}

/// Recuentos de un análisis (sin los descartados).
Map<VhrClass, int> vhrCounts(VhrAnalysis? a) => a?.counts ?? const {};

/// Lo que se sabe de una imagen, en filas de etiqueta y valor.
List<(String, String)> vhrFicha(VhrImage i, {bool usage = true}) => [
  ('Proveedor', i.provider.trim().isEmpty ? 'sin indicar' : i.provider.trim()),
  ('Sensor', '${i.sensor.trim().isEmpty ? 'sin indicar' : i.sensor.trim()} (${vhrKind(sar: i.sar)})'),
  ('Captura', vhrStamp(i.capturedAt)),
  ('Resolución', '${vhrGsd(i.gsdM)} por píxel'),
  ('Licencia', i.license.trim().isEmpty ? 'sin indicar' : i.license.trim()),
  if (usage)
    ('Uso', vhrPersonalOnly(i) ? 'Solo uso personal: no va a informes' : 'Apta para informes de cliente'),
  if (usage) ('Coste', i.costUsd > 0 ? vhrMoney(i.costUsd) : (i.openData ? 'Gratis (datos abiertos)' : 'Gratis')),
];

/// La línea de crédito de una imagen.
String vhrCredit(VhrImage i) {
  final c = i.credit.trim();
  if (c.isNotEmpty) return c;
  return 'Imagen © ${i.provider.trim().isEmpty ? 'proveedor' : i.provider.trim()} ${i.capturedAt.toUtc().year}';
}
