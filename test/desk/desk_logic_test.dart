import 'dart:convert';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/origins.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/watch.dart' show AlertFeedback, Bloc;
import 'package:centinela/modules/desk/desk_logic.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime.utc(2026, 12, 23, 10);

class Desk {
  Desk({Object? saved}) {
    if (saved != null) logic.load(jsonDecode(jsonEncode(saved)));
  }
  DateTime now = t0;
  late final logic = DeskLogic(now: () => now, local: (t) => t);

  List<AlertDelivery> alert(
    String rule, {
    String? title,
    AlertLevel level = AlertLevel.warning,
    bool official = false,
    int origins = 1,
    Set<String> keys = const {},
    String? country,
    String? topic,
    List<String> refs = const [],
    int? reach,
    bool words = false,
    bool bypass = false,
    bool retracts = false,
    bool authority = false,
  }) => logic.onAlert(
    Alert(
      source: 't',
      at: now,
      ruleId: rule,
      level: level,
      title: title ?? rule,
      body: 'cuerpo',
      official: official,
      origins: origins,
      originKeys: keys,
      country: country,
      topic: topic,
      refs: refs,
      reach: reach,
      wordsOnly: words,
      bypass: bypass,
      retracts: retracts,
      authority: authority,
    ),
  );

  List<AlertDelivery> board({List<Situation> open = const [], List<Situation> weak = const [], List<Situation> closed = const []}) =>
      logic.onSituations(SituationBoard(source: 't', at: now, situations: open, weak: weak, closed: closed));
}

SituationEvidence ev(String origin, EvidenceKind kind, {bool against = false}) =>
    SituationEvidence(id: '$origin:${kind.name}', kind: kind, origin: origin, title: 'Dice $origin', at: t0, against: against);

final solid = [ev('ministerio', EvidenceKind.measurement), ev('reuters', EvidenceKind.press)];

Situation situation(ActionTier tier, {List<SituationEvidence>? evidence, int version = 1, bool closed = false, String id = 's1'}) => Situation(
  id: id,
  title: 'Presión sobre el flanco báltico',
  summary: 'Resumen.',
  domain: SituationDomain.military,
  tier: tier,
  firstAt: t0,
  updatedAt: t0,
  evidence: evidence ?? solid,
  places: const {'LT'},
  version: version,
  closed: closed,
);

