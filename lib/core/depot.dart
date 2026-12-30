import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashing;
import 'package:flutter/foundation.dart';

/// Todas las descargas de Centinela, en una sola cola: la inteligencia, los
/// vídeos, los manuales y los libros.
///
/// Lo que promete: lo que se pide, llega. Si se corta la red, si Android cierra
/// la app o si se reinicia el móvil, sigue sola por donde iba; no se da nada
/// por bueno sin comprobarlo; y si de verdad no puede (no hay sitio, el
/// servidor ya no lo tiene), lo dice y dice qué hacer.

/// Cómo está la conexión. [free]: sin medir (wifi o cable).
typedef NetNow = ({bool online, bool free});

/// En qué anda una descarga.
enum JobState {
  queued,
  running,
  checking,

  /// Espera a algo ([DepotJob.wait]) y sigue sola.
  waiting,

  /// La paró la persona.
  paused,

  /// No puede seguir sin ayuda.
  failed,
}

enum WaitFor { network, wifi, space, retry }

/// Un archivo que hay que traer entero.
class DepotJob {
  DepotJob({
    required this.id,
    required this.kind,
    required this.title,
    required this.path,
    this.urls = const [],
    this.sha256,
    this.bytes = 0,
    this.anyNetwork = false,
    this.extra = const {},
  });

  /// Único: «saber:agua.mp4», «modelo:gemma-4-e2b».
  final String id;

  /// De quién es: decide de dónde baja y cómo se comprueba ([DepotKind]).
  final String kind;
  String title;

  /// Dónde queda al terminar. Mientras, en `<path>.part`.
  final String path;
  List<Uri> urls;
  String? sha256;

  /// Lo que ocupa, si se sabe (0: no).
  int bytes;

  /// Vale con datos móviles. Si no, lo que pase de [Depot.freeBytes] espera al wifi.
  bool anyNetwork;

  /// Lo que su dueño necesite para reconocerla al volver a abrir.
  Map<String, Object?> extra;

  JobState state = JobState.queued;
  WaitFor? wait;

  /// Qué pasa, para una persona. Null si va bien.
  String? note;
  int received = 0;
  int? total;

  /// Bytes por segundo, suavizado.
  double speed = 0;
  DateTime? retryAt;

  /// Nombre del archivo en el servidor: si cambia (otra edición), lo bajado no vale.
  String? _origin;
  int _damaged = 0;
  int _tries = 0;
  bool _busy = false;
  bool _stop = false;
  bool _gone = false;
  HttpClient? _http;

  /// Le dice al hilo que baja que pare.
  void Function()? _halt;

  File get part => File('$path.part');

  /// Sigue en ello, aunque ahora mismo esté esperando.
  bool get running => switch (state) {
    JobState.queued || JobState.running || JobState.checking || JobState.waiting => true,
    JobState.paused || JobState.failed => false,
  };
  bool get checking => state == JobState.checking;
  String? get error => state == JobState.failed ? note : null;

  int? get size => total ?? (bytes > 0 ? bytes : null);
  double? get value => switch (size) {
    null || 0 => null,
    final s => (received / s).clamp(0, 1).toDouble(),
  };

  /// Lo que falta, si se puede calcular.
  Duration? get left => state != JobState.running || size == null || speed < 1024
      ? null
      : Duration(seconds: max(0, size! - received) ~/ speed);

  bool get big => (size ?? 0) > 400 << 20;

  Map<String, Object?> toJson() => {
    'id': id,
    'tipo': kind,
    'titulo': title,
    'ruta': path,
    'urls': [for (final u in urls) '$u'],
    'sha256': ?sha256,
    'bytes': bytes,
    'datos': anyNetwork,
    'extra': extra,
    'estado': running ? 'cola' : state.name,
    'nota': ?note,
    'origen': ?_origin,
  };

