// La central: una vuelta del motor de la app en un servidor. Lee las fuentes,
// traduce, analiza y deja el paquete listo para publicar.
//
//   CENTRAL_ESTADO=dir CENTRAL_SALIDA=dir [CENTRAL_IA=http://127.0.0.1:8080]
//   [CENTRAL_MINUTOS=9] [CENTRAL_PUBLICAR=tool/central/publicar.sh]
//   flutter test tool/central/central_test.dart
//
// Corre como «prueba» porque así el mismo código de la app funciona sin móvil
// ni pantalla. No lleva nada de ninguna persona: ni sitio, ni perfil, ni claves.
import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/brain.dart';
import 'package:centinela/core/central.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/news.dart';
import 'package:centinela/core/now.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/translate.dart';
import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/brain/brain_module.dart';
import 'package:centinela/modules/desk/desk_module.dart';
import 'package:centinela/modules/forecast/forecast_module.dart';
import 'package:centinela/modules/osint/engine/recorders.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:centinela/modules/osint/store.dart';
import 'package:centinela/modules/situation/situation_module.dart';
import 'package:centinela/modules/threats/threats_module.dart';
import 'package:centinela/modules/watch/brief/brief_part.dart';
import 'package:centinela/modules/watch/cases/cases_part.dart';
import 'package:centinela/modules/watch/cbrn/cbrn_part.dart';
import 'package:centinela/modules/watch/dims/dims_part.dart';
import 'package:centinela/modules/watch/east/east_part.dart';
import 'package:centinela/modules/watch/feeds/poller.dart';
import 'package:centinela/modules/watch/news/news_part.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:centinela/modules/watch/sweep/sweep_part.dart';
import 'package:centinela/modules/watch/voices/voices_part.dart';
import 'package:centinela/modules/watch/watch_module.dart';
import 'package:flutter_test/flutter_test.dart';

import 'enviado.dart';
import 'modelo.dart';
import 'reparar.dart';

final _clock = Stopwatch();
void say(String s) => stdout.writeln('CENTRAL ${_clock.elapsed.inSeconds.toString().padLeft(4)}s  $s');

File _file(Directory d, String k) => File('${d.path}/${k.replaceAll(RegExp('[^a-zA-Z0-9.]'), '_')}');
Future<String?> _text(File f) async => await f.exists() ? f.readAsString() : null;

/// Un archivo por clave, en la carpeta de estado.
class DirStore implements KeyValueStore {
  DirStore(this.dir);
  final Directory dir;
  @override
  Future<String?> read(String key) => _text(_file(dir, key));
  @override
  Future<void> write(String key, String? value) async {
    final f = _file(dir, key);
    if (value != null) {
      await f.writeAsString(value, flush: true);
    } else if (await f.exists()) {
      await f.delete();
    }
  }
}

class OneFile implements WorldStore, EngineStore {
  OneFile(this.f);
  final File f;
  @override
  Future<String?> read() => _text(f);
  @override
  Future<void> write(String data) => f.writeAsString(data, flush: true);
  @override
  Future<void> clear() async {}
}

class DirDisk implements WatchDisk {
  DirDisk(this.f);
  final File f;
  @override
  Future<List<int>?> read() async => await f.exists() ? f.readAsBytes() : null;
  @override
  Future<void> write(List<int> bytes) => f.writeAsBytes(bytes, flush: true);
}

String _env(String k, String other) => (Platform.environment[k] ?? '').isEmpty ? other : Platform.environment[k]!;

