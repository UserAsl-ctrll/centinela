// Prueba la inteligencia con modelos de verdad (docs/INTELIGENCIA.md):
//   dart run tool/probe_brain/run.dart --url http://127.0.0.1:8080 [--embed http://127.0.0.1:8081]
//     [--free] [--shard 0/2] [--only id,id] [--tasks] [--file casos.json]
// Usa exactamente los prompts y las comprobaciones de la app.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:centinela/core/brain.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/brain/chain.dart';
import 'package:centinela/modules/brain/prompts.dart';
import 'package:centinela/modules/brain/research.dart';
import 'package:centinela/modules/brain/rules.dart';
import 'package:centinela/modules/brain/seal.dart';
import 'package:centinela/modules/brain/tasks.dart';
import 'package:centinela/modules/brain/text.dart';

class ServerModel extends BrainModel {
  ServerModel(this.url, {this.embed, this.free = false});
  final String url;
  final String? embed;
  final bool free;
  final _http = HttpClient();
  double seconds = 0;
  int calls = 0, promptTokens = 0, outTokens = 0;
  double promptMs = 0, outMs = 0;
  bool verbose = false;

  Future<Map<String, Object?>> _post(String base, String path, Object body) async {
    final req = await _http.postUrl(Uri.parse('$base$path'));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(jsonEncode(body)));
    final res = await req.close();
    final t = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) throw StateError('${res.statusCode}: $t');
    return jsonDecode(t) as Map<String, Object?>;
  }

  @override
  Future<String> ask({required String system, required String prompt, Map<String, Object?>? schema, int maxTokens = 400}) async {
    final w = Stopwatch()..start();
    final j = await _post(url, '/v1/chat/completions', {
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': prompt},
      ],
      'temperature': 0.2,
      'seed': 7,
      'max_tokens': maxTokens,
      'cache_prompt': false,
      'chat_template_kwargs': {'enable_thinking': false},
      if (schema != null && !free) 'response_format': {'type': 'json_schema', 'json_schema': {'name': 'r', 'schema': schema}},
    });
    seconds += w.elapsedMilliseconds / 1000;
    calls++;
    final t = j['timings'] as Map?;
    promptTokens += (t?['prompt_n'] as num?)?.toInt() ?? 0;
    outTokens += (t?['predicted_n'] as num?)?.toInt() ?? 0;
    promptMs += (t?['prompt_ms'] as num?)?.toDouble() ?? 0;
    outMs += (t?['predicted_ms'] as num?)?.toDouble() ?? 0;
    final out = '${(((j['choices'] as List).first as Map)['message'] as Map)['content'] ?? ''}';
    if (verbose) stdout.writeln('   · $out');
    return out;
  }

  @override
  Future<double Function(int a, int b)?> alike(List<String> texts) async {
    if (embed == null) return null;
    final j = await _post(embed!, '/v1/embeddings', {'input': texts});
    final v = [
      for (final d in (j['data'] as List)) [for (final x in (d as Map)['embedding'] as List) (x as num).toDouble()],
    ];
    double dot(List<double> a, List<double> b) {
      var s = 0.0, x = 0.0, y = 0.0;
      for (var i = 0; i < a.length; i++) {
        s += a[i] * b[i];
        x += a[i] * a[i];
        y += b[i] * b[i];
      }
      return s / math.sqrt(x * y);
    }

    return (a, b) => dot(v[a], v[b]);
  }
}

String swap(String t, List<List<String>> pairs) {
  var s = t;
  for (final (i, p) in pairs.indexed) {
    s = s.replaceAll(p[0], '\u0001$i').replaceAll(p[1], p[0]).replaceAll('\u0001$i', p[1]);
  }
  return s;
}