  static DepotJob fromJson(Map<String, Object?> j) {
    final job = DepotJob(
      id: j['id']! as String,
      kind: j['tipo']! as String,
      title: j['titulo']! as String,
      path: j['ruta']! as String,
      urls: [for (final u in j['urls']! as List) Uri.parse(u as String)],
      sha256: j['sha256'] as String?,
      bytes: j['bytes'] as int? ?? 0,
      anyNetwork: j['datos'] as bool? ?? false,
      extra: (j['extra'] as Map?)?.cast<String, Object?>() ?? const {},
    ).._origin = j['origen'] as String?;
    if (j['estado'] == JobState.paused.name) job.state = JobState.paused;
    return job;
  }
}

/// Lo propio de cada tipo de descarga.
class DepotKind {
  const DepotKind({this.resolve, this.check, this.finish});

  /// De dónde baja, si no se sabe de antemano. Por orden de preferencia.
  final Future<List<Uri>> Function(DepotJob job, HttpClient client)? resolve;

  /// Mira si lo que llegó vale. Devuelve qué le pasa, o null si está bien.
  final Future<String?> Function(DepotJob job, File part)? check;

  /// Lo coloca en su sitio. Si no se da, se renombra sin más.
  final Future<void> Function(DepotJob job, File part)? finish;
}

/// Lo que pone el móvil: red, sitio, huellas rápidas y que no se duerma.
class DepotPlatform {
  const DepotPlatform({this.net, this.netChanges, this.freeBytes, this.sha256, this.onWork, this.onDone});
  final Future<NetNow> Function()? net;
  final Stream<void> Function()? netChanges;

  /// Sitio libre, en bytes; null si no se sabe.
  final Future<int?> Function()? freeBytes;
  final Future<String> Function(File file)? sha256;

  /// Hay trabajo (con lo que se enseña en la notificación) o, con null, ya no.
  final void Function(String? line, int? percent)? onWork;
  final void Function(DepotJob job)? onDone;
}

class Depot extends ChangeNotifier {
  Depot({
    this.queueFile,
    this.platform = const DepotPlatform(),
    HttpClient Function()? client,
    this.stall = const Duration(seconds: 30),
    this.backoff = const [2, 5, 10, 20, 40, 60, 120, 300],
    this.parallel = 3,
  }) : _client = client ?? HttpClient.new;

  /// La de la app. En las pruebas no toca el disco ni la red.
  static Depot shared = Depot();

  /// Dónde se apunta la cola para que sobreviva a un cierre.
  final Future<File> Function()? queueFile;
  DepotPlatform platform;
  final HttpClient Function() _client;

  /// Sin recibir nada este tiempo, se da por cortada y se vuelve a conectar.
  final Duration stall;

  /// Segundos entre intentos. El último se repite: nunca se rinde por la red.
  final List<int> backoff;
  final int parallel;

  /// Hasta aquí se baja también con datos móviles sin preguntar.
  static const freeBytes = 30 << 20;

  /// Lo que siempre se deja libre en el móvil.
  static const spareBytes = 300 << 20;

  /// Veces que se vuelve a bajar algo que llega dañado.
  static const maxDamaged = 3;

  final _jobs = <String, DepotJob>{};
  final _kinds = <String, DepotKind>{};
  final _of = <String, _Kind>{};
  final _waiters = <String, List<Completer<bool>>>{};
  Future<void>? _loading;
  bool _loaded = false;
  bool _closed = false;
  Timer? _timer;
  StreamSubscription<void>? _net;
  Future<void> _saving = Future.value();
  bool _working = false;

  /// Archivos en los que alguien está escribiendo ahora mismo.
  final _writing = <String>{};

  List<DepotJob> get jobs => List.unmodifiable(_jobs.values);
  DepotJob? job(String id) => _jobs[id];
  bool get busy => _jobs.values.any((j) => j.running);

  /// Avisa solo de lo que cambia en un tipo.
  Listenable of(String kind) => _of[kind] ??= _Kind();

  /// Quien baja por su cuenta (los mapas, a trozos) también quiere saber que es
  /// buen momento para seguir.
  final onKick = <VoidCallback>[];
  String? _guest;
  int? _guestPercent;

