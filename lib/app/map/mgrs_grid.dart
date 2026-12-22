import 'dart:math';

import 'package:flutter/painting.dart';

import '../../core/coords.dart';
import '../../core/geo.dart';
import 'map_view.dart';

/// Cuadrícula militar (UTM/MGRS) encima del mapa, como en los mapas del
/// Ejército y en ATAK: líneas cada 1 km de cerca, cada 10 km de lejos y cada
/// 100 km más lejos, con sus cifras en los bordes para leer coordenadas a ojo.
abstract final class MgrsGrid {
  /// Separación de las líneas a este zoom, o null si ya no se dibuja.
  static int? spacingFor(double zoom) => zoom >= 12.5
      ? 1000
      : zoom >= 9.5
      ? 10000
      : zoom >= 7
      ? 100000
      : null;

  /// Cifra que se escribe en la línea: kilómetros dentro del cuadrado de 100 km
  /// (dos cifras, «07»), o el cuadrado entero para las líneas de 100 km.
  static String label(double meters, int spacing) =>
      spacing >= 100000 ? '${(meters / 1000).round()} km' : ((meters / 1000).round() % 100).toString().padLeft(2, '0');

  static void paint(Canvas canvas, Size size, MapController cam, {required bool onImage}) {
    final spacing0 = spacingFor(cam.zoom);
    if (spacing0 == null) return;
    final center = Geo.fromMercator(cam.x, cam.y);
    if (center.lat > 84 || center.lat < -80) return;
    final zone = Coords.zoneOf(center);

    GeoPoint geoAt(Offset o) {
      final (mx, my) = cam.toMercator(o, size);
      return Geo.fromMercator(mx.clamp(0.0, 1.0), my.clamp(0.0, 1.0));
    }

    // Extremos UTM de la vista (en la zona del centro), con los bordes muestreados.
    var minE = double.infinity, maxE = -double.infinity, minN = double.infinity, maxN = -double.infinity;
    for (var i = 0; i <= 4; i++) {
      for (final o in [
        Offset(size.width * i / 4, 0),
        Offset(size.width * i / 4, size.height),
        Offset(0, size.height * i / 4),
        Offset(size.width, size.height * i / 4),
      ]) {
        final u = Coords.utmIn(geoAt(o), zone);
        if (u == null) continue;
        minE = min(minE, u.$1);
        maxE = max(maxE, u.$1);
        minN = min(minN, u.$2);
        maxN = max(maxN, u.$2);
      }
    }
    if (!minE.isFinite) return;
    var spacing = spacing0;
    while ((maxE - minE) / spacing > 40 || (maxN - minN) / spacing > 60) {
      spacing *= 10;
    }
    final north = center.lat >= 0;

    // Solo dentro de la zona: en el borde empieza la cuadrícula de la vecina.
    final lon0 = (zone - 1) * 6 - 180.0;
    final west = cam.geoToScreen(GeoPoint(center.lat, lon0), size).dx;
    final east = cam.geoToScreen(GeoPoint(center.lat, lon0 + 6), size).dx;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(max(0, west), 0, min(size.width, east), size.height));

    final color = onImage ? const Color(0xFFFFE14D) : const Color(0xFF1D4ED8);
    final halo = onImage ? const Color(0xCC000000) : const Color(0xE6FFFFFF);
    final thin = Paint()
      ..color = color.withValues(alpha: onImage ? 0.75 : 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final thick = Paint()
      ..color = color.withValues(alpha: onImage ? 0.95 : 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    Offset screen(double e, double n) => cam.geoToScreen(Coords.fromUtm(zone, north, e, n), size);
    final steps = 16;
    final e0 = (minE / spacing).floor() * spacing, n0 = (minN / spacing).floor() * spacing;
    final labelsTop = <(double, String)>[], labelsLeft = <(double, String)>[];
    const topY = 150.0, leftX = 6.0; // bajo la tarjeta de arriba; pegado a la izquierda

    for (var e = e0.toDouble(); e <= maxE + spacing; e += spacing) {
      final pts = [for (var i = 0; i <= steps; i++) screen(e, minN + (maxN - minN) * i / steps)];
      canvas.drawPath(Path()..addPolygon(pts, false), e % (spacing * 10) == 0 ? thick : thin);
      final x = _crossAtY(pts, topY);
      if (x != null && x > west && x < east) labelsTop.add((x, label(e, spacing)));
    }
    for (var n = n0.toDouble(); n <= maxN + spacing; n += spacing) {
      final pts = [for (var i = 0; i <= steps; i++) screen(minE + (maxE - minE) * i / steps, n)];
      canvas.drawPath(Path()..addPolygon(pts, false), n % (spacing * 10) == 0 ? thick : thin);
      final y = _crossAtX(pts, max(leftX, west));
      if (y != null) labelsLeft.add((y, label(n, spacing)));
    }

    void text(String s, Offset at, {bool centered = true}) {
      final tp = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            fontFamily: 'Inter',
            shadows: [
              Shadow(color: halo, blurRadius: 3),
              Shadow(color: halo, blurRadius: 1),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, centered ? at - Offset(tp.width / 2, tp.height / 2) : at - Offset(0, tp.height / 2));
    }

    for (final (x, s) in labelsTop) {
      text(s, Offset(x, topY));
    }
    for (final (y, s) in labelsLeft) {
      if (y > topY + 12) text(s, Offset(max(leftX, west + 2), y), centered: false);
    }
    // El cuadrado de 100 km donde está el centro, para leer la coordenada entera.
    final here = Coords.mgrs(center);
    if (here != null) {
      final parts = here.split(' ');
      text('${parts[0]} ${parts[1]}', Offset(max(leftX, west + 2), topY - 20), centered: false);
    }
    canvas.restore();
  }

  /// Dónde corta la polilínea la horizontal [y].
  static double? _crossAtY(List<Offset> pts, double y) {
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      if ((a.dy - y) * (b.dy - y) <= 0 && a.dy != b.dy) return a.dx + (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy);
    }
    return null;
  }

  /// Dónde corta la polilínea la vertical [x].
  static double? _crossAtX(List<Offset> pts, double x) {
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1], b = pts[i];
      if ((a.dx - x) * (b.dx - x) <= 0 && a.dx != b.dx) return a.dy + (b.dy - a.dy) * (x - a.dx) / (b.dx - a.dx);
    }
    return null;
  }
}
