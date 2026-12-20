/// Barrido mundial: lo que se sale de lo normal en cualquier país.
///
/// Sale de los eventos de GDELT 2.0 (codificación automática CAMEO de la
/// prensa mundial, cada 15 minutos), contados por país y tipo y comparados
/// con su propia línea base. Así aparece lo que no sale en los titulares
/// de aquí (las protestas de Francia semanas antes de llegar a Bélgica).
library;

import 'events.dart';

/// Tipos que se vigilan (raíces CAMEO, más los disturbios: código 145).
enum SweepKind {
  threaten('13', 'Amenazas', 0.3, act: false),
  protest('14', 'Protestas', 0.4, act: false),
  riot('145', 'Disturbios (protesta violenta)', 0.75, act: true),
  posture('15', 'Postura militar', 0.5, act: true),
  coerce('17', 'Coerción (detenciones, prohibiciones)', 0.5, act: true),
  assault('18', 'Asaltos y violencia', 0.8, act: true),
  fight('19', 'Combates', 0.9, act: true),
  massViolence('20', 'Violencia masiva', 1.0, act: true);

  const SweepKind(this.code, this.label, this.severity, {required this.act});

  /// Código CAMEO (raíz de 2 cifras o evento de 3).
  final String code;
  final String label;

  /// 0–1, para la relevancia.
  final double severity;
  final bool act;

  static SweepKind? ofCode(String code) => values.where((k) => k.code == code).firstOrNull;
}

/// Una noticia que sostiene una anomalía.
class SweepRef {
  const SweepRef({required this.title, required this.url, required this.domain, required this.at, this.place, this.mentions = 0});
  final String title;
  final String url;
  final String domain;
  final DateTime at;
  final String? place;
  final int mentions;
}

/// Un país × tipo que se sale de lo normal.
class SweepAnomaly {
  const SweepAnomaly({
    required this.country,
    required this.name,
    required this.kind,
    required this.count,
    required this.expected,
    required this.z,
    required this.level,
    required this.relevance,
    this.domains = 0,
    this.coldStart = false,
    this.trend = const [],
    this.refs = const [],
    this.since,
  });

  /// ISO2.
  final String country;
  final String name;
  final SweepKind kind;

  /// Eventos hoy (en las rebanadas leídas) y lo esperable para las mismas.
  final int count;
  final double expected;
  final double z;

  /// 1 notable, 2 fuerte, 3 extremo.
  final int level;

  /// 0–1: cuánto te importa en Bélgica.
  final double relevance;

  /// Medios distintos que lo cuentan.
  final int domains;

  /// Aún sin 14 días de historia: umbral más exigente.
  final bool coldStart;

  /// Tasa diaria de los últimos 14 días (eventos por rebanada).
  final List<double?> trend;
  final List<SweepRef> refs;

  /// Desde cuándo está anómalo.
  final DateTime? since;

  String get key => 'sweep:$country:${kind.code}';

  double get ratio => expected <= 0 ? count.toDouble() : count / expected;

  String get levelLabel => switch (level) {
    3 => 'Extremo',
    2 => 'Fuerte',
    _ => 'Notable',
  };
}

/// Algo nuevo que casi nadie cuenta todavía.
class OffRadarItem {
  const OffRadarItem({
    required this.title,
    required this.country,
    required this.name,
    required this.kind,
    required this.why,
    required this.novelty,
    required this.relevance,
    this.url,
    this.domains = 0,
  });
  final String title;
  final String country;
  final String name;
  final SweepKind kind;
  final String why;

  /// 0–1: cuánto de esto no se había visto en 30 días.
  final double novelty;
  final double relevance;
  final String? url;
  final int domains;
}

class GlobalSweep extends AppEvent {
  const GlobalSweep({
    required super.source,
    required super.at,
    this.anomalies = const [],
    this.offRadar = const [],
    this.slicesToday = 0,
    this.lastSlice,
    this.historyDays = 0,
    this.countries = 0,
  });

  /// De más a menos importante (relevancia × intensidad).
  final List<SweepAnomaly> anomalies;
  final List<OffRadarItem> offRadar;

  /// Rebanadas de 15 minutos leídas hoy (de 96).
  final int slicesToday;
  final DateTime? lastSlice;

  /// Días de historia acumulada (menos de 14 = arranque en frío).
  final int historyDays;

  /// Países con algún evento vigilado hoy.
  final int countries;

  bool get coldStart => historyDays < 14;

  @override
  bool get keepHistory => false;
}