void main() {
  test('cinco avisos importantes en un día: suenan tres y los otros dos salen al día siguiente', () {
    final d = Desk();
    final out = [for (var i = 0; i < 5; i++) ...d.alert('watch:dims:kev:$i', title: 'Fallo $i', official: true)];
    expect(out, hasLength(5), reason: 'los cinco llegan ya, con o sin sonido');
    expect(out.map((x) => x.sound), [true, true, true, false, false]);
    expect(out.last.why.last, contains('Queda en cola'));
    expect(d.logic.queue.map((f) => f.title), ['Fallo 3', 'Fallo 4']);

    d.now = t0.add(const Duration(hours: 10));
    expect(d.logic.tick(), isEmpty, reason: 'el mismo día no hay hueco');
    d.now = DateTime.utc(2026, 12, 24, 3);
    expect(d.logic.tick(), isEmpty, reason: 'de madrugada no se despierta a nadie');
    d.now = DateTime.utc(2026, 12, 24, 8, 5);
    final late = d.logic.tick().single;
    expect((late.sound, late.queued, late.tier), (true, true, ActionTier.prepare));
    expect(late.body, 'Fallo 3 · Fallo 4');
    expect(d.logic.queue, isEmpty);
    expect(d.logic.tick(), isEmpty, reason: 'una sola vez');
    expect(d.logic.ledger, hasLength(5), reason: 'cada uno cuenta para la nota');
  });

  test('uno solo en cola sale tal cual; si caduca o se desmiente, no', () {
    final d = Desk();
    for (var i = 0; i < 4; i++) {
      d.alert('watch:dims:kev:$i', title: 'Fallo $i', official: true, refs: ['r$i']);
    }
    final saved = d.logic.toJson();
    d.now = DateTime.utc(2026, 12, 24, 9);
    expect(d.logic.tick().single.title, 'Fallo 3');

    final old = Desk(saved: saved)..now = t0.add(const Duration(hours: 49));
    expect(old.logic.tick(), isEmpty);

    final fixed = Desk(saved: saved)..now = DateTime.utc(2026, 12, 23, 20);
    fixed.alert('watch:fix:1', title: 'Rectificación', refs: ['r3'], retracts: true);
    fixed.now = DateTime.utc(2026, 12, 24, 9);
    expect(fixed.logic.tick(), isEmpty);
  });

  test('lo urgente y lo oficial no tienen cupo; lo inmediato, tampoco', () {
    final d = Desk();
    for (var i = 0; i < 6; i++) {
      d.alert('watch:dims:kev:$i', title: 'Fallo $i', official: true);
    }
    final act = d.alert('watch:east:p0:1', title: 'Dron con daños', level: AlertLevel.critical, official: true, reach: 1).single;
    expect((act.sound, act.tier, act.loud), (true, ActionTier.act, true));
    final red = d.alert('world:cap:1', title: 'Rojo en tu zona', level: AlertLevel.critical, official: true, authority: true).single;
    expect((red.sound, red.tier), (true, ActionTier.official));
    final sos = d.alert('peer:Ana:SOS', title: 'Ana: SOS', level: AlertLevel.critical, bypass: true).single;
    expect((sos.sound, sos.immediate, sos.loud), (true, true, true));
    final again = d.alert('peer:Ana:SOS', title: 'Ana: SOS', level: AlertLevel.critical, bypass: true).single;
    expect(again.sound, isTrue, reason: 'un SOS repetido vuelve a sonar');
    final back = d.alert('return_warning', title: 'Piensa en volver', bypass: true).single;
    expect((back.sound, back.loud), (true, false), reason: 'suena siempre, pero sin tono de alarma');
    expect(d.logic.ledger.any((e) => e.factId.startsWith('ya:')), isFalse, reason: 'tu seguridad no entra en la nota');
  });

  test('tú eliges cuántos suenan al día y qué capas; lo urgente suena igual', () {
    final d = Desk();
    d.logic
      ..perDay = 1
      ..layers = {'cyber'};
    expect(d.alert('watch:dims:1', official: true, topic: 'cyber').single.sound, isTrue);
    expect(d.alert('watch:dims:2', official: true, topic: 'cyber').single.sound, isFalse, reason: 'uno al día');
    final other = d.alert('watch:news:3', title: 'Bolsa', origins: 3, topic: 'economic').single;
    expect(other.why.last, contains('no seguir esta capa'));
    expect(d.logic.queue, hasLength(1), reason: 'lo que no sigues no espera turno');
    expect(d.alert('watch:east:p0:4', level: AlertLevel.critical, official: true, topic: 'military').single.sound, isTrue);
    final back = Desk(saved: d.logic.toJson());
    expect((back.logic.perDay, back.logic.layers.single), (1, 'cyber'));
  });

  test('la valoración de la ficha de una situación llega a su aviso', () {
    final d = Desk()..board(open: [situation(ActionTier.act)]);
    d.logic.onFeedback('situation:s1', AlertFeedback.noise);
    expect(d.logic.score().wrong, 1);
  });

  test('algo grave pero lejos suena sin cupo, y no te manda actuar', () {
    final d = Desk();
    final x = d.alert('world:usgs:1', title: 'Terremoto M8', level: AlertLevel.critical, official: true, reach: 0).single;
    expect((x.sound, x.tier, x.loud), (true, ActionTier.prepare, false));
  });

  test('un hecho por cuatro caminos es una sola entrega; el resto, actualizaciones calladas', () {
    final d = Desk();
    final a = d
        .alert(
          'watch:sweep:FR:145',
          title: 'Disturbios (protesta violenta) fuera de lo normal en Francia',
          level: AlertLevel.critical,
          keys: {'gdelt'},
          country: 'FR',
          topic: 'social',
        )
        .single;
    expect((a.sound, a.tier), (false, ActionTier.prepare), reason: 'GDELT solo es un origen');
    final b = d
        .alert(
          'watch:news:x',
          title: 'Violentos disturbios en París',
          keys: {'prensa:euNato:fr', 'agencia:reuters'},
          origins: 2,
          country: 'FR',
          topic: 'social',
          reach: 1,
        )
        .single;
    expect((b.id, b.sound, b.tier), (a.id, true, ActionTier.act), reason: 'ya son dos orígenes: ahora sí');
    final c = d.alert('world:gdacs:9', title: 'Riots in Paris', country: 'FR', topic: 'social').single;
    expect((c.id, c.sound, c.kind), (a.id, false, DeliveryKind.update));
    final s = d.board(
      open: [
        Situation(
          id: 'fr',
          title: 'Disturbios en Francia',
          domain: SituationDomain.social,
          tier: ActionTier.act,
          firstAt: t0,
          updatedAt: t0,
          evidence: solid,
          places: const {'FR'},
        ),
      ],
    ).single;
    expect((s.id, s.sound, s.situationId), (a.id, false, 'fr'));
    expect(s.merged, contains('Riots in Paris'));
    expect(d.logic.facts, hasLength(1));
    expect(d.logic.ledger, hasLength(1));
  });

  test('el aviso rojo de tu zona y el nivel de familia que sale de él suenan una vez', () {
    final d = Desk();
    final a = d
        .alert('world:near:cap:7', title: 'Viento rojo en tu zona', level: AlertLevel.critical, official: true, authority: true, refs: ['cap:7'])
        .single;
    final b = d.alert('family:4', title: 'Nivel de alerta 4: Actuar', level: AlertLevel.critical, official: true, authority: true, refs: ['cap:7']).single;
    expect((a.sound, a.tier), (true, ActionTier.official));
    expect((b.id, b.sound, b.title), (a.id, false, 'Viento rojo en tu zona'));
    expect(b.merged, ['Nivel de alerta 4: Actuar']);
  });

  test('el mismo texto otra vez, aunque traiga otro número, es el mismo hecho', () {
    final d = Desk();
    d.alert('noticias:1', title: 'Gran apagón deja Portugal sin luz', country: 'PT', origins: 2);
    final again = d.alert('noticias:2', title: 'Gran apagón deja Portugal sin luz', country: 'PT', origins: 2);
    expect(again.where((x) => x.sound), isEmpty);
    expect(d.logic.facts, hasLength(1));
    d.alert('noticias:3', title: 'Gran apagón deja Marruecos sin luz', country: 'MA', origins: 2);
    expect(d.logic.facts, hasLength(2));
  });

  test('dos hechos distintos no se juntan', () {
    final d = Desk();
    d.alert('watch:dims:kev:CVE-2026-1111', title: 'Fallo ya explotado en software de uso común', official: true, topic: 'cyber');
    d.alert('watch:dims:kev:CVE-2026-2222', title: 'Fallo ya explotado en software de uso común', official: true, topic: 'cyber');
    d.alert('watch:news:a', title: 'Explosion in Antwerp harbour', country: 'BE', topic: 'natural');
    d.alert('watch:sweep:FR:14', title: 'Protesta fuera de lo normal en Francia', country: 'FR', topic: 'social');
    expect(d.logic.facts, hasLength(4));
    d.now = t0.add(const Duration(hours: 25));
    d.alert('tension:FR', title: 'Protestas', country: 'FR', topic: 'social');
    expect(d.logic.facts, hasLength(5), reason: 'pasado un día es otro hecho');
  });

  test('el mismo número de fallo une aunque lo cuenten de otra manera', () {
    final d = Desk();
    final a = d.alert('watch:dims:kev:1', title: 'Android (CVE-2026-1234)', official: true, topic: 'cyber').single;
    final b = d.alert('watch:news:1', title: 'Hackers use CVE-2026-1234 phones bug', origins: 2, topic: 'cyber').single;
    expect(b.id, a.id);
    expect(b.sound, isFalse);
  });

  test('las palabras solas nunca suenan, por muchas voces que haya', () {
    final d = Desk();
    final x = d.alert('tension:BE', title: 'Convocatorias', level: AlertLevel.critical, words: true, origins: 5, country: 'BE').single;
    expect((x.sound, x.tier), (false, ActionTier.watch));
    expect(x.why.last, contains('declaraciones o redes'));
    final talk = [ev('a', EvidenceKind.words), ev('b', EvidenceKind.social)];
    expect(d.board(open: [situation(ActionTier.act, evidence: talk)]), isEmpty, reason: 'se queda en Vigilar');
  });

  test('una situación sin confirmar no pasa de Preparar; al confirmarse, suena', () {
    final d = Desk();
    final one = [ev('reuters', EvidenceKind.press), ev('afp', EvidenceKind.press)];
    final a = d.board(open: [situation(ActionTier.act, evidence: one)]).single;
    expect((a.sound, a.tier), (false, ActionTier.prepare));
    expect(d.board(open: [situation(ActionTier.act, evidence: one)]), isEmpty, reason: 'nada nuevo');
    final b = d.board(open: [situation(ActionTier.act, version: 2)]).single;
    expect((b.id, b.sound, b.tier, b.situationId), (a.id, true, ActionTier.act, 's1'));
    expect(d.board(open: [situation(ActionTier.watch, id: 's9')]), isEmpty, reason: 'Vigilar solo se ve en Hoy');
  });

  test('al bajar o cerrarse, se dice; no se vuelve a sonar por ir y venir', () {
    final d = Desk();
    d.board(open: [situation(ActionTier.act)]);
    d.now = t0.add(const Duration(hours: 1));
    final down = d.board(open: [situation(ActionTier.prepare, version: 2)]).single;
    expect((down.kind, down.sound, down.tier), (DeliveryKind.allClear, false, ActionTier.prepare));
    d.now = t0.add(const Duration(hours: 2));
    expect(d.board(open: [situation(ActionTier.act, version: 3)]).where((x) => x.sound), isEmpty);
    d.now = t0.add(const Duration(hours: 9));
    final end = d.board(closed: [situation(ActionTier.watch, closed: true, version: 4)]).single;
    expect((end.kind, end.title), (DeliveryKind.allClear, 'Se acabó: Presión sobre el flanco báltico'));
    expect(d.board(closed: [situation(ActionTier.watch, closed: true, version: 4)]), isEmpty);
    d.now = t0.add(const Duration(hours: 20));
    expect(d.board(open: [situation(ActionTier.act, version: 5)]).single.sound, isTrue, reason: 'ha vuelto de verdad');
  });

  test('un desmentido suena si el original sonó, y cuenta como fallo', () {
    final d = Desk();
    final a = d.alert('watch:news:1', title: 'Explosión en Amberes', origins: 2, refs: ['n1'], country: 'BE').single;
    expect(a.sound, isTrue);
    final fix = d.alert('watch:fix:9', title: 'Rectificación: no hubo explosión', refs: ['n1'], retracts: true).single;
    expect((fix.id, fix.kind, fix.sound), (a.id, DeliveryKind.correction, true));
    expect(d.logic.score().wrong, 1);

    d.alert('watch:news:2', title: 'Humo en Gante', refs: ['n2'], country: 'BE');
    final quiet = d.alert('watch:fix:10', title: 'Rectificación: era niebla', refs: ['n2'], retracts: true).single;
    expect((quiet.kind, quiet.sound), (DeliveryKind.correction, false));

    final s = Desk()..board(open: [situation(ActionTier.act)]);
    final no = s.board(
      closed: [
        situation(ActionTier.watch, closed: true, evidence: [...solid, ev('gobierno', EvidenceKind.official, against: true)]),
      ],
    ).single;
    expect((no.kind, no.sound), (DeliveryKind.correction, true));
  });

  test('un cierre a mitad no pierde ni repite', () {
    final d = Desk();
    for (var i = 0; i < 4; i++) {
      d.alert('watch:dims:kev:$i', title: 'Fallo $i', official: true);
    }
    d.logic.shown('watch:dims:kev:0', t0);
    d.logic.shown('watch:dims:kev:1', t0);

    final b = Desk(saved: d.logic.toJson())..now = t0.add(const Duration(minutes: 3));
    final back = b.logic.recover();
    expect(back.map((x) => (x.id, x.sound)), [('watch:dims:kev:2', true), ('watch:dims:kev:3', false)]);
    // El mismo aviso otra vez (el centro no llegó a apuntar que ya lo dio).
    expect(b.alert('watch:dims:kev:2', title: 'Fallo 2', official: true), isEmpty);
    expect(b.alert('watch:dims:kev:7', title: 'Fallo 7', official: true).single.sound, isFalse, reason: 'el cupo no se reinicia');
    expect(b.logic.queue.map((f) => f.title), ['Fallo 3', 'Fallo 7']);

    final c = Desk(saved: b.logic.toJson())..now = t0.add(const Duration(minutes: 6));
    expect(c.logic.recover().map((x) => x.id), ['watch:dims:kev:7'], reason: 'lo ya reintentado no vuelve');
  });

  group('la nota', () {
    test('oficial sin retirar a las 48 h: confirmado; dos medios que callan: sin comprobar', () {
      final d = Desk();
      d.alert('watch:dims:ccb:1', title: 'Aviso del CCB', official: true);
      d.alert('watch:news:1', title: 'Explosión en Lille', origins: 2, refs: ['n1'], country: 'FR');
      d.now = t0.add(const Duration(hours: 47));
      d.logic.tick();
      expect(d.logic.score().open, 2);
      d.now = t0.add(const Duration(hours: 49));
      d.logic.tick();
      expect((d.logic.score().confirmed, d.logic.score().open), (1, 1));
      d.now = t0.add(const Duration(days: 8));
      d.logic.tick();
      final s = d.logic.score();
      expect((s.confirmed, s.wrong, s.unverified, s.open), (1, 0, 1, 0));
      expect(s.precision, 1);
      expect(s.enough, isFalse);
      expect(s.note, contains('Uno no se pudo comprobar'));
      expect(s.log.map((e) => e.outcome), [SoundedOutcome.unverified, SoundedOutcome.confirmed]);
    });

    test('dos orígenes que lo siguen contando a las 48 h lo confirman', () {
      final d = Desk();
      d.alert('watch:news:1', title: 'Explosión en Lille', origins: 2, refs: ['n1'], country: 'FR');
      d.now = t0.add(const Duration(hours: 50));
      NewsRef ref(String id, Bloc bloc, String lang, DateTime at) =>
          NewsRef(id: id, outlet: id, title: 'Explosión en Lille', at: at, bloc: bloc, lang: lang);
      d.logic.onNews(
        NewsBoard(
          source: 't',
          at: d.now,
          home: 'Bélgica',
          stories: [
            NewsStory(
              id: 'n1',
              title: 'Explosión en Lille',
              topic: NewsTopic.disaster,
              reach: NewsReach.europe,
              score: 1,
              refs: [ref('n8', Bloc.euNato, 'fr', d.now), ref('n9', Bloc.us, 'en', d.now), ref('n1', Bloc.euNato, 'fr', t0)],
            ),
          ],
        ),
      );
      d.logic.tick();
      expect(d.logic.score().confirmed, 1);
    });

    test('tu valoración manda, y por debajo del 95 % se exige un origen más donde se falló', () {
      final d = Desk();
      for (var i = 0; i < 20; i++) {
        d.now = t0.add(Duration(days: i));
        final id = i < 2 ? 'watch:news:$i' : 'watch:dims:ccb:$i';
        final x = d.alert(id, title: 'Asunto número $i', origins: i < 2 ? 2 : 1, official: i >= 2).single;
        expect(x.sound, isTrue);
        d.logic.onFeedback(i < 2 ? 'news:$i' : id, i < 2 ? AlertFeedback.noise : AlertFeedback.useful);
      }
      final s = d.logic.score();
      expect((s.confirmed, s.wrong, s.precision), (18, 2, 0.9));
      expect(s.stricter, ['Noticias']);
      expect(s.note, contains('se exige un origen independiente más para que suene: Noticias'));
      d.now = t0.add(const Duration(days: 30));
      final two = d.alert('watch:news:90', title: 'Incendio en Namur', origins: 2).single;
      expect(two.sound, isFalse);
      expect(two.why.last, contains('ahora se pide un origen más'));
      expect(d.alert('watch:news:91', title: 'Apagón general en Lieja', origins: 3).single.sound, isTrue);
      expect(d.alert('watch:dims:ccb:91', title: 'Otro del CCB', official: true).single.sound, isTrue, reason: 'esa no ha fallado');
    });
  });

  test('una capa clave seis horas a ciegas con internet se avisa una vez, sin sonido, y se dice al volver', () {
    final d = Desk();
    CoverageBoard cover(DateTime? blind, {bool online = true}) => CoverageBoard(
      source: 'desk',
      at: d.now,
      online: online,
      layers: [LayerCoverage(domain: SituationDomain.cyber, expected: 6, alive: blind == null ? 6 : 0, blindSince: blind)],
      causes: {if (blind != null) SituationDomain.cyber: online ? BlindCause.broken : BlindCause.offline},
    );
    expect(d.logic.onCoverage(cover(t0)), isEmpty);
    d.now = t0.add(const Duration(hours: 5));
    expect(d.logic.onCoverage(cover(t0)), isEmpty);
    d.now = t0.add(const Duration(hours: 6, minutes: 5));
    final x = d.logic.onCoverage(cover(t0)).single;
    expect((x.sound, x.tier, x.title), (false, ActionTier.watch, 'Vigilando a ciegas: ciberseguridad'));
    expect(d.logic.onCoverage(cover(t0)), isEmpty);
    final back = Desk(saved: d.logic.toJson())..now = d.now;
    expect(back.logic.onCoverage(cover(null)).single.kind, DeliveryKind.allClear);

    final off = Desk();
    off.logic.onCoverage(cover(t0, online: false));
    off.now = t0.add(const Duration(hours: 9));
    expect(off.logic.onCoverage(cover(t0, online: false)), isEmpty, reason: 'sin internet no es culpa de las fuentes');
    expect(off.logic.onCoverage(cover(t0)), isEmpty, reason: 'recién vuelta la red, se les da tiempo');
  });

  test('orígenes: diez medios que copian una agencia son uno, y GDELT no suma a la prensa', () {
    NewsRef ref(String o, String text, {Bloc bloc = Bloc.euNato, String lang = 'es'}) =>
        NewsRef(id: o, outlet: o, title: text, at: t0, bloc: bloc, lang: lang);
    expect(Origins.ofNews([for (var i = 0; i < 10; i++) ref('$i', 'Explosión en Lille, según Reuters', bloc: Bloc.values[i])]), {
      'agencia:reuters',
    });
    expect(Origins.ofNews([ref('a', 'Explosión en Lille'), ref('b', 'Estalla una fábrica')]), hasLength(1));
    expect(Origins.independent({'gdelt', 'prensa:us:en'}), {'prensa:us:en'});
    expect(Origins.independent({'gdelt', 'usgs'}), hasLength(2));
  });
}