  /// Trabajo de fuera de la cola: el móvil tampoco se duerme con él. Null: ya no.
  void guest(String? line, [int? percent]) {
    _guest = line;
    _guestPercent = percent;
    _report();
  }

  /// Quién se ocupa de [kind]. Lo que hubiera en la cola de ese tipo empieza ahora.
  void register(String kind, DepotKind k) {
    _kinds[kind] = k;
    if (_loaded) _fill();
  }

  /// Lee la cola que quedó pendiente y se pone con ella.
  Future<void> start() => _loading ??= _start();

  Future<void> _start() async {
    try {
      final f = await queueFile?.call();
      if (f != null && await f.exists()) {
        for (final raw in jsonDecode(await f.readAsString()) as List) {
          try {
            final j = DepotJob.fromJson((raw as Map).cast<String, Object?>());
            if (_jobs.containsKey(j.id)) continue;
            if (await j.part.exists()) j.received = await j.part.length();
            _jobs[j.id] = j;
          } on Object {
            // Una línea que no se entiende no pierde las demás.
          }
        }
      }
    } on Object {
      // Sin cola guardada: se empieza de cero.
    }
    _loaded = true;
    if (_closed) return;
    try {
      _net = platform.netChanges?.call().listen((_) => kick(), onError: (Object _) {});
    } on Object {
      // Sin avisos de red: se mira cada poco.
    }
    _tell();
    _fill();
  }

  /// Pide algo. Si ya estaba, sigue; si estaba parada o había fallado, se reanuda.
  DepotJob add(DepotJob j) {
    final old = _jobs[j.id];
    if (old != null) {
      old
        ..title = j.title
        ..urls = j.urls
        ..sha256 = j.sha256
        ..bytes = j.bytes
        ..extra = j.extra
        ..anyNetwork = old.anyNetwork || j.anyNetwork;
      if (!old.running) resume(old.id);
      return old;
    }
    _jobs[j.id] = j;
    _tell(j.kind);
    unawaited(_save());
    unawaited(start().then((_) => _fill()));
    return j;
  }

  /// Apunta algo que quedó a medias y que nadie había pedido seguir.
  void adopt(DepotJob j) {
    if (_jobs.containsKey(j.id)) return;
    _jobs[j.id] = j..state = JobState.paused;
    _tell(j.kind);
  }

  /// true cuando llega; false si se para, se quita o no puede seguir.
  Future<bool> done(String id) {
    final j = _jobs[id];
    if (j == null || (!j.running && !j._busy)) return Future.value(false);
    final c = Completer<bool>();
    (_waiters[id] ??= []).add(c);
    return c.future;
  }

  void _end(String id, bool ok) {
    for (final c in _waiters.remove(id) ?? const <Completer<bool>>[]) {
      c.complete(ok);
    }
  }

  /// La para; lo bajado se queda.
  void pause(String id) {
    final j = _jobs[id];
    if (j == null || !j.running) return;
    j
      .._stop = true
      ..state = JobState.paused
      ..wait = null
      ..note = null
      ..speed = 0;
    j._http?.close(force: true);
    j._halt?.call();
    if (!j._busy) _end(id, false);
    _tell(j.kind);
    unawaited(_save());
    _fill();
  }

  void resume(String id, {bool? anyNetwork}) {
    final j = _jobs[id];
    if (j == null) return;
    if (anyNetwork != null) j.anyNetwork = anyNetwork;
    if (j.state == JobState.running || j.state == JobState.checking) return;
    j
      ..state = JobState.queued
      ..wait = null
      ..note = null
      ..retryAt = null
      .._tries = 0
      .._damaged = 0;
    _tell(j.kind);
    unawaited(_save());
    _fill();
  }

  void resumeAll({bool? anyNetwork}) {
    for (final j in [..._jobs.values]) {
      if (j.state != JobState.running && j.state != JobState.checking) resume(j.id, anyNetwork: anyNetwork);
    }
  }

