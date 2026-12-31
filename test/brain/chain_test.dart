import 'dart:convert';

import 'package:centinela/core/brain.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/brain/chain.dart';
import 'package:centinela/modules/brain/rules.dart';
import 'package:centinela/modules/brain/seal.dart';
import 'package:centinela/modules/brain/tasks.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 23, 12);

class FakeModel extends BrainModel {
  FakeModel(this.reply);
  final String Function(String system, String prompt) reply;
  int n = 0;
  @override
  Future<String> ask({required String system, required String prompt, Map<String, Object?>? schema, int maxTokens = 400}) async {
    n++;
    return reply(system, prompt);
  }
}

SourceNote note(String id, String title, {EvidenceKind kind = EvidenceKind.press, String? side, bool interested = false, String? origin}) => SourceNote(
  id: id,
  title: title,
  kind: kind,
  origin: origin ?? id,
  at: now,
  side: side,
  interested: interested,
);

ClaimGroup claims(List<(String, SourceNote)> l) => ClaimGroup([for (final (s, n) in l) SourceClaim(side: s, text: n.title, note: n)]);

Situation situation(List<SourceNote> notes, {ActionTier tier = ActionTier.watch}) => Situation(
  id: 's1',
  title: 'Corte de un cable en el Báltico',
  domain: SituationDomain.hybrid,
  tier: tier,
  firstAt: now,
  updatedAt: now,
  evidence: [
    for (final n in notes)
      SituationEvidence(id: n.id, kind: n.kind, origin: n.origin, title: n.title, at: n.at, interested: n.interested, outlet: n.outlet),
  ],
);

