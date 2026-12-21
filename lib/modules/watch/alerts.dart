import '../../core/events.dart';
import '../../core/watch.dart';
import 'store.dart';

/// La mesa de alertas: decide qué propuesta se notifica.
///
/// - Histéresis: misma clave y mismo nivel no se repite (sí si sube).
/// - Presupuesto: como mucho [p1PerDay] notificaciones P1 al día; las
///   demás quedan en la lista (sin sonar).
/// - P0 y rectificaciones siempre suenan. P2 nunca suena.
class AlertDesk {
  AlertDesk({required this.store, required this.publish, this.p1PerDay = 3, this.source = 'watch', this.render});
  final WatchStore store;
  final void Function(AppEvent e) publish;
  final int p1PerDay;
  final String source;

  /// Pone en español lo que esté traducido (titulares dentro del texto).
  final String Function(String text)? render;

  String _es(String t) => render?.call(t) ?? t;

  /// Lo propuesto hoy (para el briefing y la lista de alertas).
  final recent = <IntelAlert>[];

  int _soundedToday(DateTime now) {
    final m = store.part('alertdesk');
    return m is Map ? ((m['${WatchStore.dayOf(now)}'] as num?)?.toInt() ?? 0) : 0;
  }

  void _markSounded(DateTime now) =>
      store.setPart('alertdesk', {'${WatchStore.dayOf(now)}': _soundedToday(now) + 1});

  /// true si se notificó con sonido.
  bool propose(IntelAlert a) {
    final prev = store.alerted[a.key];
    if (prev != null && prev.level >= a.level) return false;
    store.alerted[a.key] = (level: a.level, at: a.at);
    recent
      ..removeWhere((x) => x.key == a.key)
      ..add(a);
    if (recent.length > 100) recent.removeAt(0);
    publish(a);
    final sound = switch (a.priority) {
      IntelPriority.p0 || IntelPriority.correction => true,
      IntelPriority.p1 => _soundedToday(a.at) < p1PerDay,
      IntelPriority.p2 => false,
    };
    if (!sound) return false;
    if (a.priority == IntelPriority.p1) _markSounded(a.at);
    publish(
      Alert(
        source: source,
        at: a.at,
        ruleId: 'watch:${a.key}',
        level: a.priority == IntelPriority.p0 ? AlertLevel.critical : AlertLevel.warning,
        title: '${a.priority == IntelPriority.correction ? 'Rectificación: ' : ''}${_es(a.title)}',
        body: [_es(a.what), if (a.meaning.isNotEmpty) _es(a.meaning)].join(' '),
      ),
    );
    return true;
  }
}
