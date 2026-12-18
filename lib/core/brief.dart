import 'events.dart';

/// Informe de inteligencia a partir de una foto del mundo.
///
/// Es la interfaz con la futura IA local: el motor decide (qué señales, qué
/// hipótesis, con qué confianza, qué impacto) y el informe lo deja escrito de
/// forma que cada afirmación lleva el número de su fuente. La IA podrá
/// reescribirlo en lenguaje natural o responder preguntas sobre él, pero no
/// inventar: solo puede citar lo que está en [sources].
///
/// Formato de los informes de inteligencia: primero la conclusión (BLUF,
/// «bottom line up front»), luego el porqué, lo que falta y las fuentes.
class IntelBrief {
  IntelBrief._(this.at, this.home, this.bluf, this.sections, this.sources);

  final DateTime at;
  final String? home;

  /// La conclusión, en una o dos frases.
  final String bluf;
  final List<({String title, List<String> lines})> sections;
  final List<SourceRef> sources;

  static IntelBrief build(WorldSnapshot s) {
    final sources = <SourceRef>[];
    final index = <String, int>{};
    String cite(Iterable<SourceRef> refs) {
      final ns = <int>{};
      for (final r in refs) {
        final key = '${r.name}|${r.url}';
        ns.add(index.putIfAbsent(key, () {
          sources.add(r);
          return sources.length;
        }));
      }
      return ns.isEmpty ? '' : ' [${(ns.toList()..sort()).join(', ')}]';
    }

    SourceRef refOf(WorldItem i) =>
        SourceRef(name: feedLabels[i.feed] ?? i.feed, url: i.url, at: i.at, verification: i.verification);

    final home = s.home?.name;
    final sets = [
      for (final h in s.hypotheses)
        if (h.top.id != 'routine') h,
    ];
    final impacts = [
      for (final i in s.impacts)
        if (i.level > 0) i,
    ];

    // Conclusión.
    final parts = <String>[];
    if (sets.isNotEmpty) {
      final t = sets.first;
      parts.add('${t.top.likelihood.label}: ${t.top.title.toLowerCase()} en ${t.countryName}.');
    } else {
      parts.add('Ningún país junta ahora señales de escalada.');
    }
    if (home != null) {
      if (impacts.isEmpty) {
        parts.add('Sin impacto visible en $home.');
      } else {
        final top = impacts.take(3).map((i) => '${i.domain.label.toLowerCase()} (${i.levelLabel.toLowerCase()})');
        parts.add('En $home, lo más expuesto: ${top.join(', ')}.');
      }
    }

    final sections = <({String title, List<String> lines})>[];
    if (sets.isNotEmpty) {
      sections.add((
        title: 'Lo que puede venir',
        lines: [
          for (final h in sets.take(5))
            '${h.countryName}: ${h.top.title} — ${h.top.likelihood.label.toLowerCase()}. '
                'Señales: ${h.signals.map((k) => k.label.toLowerCase()).join(', ')}.'
                '${cite(h.evidence.map(refOf))}'
                '${h.reading == null ? '' : ' ${h.reading!.label} (prensa ×${h.press!.toStringAsFixed(1).replaceAll('.', ',')}).'}'
                '${h.top.missing.isEmpty ? '' : ' Lo confirmaría: ${h.top.missing.first}'}',
        ],
      ));
    }
    if (home != null && impacts.isNotEmpty) {
      sections.add((
        title: 'Impacto en $home',
        lines: [
          for (final i in impacts.take(6))
            if (i.chains.isNotEmpty)
              '${i.domain.label} — ${i.levelLabel.toLowerCase()}, ${i.likelihood.label.toLowerCase()}: '
                  '${i.chains.first.origin} → ${i.chains.first.steps.skip(1).map((st) => st.label).join(' → ')}.'
                  '${cite(i.chains.first.sources)}',
        ],
      ));
    }
    final patterns = [
      for (final l in s.discoveries)
        if (l.status == PatternStatus.confirmed || l.activeNow) l,
    ];
    if (patterns.isNotEmpty) {
      sections.add((
        title: 'Patrones que ha visto la máquina',
        lines: [
          for (final l in patterns.take(5))
            '${l.activeNow ? 'ACTIVO: ' : ''}«${l.aLabel}» se adelanta ${l.lagDays} días a «${l.bLabel}» '
                '(fuerza ${(l.r.abs() * 100).round()} %, ${l.status.label.toLowerCase()})'
                '${l.explanation == null ? ', sin explicar' : '; lo explicaría: ${l.explanation}'}.',
        ],
      ));
    }
    final watch = [
      for (final i in s.items)
        if (i.claim != Claim.fact) i,
    ];
    if (watch.isNotEmpty) {
      sections.add((
        title: 'Se vigila (indicios sin confirmar)',
        lines: [for (final i in watch.take(6)) '${i.title}.${cite([refOf(i)])}'],
      ));
    }
    if (s.trends.isNotEmpty) {
      sections.add((
        title: 'Tendencias lentas${home == null ? '' : ' de $home'}',
        lines: [
          for (final t in s.trends)
            '${t.label}: ${_num(t.value)}${t.unit == '%' ? ' %' : t.unit.isEmpty ? '' : ' ${t.unit}'} (${t.period})'
                '${t.before == null ? '' : '; antes ${_num(t.before!)} (${t.beforePeriod})'}.'
                '${cite([?t.source])}',
        ],
      ));
    }
    return IntelBrief._(s.at, home, parts.join(' '), sections, sources);
  }