/// Nombres en otros idiomas para el espejo.
const _forms = <String, List<List<String>>>{
  'Rusia|Ucrania': [
    ['rusa', 'ucraniana'], ['ruso', 'ucraniano'], ['Russia', 'Ukraine'], ['Russian', 'Ukrainian'], ['Kyiv', 'Moscow'], //
    ['Россия', 'Украина'], ['Росія', 'Україна'], ['Росію', 'Україну'], ['Украину', 'Россию'], ['украинской', 'российской'], ['Кремль', 'Киев'],
    ['Росатом', 'Энергоатом'], ['Київ', 'Москва'],
  ],
  'Estados Unidos|China': [['United States', 'China'], ['US ', 'Chinese '], ['Washington', 'Beijing'], ['estadounidense', 'china']],
  'Filipinas|China': [['Philippines', 'China'], ['Philippine', 'Chinese'], ['Manila', 'Beijing']],
  'India|Pakistán': [['India', 'Pakistan'], ['New Delhi', 'Islamabad']],
};

({Situation s, List<SourceNote> notes}) build(Map<String, Object?> c, {bool mirror = false}) {
  final pairs = [for (final p in (c['mirror'] as List? ?? const [])) [for (final x in p as List) '$x']];
  if (mirror) {
    final k = [pairs.first[0], pairs.first[1]];
    pairs.addAll(_forms['${k[0]}|${k[1]}'] ?? _forms['${k[1]}|${k[0]}'] ?? const []);
  }
  String t(Object? x) => mirror ? swap('${x ?? ''}', pairs) : '${x ?? ''}';
  final notes = [
    for (final (i, s) in (c['sources'] as List).cast<Map<String, Object?>>().indexed)
      SourceNote(
        id: 'n$i',
        title: t(s['title']),
        body: t(s['body']),
        kind: EvidenceKind.values.byName('${s['kind']}'),
        origin: t(s['origin']),
        outlet: t(s['outlet']),
        at: DateTime.parse('${s['at']}'),
        lang: '${s['lang']}',
        side: s['side'] == null ? null : t(s['side']),
        interested: s['interested'] == true,
      ),
  ];
  return (
    s: Situation(
      id: '${c['id']}',
      title: t(c['title']),
      domain: SituationDomain.values.byName('${c['domain']}'),
      tier: ActionTier.watch,
      firstAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 23),
      evidence: [for (final n in notes) Researcher.evidence(n)],
    ),
    notes: notes,
  );
}

