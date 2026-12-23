import '../../../core/alert_prefs.dart';
import '../../../core/events.dart';
import '../../../core/situation.dart';
import '../../../core/today.dart';
import '../../../core/translate.dart';
import '../../../core/watch.dart';
import '../../../core/watch_brief.dart';
import '../part.dart';

/// Ensambla el briefing con lo último que ha aportado cada parte. Va la
/// última en la lista de partes. Guarda lo que salió ayer para decir qué es
/// nuevo, y avisa una vez al día (a la hora que pidas, por defecto las 07:00)
/// de que está listo. Si hay situaciones, el aviso parte de ellas.
class BriefPart implements WatchPart {
  BriefPart({this.local = _toLocal});

  /// Hora local (inyectable en pruebas).
  final DateTime Function(DateTime utc) local;
  static DateTime _toLocal(DateTime t) => t.toLocal();

  @override
  String get id => 'brief';

  @override
  List<Collector> get collectors => const [];

  @override
  Future<void> analyze(WatchRun run) async {
    // Que lleguen a la pizarra los aportes recién publicados en esta vuelta.
    await Future<void>.delayed(Duration.zero);
    final latest = <String, BriefContribution>{};
    for (final c in run.board.recent<BriefContribution>()) {
      final prev = latest[c.part];
      if (prev == null || c.at.isAfter(prev.at)) latest[c.part] = c;
    }
    // Los titulares en otros idiomas, en español (el original se guarda).
    final book = run.board.latest<TranslationBook>();
    final translated = <String, BriefTranslation>{};
    final parts = book == null ? latest.values : [for (final c in latest.values) _spanish(c, book, translated)];
    final sections = Briefing.assemble(parts);
    final prefs = run.board.latest<AlertPrefs>();
    final hour = prefs?.briefHour ?? AlertPrefs.defaultBriefHour;
    final edition = Briefing.edition(local(run.now), hour: hour);

    // Lo de ayer, para marcar lo nuevo.
    final state = run.store.part(id);
    final m = state is Map ? state : const {};
    var today = '${m['edition'] ?? ''}' == edition ? Set<String>.from(m['today'] as List? ?? const []) : <String>{};
    final yesterday = '${m['edition'] ?? ''}' == edition
        ? Set<String>.from(m['yesterday'] as List? ?? const [])
        : Set<String>.from(m['today'] as List? ?? const []);
    final keys = {for (final l in sections.values) for (final i in l) Briefing.key(i)};
    today = {...today, ...keys};
    final fresh = yesterday.isEmpty ? <String>{} : keys.difference(yesterday);
    var announced = m['announced'] == edition;

    final h = run.board.latest<SourceHealthReport>();
    final ok = h?.health.values.where((x) => x.fresh(run.now, const Duration(hours: 24))).length ?? 0;
    final stale = [
      for (final s in h?.sources ?? const <IntelSource>[])
        if (!(h!.health[s.id]?.fresh(run.now, const Duration(hours: 24)) ?? false)) s.name,
    ];

    final b = DailyBriefing(
      source: 'watch',
      at: run.now,
      edition: edition,
      sections: sections,
      newSinceYesterday: fresh,
      sourcesOk: ok,
      sourcesTotal: h?.health.length ?? 0,
      stale: stale,
      translated: {
        for (final l in sections.values)
          for (final i in l)
            i.text: ?translated[i.text],
      },
    );
    run.publish(b);

    final situations = run.board.latest<SituationBoard>();
    if (!announced && local(run.now).hour >= hour && (situations != null || b.of(BriefSection.essentials).isNotEmpty)) {
      announced = true;
      run.publish(
        Alert(
          source: 'watch',
          at: run.now,
          ruleId: 'watch:brief:$edition',
          level: AlertLevel.info,
          title: situations == null ? 'Briefing del día listo' : 'Resumen de la mañana',
          body: situations == null
              ? b.of(BriefSection.essentials).map((i) => i.text).join(' · ')
              : MorningText.of(situations, run.now, prefs: prefs, es: book == null ? null : (t) => book.render(t).text),
        ),
      );
    }
    run.store.setPart(id, {
      'edition': edition,
      'today': today.toList(),
      'yesterday': yesterday.toList(),
      'announced': announced ? edition : m['announced'],
    });
  }

  static BriefContribution _spanish(BriefContribution c, TranslationBook book, Map<String, BriefTranslation> out) {
    final items = <BriefItem>[];
    for (final i in c.items) {
      final r = book.render(i.text);
      if (!r.translated || r.text == i.text) {
        items.add(i);
        continue;
      }
      out[r.text] = BriefTranslation(original: i.text, hint: r.hint, doubtful: r.doubtful);
      items.add(
        BriefItem(
          section: i.section,
          text: r.text,
          at: i.at,
          weight: i.weight,
          basis: i.basis,
          url: i.url,
          bloc: i.bloc,
          confidence: i.confidence,
          probability: i.probability,
        ),
      );
    }
    return BriefContribution(source: c.source, at: c.at, part: c.part, items: items);
  }
}
