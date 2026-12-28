import 'dart:convert';

import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/situation_signals.dart';
import 'package:centinela/core/situations.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 23, 12);
var _n = 0;

SignalPiece piece({
  String? id,
  String? fact,
  EvidenceKind kind = EvidenceKind.press,
  String origin = 'Agencia Reuters',
  String outlet = 'Medio',
  String title = 'Un hecho',
  double hours = 1,
  SituationDomain domain = SituationDomain.hybrid,
  Set<String> states = const {},
  Set<String> chokes = const {},
  Set<String> ideas = const {},
  bool weak = false,
  bool authority = false,
  bool urgent = false,
  bool resolved = false,
  bool capWatch = false,
  bool interested = false,
  bool against = false,
  String? headline,
}) => SignalPiece(
  fact: fact,
  evidence: SituationEvidence(
    id: id ?? 'e${_n++}',
    kind: kind,
    origin: origin,
    outlet: outlet,
    title: title,
    at: now.subtract(Duration(minutes: (hours * 60).round())),
    interested: interested,
    against: against,
  ),
  headline: headline,
  domain: domain,
  states: states,
  chokepoints: chokes,
  ideas: ideas,
  weak: weak,
  authority: authority,
  urgent: urgent,
  resolved: resolved,
  capWatch: capWatch,
);

SituationBoard run(List<SignalPiece> p, {SituationEngine? engine, DateTime? at, PersonalProfile? profile}) =>
    (engine ?? SituationEngine()).build(p, SituationContext(now: at ?? now, profile: profile ?? const PersonalProfile()));

List<SignalPiece> baltic() => [
  piece(title: 'Cable cut between Finland and Estonia', states: {'FI', 'EE'}, ideas: {'seabed'}, fact: 'a'),
  piece(
    title: 'GPS degradado', states: {}, chokes: {'baltic'}, ideas: {'gnss'}, kind: EvidenceKind.measurement, //
    origin: 'ADS-B', fact: 'b',
  ),
  piece(title: 'Cyberattack on Estonian banks', states: {'EE'}, ideas: {'cyber', 'infra'}, domain: SituationDomain.cyber, origin: 'Agencia AFP', fact: 'c'),
  piece(title: 'Polish troops moved to border', states: {'PL', 'BY'}, ideas: {'troops'}, domain: SituationDomain.military, fact: 'd'),
];