  void pauseAll() {
    for (final j in [..._jobs.values]) {
      pause(j.id);
    }
  }

  /// La quita y borra lo que hubiera bajado.
  Future<void> drop(String id) async {
    final j = _jobs.remove(id);
    if (j == null) return;
    j
      .._stop = true
      .._gone = true;
    j._http?.close(force: true);
    j._halt?.call();
    _tell(j.kind);
    unawaited(_save());
    if (!j._busy) {
      _end(id, false);
      await _delete(j.part);
    }
    _fill();
  }

  /// Algo ha cambiado (la red, la hora, la app vuelve): lo que espera lo
  /// intenta ya.
  void kick() {
    if (_closed) return;
    for (final j in _jobs.values) {
      if (j.state == JobState.waiting) {
        j
          ..state = JobState.queued
          ..retryAt = null;
      }
    }
    _fill();
    for (final f in [...onKick]) {
      f();
    }
  }

  // ─────────────────────────────────────────────────────────── El trabajo ──

  void _fill() {
    if (_closed || !_loaded) return;
    for (final j in [..._jobs.values]) {
      if (j.state != JobState.queued || j._busy || !_kinds.containsKey(j.kind) || _writing.contains(j.path)) continue;
      final on = [for (final x in _jobs.values) if (x._busy) x];
      if (on.length >= parallel) break;
      if (j.big && on.any((x) => x.big)) continue; // las grandes, de una en una
      final host = j.urls.firstOrNull?.host;
      if (host != null && on.where((x) => x.urls.firstOrNull?.host == host).length >= 2) continue;
      unawaited(_run(j));
    }
    _schedule();
    _report();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    DateTime? next;
    for (final j in _jobs.values) {
      final t = j.state == JobState.waiting ? j.retryAt : null;
      if (t != null && (next == null || t.isBefore(next))) next = t;
    }
    if (next == null || _closed) return;
    final d = next.difference(DateTime.now());
    _timer = Timer(d.isNegative ? Duration.zero : d, () {
      final now = DateTime.now();
      for (final j in _jobs.values) {
        if (j.state == JobState.waiting && !(j.retryAt?.isAfter(now) ?? true)) j.state = JobState.queued;
      }
      _fill();
    });
  }

  Future<void> _run(DepotJob j) async {
    j
      .._busy = true
      .._stop = false
      ..state = JobState.running
      ..wait = null
      ..note = null
      ..speed = 0;
    _writing.add(j.path);
    _tell(j.kind);
    final client = j._http = _client()..connectionTimeout = const Duration(seconds: 20);
    var ok = false;
    final before = j.received;
    try {
      final kind = _kinds[j.kind]!;
      await _saving; // primero apuntada: si la app se cierra ahora, no se olvida
      _alive(j);
      await j.part.parent.create(recursive: true);
      j.received = await j.part.exists() ? await j.part.length() : 0;
      await _gate(j);
      await _get(client, j, kind);
      _alive(j);
      j
        ..state = JobState.checking
        ..speed = 0;
      _tell(j.kind);
      final bad = await _check(j, kind);
      _alive(j);
      if (bad != null) {
        await _delete(j.part);
        j.received = 0;
        throw _Damaged(bad);
      }
      if (kind.finish case final f?) {
        await f(j, j.part);
      } else {
        await j.part.rename(j.path);
      }
      ok = true;
    } on Object catch (e) {
      if (j.received - before > 1 << 20) j._tries = 0; // avanzaba: no cuenta como fallo
      if (!j._stop) _problem(j, e);
    } finally {
      client.close(force: true);
      j
        .._http = null
        .._busy = false;
    }
    if (j._gone) {
      await _delete(j.part);
      if (ok) await _delete(File(j.path));
      _end(j.id, false);
    } else if (ok) {
      _jobs.remove(j.id);
      _end(j.id, true);
      platform.onDone?.call(j);
    } else if (!j.running) {
      _end(j.id, false);
    }
    _writing.remove(j.path);
    _tell(j.kind);
    unawaited(_save());
    _fill();
  }

