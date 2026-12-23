/// El briefing diario: nueve bloques armados por código a partir de lo que
/// aporta cada parte del centro (BriefContribution). La IA local solo pule
/// la redacción de cada bloque, con las mismas citas y sin añadir hechos.
library;

import 'events.dart';
import 'watch.dart';

class DailyBriefing extends AppEvent {
  const DailyBriefing({
    required super.source,
    required super.at,
    required this.edition,
    required this.sections,
    this.newSinceYesterday = const {},
    this.sourcesOk = 0,
    this.sourcesTotal = 0,
    this.stale = const [],
    this.translated = const {},
  });

  /// Día del briefing (aaaa-mm-dd, hora local).
  final String edition;
  final Map<BriefSection, List<BriefItem>> sections;

  /// Textos que no estaban en el briefing de ayer.
  final Set<String> newSinceYesterday;
  final int sourcesOk;
  final int sourcesTotal;

  /// Fuentes sin datos recientes (para no confundir silencio con calma).
  final List<String> stale;

  /// Frases con algo traducido (texto en español → su original).
  final Map<String, BriefTranslation> translated;

  BriefTranslation? translationOf(BriefItem i) => translated[i.text];

  List<BriefItem> of(BriefSection s) => sections[s] ?? const [];
  bool isNew(BriefItem i) => newSinceYesterday.contains(Briefing.key(i));

  /// Huella del contenido: cambia si cambia algo que importe.
  String get digest => stableId('brief', [
    for (final s in BriefSection.values)
      for (final i in of(s)) '${s.name}|${i.text}',
  ].join('\n'));

  @override
  bool get keepHistory => false;
}

/// Una frase del briefing con algo traducido: el original y de qué idioma.
class BriefTranslation {
  const BriefTranslation({required this.original, required this.hint, this.doubtful = false});
  final String original;

  /// «Traducido del ruso».
  final String hint;
  final bool doubtful;
}

/// La redacción pulida por la IA local, por bloque. Si no hay IA, se
/// enseñan las frases del código tal cual.
class BriefingProse extends AppEvent {
  const BriefingProse({
    required super.source,
    required super.at,
    required this.digest,
    required this.sections,
    required this.model,
    this.unverified = const [],
  });

  /// De qué briefing es (DailyBriefing.digest).
  final String digest;
  final Map<BriefSection, String> sections;
  final String model;
  final List<String> unverified;

  @override
  bool get keepHistory => false;
}

/// Reglas del ensamblado.
abstract final class Briefing {
  /// Cuántas frases caben por bloque.
  static const limits = <BriefSection, int>{
    BriefSection.essentials: 3,
    BriefSection.changes: 6,
    BriefSection.eastFlank: 6,
    BriefSection.belgium: 5,
    BriefSection.offRadar: 3,
    BriefSection.topic: 5,
    BriefSection.watch72h: 5,
    BriefSection.scenarios: 4,
    BriefSection.voices: 12,
  };

  /// Voces: como mucho esto por bloque (mismo espacio para todos).
  static const perBloc = 1;

  static String key(BriefItem i) => stableId('bi', '${i.section.name}|${i.text}');

  static String _norm(String t) => t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9áéíóúñü ]'), '').trim();

  /// Arma los bloques: ordena por peso, quita repetidos, recorta, equilibra
  /// las voces por bloque y saca "lo esencial" de lo más importante.
  static Map<BriefSection, List<BriefItem>> assemble(Iterable<BriefContribution> latestPerPart) {
    final all = [for (final c in latestPerPart) ...c.items];
    final by = <BriefSection, List<BriefItem>>{};
    for (final s in BriefSection.values) {
      if (s == BriefSection.essentials) continue;
      final seen = <String>{};
      final items = all.where((i) => i.section == s).toList()
        ..sort((a, b) {
          final w = b.weight.compareTo(a.weight);
          return w != 0 ? w : b.at.compareTo(a.at);
        });
      final out = <BriefItem>[];
      final blocs = <Bloc?, int>{};
      for (final i in items) {
        if (!seen.add(_norm(i.text))) continue;
        if (s == BriefSection.voices) {
          final n = blocs[i.bloc] ?? 0;
          if (n >= perBloc) continue;
          blocs[i.bloc] = n + 1;
        }
        out.add(i);
        if (out.length >= limits[s]!) break;
      }
      if (out.isNotEmpty) by[s] = out;
    }
    // Lo esencial: lo de más peso de los bloques que más te afectan.
    const sources = [BriefSection.eastFlank, BriefSection.belgium, BriefSection.topic, BriefSection.offRadar, BriefSection.changes];
    final candidates = [
      for (final s in sources) ...?by[s],
      for (final i in all)
        if (i.section == BriefSection.essentials) i,
    ];
    // Lo reciente primero: con el mismo peso, lo de hoy gana a lo de hace
    // días, y lo de más de 3 días no entra en lo esencial.
    final newest = candidates.fold<DateTime?>(null, (m, i) => m == null || i.at.isAfter(m) ? i.at : m);
    double fresh(BriefItem i) {
      final h = newest == null ? 0 : newest.difference(i.at).inHours;
      return h <= 24 ? 1.0 : h <= 72 ? 0.8 : 0.0;
    }
    candidates.sort((a, b) => (b.weight * fresh(b)).compareTo(a.weight * fresh(a)));
    final seen = <String>{};
    final essentials = <BriefItem>[];
    for (final i in candidates) {
      if (i.weight * fresh(i) < 0.6 || !seen.add(_norm(i.text))) continue;
      essentials.add(
        BriefItem(
          section: BriefSection.essentials,
          text: i.text,
          at: i.at,
          weight: i.weight,
          basis: i.basis,
          url: i.url,
          bloc: i.bloc,
          confidence: i.confidence,
          probability: i.probability,
        ),
      );
      if (essentials.length >= limits[BriefSection.essentials]!) break;
    }
    if (essentials.isNotEmpty) by[BriefSection.essentials] = essentials;
    return {for (final s in BriefSection.values) s: ?by[s]};
  }

  /// Edición del día en hora local (el briefing "de hoy" sale a las [hour]).
  static String edition(DateTime nowLocal, {int hour = 7}) {
    final d = nowLocal.hour < hour ? nowLocal.subtract(const Duration(days: 1)) : nowLocal;
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }
}