void main() {
  group('juntar', () {
    test('cuatro capas en un tablero son una situación, no cuatro noticias', () {
      final b = run(baltic());
      final s = b.situations.single;
      expect(s.title, 'Presión sobre el flanco este de Europa');
      expect({s.domain, ...s.also}, {SituationDomain.hybrid, SituationDomain.cyber, SituationDomain.military});
      expect(s.reach, 1);
      expect(s.evidence, hasLength(4));
      expect(s.tier, ActionTier.watch, reason: 'juntar capas sube el interés, no la certeza ni el nivel');
      expect(s.summary, contains('Se juntan'));
    });

    test('dos hechos distintos en el mismo país son dos', () {
      final b = run([
        for (final o in ['A', 'B'])
          piece(fact: 'huelga', origin: o, outlet: o, title: 'Huelga general en Bélgica', states: {'BE'}, domain: SituationDomain.social, ideas: {'laborstrike', 'paralyse'}),
        for (final o in ['A', 'B'])
          piece(fact: 'ciber', origin: o, outlet: o, title: 'Ciberataque a los hospitales belgas', states: {'BE'}, domain: SituationDomain.cyber, ideas: {'cyber', 'infra'}),
      ]);
      expect(b.situations, hasLength(2));
    });

    test('diez copias del mismo hecho: una situación y un origen', () {
      final b = run([
        for (var i = 0; i < 10; i++)
          piece(fact: 'f', outlet: 'Medio $i', title: 'Corte de luz en Lieja', states: {'BE'}, domain: SituationDomain.energy, ideas: {'outage'}),
      ]);
      expect(b.situations, isEmpty, reason: 'un origen copiado diez veces no abre nada');
      final s = b.weak.single;
      expect(s.origins, hasLength(1));
      expect(s.outlets, hasLength(10));
      expect(s.confidence, Confidence.low);
      expect(s.tier, ActionTier.watch, reason: 'un solo origen de prensa no basta para pedir nada');
    });

    test('dos Estados fuera de los tableros: se dice qué pasa entre ellos', () {
      final s = run([
        piece(origin: 'A', states: {'BR', 'AR'}, domain: SituationDomain.political, ideas: {'dipbreak'}),
        piece(origin: 'B', states: {'AR', 'BR'}, domain: SituationDomain.political, ideas: {'diplo'}),
      ]).situations.single;
      expect(s.title, 'Argentina y Brasil: ruptura diplomática');
    });

    test('como mucho doce abiertas; el resto baja a señales débiles', () {
      final b = run([
        for (var i = 0; i < 20; i++)
          for (final o in ['A', 'B'])
            piece(fact: 'f$i', origin: o, outlet: o, title: 'Hecho número$i palabra$i distinta$i', states: {'BE'}, domain: SituationDomain.social, ideas: {'laborstrike'}),
      ]);
      expect(b.situations, hasLength(12));
      expect(b.weak, hasLength(8));
    });
  });

  group('nivel', () {
    final home = {'BE'};
    test('solo palabras o redes no pasan de Vigilar', () {
      final b = run([
        for (final k in [EvidenceKind.words, EvidenceKind.social])
          for (var i = 0; i < 6; i++)
            piece(kind: k, origin: 'o$i$k', states: {'BE', 'RU'}, domain: SituationDomain.military, ideas: {'threat', 'outage', 'cyber', 'infra'}, urgent: true),
      ]);
      expect([...b.situations, ...b.weak].every((s) => s.tier == ActionTier.watch), isTrue);
    });

    test('dos orígenes de prensa en casa, con algo útil que hacer: Preparar', () {
      final s = run([
        for (final o in ['Agencia AFP', 'Agencia Belga'])
          piece(fact: 'x', origin: o, outlet: o, states: home, domain: SituationDomain.energy, ideas: {'outage'}, urgent: true),
      ]).situations.single;
      expect(s.tier, ActionTier.prepare, reason: 'son del mismo tipo: aún no puede sonar');
      expect(s.actions, isNotEmpty);
      expect(s.impact.first, contains('puede irse la luz'));
    });

    test('Actuar pide orígenes de tipo distinto, en casa y ahora', () {
      List<SignalPiece> outage({double hours = 1, Set<String> states = const {'BE'}, bool urgent = true}) => [
        piece(fact: 'x', origin: 'Agencia Belga', states: states, domain: SituationDomain.energy, ideas: {'outage'}, urgent: urgent, hours: hours),
        piece(
          fact: 'x', origin: 'Medición de internet (IODA)', kind: EvidenceKind.measurement, states: states, //
          domain: SituationDomain.energy, ideas: {'outage'}, urgent: urgent, hours: hours,
        ),
      ];
      expect(run(outage()).situations.single.tier, ActionTier.act);
      expect(run(outage(states: {'PT'})).situations.single.tier, ActionTier.watch, reason: 'lejos no hay nada que hacer');
      expect(run(outage(hours: 20)).situations.single.tier, ActionTier.prepare, reason: 'ya no es de ahora');
      expect(run(outage(urgent: false)).situations.single.tier, ActionTier.prepare);
    });

    test('una nota oficial suelta que no es de la autoridad no hace sonar nada', () {
      final s = run([
        piece(kind: EvidenceKind.official, origin: 'OTAN', states: home, domain: SituationDomain.cyber, ideas: {'cyber', 'infra'}, urgent: true),
      ]).situations.single;
      expect(s.tier.index, lessThan(ActionTier.act.index));
    });

    test('emergencia oficial: solo la autoridad, para tu zona', () {
      final s = run([
        piece(
          kind: EvidenceKind.official, origin: 'Centro de Crisis', states: home, domain: SituationDomain.cbrn, //
          ideas: {'cbrn'}, authority: true, urgent: true, fact: 'q', headline: 'Quédese dentro',
        ),
      ]).situations.single;
      expect(s.tier, ActionTier.official);
      expect(s.actions.first, contains('cierra puertas'));
    });

    test('el tablero de señales de guerra no pasa de Vigilar, aunque sea en casa', () {
      final s = run([
        piece(kind: EvidenceKind.words, origin: 'Tablero', states: home, domain: SituationDomain.military, capWatch: true, urgent: true, ideas: {'outage'}),
      ]).situations.single;
      expect(s.tier, ActionTier.watch);
    });

    test('la parte interesada se enseña y no suma', () {
      final s = run([
        piece(origin: 'Agencia AFP', states: {'UA'}, domain: SituationDomain.military, ideas: {'weapon', 'kinetic'}),
        piece(origin: 'Voz del Estado: Rusia', title: 'Propaganda de última hora', hours: 0.1, kind: EvidenceKind.words, interested: true, states: {'UA'}, domain: SituationDomain.military, ideas: {'weapon'}),
      ]).weak.single;
      expect(s.origins, {'Agencia AFP'});
      expect(s.summary, isNot(contains('Propaganda de última hora')), reason: '«lo último» lo cuenta alguien sin parte');
      expect(s.evidence, hasLength(2));
    });

    test('una nota local de un solo medio no pasa por delante de una guerra', () {
      final local = [
        for (final (i, t) in ['Drones chinos en la policía de Amberes', 'La policía de Amberes defiende sus drones chinos'].indexed)
          piece(id: 'l$i', title: t, origin: 'Prensa europea en neerlandés', outlet: 'Medio $i', states: {'BE', 'CN'}, domain: SituationDomain.military, ideas: {'weapon'}),
      ];
      final war = [
        for (final o in ['Agencia Reuters', 'Agencia AFP', 'Prensa de EE. UU. en inglés'])
          piece(origin: o, outlet: o, title: 'Combates en Járkov', states: {'UA', 'RU'}, domain: SituationDomain.military, ideas: {'battle'}),
      ];
      final b = run([...local, ...war]);
      expect(b.situations.first.places, contains('UA'));
      expect(b.weak.map((s) => s.places), contains(contains('BE')), reason: 'un origen: señal débil hasta que otro lo confirme');
    });

    test('lo que ha pasado es un suceso que cuentan varios, no el nombre del tema', () {
      final b = run([
        for (final o in ['Agencia Reuters', 'Agencia AFP', 'Prensa de EE. UU. en inglés'])
          piece(fact: 'odesa', origin: o, outlet: o, title: 'Ataque con drones deja Odesa sin luz', states: {'UA', 'RU'}, domain: SituationDomain.military, ideas: {'battle'}),
        piece(origin: 'Agencia EFE', title: 'Moscú celebra un concierto', states: {'RU'}, domain: SituationDomain.military, ideas: {'battle'}),
      ]);
      final s = b.situations.firstWhere((s) => s.places.contains('UA'));
      expect(s.events.first.title, 'Ataque con drones deja Odesa sin luz');
      expect(s.events.first.origins, 3);
      expect([for (final e in s.events) e.title], isNot(contains('Moscú celebra un concierto')));
    });

    test('que nombren a tu país de paso no acerca una guerra', () {
      final b = run([
        for (var i = 0; i < 12; i++)
          piece(id: 'g$i', fact: 'g$i', origin: 'o${i % 4}', outlet: 'm$i', title: 'Combates en Járkov, parte $i', states: {'UA', 'RU'}, domain: SituationDomain.military, ideas: {'battle'}),
        piece(id: 'be', fact: 'be', origin: 'o9', outlet: 'm9', title: 'Bélgica promete aviones a Ucrania', states: {'BE', 'UA'}, domain: SituationDomain.military, ideas: {'weapon'}),
      ]);
      expect(b.situations.firstWhere((s) => s.places.contains('UA')).reach, 1);
    });

    test('sin nada que te toque, vacío: no tienes que hacer nada', () {
      final s = run([
        for (final o in ['a', 'b']) piece(origin: o, states: {'IN', 'PK'}, domain: SituationDomain.military, ideas: {'kinetic'}),
      ]).situations.single;
      expect(s.impact.single, startsWith('Si va a más: '), reason: 'lo que podría pasar, siempre en condicional');
      expect(s.actions, isEmpty);
    });

    test('lo que depende de ti sale en el impacto', () {
      final s = run(
        [
          for (final o in ['a', 'b']) piece(fact: 'x', origin: o, states: home, domain: SituationDomain.energy, ideas: {'outage'}),
        ],
        profile: const PersonalProfile(deps: {Dependency.remoteWork}),
      ).situations.single;
      expect(s.impact.last, contains('trabajo por internet'));
    });
  });

  group('vida', () {
    test('mismo id tras reiniciar, y la versión solo sube si cambia algo', () {
      final e = SituationEngine();
      final p = baltic();
      final first = run(p, engine: e).situations.single;
      expect(run(p, engine: e).situations.single.version, first.version);
      final again = SituationEngine()..load(jsonDecode(jsonEncode(e.toJson())));
      final saved = again.build(const [], SituationContext(now: now), restoring: true).situations.single;
      expect(saved.id, first.id);
      expect(saved.version, first.version);
      final more = run([...p, piece(origin: 'Agencia dpa', states: {'LT'}, ideas: {'sabotage'})], engine: again).situations.single;
      expect(more.id, first.id);
      expect(more.version, greaterThan(first.version));
      expect(more.firstAt, first.firstAt);
    });

    test('sin novedades se cierra, con el plazo de su capa, y luego se olvida', () {
      final e = SituationEngine();
      run(baltic(), engine: e);
      expect(run(const [], engine: e, at: now.add(const Duration(days: 3))).situations, hasLength(1));
      final over = run(const [], engine: e, at: now.add(const Duration(days: 8)));
      expect(over.situations, isEmpty);
      expect(over.closed.single.closed, isTrue);
      expect(run(const [], engine: e, at: now.add(const Duration(days: 11))).closed, isEmpty);
    });

    test('una señal resuelta cierra su situación', () {
      final e = SituationEngine();
      SignalPiece rad({bool resolved = false, double hours = 5}) => piece(
        id: 'rad$resolved', fact: 'senal:rad', kind: EvidenceKind.measurement, origin: 'Telerad', states: {'BE'}, //
        domain: SituationDomain.cbrn, ideas: {'cbrn'}, resolved: resolved, against: resolved, hours: hours,
      );
      expect(run([rad()], engine: e).situations, hasLength(1));
      final b = run([rad(), rad(resolved: true, hours: 0)], engine: e);
      expect(b.situations, isEmpty);
      expect(b.closed, hasLength(1));
    });

    test('un aviso que su fuente retira deja de contar', () {
      final e = SituationEngine();
      run([
        piece(id: 'mundo:cap:1', kind: EvidenceKind.official, states: {'BE'}, domain: SituationDomain.natural, authority: true, urgent: true),
      ], engine: e);
      e.retire((id) => id == 'mundo:cap:1', now);
      final b = run(const [], engine: e);
      expect(b.situations, isEmpty);
      expect(b.closed, hasLength(1));
    });

    test('tendencia: más hechos y capas hoy que ayer, sube', () {
      final s = run([
        piece(states: {'EE', 'RU'}, hours: 30, fact: 'viejo', ideas: {'spy'}),
        ...baltic(),
      ]).situations.single;
      expect(s.trend, 1);
    });
  });

  test('siempre hay «otra cosa», y sin ventaja clara no se señala a ninguna', () {
    final s = run(baltic()).situations.single;
    expect(s.hypotheses.last.id, 'other');
    expect(s.hypotheses.where((h) => h.leading).length, lessThanOrEqualTo(1));
    expect(s.raises, isNotEmpty);
    expect(s.lowers, isNotEmpty);
    expect(s.unseen, isNotEmpty);
  });
}