  static void _alive(DepotJob j) {
    if (j._stop) throw const _Stopped();
  }

  /// Antes de gastar datos o sitio: ¿se puede ahora?
  Future<void> _gate(DepotJob j) async {
    final left = j.bytes > 0 ? j.bytes - j.received : null;
    if (!j.anyNetwork && (left == null || left > freeBytes)) {
      if (platform.net case final net?) {
        final now = await net();
        if (now.online && !now.free) throw const _Wait(WaitFor.wifi, 'Espera al wifi para no gastar tus datos.', 600);
      }
    }
    if (left != null && left > 0) {
      if (await platform.freeBytes?.call() case final free? when free < left + spareBytes) {
        throw _Wait(WaitFor.space, 'Falta sitio: libera ${sizeLabel(left + spareBytes - free)} y sigue sola.', 300);
      }
    }
    _alive(j);
  }

  Future<String?> _check(DepotJob j, DepotKind kind) async {
    if (j.sha256 case final want?) {
      final got = await (platform.sha256 ?? _sha)(j.part);
      if (got.toLowerCase() != want.toLowerCase()) return 'Llegó distinto del original y se ha descartado.';
    }
    return kind.check?.call(j, j.part);
  }

  static Future<String> _sha(File f) {
    final path = f.path;
    return Isolate.run(() async => '${await hashing.sha256.bind(File(path).openRead()).first}');
  }

  void _problem(DepotJob j, Object e) {
    void wait(WaitFor w, String note, int seconds) => j
      ..state = JobState.waiting
      ..wait = w
      ..note = note
      ..speed = 0
      ..retryAt = DateTime.now().add(Duration(seconds: seconds));
    void fail(String note) => j
      ..state = JobState.failed
      ..wait = null
      ..note = note
      ..speed = 0;
    int again() => backoff[min(j._tries++, backoff.length - 1)];

    switch (e) {
      case _Wait():
        wait(e.wait, e.note, e.seconds);
      case _Damaged():
        if (++j._damaged >= maxDamaged) return fail(e.note);
        j.state = JobState.queued; // otra vez desde el principio, ya
      case _Http(:final status, :final after):
        if (status == 429 || status == 408 || status >= 500) {
          return wait(WaitFor.retry, 'El servidor está ocupado. Vuelve a intentarlo sola.', max(after ?? 0, again()));
        }
        fail('El servidor respondió $status.');
      case FormatException():
        fail(e.message);
      case FileSystemException():
        if (e.osError?.errorCode == 28) {
          return wait(WaitFor.space, 'No queda sitio en el móvil. Libera espacio y sigue sola.', 300);
        }
        fail('No se pudo guardar en el móvil.');
      default:
        unawaited(_network(j, wait, again()));
    }
  }

  /// Un corte: ¿no hay red o ha sido el servidor?
  Future<void> _network(DepotJob j, void Function(WaitFor, String, int) wait, int seconds) async {
    wait(WaitFor.retry, 'Se ha cortado. Vuelve a intentarlo sola.', seconds);
    try {
      final now = await platform.net?.call();
      if (now != null && !now.online && j.state == JobState.waiting && j.wait == WaitFor.retry) {
        wait(WaitFor.network, 'Sin conexión. Sigue sola cuando vuelva.', max(seconds, 60));
        _tell(j.kind);
        _schedule();
      }
    } on Object {
      // No se sabe: vale con reintentar.
    }
  }

  Future<void> _get(HttpClient client, DepotJob j, DepotKind kind) async {
    if (j.sha256 != null && j.bytes > 0 && j.received == j.bytes) return; // ya estaba entero
    final urls = j.urls.isNotEmpty ? j.urls : await kind.resolve?.call(j, client) ?? const <Uri>[];
    if (urls.isEmpty) throw const FormatException('No se sabe de dónde descargarlo.');
    Object? last;
    for (final u in urls) {
      _alive(j);
      try {
        return await _from(u, j);
      } on FileSystemException {
        rethrow;
      } on Object catch (e) {
        _alive(j);
        // Si un sitio dice «no lo tengo» y otro se corta, manda el corte.
        if (last == null || last is _Http) last = e;
      }
    }
    throw last!;
  }