  /// Nombre corto de cada fuente.
  static const feedLabels = {
    'gdacs': 'GDACS (ONU y UE)',
    'usgs': 'USGS',
    'eonet': 'NASA EONET',
    'swpc': 'NOAA',
    'gdelt': 'GDELT (prensa mundial)',
    'cap': 'Aviso oficial',
    'emsc': 'EMSC',
    'firms': 'NASA FIRMS',
    'state': 'Departamento de Estado de EE. UU.',
    'easa': 'EASA',
    'kev': 'CISA',
    'wiki': 'Wikipedia (lecturas)',
    'fx': 'Banco Central Europeo',
    'ioda': 'IODA (Georgia Tech)',
    'poly': 'Polymarket',
    'home': 'GDELT (prensa de tu país)',
    'eurostat': 'Eurostat',
    'adsb': 'adsb.lol (recuentos de aviones militares)',
    'sky': 'adsb.lol (aviones en vuelo por zona)',
    'ships': 'IMF PortWatch (barcos por estrechos)',
    'power': 'Energy-Charts (Fraunhofer ISE)',
    'who': 'OMS',
    'fao': 'FAO',
  };

  static String _num(double v) {
    final r = v.abs() >= 100 ? v.round().toString() : v.toStringAsFixed(1);
    return r.replaceAll('.', ',');
  }

  /// Texto para leer o compartir.
  String toText() {
    final b = StringBuffer()
      ..writeln('INFORME CENTINELA · ${at.toUtc().toIso8601String().substring(0, 16).replaceAll('T', ' ')} UTC')
      ..writeln()
      ..writeln('CONCLUSIÓN')
      ..writeln(bluf);
    for (final s in sections) {
      b
        ..writeln()
        ..writeln(s.title.toUpperCase());
      for (final l in s.lines) {
        b.writeln('· $l');
      }
    }
    if (sources.isNotEmpty) {
      b
        ..writeln()
        ..writeln('FUENTES');
      for (final (n, r) in sources.indexed) {
        b.writeln(
          '[${n + 1}] ${r.name}${r.verification == null ? '' : ' (fiabilidad ${r.verification!.letter})'}'
          '${r.url == null ? '' : ' — ${r.url}'}',
        );
      }
    }
    b
      ..writeln()
      ..writeln(
        'Valoración automática a partir de fuentes públicas. La confianza va en palabras, nunca «seguro». '
        'Las decisiones son tuyas.',
      );
    return b.toString();
  }

  /// Para la IA: lo mismo, estructurado. Cada línea cita fuentes por número.
  Map<String, Object?> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'home': home,
    'bluf': bluf,
    'sections': [
      for (final s in sections) {'title': s.title, 'lines': s.lines},
    ],
    'sources': [
      for (final (n, r) in sources.indexed) {...r.toJson(), 'id': n + 1},
    ],
  };
}
