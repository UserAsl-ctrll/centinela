import 'dart:io';

import 'package:centinela/core/base_rates.dart';
import 'package:centinela/core/forecast.dart';
import 'package:centinela/core/situation.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 23, 12);

SituationEvidence ev(String origin, EvidenceKind kind, {String title = '', bool against = false}) =>
    SituationEvidence(id: origin, kind: kind, origin: origin, title: title, at: now, against: against);

Situation sit(
  SituationDomain domain,
  String title, {
  List<SituationEvidence> evidence = const [],
  Set<String> places = const {},
  bool closed = false,
}) => Situation(
  id: 's',
  title: title,
  domain: domain,
  tier: ActionTier.watch,
  firstAt: now,
  updatedAt: now,
  evidence: evidence,
  places: places,
  closed: closed,
);

void main() {
  setUpAll(() => BaseRates.use(File(BaseRates.asset).readAsStringSync()));

  test('la tabla se lee entera; cada fila tiene fuente, fecha y una cuenta posible', () {
    expect(BaseRates.table.length, greaterThanOrEqualTo(25));
    expect({for (final r in BaseRates.table) r.id}.length, BaseRates.table.length);
    for (final r in BaseRates.table) {
      expect(r.url, startsWith('https://'), reason: r.id);
      expect(r.source, isNotEmpty, reason: r.id);
      expect(r.fact, isNotEmpty, reason: r.id);
      expect(r.k, greaterThan(0), reason: r.id);
      expect(r.to.isAfter(r.from), isTrue, reason: r.id);
      expect(r.domains, isNotEmpty, reason: r.id);
      final e = r.estimate(r.days);
      expect(e.low <= e.p && e.p <= e.high, isTrue, reason: '${r.id}: ${e.low} ${e.p} ${e.high}');
      if (r.probeDays != null) expect(r.rule.automatic, isTrue, reason: r.id);
    }
    expect(BaseRates.table.where((r) => r.rule.automatic).length, greaterThanOrEqualTo(8));
  });

  test('cuentas hechas a mano', () {
    // 330 terremotos en 8036 días, a 30 días.
    expect(BaseRates.byId('quake7')!.estimate(30).p, closeTo(0.7083, 1e-4));
    expect(BaseRates.byId('baltic_cable')!.estimate(90).p, closeTo(0.2571, 1e-4));
    expect(BaseRates.byId('pheic')!.estimate(365).p, closeTo(0.3692, 1e-4));
    // Las tormentas solares vienen de dos en dos días: 194 días son 97.
    expect(BaseRates.byId('geomag3')!.estimate(30).p, closeTo(0.5153, 1e-4));
  });

  test('una situación con una sola fuente da la frecuencia normal, y lo dice', () {
    final o = BaseRates.outlookFor(sit(SituationDomain.hybrid, 'Cable submarino dañado en el Báltico', evidence: [ev('yle', EvidenceKind.press)]), now)!;
    expect(o.forecastId, 'sit:baltic_cable');
    expect(o.p, closeTo(o.baseRate, 1e-9));
    expect(o.basis, contains('sin ajustar'));
    expect(o.horizon.inDays, 90);
  });

  test('orígenes independientes la mueven poco; las palabras y las copias, nada', () {
    Situation s(List<SituationEvidence> e) => sit(SituationDomain.hybrid, 'Cable submarino dañado', evidence: e);
    expect(BaseRates.ratio(s([ev('a', EvidenceKind.official), ev('b', EvidenceKind.press)])), closeTo(1.8, 1e-9));
    expect(BaseRates.ratio(s([ev('a', EvidenceKind.press), ev('a', EvidenceKind.press)])), 1, reason: 'la misma agencia dos veces');
    expect(BaseRates.ratio(s([ev('a', EvidenceKind.press), ev('x', EvidenceKind.social), ev('y', EvidenceKind.words)])), 1);
    expect(BaseRates.ratio(s([ev('a', EvidenceKind.press), ev('n', EvidenceKind.official, against: true)])), closeTo(1 / 1.5, 1e-9));
    final many = [for (var i = 0; i < 20; i++) ev('o$i', EvidenceKind.official, title: 'Otro cable cortado')];
    expect(BaseRates.ratio(s(many)), BaseRates.maxRatio, reason: 'con tope');
    // Que falle el GPS no dice nada de si se cortará un cable.
    SituationEvidence gps(String o) => SituationEvidence(
      id: o,
      kind: EvidenceKind.measurement,
      origin: o,
      title: 'Aviones con el GPS degradado',
      at: now,
    );
    final cable = BaseRates.byId('baltic_cable')!;
    expect(BaseRates.ratio(s([gps('a'), gps('b'), gps('c')]), about: cable), 1);
    final other = BaseRates.outlookFor(s([gps('a'), gps('b'), gps('c')]), now)!;
    expect(other.p, closeTo(other.baseRate, 1e-9));
    final o = BaseRates.outlookFor(s(many), now)!;
    expect(o.high, lessThanOrEqualTo(BaseRates.ceiling));
  });

  test('a un terremoto no lo mueven las noticias', () {
    final o = BaseRates.outlookFor(
      sit(SituationDomain.natural, 'Terremoto en Chile', evidence: [for (var i = 0; i < 5; i++) ev('o$i', EvidenceKind.official)]),
      now,
    )!;
    expect(o.p, closeTo(o.baseRate, 1e-9));
  });

  test('nunca fuera de 2–90 %, en ninguna clase', () {
    for (final r in BaseRates.table) {
      final s = sit(
        r.domains.first,
        r.words.firstOrNull ?? 'x',
        places: r.places,
        evidence: [for (var i = 0; i < 9; i++) ev('o$i', EvidenceKind.official)],
      );
      final o = BaseRates.outlookFor(s, now)!;
      for (final p in [o.p, o.low, o.high, o.baseRate]) {
        expect(p, inInclusiveRange(BaseRates.floor, BaseRates.ceiling), reason: r.id);
      }
    }
  });

  test('sin frecuencia no hay número y se dice por qué', () {
    final war = sit(SituationDomain.military, 'Presión sobre el flanco báltico');
    expect(BaseRates.outlookFor(war, now), isNull);
    expect(BaseRates.reasonWithout(war), contains('ningún modelo publicado'));
    expect(BaseRates.outlookFor(sit(SituationDomain.natural, 'Terremoto', closed: true), now), isNull);
    expect(BaseRates.reasonWithout(sit(SituationDomain.natural, 'Terremoto')), isNull);
  });

  test('las palabras cortas van enteras y el lugar cuenta', () {
    expect(BaseRates.rateFor(sit(SituationDomain.cyber, 'Ataque ddos', places: {'FR'})), isNull, reason: 'la cuenta es de Bélgica');
    expect(BaseRates.rateFor(sit(SituationDomain.cyber, 'Ataque ddos', places: {'BE'}))!.id, 'ddos_be');
    expect(BaseRates.rateFor(sit(SituationDomain.political, 'Un problema agolpeado')), isNull);
  });

  test('la regla va y vuelve de JSON', () {
    for (final r in BaseRates.table) {
      final back = ResolutionRule.fromJson(r.rule.toJson())!;
      expect((back.kind, back.feed, back.min, back.memoryDays), (r.rule.kind, r.rule.feed, r.rule.min, r.rule.memoryDays));
    }
  });
}