  /// Baja [url] en su propio hilo. En el de la pantalla compite con todo lo
  /// que hace la app y no pasaba de 0,3 MB/s (medido el 29-12-2026).
  Future<void> _from(Uri url, DepotJob j) async {
    final inbox = ReceivePort();
    final done = Completer<void>();
    SendPort? orders;
    void fail(Object e) {
      if (!done.isCompleted) done.completeError(e);
    }

    final clock = Stopwatch()..start();
    var mark = -1;
    final sub = inbox.listen((m) {
      switch (m) {
        case final SendPort p:
          orders = p;
          if (j._stop) p.send(null);
        case (origin: final String o):
          if (j._origin != o) {
            j._origin = o;
            unawaited(_save());
          }
        case (start: final int from, total: final int? total):
          j
            ..received = from
            ..total = total;
          mark = from;
          clock.reset();
          _tell(j.kind);
          unawaited(_fits(j, total == null ? null : total - from).then((e) {
            if (e == null) return;
            fail(e);
            orders?.send(null);
          }));
        case final int received:
          j.received = received;
          final ms = clock.elapsedMilliseconds;
          if (ms >= 1000) {
            final now = (received - mark) * 1000 / ms;
            j.speed = j.speed == 0 ? now : j.speed * .7 + now * .3;
            mark = received;
            clock.reset();
            _report();
          }
          _tell(j.kind);
        case (kind: final String k, text: final String text, code: final int code, after: final int? after):
          fail(switch (k) {
            'http' => _Http(code, after),
            'format' => FormatException(text),
            'disk' => FileSystemException(text, null, OSError(text, code)),
            _ => HttpException(text),
          });
        case true:
          if (!done.isCompleted) done.complete();
        case null:
          fail(const HttpException('El hilo de la descarga se ha cerrado')); // onExit sin haber dicho nada
      }
    });
    j._halt = () => orders?.send(null);
    try {
      await Isolate.spawn(_fetch, (
        port: inbox.sendPort,
        url: '$url',
        path: j.part.path,
        origin: j._origin,
        exact: j.sha256 != null && j.bytes > 0 ? j.bytes : null,
        stall: stall,
      ), onExit: inbox.sendPort, debugName: 'descarga');
      await done.future;
    } finally {
      j._halt = null;
      await sub.cancel();
      inbox.close();
    }
  }

  /// ¿Cabe lo que falta? Null: sí, o no se sabe.
  Future<_Wait?> _fits(DepotJob j, int? left) async {
    if (left == null || left <= 0) return null;
    final free = await platform.freeBytes?.call();
    if (free == null || free >= left + spareBytes) return null;
    return _Wait(WaitFor.space, 'Falta sitio: libera ${sizeLabel(left + spareBytes - free)} y sigue sola.', 300);
  }

  /// El hilo que baja: habla por su puerto y para si le llega cualquier cosa.
  static Future<void> _fetch(_Fetch f) async {
    final orders = ReceivePort();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    var stop = false;
    orders.listen((_) {
      stop = true;
      client.close(force: true);
    });
    f.port.send(orders.sendPort);
    void bad(String kind, String text, {int code = 0, int? after}) =>
        f.port.send((kind: kind, text: text, code: code, after: after));
    try {
      await _pull(f, client, () => stop);
      f.port.send(true);
    } on _Http catch (e) {
      bad('http', '', code: e.status, after: e.after);
    } on FormatException catch (e) {
      bad('format', e.message);
    } on FileSystemException catch (e) {
      bad('disk', e.message, code: e.osError?.errorCode ?? 0);
    } on Object catch (e) {
      bad('net', '$e');
    } finally {
      client.close(force: true);
      orders.close();
    }
  }

