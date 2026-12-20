import '../../core/ai.dart';
import '../../core/events.dart';
import '../../core/personal.dart';
import '../../core/tension.dart';
import '../../core/warning.dart';

/// Lo que el modelo de inteligencia recibe y cómo se comprueba lo que dice.
///
/// El modelo solo ve líneas de evidencia numeradas (E1, E2…), sacadas de lo
/// que los motores de Centinela ya han medido. Se le pide que cite esas
/// líneas y que no añada cifras. Después, cualquier cifra de su respuesta
/// que no esté en la evidencia se marca como no verificada: un modelo pequeño
/// puede inventar, y eso tiene que verse.
abstract final class IntelPrompt {
  static const maxEvidence = 24;

  static const system =
      'Eres el analista de Centinela, una app de preparación ante crisis. Escribes en español, claro y breve, '
      'para una persona que vive en el país indicado. Usa SOLO la evidencia numerada que se te da: no inventes '
      'hechos, nombres ni cifras. Cita la evidencia entre corchetes, por ejemplo [E3]. Si la evidencia no basta '
      'para algo, dilo. No exageres ni alarmes: separa lo seguro de lo posible.';

  static List<AiEvidence> evidence({
    WorldSnapshot? world,
    TensionReport? tension,
    PersonalProfile? profile,
    WarningBoard? warning,
  }) {
    final out = <String>[];
    final urls = <String?>[];
    void add(String s, [String? url]) {
      if (out.length >= maxEvidence) return;
      out.add(s);
      urls.add(url);
    }

    if (world != null) {
      for (final s in world.hypotheses.take(4)) {
        final h = s.top;
        add(
          '${s.countryName}: «${h.title}», ${h.likelihood.label.toLowerCase()}. '
          'Señales: ${[for (final k in s.signals) k.label.toLowerCase()].join(', ')}.'
          '${h.missing.isEmpty ? '' : ' Falta para confirmarlo: ${h.missing.first}'}'
          '${h.refutedBy.isEmpty ? '' : ' Lo descartaría: ${h.refutedBy.first}'}',
        );
      }
      for (final i in world.impacts.where((i) => i.level >= 2).take(4)) {
        add(
          'Impacto en ${world.home?.name ?? 'tu país'} · ${i.domain.label}: ${i.levelLabel.toLowerCase()}. '
          'Camino: ${[for (final st in i.chains.first.steps) st.label].join(' → ')}.'
          '${i.personal.isEmpty ? '' : ' Te toca más por: ${i.personal.join(', ').toLowerCase()}.'}',
        );
      }
      final top = [...world.items]..sort((a, b) => b.level.index.compareTo(a.level.index));
      for (final i in top.where((i) => i.level.index >= WorldLevel.high.index).take(6)) {
        add('${i.place ?? i.country ?? ''}: ${i.title}${i.isNear ? ' (cerca de ti)' : ''}.', i.url);
      }
    }
    for (final c in warning?.countries.where((c) => c.level.index >= WarningLevel.convergence.index).take(3) ?? const <WarningCountry>[]) {
      add(
        'Señales previas a una guerra en ${c.name}: ${c.level.label.toLowerCase()}, ${c.dims.length} de 10 dimensiones '
        '(${[for (final d in c.dims) d.label.toLowerCase()].join(', ')})'
        '${c.views == null ? '' : '; VIEWS da ${(c.views!.probability * 100).round()} % de conflicto armado el próximo mes'}.',
      );
    }
    if (tension != null) {
      add('Tensión social en ${tension.countryName}: ${tension.levelLabel.toLowerCase()}, peldaño «${tension.stage.label}». ${tension.headline}.');
      for (final f in tension.factors.where((f) => f.score >= 0.3).take(3)) {
        add('Tensión · ${f.label}: ${f.detail}');
      }
      final hot = tension.days.where((d) => d.risk >= 2).take(2);
      for (final d in hot) {
        add('Día delicado: ${d.day.day}/${d.day.month}, riesgo ${d.label.toLowerCase()}${d.why.isEmpty ? '' : ' (${d.why.join(', ')})'}.');
      }
      if (tension.places.isNotEmpty) add('Sitios más mencionados: ${tension.places.keys.take(3).join(', ')}.');
    }
    if (profile != null && !profile.isEmpty) {
      final weak = profile.weakPoints().take(2);
      add(
        'Perfil de la persona: depende de ${[for (final d in profile.deps) d.label.toLowerCase()].join('; ')}.'
        '${weak.isEmpty ? '' : ' Puntos débiles: ${[for (final w in weak) w.service.label.toLowerCase()].join(', ')}.'}',
      );
    }
    return [
      for (var i = 0; i < out.length; i++) AiEvidence(ref: 'E${i + 1}', text: out[i], url: urls[i]),
    ];
  }

  static String user(List<AiEvidence> ev, String country) => [
    'País: $country.',
    'Evidencia:',
    for (final e in ev) '[${e.ref}] ${e.text}',
    '',
    'Responde con estas cuatro secciones, cada una de dos o tres frases:',
    'SITUACIÓN: qué está pasando ahora.',
    'POR QUÉ IMPORTA: qué conecta con qué y cómo puede llegar a la vida de esta persona.',
    'VIGILAR: qué confirmaría o descartaría lo más importante en los próximos días.',
    'QUÉ HACER: dos o tres acciones concretas y proporcionadas.',
  ].join('\n');

  static final _heads = {
    'situation': RegExp(r'situaci[oó]n\s*:', caseSensitive: false),
    'why': RegExp(r'por\s+qu[eé]\s+importa\s*:', caseSensitive: false),
    'watch': RegExp(r'vigilar\s*:', caseSensitive: false),
    'doNow': RegExp(r'qu[eé]\s+hacer\s*:', caseSensitive: false),
  };

  /// Las cuatro secciones; lo que falte queda vacío.
  static Map<String, String> sections(String text) {
    final marks = <({String key, int start, int end})>[];
    for (final e in _heads.entries) {
      final m = e.value.firstMatch(text);
      if (m != null) marks.add((key: e.key, start: m.start, end: m.end));
    }
    marks.sort((a, b) => a.start.compareTo(b.start));
    final out = {for (final k in _heads.keys) k: ''};
    for (var i = 0; i < marks.length; i++) {
      final end = i + 1 < marks.length ? marks[i + 1].start : text.length;
      out[marks[i].key] = text.substring(marks[i].end, end).replaceAll(RegExp(r'[*#]+'), '').trim();
    }
    return out;
  }

  static final _num = RegExp(r'\d+(?:[.,]\d+)?');

  static String _norm(String n) => n.replaceAll(',', '.').replaceFirst(RegExp(r'\.0+$'), '');

  /// Cifras de la respuesta que no aparecen en la evidencia (las de 0 a 10
  /// y las referencias [E3] no cuentan: son demasiado comunes para juzgarlas).
  static List<String> unverified(String answer, List<AiEvidence> ev) {
    final allowed = {for (final e in ev) for (final m in _num.allMatches(e.text)) _norm(m.group(0)!)};
    final clean = answer.replaceAll(RegExp(r'\[[A-Z]\d+\]'), '');
    final out = <String>{};
    for (final m in _num.allMatches(clean)) {
      final n = _norm(m.group(0)!);
      final v = double.tryParse(n);
      if (v != null && v <= 10) continue;
      if (!allowed.contains(n)) out.add(m.group(0)!);
    }
    return out.toList();
  }
}