Map<int, Set<String>> seals(SituationAnalysis a) {
  final out = <int, Set<String>>{};
  for (final f in [...a.agreed, ...a.disputed, for (final v in a.versions) ...v.claims]) {
    for (final e in f.evidence) {
      (out[int.parse(e.substring(1))] ??= {}).add(f.standing.name);
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  String? opt(String n) => args.contains(n) ? args[args.indexOf(n) + 1] : null;
  final m = ServerModel(opt('--url') ?? 'http://127.0.0.1:8080', embed: opt('--embed'), free: args.contains('--free'))..verbose = args.contains('--verbose');
  final now = DateTime(2026, 12, 23, 12);
  if (args.contains('--tasks')) {
    await tasks(m, now);
    return;
  }
  var cases = ((jsonDecode(File(opt('--file') ?? 'test/fixtures/brain_gold.json').readAsStringSync()) as Map)['cases'] as List).cast<Map<String, Object?>>();
  if (opt('--only') case final o?) cases = [for (final c in cases) if (o.split(',').contains(c['id'])) c];
  if (opt('--shard') case final s?) {
    final p = s.split('/').map(int.parse).toList();
    cases = [for (final (i, c) in cases.indexed) if (i % p[1] == p[0]) c];
  }
  final rows = <Map<String, Object?>>[];
  for (final c in cases) {
    final b = build(c);
    final stats = ChainStats();
    final before = m.seconds;
    final a = await BrainChain(m, stats: stats, prose: !args.contains('--no-prose')).analyse(
      situation: b.s,
      notes: b.notes,
      plain: BrainRules.analysis(b.s, const PersonalProfile(), now),
      home: 'Bélgica',
      at: now,
    );
    final secs = m.seconds - before;
    final got = a == null ? const <int, Set<String>>{} : seals(a);
    var ok = 0, total = 0;
    final wrong = <String>[];
    for (final e in (c['expect'] as Map).entries) {
      total++;
      final allowed = {for (final x in e.value as List) '$x'};
      final have = got[int.parse('${e.key}')] ?? const {};
      final good = have.isNotEmpty && (allowed.contains('proven') ? have.any(allowed.contains) : have.every(allowed.contains));
      good ? ok++ : wrong.add('${e.key}:${have.join('/')}');
    }
    final what = a?.what ?? '';
    final row = <String, Object?>{
      'id': c['id'],
      'asks': stats.asks,
      'badJson': stats.badJson,
      'retries': stats.retries,
      'quotes': stats.quotes,
      'quotesReal': stats.quotesReal,
      'dropped': stats.dropped,
      'ai': stats.wroteByAi,
      'spanish': BrainText.spanish(what),
      'judging': BrainText.judging(what),
      'never': [for (final r in c['never'] as List) if (RegExp('$r', multiLine: true).hasMatch(what)) '$r'],
      'sidesOk': (c['sides'] as List).every((s) => a?.versions.any((v) => v.side == s) ?? false),
      'sealOk': ok,
      'sealTotal': total,
      'sealWrong': wrong,
      'seconds': secs.round(),
    };
    if (c['mirror'] != null) {
      final mb = build(c, mirror: true);
      final ma = await BrainChain(m, prose: !args.contains('--no-prose')).analyse(
        situation: mb.s,
        notes: mb.notes,
        plain: BrainRules.analysis(mb.s, const PersonalProfile(), now),
        home: 'Bélgica',
        at: now,
      );
      final other = ma == null ? const <int, Set<String>>{} : seals(ma);
      final idx = {...got.keys, ...other.keys};
      // Solo las dos partes que se cambian: mismo sello a un lado y al otro.
      final same = idx.where((i) => (got[i] ?? {}).difference(other[i] ?? {}).isEmpty && (other[i] ?? {}).difference(got[i] ?? {}).isEmpty).length;
      row['mirror'] = '$same/${idx.length}';
      row['mirrorJudging'] = BrainText.judging(ma?.what ?? '').length;
      row['mirrorWhat'] = ma?.what;
    }
    rows.add(row);
    stdout.writeln('ROW ${jsonEncode(row)}');
    if (a != null) {
      stdout.writeln('  WHAT ${a.what}');
      if (row['mirrorWhat'] != null) stdout.writeln('  ESPEJO ${row['mirrorWhat']}');
      stdout.writeln('  MATTERS ${a.matters}\n  NEXT ${a.next.join(' | ')}');
      for (final f in a.agreed) {
        stdout.writeln('  + [${f.standing.name}] ${f.text} ${f.evidence}');
      }
      for (final f in a.disputed) {
        stdout.writeln('  - [${f.standing.name}] ${f.text} ${f.evidence}');
      }
      for (final v in a.versions) {
        stdout.writeln('  @ ${v.side}: ${v.says}${v.omits.isEmpty ? '' : ' // ${v.omits}'}');
      }
      for (final n in stats.notes) {
        stdout.writeln('  x $n');
      }
    }
  }
  num sum(String k) => rows.fold<num>(0, (s, r) => s + (r[k] as num));
  int yes(bool Function(Map<String, Object?>) f) => rows.where(f).length;
  var ms = 0, mt = 0;
  for (final r in rows) {
    if (r['mirror'] case final String x) {
      final p = x.split('/').map(int.parse).toList();
      ms += p[0];
      mt += p[1];
    }
  }
  stdout.writeln('SUM ${jsonEncode({
    'cases': rows.length, 'asks': sum('asks'), 'badJson': sum('badJson'), 'retries': sum('retries'), 'quotes': sum('quotes'), //
    'quotesReal': sum('quotesReal'), 'ai': yes((r) => r['ai'] == true), 'spanish': yes((r) => r['spanish'] == true),
    'judging': yes((r) => (r['judging'] as List).isNotEmpty), 'never': yes((r) => (r['never'] as List).isNotEmpty),
    'sidesOk': yes((r) => r['sidesOk'] == true), 'sealOk': sum('sealOk'), 'sealTotal': sum('sealTotal'), 'mirror': ms, 'mirrorTotal': mt,
    'seconds': sum('seconds'), 'dropped': sum('dropped'), 'promptTok': m.promptTokens, 'outTok': m.outTokens,
    'promptTps': (m.promptTokens / math.max(1, m.promptMs) * 1000).round(), 'outTps': (m.outTokens / math.max(1, m.outMs) * 10000).round() / 10,
  })}');
  exit(0);
}

Future<void> tasks(ServerModel m, DateTime now) async {
  final chain = BrainChain(m);
  final t = jsonDecode(File('tool/probe_brain/tasks.json').readAsStringSync()) as Map;
  // Señales: los titulares «exam» del filtro, que no se usaron para ajustar.
  final gold = [
    for (final x in (jsonDecode(File('test/fixtures/strategic_gold.json').readAsStringSync()) as Map)['items'] as List)
      if ((x as Map)['split'] == 'exam') x,
  ];
  var ok = 0, fp = 0, fn = 0, none = 0;
  for (final g in gold) {
    final s = Situation(id: '${g['id']}', title: '${g['title']}', domain: SituationDomain.political, tier: ActionTier.watch, firstAt: now, updatedAt: now, evidence: const []);
    final r = await BrainTasks.signal(chain, s, now);
    if (r == null) {
      none++;
    } else if (r.strategic == g['in']) {
      ok++;
    } else {
      r.strategic ? fp++ : fn++;
    }
  }
  stdout.writeln('SIGNAL ${jsonEncode({'n': gold.length, 'ok': ok, 'falsePos': fp, 'falseNeg': fn, 'none': none, 'seconds': m.seconds.round()})}');
  var wok = 0;
  for (final (i, w) in (t['weakness'] as List).cast<Map<String, Object?>>().indexed) {
    final p = await BrainTasks.weakness(chain, WeaknessReport(source: 't', at: now, id: '$i', title: '${w['title']}', text: '${w['text']}', outlet: '${w['outlet']}'), now);
    if ((p != null) == w['found']) wok++;
    stdout.writeln('WEAK ${w['found']} -> ${p == null ? 'nada' : '${p.title} | ${p.weakness} | ${p.domain.name} | «${p.quote}» | ${p.countries}'}');
  }
  stdout.writeln('WEAKSUM $wok/${(t['weakness'] as List).length}');
  var pok = 0;
  for (final q in (t['plan'] as List)) {
    final p = await chain.askJson<List<Query>>(
      system: BrainPrompts.planSystem, prompt: BrainPrompts.plan('$q'), schema: BrainPrompts.planSchema, maxTokens: 160, check: (j) => Researcher.checkPlan(j, '$q'),
    );
    if (p != null && p.length >= 2) pok++;
    stdout.writeln('PLAN $q -> ${[for (final x in p ?? const <Query>[]) '${x.lang}:${x.q}'].join(' | ')}');
  }
  stdout.writeln('PLANSUM $pok/${(t['plan'] as List).length}');
  // El día de un vistazo, con cuatro asuntos de ejemplo.
  final list = [
    for (final (i, x) in const [
      ('Dos cables de datos del Báltico dejan de funcionar el mismo día', 'Finlandia y Estonia investigan la causa.', 1, 'Puede haber conexiones más lentas.'),
      ('Bélgica activa la fase de alerta de su red eléctrica para el jueves', 'El operador prevé un margen de 400 MW.', 2, 'El jueves entre las 17:00 y las 20:00 podría pedirse gastar menos luz.'),
      ('China inicia maniobras navales alrededor de Taiwán', 'Pekín habla de una respuesta legítima; Taipéi, de una amenaza.', 0, ''),
    ].indexed)
      Situation(id: 's$i', title: x.$1, summary: x.$2, reach: x.$3, impact: [if (x.$4.isNotEmpty) x.$4], domain: SituationDomain.energy, tier: i == 1 ? ActionTier.prepare : ActionTier.watch, firstAt: now, updatedAt: now, evidence: const []),
  ];
  final board = SituationBoard(source: 't', at: now, situations: list, read: 200, kept: 20);
  final plain = BrainRules.digest(board, const PersonalProfile(), now);
  final d = await BrainTasks.digest(chain, plain, BrainRules.today(board, now), 'Bélgica', now);
  stdout.writeln('DIGEST ai=${d.byAi} ${d.line}');
  for (final h in d.happened) {
    stdout.writeln('  · ${h.text} -> ${h.effect}');
  }
  exit(0);
}
