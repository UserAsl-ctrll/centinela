import '../../core/events.dart';
import '../../core/watch.dart';
import 'store.dart';

/// La mesa del centro: quita repetidos y pasa cada propuesta al mostrador
/// único (módulo `desk`), que es quien decide si suena, cuándo y con qué cupo.
///
/// - Histéresis: misma clave y mismo nivel no se repite (sí si sube).
/// - Lo de contexto (P2) se queda en la lista: no llega al mostrador.
/// - Aquí ya no hay cupo: antes, lo que pasaba de tres al día se daba por
///   avisado sin haber sonado y no volvía a salir nunca.
class AlertDesk {
  AlertDesk({required this.store, required this.publish, this.source = 'watch', this.render, this.onMark});
  final WatchStore store;
  final void Function(AppEvent e) publish;
  final String source;

  /// Pone en español lo que esté traducido (titulares dentro del texto).
  final String Function(String text)? render;

  /// Se acaba de dar algo por avisado: quien guarda lo hace ya, para que un
  /// cierre de la app no lo repita.
  final void Function()? onMark;

  String _es(String t) => render?.call(t) ?? t;

  /// Lo propuesto hoy (para el briefing y la lista de alertas).
  final recent = <IntelAlert>[];

  /// true si ha pasado al mostrador.
  bool propose(IntelAlert a) {
    final prev = store.alerted[a.key];
    if (prev != null && prev.level >= a.level) return false;
    store.alerted[a.key] = (level: a.level, at: a.at);
    recent
      ..removeWhere((x) => x.key == a.key)
      ..add(a);
    if (recent.length > 100) recent.removeAt(0);
    publish(a);
    final forward = a.priority != IntelPriority.p2;
    if (forward) publish(toAlert(a));
    onMark?.call();
    return forward;
  }

  Alert toAlert(IntelAlert a) => Alert(
    source: source,
    at: a.at,
    ruleId: 'watch:${a.key}',
    level: a.priority == IntelPriority.p0 ? AlertLevel.critical : AlertLevel.warning,
    title: '${a.priority == IntelPriority.correction ? 'Rectificación: ' : ''}${_es(a.title)}',
    body: [_es(a.what), if (a.meaning.isNotEmpty) _es(a.meaning)].join(' '),
    why: a.why,
    official: a.official,
    origins: a.origins,
    originKeys: a.originKeys,
    refs: [...a.basis, ?a.url],
    country: a.country,
    topic: a.topic,
    reach: a.reach,
    wordsOnly: a.wordsOnly,
    retracts: a.priority == IntelPriority.correction,
  );
}
