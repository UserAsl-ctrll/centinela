import 'dart:math';

import '../../core/events.dart';
import 'engine/series.dart';

/// Zona del mundo donde se vigila la actividad aérea militar, con los países
/// a los que concierne (para cruzarla con otras señales de esos países).
class Theater {
  const Theater(this.id, this.name, this.south, this.north, this.west, this.east, this.countries);
  final String id;
  final String name;
  final double south, north, west, east;
  final Set<String> countries;

  bool contains(double lat, double lon) => lat >= south && lat <= north && lon >= west && lon <= east;
}

/// Tipo de avión de apoyo que se cuenta.
enum AirRole {
  tanker('aviones cisterna', 'Permiten que cazas y bombarderos operen lejos y durante horas: su concentración suele ir antes de operaciones aéreas.'),
  surveillance('aviones de vigilancia y mando', 'Radar volante, escucha electrónica y patrulla: se despliegan para ver antes de actuar.'),
  airlift('aviones de transporte pesado', 'Un puente aéreo mueve tropas, material o evacúa: suele ir antes de un despliegue.');

  const AirRole(this.label, this.why);
  final String label;
  final String why;
}

/// Actividad aérea militar inusual, a nivel de zona.
///
/// Fuente: adsb.lol (red comunitaria de receptores ADS-B; datos ODbL), lista
/// de aviones marcados como militares que emiten su posición. Solo se usan
/// RECUENTOS por zona y tipo de avión de apoyo. Nunca se guarda ni se enseña
/// la posición, la matrícula ni el indicativo de un avión: lo que interesa es
/// el conjunto ("hay el triple de cisternas de lo normal sobre el Golfo"),
/// que es lo que avisa a la población; no seguir a nadie.
///
/// Limitación: muchos aviones militares vuelan con el transpondedor apagado.
/// Más aviones visibles es una señal; que no se vean no prueba nada.
abstract final class MilitaryAir {
  static final uri = Uri.parse('https://api.adsb.lol/v2/mil');
  static const page = 'https://adsb.lol';

  static const theaters = [
    Theater('gulf', 'Golfo Pérsico', 22, 32, 46, 60, {'IR', 'IQ', 'KW', 'SA', 'BH', 'QA', 'AE', 'OM'}),
    Theater('eastmed', 'Mediterráneo oriental', 30, 37.5, 28, 37, {'IL', 'LB', 'SY', 'CY', 'PS', 'JO', 'EG'}),
    Theater('redsea', 'Mar Rojo y golfo de Adén', 11, 22, 36, 51, {'YE', 'SA', 'ER', 'DJ', 'SD', 'EG', 'SO'}),
    Theater('blacksea', 'Mar Negro', 40.5, 47.5, 27, 42, {'UA', 'RU', 'RO', 'BG', 'TR', 'GE', 'MD'}),
    Theater('eastflank', 'Polonia y el Báltico', 50, 60, 14, 28.5, {'PL', 'LT', 'LV', 'EE', 'BY'}),
    Theater('taiwan', 'Estrecho de Taiwán', 20, 27, 116, 125, {'TW', 'CN'}),
    Theater('korea', 'Península de Corea', 33, 43, 124, 131.5, {'KR', 'KP'}),
  ];

  static Theater? theater(String id) => theaters.where((t) => t.id == id).firstOrNull;

  /// Designadores OACI de tipo de avión (Doc 8643) por papel. Solo llegan
  /// aviones marcados como militares, así que un A332 aquí es un cisterna MRTT.
  static const _roles = {
    'K35R': AirRole.tanker, 'K35E': AirRole.tanker, 'KC46': AirRole.tanker, 'K46': AirRole.tanker, //
    'A332': AirRole.tanker, 'MRTT': AirRole.tanker, 'DC10': AirRole.tanker, 'KC10': AirRole.tanker,
    'E3TF': AirRole.surveillance, 'E3CF': AirRole.surveillance, 'R135': AirRole.surveillance, //
    'P8': AirRole.surveillance, 'E6': AirRole.surveillance, 'Q4': AirRole.surveillance, 'E737': AirRole.surveillance,
    'C17': AirRole.airlift, 'C5': AirRole.airlift, 'C5M': AirRole.airlift, 'A400': AirRole.airlift,
  };

  static AirRole? roleOf(String? type) => type == null ? null : _roles[type.trim().toUpperCase()];

  /// Recuento por zona y papel de una respuesta /v2/mil.
  static Map<(String, AirRole), int> count(Object? json) {
    final out = <(String, AirRole), int>{};
    final list = (json is Map ? json['ac'] : null) as List? ?? const [];
    for (final a in list.whereType<Map<dynamic, dynamic>>()) {
      final role = roleOf(a['t'] as String?);
      final lat = a['lat'], lon = a['lon'];
      if (role == null || lat is! num || lon is! num) continue;
      for (final t in theaters) {
        if (t.contains(lat.toDouble(), lon.toDouble())) out[(t.id, role)] = (out[(t.id, role)] ?? 0) + 1;
      }
    }
    return out;
  }

  static SeriesMeta meta(Theater t, AirRole r) =>
      SeriesMeta(id: 'air:${t.id}:${r.name}', label: 'Aviones militares de apoyo: ${r.label}, ${t.name}', feed: 'adsb');

  /// Días de historia necesarios antes de juzgar.
  static const minDays = 7;

  /// Apunta los recuentos (el máximo de cada día, también los ceros) y
  /// devuelve las zonas donde hoy hay muchos más de lo normal.
  ///
  /// Lo normal = mediana de los máximos diarios anteriores (conservador: el
  /// recuento de ahora es de un instante y se compara con el pico de cada día).
  /// Señal si hay al menos 4 y supera la mediana en 3 escalas robustas y en
  /// el doble.
  static List<WorldItem> assess(SeriesBook book, Map<(String, AirRole), int> counts, DateTime now) {
    final today = SeriesBook.dayOf(now);
    final out = <WorldItem>[];
    for (final t in theaters) {
      for (final r in AirRole.values) {
        final n = counts[(t.id, r)] ?? 0;
        final m = meta(t, r);
        final past = [
          for (final e in (book.data[m.id] ?? const <int, double>{}).entries)
            if (e.key < today && e.key >= today - 60) e.value,
        ]..sort();
        book.put(m, now, n.toDouble(), keepMax: true);
        if (past.length < minDays || n < 4) continue;
        final med = past[past.length ~/ 2];
        final dev = [for (final v in past) (v - med).abs()]..sort();
        final scale = max(1.4826 * dev[dev.length ~/ 2], 1.0);
        if (n < med + 3 * scale || n < 2 * med) continue;
        final high = n >= 3 * med + 2 && n >= 6;
        out.add(
          WorldItem(
            id: 'adsb:${t.id}:${r.name}',
            feed: 'adsb',
            hazard: WorldHazard.signal,
            level: high ? WorldLevel.high : WorldLevel.elevated,
            title: 'Más ${r.label} militares de lo normal: ${t.name} ($n; lo normal, ${med.round()})',
            detail:
                '${r.why} Se cuentan solo los aviones que emiten su posición; muchos vuelan sin ella, así que '
                'que no se vean no prueba nada. Recuento de Centinela con datos de adsb.lol (ODbL).',
            place: t.name,
            point: GeoPoint((t.south + t.north) / 2, (t.west + t.east) / 2),
            at: now,
            url: page,
            layer: IntelLayer.security,
            verification: Verification.provisional,
            claim: Claim.signal,
          ),
        );
      }
    }
    return out;
  }
}