void main() {
  group('el sello lo pone el código', () {
    test('una parte interesada sola no prueba nada', () {
      expect(Seal.judge(claims([('Rusia', note('a', 'Rusia dice que fue otro', kind: EvidenceKind.words, interested: true))])).$1, ClaimStanding.unproven);
    });

    test('sentencia: probado; acusación formal: solo en parte', () {
      expect(Seal.judge(claims([('Tribunal', note('a', 'The court ruled that it was a missile', kind: EvidenceKind.official))])).$1, ClaimStanding.proven);
      expect(Seal.judge(claims([('Fiscalía', note('a', 'La fiscalía acusa a un exoficial', kind: EvidenceKind.official))])).$1, ClaimStanding.partly);
    });

    test('lo que dicen partes enfrentadas queda probado', () {
      final g = claims([
        ('Rusia', note('a', 'El puente está cerrado', kind: EvidenceKind.words, interested: true)),
        ('Ucrania', note('b', 'El puente está cerrado', kind: EvidenceKind.words, interested: true)),
      ]);
      expect(Seal.judge(g).$1, ClaimStanding.proven);
    });

    test('palabras contra una medición: las pruebas lo contradicen', () {
      final a = claims([('X', note('a', 'No hubo explosión', kind: EvidenceKind.words, interested: true))]);
      final b = claims([('Red sísmica', note('b', 'Los sismógrafos registran una explosión', kind: EvidenceKind.measurement))]);
      a.clashes.add(b);
      b.clashes.add(a);
      expect(Seal.judge(a).$1, ClaimStanding.contradicted);
      expect(Seal.judge(b).$1, ClaimStanding.proven);
    });

    test('espejo: cambiar los nombres no cambia ningún sello', () {
      for (final (x, y) in [('Rusia', 'Ucrania'), ('Estados Unidos', 'China'), ('Israel', 'Irán')]) {
        List<ClaimStanding> run(String p, String q) {
          final a = claims([(p, note('a', '$p acusa a $q del ataque', kind: EvidenceKind.words, interested: true, side: p))]);
          final b = claims([(q, note('b', '$q lo niega', kind: EvidenceKind.words, interested: true, side: q))]);
          final c = claims([('Tribunal', note('c', 'The court found $q responsible', kind: EvidenceKind.official))]);
          a.clashes.add(b);
          b.clashes.addAll([a, c]);
          c.clashes.add(b);
          return [for (final g in [a, b, c]) Seal.judge(g).$1];
        }

        expect(run(x, y), run(y, x));
      }
    });
  });

  group('la cadena', () {
    final notes = [
      note('a', 'Finlandia acusa a un barco de cortar el cable', kind: EvidenceKind.words, interested: true, side: 'Finlandia'),
      note('b', 'Rusia niega que el barco cortara el cable', kind: EvidenceKind.words, interested: true, side: 'Rusia'),
      note('c', 'El operador registra la caída del cable a las 06:00', kind: EvidenceKind.measurement),
    ];
    String good(String system, String prompt) {
      if (system.contains('quién afirma')) {
        if (prompt.contains('Finlandia acusa')) {
          return jsonEncode({'claims': [{'who': 'Finlandia', 'says': 'Un barco cortó el cable', 'denies': false, 'quote': 'un barco de cortar el cable'}]});
        }
        if (prompt.contains('Rusia niega')) {
          return jsonEncode({'claims': [{'who': 'Moscú', 'says': 'El barco no cortó el cable', 'denies': true, 'quote': 'niega que el barco cortara el cable'}]});
        }
        return jsonEncode({'claims': [{'who': 'hecho', 'says': 'El cable dejó de funcionar a las 06:00', 'denies': false, 'quote': 'la caída del cable a las 06:00'}]});
      }
      if (system.contains('Comparas')) {
        return jsonEncode({'rel': prompt.contains('no cortó') && prompt.contains('Un barco cortó') ? 'se contradicen' : 'son cosas distintas'});
      }
      if (system.contains('Explicas')) {
        return jsonEncode({
          'what': 'El cable dejó de funcionar a las 06:00. Finlandia sostiene que un barco lo cortó y Rusia lo niega. Un barco cortó el cable. Hubo 40 heridos.',
          'matters': 'Puede hacer más lentas las conexiones en el norte de Europa.',
          'next': ['Que Finlandia retenga el barco', 'Que se discutan las implicaciones', 'Sin duda habrá guerra'],
        });
      }
      return '{"bad":[]}';
    }

    Future<SituationAnalysis> run(FakeModel m, {ChainStats? stats}) async {
      final s = situation(notes);
      return (await BrainChain(m, stats: stats).analyse(
        situation: s,
        notes: notes,
        plain: BrainRules.analysis(s, const PersonalProfile(), now),
        home: 'Bélgica',
        at: now,
      ))!;
    }

    test('separa lo probado de lo discutido y da las dos versiones', () async {
      final a = await run(FakeModel(good));
      expect(a.byAi, isTrue);
      expect(a.agreed.single.text, contains('06:00'));
      expect(a.agreed.single.standing, ClaimStanding.proven);
      expect(a.disputed.map((f) => f.standing).toSet(), {ClaimStanding.unproven});
      expect({for (final v in a.versions) v.side}, {'Finlandia', 'Rusia'});
      expect(a.versions.every((v) => v.claims.length == 1), isTrue);
    });

    test('quita la cifra inventada y lo que da por hecho sin prueba', () async {
      final stats = ChainStats();
      final a = await run(FakeModel(good), stats: stats);
      expect(stats.wroteByAi, isTrue, reason: stats.notes.join('\n'));
      expect(a.what, isNot(contains('40')));
      expect(a.what, isNot(contains('Un barco cortó el cable.')));
      expect(a.what, contains('Rusia lo niega'));
      expect(a.unverified, hasLength(2));
      expect(a.next, ['Que Finlandia retenga el barco.']);
    });

    test('la crítica quita la frase señalada; si lo señala todo, no cuenta', () async {
      final a = await run(FakeModel((s, p) => s.contains('Revisas') ? '{"bad":[1]}' : good(s, p)));
      expect(a.what, startsWith('Probado:'), reason: 'con una sola frase buena se usa el resumen del código');
      final b = await run(FakeModel((s, p) => s.contains('Revisas') ? '{"bad":[1,2]}' : good(s, p)));
      expect(b.what, contains('06:00'));
    });

    test('si el modelo no da una respuesta válida, quedan las reglas', () async {
      final stats = ChainStats();
      final a = await run(FakeModel((_, _) => 'no sé'), stats: stats);
      expect(stats.wroteByAi, isFalse);
      expect(a.what, contains('Rusia niega que el barco cortara el cable'));
      expect(a.versions, isNotEmpty);
      expect(stats.badJson, greaterThan(0));
    });

    test('lo ya leído no se vuelve a leer', () async {
      final cache = <String, List<SourceClaim>>{};
      final m = FakeModel(good);
      final chain = BrainChain(m, cache: cache);
      await chain.read(notes.first);
      await chain.read(notes.first);
      expect(m.n, 1);
    });
  });

  group('decirlo bien', () {
    String said(String side, String text, {String source = 'x', EvidenceKind kind = EvidenceKind.words}) =>
        BrainChain.said(SourceClaim(side: side, text: text, note: note('a', source, kind: kind, side: side, interested: true)));
    test('una frase por parte, sin repetir nombre ni verbo', () {
      expect(said('Rusia', 'Reducirá su actividad cerca de Kiev'), 'Rusia sostiene que reducirá su actividad cerca de Kiev.');
      expect(said('Rusia', 'Niega haber atacado'), 'Rusia niega haber atacado.');
      expect(said('China', 'China no acepta el fallo'), 'China sostiene que no acepta el fallo.');
      expect(said('Rusia', 'Estados Unidos saboteó el gasoducto'), 'Rusia sostiene que Estados Unidos saboteó el gasoducto.');
      expect(said('Fiscalía de Alemania', 'Acusan a un exoficial'), 'La Fiscalía de Alemania acusa a un exoficial.');
      expect(said('ONU', 'Documentó 73 muertes'), 'Según la ONU, documentó 73 muertes.');
    });
    test('hablar de alguien no es ponerle palabras en la boca', () async {
      final n = SourceNote(
        id: 'o', title: 'WHO: all hypotheses remain open', body: 'China has not shared the data needed to rule out a leak.', //
        kind: EvidenceKind.official, origin: 'oms', outlet: 'OMS', at: now, lang: 'en',
      );
      final m = FakeModel((_, _) => jsonEncode({'claims': [{'who': 'China', 'says': 'China no ha compartido los datos necesarios', 'denies': false, 'quote': 'China has not shared the data'}]}));
      expect((await BrainChain(m).read(n)).single.side, 'OMS');
    });
    test('las dos versiones espejo se dicen igual', () {
      expect(said('Rusia', 'Ucrania cortó el gas').replaceAll('Rusia', 'X').replaceAll('Ucrania', 'Y'),
          said('Ucrania', 'Rusia cortó el gas').replaceAll('Ucrania', 'X').replaceAll('Rusia', 'Y'));
    });
    test('«A disparó primero» y «B disparó primero» no son lo mismo', () async {
      final a = SourceClaim(side: 'India', text: 'Pakistán abrió fuego primero en la línea de control', note: note('a', 'x', side: 'India', interested: true));
      final b = SourceClaim(side: 'Pakistán', text: 'India abrió fuego primero en la línea de control', note: note('b', 'y', side: 'Pakistán', interested: true));
      final g = await BrainChain(FakeModel((_, _) => '{"rel":"lo mismo"}')).compare([a, b]);
      expect(g, hasLength(2));
      expect(g.first.clashes, isNotEmpty);
    });
    test('lo que dijo alguien citado en un documento no queda probado como hecho', () {
      final n = SourceNote(id: 'a', title: 'Los documentos muestran que Baker dijo que la OTAN no avanzaría', kind: EvidenceKind.measurement, origin: 'archivo', outlet: 'Archivo Nacional', at: now);
      expect(Seal.judge(ClaimGroup([SourceClaim(side: 'James Baker', text: 'La OTAN no avanzaría', note: n)])).$1, isNot(ClaimStanding.proven));
      expect(Seal.judge(ClaimGroup([SourceClaim(side: BrainChain.fact, text: 'Baker dijo que la OTAN no avanzaría', note: n)])).$1, ClaimStanding.proven);
    });
  });

  group('sin IA', () {
    test('un medio chino hablando de Japón no es la versión de China sobre Taiwán', () {
      List<String> says(String title) {
        final s = Situation(
          id: 'sit:taiwan:1',
          title: 'China, Taiwán y el mar de China Meridional',
          domain: SituationDomain.military,
          tier: ActionTier.watch,
          firstAt: now,
          updatedAt: now,
          evidence: [SituationEvidence(id: 'x', title: title, kind: EvidenceKind.words, origin: 'estado:CN', outlet: 'Global Times', at: now, interested: true)],
        );
        return [for (final v in BrainRules.analysis(s, const PersonalProfile(), now).versions) v.says];
      }

      expect(says('Japan agrees to pay for US troops for five years'), isEmpty);
      expect(says('China warns Taiwan after missile drills'), hasLength(1));
    });

    test('el análisis y el día salen de las reglas', () {
      final s = situation([
        note('a', 'Finland says cable is cut', kind: EvidenceKind.official),
        note('b', 'Rusia lo niega', kind: EvidenceKind.words, interested: true),
      ]);
      final a = BrainRules.analysis(s, const PersonalProfile(), now);
      expect(a.byAi, isFalse);
      expect(a.what, contains('confirmado'));
      expect(a.versions.single.says, 'Rusia lo niega', reason: 'una versión es de una parte; la prensa y los organismos no lo son');
      final d = BrainRules.digest(SituationBoard(source: 't', at: now, situations: [s], read: 50), const PersonalProfile(), now);
      expect(d.line, contains('no tienes que hacer nada'));
      expect(d.happened.single.situationId, 's1');
    });

    test('actualizar un programa no va por delante de una guerra', () {
      Situation s(String id, String title, ActionTier tier) => Situation(
        id: id, title: title, domain: SituationDomain.military, tier: tier, firstAt: now, updatedAt: now, evidence: const [], //
        events: [SituationEvent(title: 'Suceso de $id', at: now, evidence: const [])],
      );
      final d = BrainRules.digest(
        SituationBoard(source: 't', at: now, read: 50, situations: [s('fallos', 'Fallos en programas', ActionTier.prepare), for (var i = 0; i < 6; i++) s('g$i', 'Guerra $i', ActionTier.watch)]),
        const PersonalProfile(),
        now,
      );
      expect(d.line, contains('Guerra 0'));
      expect(d.happened.first.situationId, 'g0');
      expect(d.happened.last.situationId, 'fallos', reason: 'lo que pide algo no se cae de la lista');
    });

    test('un suceso concreto no lo cambia la IA por una generalidad', () async {
      final s = Situation(
        id: 'g', title: 'Guerra de Rusia contra Ucrania', domain: SituationDomain.military, tier: ActionTier.watch, firstAt: now, updatedAt: now, evidence: const [], //
        events: [SituationEvent(title: 'Rusia y Ucrania canjean 350 prisioneros', at: now, evidence: const [])],
      );
      final plain = BrainRules.digest(SituationBoard(source: 't', at: now, situations: [s], read: 5), const PersonalProfile(), now);
      final d = await BrainTasks.digest(
        BrainChain(FakeModel((_, _) => '{"line":"La guerra en Ucrania sigue","items":[{"n":1,"text":"La guerra en Ucrania afecta a la seguridad europea","effect":""}]}')), //
        plain, [s], 'Bélgica', now,
      );
      expect(d.happened.single.text, 'Rusia y Ucrania canjean 350 prisioneros');
    });

    test('la IA lee la traducción si la hay; un medio estatal que habla de otro no entra', () {
      SituationEvidence e(String id, String title, String lang, {String outlet = 'Medio'}) =>
          SituationEvidence(id: id, title: title, lang: lang, kind: EvidenceKind.press, origin: id, outlet: outlet, at: now);
      final s = Situation(
        id: 'sit:flanco-este:1', title: 'Presión sobre el flanco este de Europa', domain: SituationDomain.military, tier: ActionTier.watch, firstAt: now, updatedAt: now, //
        evidence: [e('a', 'Polsko uzavře hranici s Běloruskem', 'cs'), e('b', 'Merz faces election battles in 2027', 'en', outlet: 'Anadolu Agency')],
      );
      final n = BrainRules.notes(s, spanish: (t) => t.startsWith('Polsko') ? 'Polonia cerrará la frontera con Bielorrusia' : null);
      expect((n.first.title, n.first.lang), ('Polonia cerrará la frontera con Bielorrusia', 'es'));
      expect([for (final x in n) BrainRules.fits(x, s)], [true, false]);
      final cuba = Situation(
        id: 'sit:caribe:1', title: 'Estados Unidos en el Caribe', domain: SituationDomain.military, tier: ActionTier.watch, firstAt: now, updatedAt: now, //
        evidence: [e('a', 'Cuba rechaza los ataques de Estados Unidos', 'es'), e('b', 'Rusia y Ucrania intercambian prisioneros', 'es')],
      );
      expect([for (final x in BrainRules.notes(cuba)) BrainRules.fits(x, cuba)], [true, false]);
    });

    test('sin datos no se dice que haya calma', () {
      final d = BrainRules.digest(SituationBoard(source: 't', at: now, situations: const []), const PersonalProfile(), now);
      expect(d.line, contains('a ciegas'));
    });

    test('un informe con una debilidad da una propuesta con su frase', () {
      final r = WeaknessReport(
        source: 't', at: now, id: 'x', title: 'Winter outlook for Belgium', //
        text: 'The operator warns of a shortage of reserve capacity in January.', outlet: 'Elia', domain: SituationDomain.energy,
      );
      final p = BrainTasks.weaknessByRule(r, now)!;
      expect(p.byAi, isFalse);
      expect(p.countries, contains('BE'));
      expect('${r.title}. ${r.text}', contains(p.quote));
    });
  });

  group('trabajos cortos', () {
    final report = WeaknessReport(
      source: 't', at: now, id: 'x', title: 'Critical flaw in VPN devices', //
      text: 'Thousands of hospitals still run unpatched devices, researchers say.', outlet: 'CERT',
    );
    test('sin cita literal no hay propuesta', () async {
      String r(String q) => jsonEncode({'found': true, 'title': 'Posible ataque a hospitales', 'weakness': 'Hay equipos sin actualizar en los hospitales', 'layer': 'cyber', 'quote': q});
      expect(await BrainTasks.weakness(BrainChain(FakeModel((_, _) => r('hospitals are doomed'))), report, now), isNull);
      final p = await BrainTasks.weakness(BrainChain(FakeModel((_, _) => r('hospitals still run unpatched devices'))), report, now);
      expect(p!.domain, SituationDomain.cyber);
      expect(p.byAi, isTrue);
    });

    test('lo urgente no lo ablanda la IA', () async {
      final s = situation([note('a', 'Aviso', kind: EvidenceKind.official)], tier: ActionTier.act);
      final plain = BrainRules.digest(SituationBoard(source: 't', at: now, situations: [s], read: 5), const PersonalProfile(), now);
      final d = await BrainTasks.digest(
        BrainChain(FakeModel((_, _) => '{"line":"Es un día tranquilo para ti y para los tuyos","items":[]}')), plain, [s], 'Bélgica', now, //
      );
      expect(d.line, plain.line);
      expect(d.byAi, isTrue);
    });
  });
}