  static Future<void> _pull(_Fetch f, HttpClient client, bool Function() stopped) async {
    final part = File(f.path);
    final url = Uri.parse(f.url);
    var from = await part.exists() ? await part.length() : 0;
    // Otra edición, o más largo de lo que debería: no vale.
    final origin = url.pathSegments.lastOrNull ?? '';
    if (from > 0 && ((f.origin != null && f.origin != origin) || (f.exact != null && from > f.exact!))) {
      await _delete(part);
      from = 0;
    }
    f.port.send((origin: origin));
    final res = await follow(client, url, from: from);
    final (start, all) = _range(res.headers.value(HttpHeaders.contentRangeHeader));
    switch (res.statusCode) {
      case HttpStatus.requestedRangeNotSatisfiable when from > 0:
        await res.drain<void>();
        if (all == null || all == from) return; // ya estaba entero; la comprobación dirá
        await _delete(part);
        throw const HttpException('El trozo guardado no encaja');
      case HttpStatus.partialContent:
        if (start != null && start != from) {
          await res.drain<void>();
          throw const HttpException('El servidor ha contestado otro trozo');
        }
      case HttpStatus.ok:
        // Una página web en vez del archivo: la wifi pide entrar, o un aviso.
        // No se pisa lo que ya se tenía.
        if (res.headers.contentType?.mimeType == 'text/html') {
          await res.drain<void>();
          throw const HttpException('Ha llegado una página web');
        }
        from = 0; // no sabe reanudar: desde el principio
      default:
        final after = int.tryParse(res.headers.value(HttpHeaders.retryAfterHeader) ?? '');
        await res.drain<void>();
        throw _Http(res.statusCode, after);
    }
    final total = all ?? (res.contentLength >= 0 ? from + res.contentLength : null);
    if (total != null && f.exact != null && total != f.exact) throw const _Http(HttpStatus.gone, null); // ya no es el mismo
    f.port.send((start: from, total: total));

    // Se escribe a trozos y esperando al disco: así un archivo de 2,6 GB no
    // llena la memoria si la red va más deprisa que el almacenamiento.
    final out = await part.open(mode: from == 0 ? FileMode.write : FileMode.append);
    final buf = BytesBuilder(copy: false);
    final clock = Stopwatch()..start();
    var got = from, unsynced = 0;
    Future<void> write() async {
      if (buf.isEmpty) return;
      unsynced += buf.length;
      await out.writeFrom(buf.takeBytes());
      if (unsynced > 64 << 20) {
        unsynced = 0;
        await out.flush(); // si se apaga el móvil, se pierde poco
      }
    }

    try {
      await for (final chunk in res.timeout(f.stall)) {
        if (stopped()) throw const HttpException('Parada');
        buf.add(chunk);
        got += chunk.length;
        if (buf.length >= 1 << 20) await write();
        if (clock.elapsedMilliseconds > 250) {
          clock.reset();
          f.port.send(got);
        }
      }
      await write();
    } on FileSystemException {
      rethrow;
    } on Object {
      await write(); // lo que ya había llegado, se guarda
      rethrow;
    } finally {
      await out.close();
    }
    f.port.send(got);
    if (total != null && got != total) throw TimeoutException('incompleto');
  }

  /// «bytes 10-99/200» → (10, 200). «bytes */200» → (null, 200).
  static (int?, int?) _range(String? h) {
    final m = h == null ? null : RegExp(r'bytes\s+(?:(\d+)-\d+|\*)/(\d+|\*)').firstMatch(h);
    return (int.tryParse(m?[1] ?? ''), int.tryParse(m?[2] ?? ''));
  }

