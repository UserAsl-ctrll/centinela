import 'dart:io';

import 'package:centinela/core/advice.dart';
import 'package:centinela/core/brain.dart';
import 'package:centinela/core/crisis_topics.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/situation_theatres.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 24, 12);

Situation sit(
  String title, {
  SituationDomain domain = SituationDomain.natural,
  Set<SituationDomain> also = const {},
  ActionTier tier = ActionTier.act,
  int reach = 2,
  Set<String> places = const {'BE'},
  DateTime? at,
  DateTime? validUntil,
  bool closed = false,
}) => Situation(
  id: 's:$title',
  title: title,
  domain: domain,
  also: also,
  tier: tier,
  reach: reach,
  places: places,
  firstAt: at ?? now,
  updatedAt: at ?? now,
  validUntil: validUntil,
  closed: closed,
  evidence: const [],
);

List<String> ids(Situation s, [Set<Dependency> deps = const {}, Set<String> countries = const {}]) => [
  for (final a in AdviceBook.forSituation(s, PersonalProfile(deps: deps, countries: countries), now)) a.id,
];

void main() {
  setUpAll(() => AdviceBook.use(File(AdviceBook.asset).readAsStringSync()));
  setUp(() => AdviceBook.done = const {});

  test('mientras solo se vigila, lo de lejos no manda llenar garrafas', () {
    Situation board(String id, String title, String place) => Situation(
      id: 'sit:$id:1',
      title: title,
      domain: SituationDomain.military,
      also: const {SituationDomain.hybrid, SituationDomain.energy, SituationDomain.economic},
      tier: ActionTier.watch,
      reach: 1,
      places: {place},
      firstAt: now,
      updatedAt: now,
      evidence: const [],
    );
    for (final s in [board('mar-rojo', 'Mar Rojo y canal de Suez', 'YE'), board('balcanes', 'Balcanes occidentales', 'RS')]) {
      expect(Theatres.ofSituation(s.id), isNotNull, reason: s.id);
      final text = [for (final a in AdviceBook.forSituation(s, const PersonalProfile(), now)) a.text].join(' ');
      expect(text, isNot(contains('Guarda agua')), reason: s.title);
      expect(text, isNot(contains('una semana sola')), reason: s.title);
    }
  });

  group('la biblioteca', () {
    test('es amplia, sin repetidos, y cada consejo dice por qué y de dónde sale', () {
      final all = AdviceBook.cards;
      expect(all.length, inInclusiveRange(150, 260));
      expect({for (final c in all) c.id}.length, all.length);
      expect({for (final c in all) c.text}.length, all.length);
      for (final c in all) {
        expect(c.why, isNotEmpty, reason: c.id);
        expect(c.text.length, lessThanOrEqualTo(125), reason: c.id);
        expect(c.source.url.isEmpty || c.source.url.startsWith('https://'), isTrue, reason: c.id);
        // Sin fuente externa se dice a la cara: es criterio nuestro.
        if (c.source.url.isEmpty) expect(c.source.name, 'Criterio de Centinela', reason: c.id);
        expect(c.tier.index, lessThanOrEqualTo(c.maxTier.index), reason: c.id);
        expect(c.days, greaterThan(0), reason: c.id);
        expect(RegExp(r'^(Si|Cuando|Para|En|Es) ').hasMatch(c.text), isFalse, reason: 'verbo primero: ${c.text}');
      }
      expect(all.where((c) => c.source.url.isNotEmpty).length * 3, greaterThanOrEqualTo(all.length * 2));
    });

    test('nada de dosis, de plantas que se comen, de armas ni de gritos', () {
      final bad = RegExp(r'\d+\s?(mg|ml|miligramos|gramos|gotas)\b|silvestre|setas|\barma\b|cuchillo|[¡!]|[A-ZÁÉÍÓÚ]{6,}', caseSensitive: true);
      for (final c in AdviceBook.cards) {
        expect(bad.hasMatch('${c.text} ${c.why}'), isFalse, reason: '${c.id}: ${c.text} ${c.why}');
      }
    });

    test('todos los temas tienen algo que decir', () {
      for (final t in CrisisTopic.values) {
        expect(AdviceBook.cards.where((c) => c.topics.contains(t)).length, greaterThanOrEqualTo(3), reason: t.name);
      }
    });
  });

  group('proporción', () {
    test('lejos y solo se vigila: nada; en Europa, un consejo tranquilo', () {
      expect(ids(sit('Combates en Sudán', domain: SituationDomain.military, tier: ActionTier.watch, reach: 0, places: const {'SD'})), isEmpty);
      final eu = AdviceBook.forSituation(
        sit('Maniobras rusas junto al Báltico', domain: SituationDomain.military, tier: ActionTier.watch, reach: 1, places: const {'EE'}),
        const PersonalProfile(),
        now,
      );
      expect(eu.length, 1);
      expect(eu.single.urgency, AdviceUrgency.calm);
    });

    test('nunca más de cinco, y «ahora» solo si pasa aquí y está confirmado', () {
      const everything = PersonalProfile(deps: {...Dependency.values});
      for (final tier in ActionTier.values) {
        for (var reach = 0; reach < 3; reach++) {
          for (final (d, t) in [
            (SituationDomain.energy, 'Apagón en media Europa'),
            (SituationDomain.health, 'Brote de gripe'),
            (SituationDomain.natural, 'Inundaciones y temporal de viento'),
            (SituationDomain.cbrn, 'Accidente nuclear'),
          ]) {
            final out = AdviceBook.forSituation(sit(t, domain: d, tier: tier, reach: reach, places: const {'XX'}), everything, now);
            expect(out.length, lessThanOrEqualTo(AdviceBook.most));
            expect(out.length, lessThanOrEqualTo(AdviceBook.room(tier, reach)));
            if (reach < 2 || tier.index < ActionTier.act.index) {
              expect(out.where((a) => a.urgency == AdviceUrgency.now), isEmpty, reason: '$t $tier $reach');
            }
            expect({for (final a in out) a.id}.length, out.length);
          }
        }
      }
    });

    test('una situación cerrada no pide nada', () => expect(ids(sit('Inundaciones en Lieja', closed: true)), isEmpty));
  });

  group('lo que sale en cada caso', () {
    test('brote que va por el aire, con transporte público: evitar la hora punta', () {
      final out = ids(sit('Brote de gripe grave en Bélgica', domain: SituationDomain.health), {Dependency.publicTransport});
      expect(out, contains('aire.transporte'));
      expect(out, contains('aire.ventila'));
      expect(out, isNot(contains('aire.sarampion')), reason: 'no va de sarampión');
      expect(ids(sit('Brote de gripe grave en Bélgica', domain: SituationDomain.health)), isNot(contains('aire.transporte')));
    });

    test('ébola no es gripe: nada de transporte ni mascarillas', () {
      final out = ids(sit('Caso de ébola en Amberes', domain: SituationDomain.health, tier: ActionTier.prepare), {Dependency.publicTransport});
      expect(out, contains('piel.contacto'));
      expect(out.where((i) => i.startsWith('aire.transporte') || i == 'aire.mascarilla'), isEmpty);
    });

    test('corte de luz: agua, nevera y monóxido; el piso alto y el aparato médico cambian el orden', () {
      final s = sit('Corte de luz de dos días en Bruselas', domain: SituationDomain.energy);
      expect(ids(s), containsAll(['luz.agua.banera', 'luz.nevera', 'luz.monoxido']));
      expect(ids(s, {Dependency.highFloor, Dependency.medicalPower}).take(3), containsAll(['luz.alto', 'luz.aparato.ya']));
    });

    test('fallo de pagos: no ir al cajero ni repetir el pago', () {
      final out = ids(sit('Falla el pago con tarjeta de Bancontact en toda Bélgica', domain: SituationDomain.cyber));
      expect(out, containsAll(['banco.cajero', 'banco.repite']));
    });

    test('nube química: dentro y no en el sótano; riada: arriba', () {
      expect(ids(sit('Nube tóxica tras un incendio industrial', domain: SituationDomain.cbrn)), contains('quimica.entra'));
      expect(ids(sit('Inundaciones en Lieja')), containsAll(['riada.sube', 'riada.coche']));
    });

    test('un país que sigues cuenta como más cerca, y habla de viajar', () {
      final s = sit('Bombardeos en el sur de Líbano', domain: SituationDomain.military, reach: 0, places: const {'LB'});
      expect(ids(s, const {}, const {'LB'}), contains('viaje.sal'));
      expect(ids(s).where((i) => i.startsWith('viaje.')), isEmpty);
    });
  });

  test('caduca: con su plazo, con el fin de la situación y con lo viejo', () {
    final a = AdviceBook.forSituation(sit('Temporal de viento en Bélgica', validUntil: now.add(const Duration(hours: 6))), const PersonalProfile(), now);
    expect(a.first.until, now.add(const Duration(hours: 6)));
    expect(ids(sit('Temporal de viento en Bélgica', at: now.subtract(const Duration(days: 90)))), isEmpty);
  });

  test('lo hecho no se repite hasta que vuelve a hacer falta', () {
    final s = sit('Ola de calor en Bélgica');
    expect(ids(s), contains('calor.casa'));
    AdviceBook.done = {'calor.casa': now.subtract(const Duration(days: 1))};
    expect(ids(s), isNot(contains('calor.casa')));
    AdviceBook.done = {'calor.casa': now.subtract(const Duration(days: 4))};
    expect(ids(s), contains('calor.casa'));
    expect(AdviceBook.decodeDone(AdviceBook.encodeDone(AdviceBook.done)), AdviceBook.done);
    expect(AdviceBook.decodeDone('esto no es json'), isEmpty);
  });

  test('una amenaza que aún no ha pasado pide preparar, sin prisas de última hora', () {
    Threat t(ThreatStage stage, {bool unconfirmed = false}) => Threat(
      id: 'x',
      title: 'Un ciberataque contra la red eléctrica',
      domain: SituationDomain.cyber,
      severity: 3,
      stage: stage,
      why: const [],
      reach: 2,
      updatedAt: now,
      unconfirmed: unconfirmed,
    );
    List<Advice> of(Threat x) => AdviceBook.forThreat(x, const PersonalProfile(), now);
    final building = of(t(ThreatStage.building));
    expect([for (final a in building) a.id], containsAll(['agua.reserva', 'efectivo']));
    expect(building.every((a) => a.urgency.index >= AdviceUrgency.week.index), isTrue);
    expect(building.first.threatId, 'x');
    expect(of(t(ThreatStage.horizon)).length, lessThanOrEqualTo(2));
    expect(of(t(ThreatStage.building, unconfirmed: true)).every((a) => a.urgency == AdviceUrgency.calm), isTrue);
  });
}
