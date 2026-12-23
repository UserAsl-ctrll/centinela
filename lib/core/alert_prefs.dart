import 'dart:convert';

import 'events.dart';
import 'key_value_store.dart';
import 'situation.dart';

/// Lo que la persona ha pedido: qué capas sigue, cuántos avisos al día acepta
/// y a qué hora quiere el resumen. Lo publica la interfaz al abrir la app y al
/// cambiarlo; lo leen el mostrador de avisos y el resumen de la mañana.
///
/// Nunca silencia una emergencia oficial ni algo que pida actuar.
class AlertPrefs extends AppEvent {
  const AlertPrefs({
    required super.source,
    required super.at,
    this.layers = const {},
    this.perDay = defaultPerDay,
    this.briefHour = defaultBriefHour,
  });

  static const defaultPerDay = 3;
  static const defaultBriefHour = 7;

  /// Opciones que se ofrecen.
  static const perDayOptions = [1, 3, 6];
  static const briefHours = [6, 7, 8, 9, 10];

  /// Capas que sigues (vacío: todas).
  final Set<SituationDomain> layers;

  /// Avisos al día, sin contar los que piden actuar ni los oficiales.
  final int perDay;

  /// Hora local del resumen de la mañana.
  final int briefHour;

  bool follows(Situation s) => layers.isEmpty || layers.contains(s.domain) || s.also.any(layers.contains);

  AlertPrefs copyWith({DateTime? at, Set<SituationDomain>? layers, int? perDay, int? briefHour}) => AlertPrefs(
    source: source,
    at: at ?? this.at,
    layers: layers ?? this.layers,
    perDay: perDay ?? this.perDay,
    briefHour: briefHour ?? this.briefHour,
  );

  Map<String, Object?> toJson() => {
    'layers': [for (final l in layers) l.name],
    'perDay': perDay,
    'briefHour': briefHour,
  };

  static AlertPrefs fromJson(Object? raw, DateTime at) {
    if (raw is! Map) return AlertPrefs(source: 'ui', at: at);
    final perDay = raw['perDay'];
    final hour = raw['briefHour'];
    final layers = raw['layers'];
    return AlertPrefs(
      source: 'ui',
      at: at,
      layers: {
        for (final d in SituationDomain.values)
          if (layers is List && layers.contains(d.name)) d,
      },
      perDay: perDay is int && perDay >= 1 && perDay <= 20 ? perDay : defaultPerDay,
      briefHour: hour is int && hour >= 0 && hour <= 23 ? hour : defaultBriefHour,
    );
  }

  @override
  bool get keepHistory => false;
}

/// Dónde se guardan (en el móvil).
abstract final class AlertPrefsStore {
  static const _key = 'avisos.preferencias.v1';

  static Future<AlertPrefs> load(DateTime now, {KeyValueStore? store}) async {
    try {
      final raw = await (store ?? PrefsStore()).read(_key);
      return AlertPrefs.fromJson(raw == null ? null : jsonDecode(raw), now);
    } catch (_) {
      return AlertPrefs(source: 'ui', at: now);
    }
  }

  static Future<void> save(AlertPrefs p, {KeyValueStore? store}) async {
    try {
      await (store ?? PrefsStore()).write(_key, jsonEncode(p.toJson()));
    } catch (_) {
      // Sin almacenamiento: vale para esta sesión.
    }
  }
}