Future<void> _until(bool Function() ok, Duration most) async {
  final sw = Stopwatch()..start();
  while (!ok() && sw.elapsed < most) {
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('una vuelta de la central', () async {
    _clock.start();
    HttpOverrides.global = null; // las pruebas cortan la red; aquí hace falta
    final state = await Directory(_env('CENTRAL_ESTADO', '/tmp/central/estado')).create(recursive: true);
    final out = await Directory(_env('CENTRAL_SALIDA', '/tmp/central/salida')).create(recursive: true);
    final before = Directory(_env('CENTRAL_ANTES', '/tmp/central/datos'));
    final minutes = int.parse(_env('CENTRAL_MINUTOS', '9'));
    final kv = DirStore(state);

    final translator = Translator(engine: null);
    final threats = ThreatsModule(store: kv);
    final situation = SituationModule(store: kv);
    final repair = FeedRepair(kv);
    final watch = WatchModule(
      parts: [
        NewsPart(mode: FeedMode.server, load: repair.catalog),
        SweepPart(),
        EastPart(),
        VoicesPart(),
        DimsPart(),
        CbrnPart(),
        CasesPart(),
        BriefPart(),
      ],
      disk: DirDisk(File('${state.path}/centro.json.gz')),
      marks: kv,
      translator: translator,
      parallel: 12,
      autoStart: false,
    );
    final osint = OsintModule(
      store: OneFile(File('${state.path}/mundo.json')),
      history: FileIntelStore(Directory('${state.path}/intel')),
      engineStore: OneFile(File('${state.path}/series.json')),
      personalStore: OneFile(File('${state.path}/previsiones.json')),
      worldEvery: const Duration(minutes: 10),
      autoSchedule: false,
    );
    final brain = BrainModule(store: kv, device: ServerFacts(), unmetered: () async => true);
    final ai = ServerAi(Uri.parse(_env('CENTRAL_IA', 'http://127.0.0.1:8080')));
    final shares = <CentralShare>[watch, osint, situation, threats, brain];
    final host = ModuleHost(
      clock: () => DateTime.now().toUtc(),
      modules: [DeskModule(store: kv), situation, ForecastModule(store: kv), threats, watch, osint, ai, brain],
    );
    await host.startAll();
    for (final e in host.status.value.entries) {
      if (e.value.state != ModuleState.running) say('${e.key}: ${e.value.state.name} ${e.value.message ?? ''}');
    }

    // Sin memoria propia (primera vez, o se perdió): se parte de lo publicado.
    if (watch.store.length == 0) {
      final f = File('${before.path}/${CentralIndex.fileName}');
      final index = await f.exists() ? CentralIndex.parse(await f.readAsString()) : null;
      if (index != null) {
        for (final (x, memory) in [(index.memory, true), (index.now, false)]) {
          final got = File('${before.path}/${x.name}');
          if (!await got.exists()) continue;
          final parts = CentralPack.open(await got.readAsBytes(), sha256: x.sha256);
          for (final s in shares) {
            // Lo que pensó la IA no: se daría por hecho y no volvería a pensar.
            if (s != brain && (s != osint || memory)) await s.centralImport(parts[s.centralKey], x.made, memory: memory);
          }
        }
        watch.store.covered.clear();
        say('memoria recuperada de lo publicado: ${watch.store.length} noticias');
      }
    }

    // 1) Leer.
    final had = watch.store.length;
    final began = DateTime.now().toUtc().subtract(const Duration(seconds: 1));
    await Future.wait([
      watch.cycle(),
      osint.sweep().timeout(const Duration(minutes: 7), onTimeout: () => say('el Mundo tardó demasiado')),
    ]);
    situation.evaluate();
    await Future<void>.delayed(const Duration(seconds: 1));
    await threats.evaluate();
    final h = host.blackboard.latest<SourceHealthReport>();
    final health = h?.health.values.toList() ?? const <SourceHealth>[];
    final now = DateTime.now().toUtc();
    final ok = health.where((x) => x.alive(now)).length;
    final asked = health.where((x) => x.lastTry != null && x.lastTry!.isAfter(began)).length;
    say('leído: $asked fuentes, ${watch.store.length - had} nuevas, ${watch.store.length} en total; $ok de ${health.length} fuentes');

    final sent = await SentLog.load(File('${state.path}/enviado.json'));
    final thoughts = await ThoughtLog.load(File('${state.path}/pensado.json'));

    Future<CentralIndex> publish(String when) async {
      final made = DateTime.now().toUtc();
      await watch.save();
      Map<String, Object?> all({required bool memory}) => {for (final s in shares) s.centralKey: ?s.centralExport(made, memory: memory)};
      Future<CentralFile> pack(String name, Map<String, Object?> parts) async {
        final bytes = CentralPack.close(parts);
        final sha = CentralPack.hash(bytes);
        final file = CentralFile(name: '$name-${sha.substring(0, 10)}.json.gz', size: bytes.length, sha256: sha, made: made);
        await File('${out.path}/${file.name}').writeAsBytes(bytes, flush: true);
        final sizes = {for (final e in parts.entries) e.key: jsonEncode(e.value).length >> 10};
        say('$when · ${file.name}: ${bytes.length >> 10} kB ($sizes kB sin comprimir)');
        return file;
      }

      final everything = all(memory: false);
      final open = {
        for (final s in host.blackboard.latest<SituationBoard>()?.situations ?? const <Situation>[]) s.id,
      };
      everything[brain.centralKey] = thoughts.merge(everything[brain.centralKey], open, made);
      await thoughts.save();
      final since = sent.since(made);
      final fresh = since == null ? null : sent.only(everything, since);
      sent.note(everything, made);
      await sent.save();
      final day = host.blackboard.latest<DayDigest>();
      final index = CentralIndex(
        made: made,
        now: await pack('ahora', everything),
        memory: await pack('memoria', all(memory: true)),
        news: fresh == null ? null : await pack('novedades', fresh),
        since: since,
        sourcesOk: ok,
        sourcesTotal: health.length,
        headlines: host.blackboard.latest<NewsBoard>()?.headlines ?? 0,
        byAi: thoughts.any,
        line: day?.line ?? '',
      );
      await File('${out.path}/${CentralIndex.fileName}').writeAsString(jsonEncode(index.toJson()), flush: true);
      await File('${out.path}/salud.json').writeAsString(
        const JsonEncoder.withIndent(' ').convert({
          'at': made.toIso8601String(),
          'bien': ok,
          'total': health.length,
          'arregladas': repair.fixed,
          'fallan': {
            for (final x in health)
              if (!x.alive(now)) x.sourceId: '${x.lastError ?? 'sin leer'} (${x.failures})',
          },
        }),
      );
      final script = _env('CENTRAL_PUBLICAR', '');
      if (script.isNotEmpty) {
        final r = await Process.run('bash', [script, out.path]);
        say('publicar: ${r.exitCode} ${'${r.stdout}'.trim()} ${'${r.stderr}'.trim()}');
      }
      return index;
    }

    // 2) Publicar ya: las noticias no esperan a la IA.
    await publish('sin IA');

    // 3) Traducir por tandas y publicar otra vez.
    final tongue = TongueServer(Uri.parse(_env('CENTRAL_TRADUCTOR', 'http://127.0.0.1:8081')));
    if (minutes > 0 && await tongue.open()) {
      final r = await watch.translate!.bulk(tongue.run, budget: Duration(minutes: minutes));
      say('traducidas ${r.done}, quedan ${r.left}');
      // Ya en español se agrupa mejor: se rehace el tablero.
      await watch.reanalyze();
      situation.evaluate();
      await Future<void>.delayed(const Duration(seconds: 1));
      await threats.evaluate();
      if (r.done > 0) await publish('traducido');
    } else {
      say('sin traductor');
    }

    // 4) Pensar, con el tiempo que quede.
    if (minutes > 0 && await ai.open()) {
      final until = DateTime.now().add(Duration(minutes: minutes));
      Duration left() => until.difference(DateTime.now());
      say('la IA contesta');
      host.bus.publish(BrainActivate(source: 'central', at: DateTime.now()));
      await Future<void>.delayed(const Duration(seconds: 2));
      var quiet = 0;
      await _until(() {
        final p = host.blackboard.latest<BrainState>()?.phase;
        quiet = p == BrainPhase.working || ai.pending > 0 ? 0 : quiet + 1;
        return quiet > 8;
      }, left());
      await threats.evaluate();
      say('IA: ${ai.written} respuestas, ${ai.failed} fallos, ${ai.tokens} fichas a ${(ai.tokens / (ai.seconds < 1 ? 1 : ai.seconds)).toStringAsFixed(1)}/s');
      final a = host.blackboard.recent<SituationAnalysis>().where((x) => x.byAi).length;
      say('análisis: $a');
      // Se apunta ya: al reagrupar, el día se rehace con las reglas.
      final said = DateTime.now().toUtc();
      thoughts.merge(brain.centralExport(said, memory: false), {
        for (final s in host.blackboard.latest<SituationBoard>()?.situations ?? const <Situation>[]) s.id,
      }, said);
      // Lo que ha llegado a la portada al reagrupar, también en español.
      if (await tongue.open(patience: const Duration(seconds: 15))) {
        final r = await watch.translate!.bulk(tongue.run, budget: const Duration(seconds: 40));
        say('repaso: traducidas ${r.done}');
        if (r.done > 0) situation.evaluate();
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      await publish('con IA');
    } else if (minutes > 0) {
      say('sin IA: el modelo no contesta');
    }

    // 5) Arreglar fuentes caídas para la próxima vuelta.
    await repair.run(watch.store).timeout(const Duration(minutes: 2), onTimeout: () {});

    final board = host.blackboard.latest<SituationBoard>();
    say('HOY: ${host.blackboard.latest<DayDigest>()?.line}');
    for (final s in board?.situations.take(8) ?? const <Situation>[]) {
      say('  [${s.tier.label}] ${s.title} (${s.origins.length} orígenes)');
    }
    final news = host.blackboard.latest<NowBoard>();
    for (final k in NowKind.values) {
      final l = news?.of(k) ?? const <NowItem>[];
      say('AHORA ${k.plural}: ${l.length}');
      for (final i in l.take(5)) {
        say('  ${i.origins}/${i.trust.name} ${i.title} · ${i.sources.first.outlet} · ${i.situationId ?? '-'}${i.summary.isEmpty ? '' : ' [+]'}');
      }
    }
    say('PORTADA');
    for (final i in news?.items.take(10) ?? const <NowItem>[]) {
      say('  ${i.kind.name} ${i.title}');
    }
    for (final t in host.blackboard.latest<ThreatBoard>()?.threats.take(5) ?? const <Threat>[]) {
      say('  amenaza: ${t.title}');
    }
    await host.stopAll();
    expect(ok, greaterThan(health.length ~/ 2), reason: 'más de la mitad de las fuentes tiene que contestar');
    expect(board?.situations, isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 40)));
}
