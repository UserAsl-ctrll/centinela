import 'package:centinela/core/alert_prefs.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/family_message.dart';
import 'package:centinela/core/family_plan.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/prep.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/today.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/situation_demo.dart';

void main() {
  final now = DateTime.utc(2026, 12, 23, 10); // miércoles
  AlertDelivery delivery({
    ActionTier tier = ActionTier.act,
    DeliveryKind kind = DeliveryKind.fresh,
    String? situationId,
    Duration ago = const Duration(minutes: 10),
  }) => AlertDelivery(
    source: 't',
    at: now.subtract(ago),
    id: 'd1',
    tier: tier,
    title: 'Aviso suelto',
    body: 'Quédate en casa.',
    sound: true,
    kind: kind,
    situationId: situationId,
  );

  group('la respuesta de la cabecera', () {
    test('viéndolo todo y sin nada que hacer, lo dice sin condiciones', () {
      final m = TodayModel.of(board: SituationDemo.board(now), now: now);
      expect(m.ask, TodayAsk.nothing);
      expect(m.headline, 'Hoy no tienes que hacer nada');
      expect(m.watching, 'Vemos 11 de 11 capas. Última vuelta, hace 12 min.');
      expect(m.blindText, isNull);
    });

    test('con una capa a ciegas la calma lleva condición y se dice cuál, desde cuándo y qué significa', () {
      final m = TodayModel.of(board: SituationDemo.board(now, blind: {SituationDomain.energy}), now: now);
      expect(m.headline, 'Por lo que vemos, hoy no tienes que hacer nada');
      expect(m.blindText, contains('Energía e infraestructura, desde las '));
      expect(m.blindText, contains('no significa que esté en calma'));
    });

    test('sin datos, con todo a ciegas o con datos viejos no contesta «nada»', () {
      expect(TodayModel.of(now: now).ask, TodayAsk.waiting);
      final all = TodayModel.of(board: SituationDemo.board(now, blind: SituationDomain.values.toSet()), now: now);
      expect(all.ask, TodayAsk.blind);
      final old = TodayModel.of(board: SituationDemo.board(now, at: now.subtract(const Duration(hours: 5))), now: now);
      expect(old.ask, TodayAsk.blind);
      expect(old.watching, contains('no lo tomes como calma'));
      final unknown = TodayModel.of(
        board: SituationBoard(source: 't', at: now, situations: const []),
        now: now,
      );
      expect(unknown.headline, startsWith('Por lo que vemos'));
      final outside = TodayModel.of(
        board: SituationBoard(source: 't', at: now, situations: const []),
        coverage: SituationDemo.coverage(now),
        now: now,
      );
      expect(outside.headline, 'Hoy no tienes que hacer nada', reason: 'la cobertura puede venir de otra pieza');
    });

    test('lo inmediato manda en portada media hora, no toda la mañana', () {
      TodayAsk after(Duration d) => TodayModel.of(
        board: SituationDemo.board(now, situations: const []),
        deliveries: [
          AlertDelivery(
            source: 'desk',
            at: now.subtract(d),
            id: 'ya:sos',
            tier: ActionTier.act,
            title: 'SOS de Ana',
            body: 'Pide ayuda.',
            sound: true,
            immediate: true,
          ),
        ],
        now: now,
      ).ask;
      expect(after(const Duration(minutes: 5)), TodayAsk.act);
      expect(after(const Duration(minutes: 45)), TodayAsk.nothing);
    });

    test('preparar y actuar, con sus pasos', () {
      final p = TodayModel.of(board: SituationDemo.board(now, situations: [SituationDemo.storm(now)]), now: now);
      expect(p.headline, 'Conviene preparar una cosa');
      expect(p.steps, ['Carga el móvil y la batería externa hoy.']);
      final a = TodayModel.of(
        board: SituationDemo.board(now, situations: [SituationDemo.storm(now), SituationDemo.plume(now)]),
        now: now,
      );
      expect(a.headline, 'Haz esto ahora');
      expect(a.asking.first.id, 'sit:plume', reason: 'lo más urgente, primero');
      expect(a.steps, hasLength(3));
    });

    test('una emergencia oficial lejos, sin nada para ti, no te da órdenes', () {
      final far = Situation(
        id: 'far',
        title: 'Aviso de tsunami en Japón',
        domain: SituationDomain.natural,
        tier: ActionTier.official,
        firstAt: now,
        updatedAt: now,
        places: const {'JP'},
        evidence: const [],
      );
      final m = TodayModel.of(board: SituationDemo.board(now, situations: [far]), now: now);
      expect(m.ask, TodayAsk.nothing);
      expect(m.shown.single.id, 'far');
    });

    test('un aviso sin situación manda; corregido o acabado, no', () {
      final b = SituationDemo.board(now);
      expect(TodayModel.of(board: b, deliveries: [delivery()], now: now).steps, ['Quédate en casa.']);
      for (final k in [DeliveryKind.correction, DeliveryKind.allClear]) {
        final m = TodayModel.of(
          board: b,
          deliveries: [delivery(kind: k, ago: const Duration(minutes: 1)), delivery()],
          now: now,
        );
        expect(m.ask, TodayAsk.nothing, reason: '$k');
      }
      expect(TodayModel.of(board: b, deliveries: [delivery(ago: const Duration(hours: 9))], now: now).ask, TodayAsk.nothing);
    });
  });

  test('las capas que no sigues no salen en Hoy, pero se cuentan; lo que pide algo sale siempre', () {
    final prefs = AlertPrefs(source: 't', at: now, layers: const {SituationDomain.cyber});
    final m = TodayModel.of(
      board: SituationDemo.board(
        now,
        situations: [SituationDemo.storm(now), SituationDemo.cables(now), SituationDemo.simple(now, 1)],
      ),
      prefs: prefs,
      now: now,
    );
    expect([for (final s in m.shown) s.id], ['sit:storm', 'sit:1']);
    expect(m.muted, 1);
  });

  test('qué ha cambiado: nuevas, suben, novedades y acabadas; ida y vuelta por JSON', () {
    final before = SituationDemo.board(
      now,
      situations: [SituationDemo.storm(now, tier: ActionTier.watch), SituationDemo.simple(now, 1), SituationDemo.simple(now, 2)],
    );
    final seen = TodaySeen.fromJson(TodaySeen.of(before, now.subtract(const Duration(hours: 8))).toJson())!;
    final m = TodayModel.of(
      board: SituationDemo.board(
        now,
        situations: [SituationDemo.storm(now), SituationDemo.cables(now), SituationDemo.simple(now, 2)],
        closed: [SituationDemo.simple(now, 1)],
      ),
      seen: seen,
      now: now,
    );
    expect({for (final c in m.changes) (c.kind, c.situationId)}, {
      (ChangeKind.up, 'sit:storm'),
      (ChangeKind.fresh, 'sit:cables'),
      (ChangeKind.over, 'sit:1'),
    });
    expect(TodaySeen.fromJson('roto'), isNull);
  });

  test('la fila de capas pone delante lo abierto y lo que va a ciegas, y lo dice con palabras', () {
    final m = TodayModel.of(
      board: SituationDemo.board(now, situations: [SituationDemo.simple(now, 1)], blind: {SituationDomain.space, SituationDomain.cyber}),
      now: now,
    );
    expect(m.layers.first.domain, SituationDomain.cyber);
    expect(m.layers.first.label, 'A ciegas, 1 abierta');
    expect(m.layers[1].label, 'A ciegas');
    expect(m.layers.last.label, 'Viendo');
  });

  test('el parte hablado cabe en un minuto y no esconde lo que va a ciegas', () {
    final m = TodayModel.of(
      board: SituationDemo.board(
        now,
        situations: [SituationDemo.plume(now), SituationDemo.storm(now), SituationDemo.cables(now), SituationDemo.simple(now, 1)],
        weak: [SituationDemo.rumour(now)],
        blind: {SituationDomain.health},
      ),
      now: now,
    );
    final said = m.spoken();
    expect(said.first, 'Haz esto ahora.');
    expect(said.join(' '), contains('A ciegas: salud'));
    expect(said.join(' ').split(' ').length, lessThanOrEqualTo(150));
  });

  test('la probabilidad se dice como frecuencia', () {
    expect(SituationText.often(0.2), 'unas 2 de cada 10 veces');
    expect(SituationText.often(0.1), 'alrededor de 1 de cada 10 veces');
    expect(SituationText.often(0.05), 'alrededor de 1 de cada 20 veces');
    expect(SituationText.often(0.004), 'menos de 1 de cada 100 veces');
    expect(SituationText.often(0.97), startsWith('casi siempre'));
    expect(SituationText.often(0.94), 'unas 9 de cada 10 veces');
  });

  test('el resumen de la mañana sale de las situaciones', () {
    final t = MorningText.of(
      SituationDemo.board(now, situations: [SituationDemo.storm(now)], blind: {SituationDomain.cyber}),
      now,
    );
    expect(t, startsWith('Conviene preparar una cosa. Hay una situación abierta: Temporal'));
    expect(t, contains('A ciegas: ciberseguridad.'));
  });

  test('preferencias: se guardan, y lo roto vuelve a lo normal', () async {
    final store = MemoryStore();
    final p = AlertPrefs(source: 'ui', at: now, layers: const {SituationDomain.energy}, perDay: 1, briefHour: 9);
    await AlertPrefsStore.save(p, store: store);
    final back = await AlertPrefsStore.load(now, store: store);
    expect((back.perDay, back.briefHour), (1, 9));
    expect(back.layers, {SituationDomain.energy});
    store.data.updateAll((_, _) => '{no');
    expect((await AlertPrefsStore.load(now, store: store)).perDay, 3);
  });

  group('mensaje a la familia', () {
    const plan = FamilyPlan(meeting: 'la puerta del colegio', outsideContact: 'la tía Ana');

    test('en los cuatro idiomas: qué hacer, plan, quién lo confirma, fuente, hora y no reenviar', () {
      final s = SituationDemo.storm(now, tier: ActionTier.act);
      final want = {
        MessageLang.es: ['Qué pasa: Temporal', 'Qué hacer ahora: Carga el móvil', 'nos vemos en', 'Confirmado por una fuente oficial', 'Fuente:', 'No lo reenvíes sin comprobarlo'],
        MessageLang.nl: ['Wat er gebeurt', 'België', 'Wat nu te doen', 'zien we elkaar', 'Bevestigd door een officiële bron', 'Bron:', 'Stuur dit niet door'],
        MessageLang.fr: ['Ce qui se passe', 'Belgique', 'Que faire maintenant', 'on se retrouve ici', 'Confirmé par une source officielle', 'Source:', 'Ne transférez pas'],
        MessageLang.en: ['What is happening', 'Belgium', 'What to do now', 'we meet here', 'Confirmed by an official source', 'Source:', 'Do not forward'],
      };
      for (final MapEntry(key: lang, value: parts) in want.entries) {
        final t = FamilyMessage.situation(s, lang: lang, now: now, plan: plan);
        for (final p in parts) {
          expect(t, contains(p), reason: lang.label);
        }
        expect(t, contains('la puerta del colegio'));
        expect(t, contains('https://example.org/viento'));
        expect(t, contains('112'));
        expect(t, matches(RegExp(r'\d\d:\d\d, \d+/\d+')));
        expect(t.length, lessThan(900), reason: 'corto');
      }
    });

    test('lo que no está confirmado lo dice, y vigilar no pide nada', () {
      final t = FamilyMessage.situation(SituationDemo.simple(now, 1), lang: MessageLang.es, now: now);
      expect(t, contains('Sin confirmar todavía.'));
      expect(t, contains('Qué hacer: nada.'));
      expect(t, contains('No es un aviso oficial.'));
      expect(t, isNot(contains('112')));
    });

    test('todas las capas tienen texto en todos los idiomas', () {
      for (final l in MessageLang.values) {
        for (final d in SituationDomain.values) {
          expect(FamilyMessage.topic(d, l), isNotEmpty);
          expect(FamilyMessage.advice(d, l), endsWith('.'));
        }
      }
    });

    test('«Estoy bien» no lleva posición si no se pide', () {
      final fix = LocationFix(source: 't', at: now, point: const GeoPoint(50.8467, 4.3525), accuracyM: 12);
      expect(FamilyMessage.imFine(lang: MessageLang.nl, now: now), isNot(contains('openstreetmap')));
      final t = FamilyMessage.imFine(lang: MessageLang.es, now: now, where: fix);
      expect(t, contains('50.8467, 4.3525'));
      expect(t, contains('±12 m'));
    });
  });

  group('prepararme', () {
    test('como mucho tres, y lo hecho esta semana cuenta', () {
      final first = Prep.week(now: now);
      expect(first, hasLength(3));
      final done = {for (final p in first.take(2)) p.task.id: now};
      final next = Prep.week(now: now, done: done);
      expect(next, hasLength(3));
      expect(next.where((p) => p.done), hasLength(2));
      final all = {for (final p in first) p.task.id: now};
      expect(Prep.week(now: now, done: all).every((p) => p.done), isTrue);
      expect(Prep.week(now: now.add(const Duration(days: 7)), done: all).any((p) => p.done), isFalse);
    });

    test('elige por lo abierto y por tu casa, y dice por qué', () {
      final w = Prep.week(
        now: now,
        open: [SituationDemo.storm(now)],
        profile: const PersonalProfile(deps: {Dependency.medication}),
      );
      expect(w.first.why, contains('Temporal'));
      final meds = Prep.week(now: now, profile: const PersonalProfile(deps: {Dependency.medication}));
      expect(meds.first.task.id, 'medication');
      expect(meds.first.why, contains('medicación'));
      expect(Prep.week(now: now).any((p) => p.task.only.isNotEmpty), isFalse, reason: 'lo que no te toca no sale');
    });

    test('caduca y vuelve; mientras vale, sale como ya hecho', () {
      final done = {'water': now.subtract(const Duration(days: 100))};
      expect(Prep.week(now: now, done: done).any((p) => p.task.id == 'water'), isFalse);
      expect(Prep.ready(now: now, done: done).single.task.id, 'water');
      final late = {'water': now.subtract(const Duration(days: 200))};
      final again = Prep.week(now: now, done: late).firstWhere((p) => p.task.id == 'water');
      expect(again.why, contains('Toca revisarlo'));
      expect(Prep.ready(now: now, done: late), isEmpty);
    });

    test('con punto de encuentro ya puesto, no se pide', () {
      expect(Prep.week(now: now).any((p) => p.task.id == 'plan'), isTrue);
      expect(Prep.week(now: now, plan: const FamilyPlan(meeting: 'casa')).any((p) => p.task.id == 'plan'), isFalse);
    });

    test('lo hecho se guarda', () async {
      final store = MemoryStore();
      await PrepStore.save({'cash': now}, store: store);
      expect(await PrepStore.load(store: store), {'cash': now});
    });
  });
}