  /// GET siguiendo las redirecciones a mano, para que el «Range» llegue al
  /// servidor final.
  static Future<HttpClientResponse> follow(HttpClient client, Uri url, {int from = 0}) async {
    for (var i = 0; i < 6; i++) {
      // Sin cifrar solo dentro de la red local (libros de otro móvil del grupo).
      if (url.scheme != 'https' && !(url.scheme == 'http' && isLanHost(url.host))) {
        throw const FormatException('El servidor no ofrece una conexión segura.');
      }
      final req = await client.getUrl(url)
        ..followRedirects = false;
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (from > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (!res.isRedirect) return res;
      final to = res.headers.value(HttpHeaders.locationHeader);
      await res.drain<void>();
      if (to == null) break;
      url = url.resolve(to);
    }
    throw const FormatException('El servidor redirige demasiadas veces.');
  }

  /// Direcciones privadas (10/8, 172.16/12, 192.168/16, 169.254/16 y la
  /// propia del móvil): solo con ellas se permite HTTP sin cifrar.
  static bool isLanHost(String host) {
    final p = host.split('.');
    if (p.length != 4) return false;
    final n = p.map(int.tryParse).toList();
    if (n.any((x) => x == null || x < 0 || x > 255)) return false;
    final a = n[0]!, b = n[1]!;
    return a == 10 || a == 127 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168) || (a == 169 && b == 254);
  }

  // ─────────────────────────────────────────────────────── Contarlo y guardarlo ──

  void _tell([String? kind]) {
    if (_closed) return;
    if (kind == null) {
      for (final k in _of.values) {
        k.tell();
      }
    } else {
      _of[kind]?.tell();
    }
    notifyListeners();
  }

  /// Que el móvil no se duerma mientras baja algo, y la notificación.
  void _report() {
    final on = [for (final j in _jobs.values) if (j._busy) j];
    if (on.isEmpty) {
      if (_guest case final line?) {
        _working = true;
        platform.onWork?.call(line, _guestPercent);
        return;
      }
      if (_working) platform.onWork?.call(null, null);
      _working = false;
      return;
    }
    _working = true;
    final lead = on.reduce((a, b) => (b.size ?? 0) > (a.size ?? 0) ? b : a);
    final rest = _jobs.values.where((j) => j.running).length - 1;
    platform.onWork?.call(
      [
        lead.title,
        if (lead.checking) 'comprobando' else if (lead.left case final l?) 'faltan ${timeLabel(l)}',
        if (rest > 0) 'y $rest más',
      ].join(' · '),
      lead.value == null || lead.checking ? null : (lead.value! * 100).floor(),
    );
  }

  Future<void> _save() => _saving = _saving.then((_) async {
    final make = queueFile;
    if (make == null) return;
    try {
      await start();
      final f = await make();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode([for (final j in _jobs.values) j.toJson()]), flush: true);
      await tmp.rename(f.path);
    } on Object {
      // No se pudo apuntar: esta sesión sigue igual.
    }
  });

  static Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      // Ya no estaba.
    }
  }

  /// «1,2 GB», «640 MB».
  static String sizeLabel(int bytes) => bytes >= 1000 << 20
      ? '${(bytes / (1 << 30)).toStringAsFixed(1).replaceAll('.', ',')} GB'
      : '${max(1, (bytes / (1 << 20)).ceil())} MB';

  static String timeLabel(Duration d) => d.inMinutes < 1
      ? 'menos de 1 min'
      : d.inMinutes < 60
      ? '${d.inMinutes} min'
      : '${d.inHours} h ${d.inMinutes % 60} min';

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    unawaited(_net?.cancel());
    for (final j in _jobs.values) {
      j._stop = true;
      j._http?.close(force: true);
      j._halt?.call();
    }
    super.dispose();
  }
}

typedef _Fetch = ({SendPort port, String url, String path, String? origin, int? exact, Duration stall});

class _Kind extends ChangeNotifier {
  void tell() => notifyListeners();
}

class _Stopped implements Exception {
  const _Stopped();
}

class _Wait implements Exception {
  const _Wait(this.wait, this.note, this.seconds);
  final WaitFor wait;
  final String note;
  final int seconds;
}

class _Damaged implements Exception {
  const _Damaged(this.note);
  final String note;
}

class _Http implements Exception {
  const _Http(this.status, this.after);
  final int status;
  final int? after;
}
