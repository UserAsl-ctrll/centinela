/// El centro de alta resolución: guarda y publica todo lo submétrico.
///
/// - Fuentes: recibe una lista de VhrSource. Las que no hacen pedidos son
///   gratuitas (Wayback, datos abiertos de Umbra, Capella y Satellogic) y se
///   bajan directamente. Las de pago (VhrOrderSource, SkyFi) solo están
///   activas con la clave del usuario y solo piden con un VhrBuy, que es la
///   confirmación hecha en pantalla con el precio a la vista, y dentro del
///   tope mensual (0 USD por defecto: no se compra nada).
/// - VhrCue (solo sitios del lado ruso o bielorruso): busca en todas las
///   fuentes, ordena gratis primero y luego por fecha y resolución, y publica
///   VhrCatalog. El mismo sitio no se vuelve a buscar en 12 h.
/// - VhrBuy: lo gratuito se baja y se recorta; lo de pago se pide, se sigue
///   (VhrOrderUpdate) y se baja al terminar. Al final, VhrReady.
/// - VhrReady, venga de donde venga (también de Wayback): registra la imagen
///   y, si hay clave de nube, pide los recuadros (VhrDetectRequest).
/// - VhrDetectResult y VhrReviewed: guarda el análisis de cada imagen (lo
///   revisado por el analista no lo pisa una detección nueva).
/// - Todo va a un JSON en la carpeta privada y sale en un VhrBoard en cada
///   cambio. VhrSettings cambia el tope y la compra automática.
///
/// El centro nunca compra por su cuenta: aun con la compra automática
/// encendida, cada compra de pago llega como un VhrBuy y respeta el tope.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../imint/cloud_vision.dart';
import '../keys/user_keys.dart';
import 'detect.dart';

// ──────────────────────────────────────────────────────────── Fuentes ──

/// Una fuente de imágenes de alta resolución. Una fuente que solo implementa
/// esto es gratuita: el centro baja sus imágenes en cuanto se piden.
abstract class VhrSource {
  const VhrSource();

  /// Id estable (va en el catálogo guardado): «skyfi», «umbra»…
  String get id;

  /// Nombre para enseñar.
  String get name;

  /// Si se puede usar ahora (por ejemplo, si hay clave).
  Future<bool> ready() async => true;

  /// Las imágenes de archivo que cubren el sitio.
  Future<List<VhrCandidate>> search(ImintSite site);

  /// Baja la imagen, la recorta a [aoi] y la guarda en la carpeta privada. El
  /// centro pone el sitio en la ficha que devuelve.
  Future<VhrImage> fetch(VhrCandidate candidate, VhrAoi aoi);
}

/// Una fuente con pedidos que tardan y pueden costar dinero (SkyFi). El
/// centro solo pide con un VhrBuy y dentro del tope; luego sigue el pedido.
abstract class VhrOrderSource extends VhrSource {
  const VhrOrderSource();

  /// El precio exacto en USD sin pedir nada; null si la fuente no lo sabe.
  Future<double?> quote(VhrCandidate candidate, VhrAoi aoi);

  /// Hace el pedido (si es de pago, cobra).
  Future<VhrOrderTicket> order(VhrCandidate candidate, VhrAoi aoi);

  /// El estado de un pedido.
  Future<VhrOrderTicket> check(String orderId);

  /// Baja y recorta un pedido terminado.
  Future<VhrImage> collect(VhrOrderTicket ticket, VhrCandidate candidate, VhrAoi aoi);
}

/// Lo que dice una fuente de un pedido.
class VhrOrderTicket {
  const VhrOrderTicket({
    required this.orderId,
    this.status = 'pedido',
    this.costUsd,
    this.note,
    this.done = false,
    this.failed = false,
  });
  final String orderId;

  /// «pedido», «procesando» o «fallo».
  final String status;

  /// Lo que cobra la fuente, si lo dice.
  final double? costUsd;
  final String? note;

  /// Terminado: ya se puede bajar.
  final bool done;
  final bool failed;
}

/// Cambia el tope mensual de gasto (USD) o la compra automática.
class VhrSettings extends AppEvent {
  const VhrSettings({required super.source, required super.at, this.capMonthUsd, this.autoBuy});
  final double? capMonthUsd;
  final bool? autoBuy;
}

// ────────────────────────────────────────────────────────── Estado ──

class _Item {
  const _Item(this.source, this.candidate);
  final String source;
  final VhrCandidate candidate;

  Map<String, Object?> toJson() => {'src': source, 'c': candidate.toJson()};

  static _Item? fromJson(Object? j) {
    if (j is! Map) return null;
    final Object? s = j['src'];
    final c = VhrCandidate.fromJson(j['c']);
    if (s is! String || c == null) return null;
    return _Item(s, c);
  }
}

class _Catalog {
  const _Catalog({required this.at, required this.items, this.failed});
  final DateTime at;
  final List<_Item> items;
  final String? failed;

  Map<String, Object?> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'items': [for (final i in items) i.toJson()],
    'failed': ?failed,
  };

  static _Catalog? fromJson(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return _Catalog(
      at: at,
      items: [for (final i in (j['items'] as List? ?? const [])) ?_Item.fromJson(i)],
      failed: j['failed'] as String?,
    );
  }
}

class _Order {
  _Order({
    required this.siteId,
    required this.source,
    required this.candidate,
    required this.aoi,
    required this.status,
    required this.at,
    this.orderId,
    this.costUsd,
    this.note,
    this.paid = false,
    this.tries = 0,
    this.imageId,
  });
  final String siteId;
  final String source;
  final VhrCandidate candidate;
  final VhrAoi aoi;
  String status;
  DateTime at;
  String? orderId;
  double? costUsd;
  String? note;
  final bool paid;
  int tries;
  String? imageId;

  bool get open => status != VhrService.ready && status != VhrService.failed;

  Map<String, Object?> toJson() => {
    'site': siteId,
    'src': source,
    'c': candidate.toJson(),
    'aoi': aoi.toJson(),
    'status': status,
    'at': at.toUtc().toIso8601String(),
    'order': ?orderId,
    'cost': ?costUsd,
    'note': ?note,
    if (paid) 'paid': true,
    if (tries > 0) 'tries': tries,
    'image': ?imageId,
  };

  static _Order? fromJson(Object? j) {
    if (j is! Map) return null;
    final c = VhrCandidate.fromJson(j['c']);
    final aoi = VhrAoi.fromJson(j['aoi']);
    final at = DateTime.tryParse('${j['at']}');
    final Object? site = j['site'], src = j['src'], status = j['status'];
    if (c == null || aoi == null || at == null || site is! String || src is! String || status is! String) return null;
    return _Order(
      siteId: site,
      source: src,
      candidate: c,
      aoi: aoi,
      status: status,
      at: at,
      orderId: j['order'] as String?,
      costUsd: (j['cost'] as num?)?.toDouble(),
      note: j['note'] as String?,
      paid: j['paid'] == true,
      tries: (j['tries'] as num?)?.toInt() ?? 0,
      imageId: j['image'] as String?,
    );
  }
}

// ──────────────────────────────────────────────────────────── Centro ──

/// El centro de alta resolución. Se engancha al bus en `main.dart` con
/// [attach], como los recuadros y la segunda opinión.
class VhrService {
  VhrService({
    List<VhrSource> sources = const [],
    UserKeys? keys,
    Future<Directory?> Function()? dir,
    DateTime Function()? clock,
    Future<bool> Function()? canDetect,
    this.pollEvery = const Duration(minutes: 5),
    this.searchTimeout = const Duration(minutes: 2),
  }) : sources = List.unmodifiable(sources),
       keys = keys ?? UserKeys(),
       _dirFn = dir ?? defaultDir,
       _now = clock ?? DateTime.now,
       _canDetectFn = canDetect;

  /// Quién publica los eventos del centro.
  static const source = 'vhr_hub';

  /// El centro enganchado ahora (lo leen las pantallas).
  static VhrService? current;

  static const fileName = 'hub.json';

  /// No se vuelve a buscar el mismo sitio antes de esto.
  static const searchEvery = Duration(hours: 12);

  /// Candidatas guardadas por sitio.
  static const maxPerSite = 60;

  /// Vueltas sin poder bajar un pedido terminado antes de darlo por perdido.
  static const maxTries = 48;

  /// Estados de pedido del contrato.
  static const ordered = 'pedido';
  static const processing = 'procesando';
  static const downloading = 'descargando';
  static const ready = 'listo';
  static const failed = 'fallo';

  static const notAllowed =
      'La alta resolución solo se usa en sitios del lado ruso o bielorruso; este sitio se vigila a 10 m.';
  static const notInCatalog =
      'Esa imagen no está en el catálogo de este sitio: busca otra vez (solo sitios del lado ruso o bielorruso).';
  static const noSources = 'No hay ninguna fuente de alta resolución disponible ahora.';

  final List<VhrSource> sources;
  final UserKeys keys;
  final Future<Directory?> Function() _dirFn;
  final DateTime Function() _now;
  final Future<bool> Function()? _canDetectFn;

  /// Cada cuánto se miran los pedidos abiertos (null: solo a mano).
  final Duration? pollEvery;
  final Duration searchTimeout;

  /// Solo sitios del lado ruso o bielorruso (regla del contrato).
  static bool allowed(ImintSite s) => s.side == ImintSide.russia || s.side == ImintSide.belarus;

  /// La carpeta privada de la alta resolución (null sin disco, en pruebas).
  static Future<Directory?> defaultDir() async {
    try {
      final d = Directory('${(await getApplicationSupportDirectory()).path}/vhr');
      await d.create(recursive: true);
      return d;
    } catch (_) {
      return null;
    }
  }

  // ────────────────────────────────────────────────────── Estado ──

  Directory? _dir;
  double _cap = 0;
  bool _auto = false;
  final _catalog = <String, _Catalog>{};
  final _searched = <String, DateTime>{};
  final _orders = <String, _Order>{};
  final _images = <String, VhrImage>{};
  final _analyses = <String, VhrAnalysis>{};
  final _spend = <String, double>{};
  String? _note;

  late final Future<void> _loaded = _load();
  Future<void> _saving = Future<void>.value();
  Future<void> _buying = Future<void>.value();
  final _searching = <String, Future<VhrCatalog>>{};
  bool _polling = false;
  Timer? _timer;
  EventBus? _bus;
  final _subs = <StreamSubscription<Object?>>[];

  double get capMonthUsd => _cap;
  bool get autoBuy => _auto;

  static String _month(DateTime t) {
    final u = t.toUtc();
    return '${u.year}-${u.month.toString().padLeft(2, '0')}';
  }

  double get spentMonthUsd => _spend[_month(_now())] ?? 0;

  VhrSource? _source(String id) => sources.where((s) => s.id == id).firstOrNull;

  /// Gratis: datos abiertos o de una fuente sin pedidos.
  bool _free(_Item it) => it.candidate.openData || (_source(it.source) is! VhrOrderSource && _source(it.source) != null);

  // ───────────────────────────────────────────────────────── Bus ──

  /// Escucha los eventos de la alta resolución y publica el tablero.
  void attach(EventBus bus) {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _subs.clear();
    _bus = bus;
    current = this;
    _subs
      ..add(bus.on<VhrCue>().listen((e) => unawaited(cue(e))))
      ..add(bus.on<VhrBuy>().listen((e) => unawaited(buy(e))))
      ..add(bus.on<VhrReady>().where((e) => e.source != source).listen((e) => unawaited(register(e.image))))
      ..add(bus.on<VhrDetectResult>().listen((e) => unawaited(detected(e))))
      ..add(bus.on<VhrReviewed>().listen((e) => unawaited(reviewed(e.analysis))))
      ..add(bus.on<VhrSettings>().listen((e) => unawaited(settings(capMonthUsd: e.capMonthUsd, autoBuy: e.autoBuy))));
    unawaited(
      _loaded.then((_) async {
        await _emit();
        _schedulePoll();
      }),
    );
  }

  Future<void> detach() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _timer?.cancel();
    _timer = null;
    _bus = null;
    if (identical(current, this)) current = null;
  }

  // ─────────────────────────────────────────────────── Catálogo ──

  /// Busca alta resolución de un sitio (solo del lado ruso o bielorruso) en
  /// todas las fuentes y publica el catálogo. Nunca lanza.
  Future<VhrCatalog> cue(VhrCue e) async {
    await _loaded;
    final site = e.site;
    if (!allowed(site)) {
      final c = VhrCatalog(source: source, at: _now(), siteId: site.id, candidates: const [], failed: notAllowed);
      _bus?.publish(c);
      return c;
    }
    final now = _now();
    final last = _searched[site.id];
    final cached = _catalog[site.id];
    if (last != null && cached != null && now.difference(last) < searchEvery) {
      final c = _catalogEvent(site.id, cached);
      _bus?.publish(c);
      return c;
    }
    final running = _searching[site.id];
    if (running != null) return running;
    final f = _search(site, now);
    _searching[site.id] = f;
    try {
      return await f;
    } finally {
      _searching.remove(site.id);
    }
  }

  Future<({List<VhrCandidate> found, String? error, bool skipped})> _searchOne(VhrSource s, ImintSite site) async {
    try {
      if (!await s.ready()) return (found: const <VhrCandidate>[], error: null, skipped: true);
      final found = await s.search(site).timeout(searchTimeout);
      return (found: found, error: null, skipped: false);
    } catch (err) {
      return (found: const <VhrCandidate>[], error: '${s.name}: ${_short(err)}', skipped: false);
    }
  }

  Future<VhrCatalog> _search(ImintSite site, DateTime now) async {
    final results = await Future.wait([for (final s in sources) _searchOne(s, site)]);
    final items = <_Item>[];
    final errors = <String>[];
    var answered = 0;
    for (var i = 0; i < sources.length; i++) {
      final r = results[i];
      if (r.skipped) continue;
      final err = r.error;
      if (err != null) {
        errors.add(err);
        continue;
      }
      answered++;
      for (final c in r.found) {
        items.add(_Item(sources[i].id, c));
      }
    }
    final old = _catalog[site.id];
    if (answered > 0) {
      _searched[site.id] = now;
      _catalog[site.id] = _Catalog(
        at: now,
        items: _rank(items).take(maxPerSite).toList(),
        failed: errors.isEmpty ? null : errors.join(' · '),
      );
      final n = _catalog[site.id]!.items.length;
      final free = _catalog[site.id]!.items.where(_free).length;
      _note = n == 0
          ? 'Sin imágenes de alta resolución de ${site.name} en las fuentes.'
          : '${site.name}: $n ${n == 1 ? 'imagen' : 'imágenes'} en el catálogo, $free gratis.';
    } else {
      final why = errors.isEmpty ? noSources : errors.join(' · ');
      _catalog[site.id] = _Catalog(at: now, items: old?.items ?? const [], failed: why);
      _note = 'No se pudo buscar en ${site.name}: $why';
    }
    await _changed();
    final c = _catalogEvent(site.id, _catalog[site.id]!);
    _bus?.publish(c);
    return c;
  }

  VhrCatalog _catalogEvent(String siteId, _Catalog c) => VhrCatalog(
    source: source,
    at: _now(),
    siteId: siteId,
    candidates: [for (final i in c.items) i.candidate],
    failed: c.items.isEmpty ? c.failed : null,
  );

  /// Gratis primero; luego la más reciente; luego la de más detalle; a
  /// igualdad, la fuente sin pedidos y el orden de la lista. Quita las
  /// repetidas (mismo proveedor y mismo minuto de captura).
  List<_Item> _rank(List<_Item> items) {
    final order = {for (var i = 0; i < sources.length; i++) sources[i].id: i};
    final list = [...items]
      ..sort((a, b) {
        final fa = _free(a), fb = _free(b);
        if (fa != fb) return fa ? -1 : 1;
        final t = b.candidate.capturedAt.compareTo(a.candidate.capturedAt);
        if (t != 0) return t;
        final g = a.candidate.gsdM.compareTo(b.candidate.gsdM);
        if (g != 0) return g;
        final da = _source(a.source) is VhrOrderSource ? 1 : 0, db = _source(b.source) is VhrOrderSource ? 1 : 0;
        if (da != db) return da - db;
        final o = (order[a.source] ?? 999).compareTo(order[b.source] ?? 999);
        if (o != 0) return o;
        return a.candidate.id.compareTo(b.candidate.id);
      });
    final seen = <String>{};
    return [
      for (final it in list)
        if (seen.add(
          '${it.candidate.provider.toLowerCase()}|${it.candidate.capturedAt.toUtc().millisecondsSinceEpoch ~/ 60000}',
        ))
          it,
    ];
  }

  // ───────────────────────────────────────────────────── Compras ──

  /// Baja o compra una imagen del catálogo. Los VhrBuy van de uno en uno
  /// para que el tope no se pueda saltar con dos a la vez. Nunca lanza.
  Future<void> buy(VhrBuy e) {
    final run = _buying.then((_) => _buy(e));
    _buying = run.catchError((Object _) {});
    return run;
  }

  Future<void> _buy(VhrBuy e) async {
    await _loaded;
    final item = _catalog[e.siteId]?.items.where((i) => i.candidate.id == e.candidate.id).firstOrNull;
    if (item == null) return _refuse(e.siteId, e.candidate, notInCatalog, keep: false);
    final src = _source(item.source);
    // La candidata del catálogo del centro (precio y licencia), no la del evento.
    final c = item.candidate;
    if (src == null) return _refuse(e.siteId, c, 'La fuente «${item.source}» ya no está disponible.');
    final prev = _orders[c.id];
    if (prev != null && (prev.open || prev.status == ready)) {
      _note = prev.status == ready ? 'Esa imagen ya está en el móvil.' : 'Esa imagen ya está pedida.';
      await _changed();
      return;
    }

    if (src is! VhrOrderSource) {
      if (!await src.ready()) return _refuse(e.siteId, c, '${src.name} no está disponible ahora.');
      final o = _Order(siteId: e.siteId, source: src.id, candidate: c, aoi: e.aoi, status: downloading, at: _now());
      _orders[c.id] = o;
      _update(o);
      await _changed();
      try {
        await _finish(o, await src.fetch(c, e.aoi));
      } catch (err) {
        o
          ..status = failed
          ..note = 'No se pudo bajar de ${src.name}: ${_short(err)}';
        _note = o.note;
        _update(o);
        await _changed();
      }
      return;
    }

    if (!await src.ready()) return _refuse(e.siteId, c, '${src.name}: falta la clave (Fuentes y claves).');
    final paid = !c.openData;
    double? price;
    try {
      price = await src.quote(c, e.aoi);
    } catch (err) {
      return _refuse(e.siteId, c, 'No se pudo comprobar el precio en ${src.name}: ${_short(err)}');
    }
    price ??= c.priceFor(e.aoi.areaKm2);
    if (paid) {
      if (price == null) return _refuse(e.siteId, c, 'Sin precio: no se compra.');
      if (_cap <= 0) {
        return _refuse(
          e.siteId,
          c,
          'El tope mensual es 0 USD: no se compra nada. Si de verdad quieres comprar, súbelo en los ajustes.',
        );
      }
      final spent = spentMonthUsd;
      if (spent + price > _cap + 1e-9) {
        return _refuse(
          e.siteId,
          c,
          'Cuesta ${money(price)} y pasa del tope mensual (${money(spent)} gastados de ${money(_cap)}): no se compra.',
        );
      }
    } else if (price != null && price > 0.005) {
      return _refuse(e.siteId, c, '${src.name} pide ${money(price)} por una imagen abierta: no se pide.');
    }

    final VhrOrderTicket t;
    try {
      t = await src.order(c, e.aoi);
    } catch (err) {
      return _refuse(e.siteId, c, 'El pedido a ${src.name} falló: ${_short(err)}');
    }
    final cost = paid ? (t.costUsd ?? price ?? 0.0) : 0.0;
    if (paid) _spend[_month(_now())] = spentMonthUsd + cost;
    final o = _Order(
      siteId: e.siteId,
      source: src.id,
      candidate: c,
      aoi: e.aoi,
      status: t.failed ? failed : ordered,
      at: _now(),
      orderId: t.orderId,
      costUsd: cost,
      note: t.failed ? (t.note ?? 'El pedido falló en ${src.name}.') : null,
      paid: paid,
    );
    _orders[c.id] = o;
    _note = paid ? 'Pedida a ${src.name} por ${money(cost)}.' : 'Pedida a ${src.name} (datos abiertos, gratis).';
    _update(o);
    await _changed();
    _schedulePoll();
  }

  /// Un pedido que no se hace: se dice por qué (y, si [keep], queda en el
  /// tablero).
  Future<void> _refuse(String siteId, VhrCandidate c, String why, {bool keep = true}) async {
    _note = why;
    final o = _Order(
      siteId: siteId,
      source: '',
      candidate: c,
      aoi: const VhrAoi(south: 0, west: 0, north: 0, east: 0),
      status: failed,
      at: _now(),
      note: why,
    );
    if (keep) _orders[c.id] = o;
    _update(o);
    await _changed();
  }

  /// Mira los pedidos abiertos y baja los terminados. Nunca lanza.
  Future<void> pollOrders() async {
    await _loaded;
    if (_polling) return;
    _polling = true;
    try {
      for (final o in _orders.values.where((o) => o.open && o.orderId != null).toList()) {
        final src = _source(o.source);
        final id = o.orderId;
        if (src is! VhrOrderSource || id == null) continue;
        if (!await src.ready()) continue;
        await _pollOne(src, o, id);
      }
    } finally {
      _polling = false;
      _schedulePoll();
    }
  }

  Future<void> _pollOne(VhrOrderSource src, _Order o, String id) async {
    final VhrOrderTicket t;
    try {
      t = await src.check(id);
    } catch (err) {
      o
        ..tries += 1
        ..note = 'No se pudo mirar el pedido: ${_short(err)}';
      if (o.tries >= maxTries) o.status = failed;
      _update(o);
      await _changed();
      return;
    }
    if (t.failed) {
      o
        ..status = failed
        ..note = t.note ?? 'El pedido falló en ${src.name}.';
      _note = o.note;
      _update(o);
      await _changed();
      return;
    }
    if (!t.done) {
      if (o.status != t.status || o.note != t.note) {
        o
          ..status = (t.status == failed ? processing : t.status)
          ..note = t.note;
        _update(o);
        await _changed();
      }
      return;
    }
    o.status = downloading;
    _update(o);
    await _changed();
    try {
      await _finish(o, await src.collect(t, o.candidate, o.aoi));
    } catch (err) {
      o
        ..tries += 1
        ..status = o.tries >= maxTries ? failed : processing
        ..note = 'No se pudo bajar todavía: ${_short(err)}';
      _update(o);
      await _changed();
    }
  }

  void _schedulePoll() {
    final every = pollEvery;
    final open = _orders.values.any((o) => o.open && o.orderId != null);
    if (every == null || _bus == null || !open) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(every, (_) => unawaited(pollOrders()));
  }

  /// La imagen bajada: con su sitio y su coste, registrada y anunciada.
  Future<void> _finish(_Order o, VhrImage got) async {
    final image = stamp(got, siteId: o.siteId, costUsd: o.costUsd ?? 0.0);
    o
      ..status = ready
      ..note = null
      ..imageId = image.id;
    _note = 'Imagen de ${image.provider} del ${_day(image.capturedAt)} lista en el móvil.';
    _update(o);
    await register(image);
    _bus?.publish(VhrReady(source: source, at: _now(), image: image));
  }

  /// La misma ficha con el sitio y el coste puestos.
  static VhrImage stamp(VhrImage i, {required String siteId, double? costUsd}) => VhrImage(
    id: i.id,
    siteId: siteId,
    candidateId: i.candidateId,
    provider: i.provider,
    capturedAt: i.capturedAt,
    gsdM: i.gsdM,
    path: i.path,
    width: i.width,
    height: i.height,
    aoi: i.aoi,
    credit: i.credit,
    sensor: i.sensor,
    license: i.license,
    costUsd: costUsd ?? i.costUsd,
    openData: i.openData,
    sar: i.sar,
  );

  // ──────────────────────────────────────────── Imágenes y análisis ──

  /// Registra una imagen lista en el móvil (de una compra, de datos abiertos
  /// o de Wayback) y, si aún no tiene análisis, pide los recuadros. Sin clave
  /// de nube lo dice con un VhrDetectResult fallido.
  Future<void> register(VhrImage image) async {
    await _loaded;
    _images[image.id] = image;
    await _changed();
    if (_analyses.containsKey(image.id)) return;
    if (await _canDetect()) {
      _bus?.publish(VhrDetectRequest(source: source, at: _now(), image: image));
    } else {
      _bus?.publish(VhrDetectResult(source: source, at: _now(), imageId: image.id, failed: VhrDetectService.noKey));
    }
  }

  Future<bool> _canDetect() async {
    try {
      final f = _canDetectFn;
      if (f != null) return await f();
      return await CloudVisionService(keys: keys).configured() != null;
    } catch (_) {
      return false;
    }
  }

  /// Guarda los recuadros propuestos (sin pisar una revisión del analista).
  Future<void> detected(VhrDetectResult e) async {
    final a = e.analysis;
    if (a == null) {
      if (e.source != source && e.failed != null) {
        await _loaded;
        _note = 'Recuadros: ${e.failed}';
        await _changed();
      }
      return;
    }
    await _loaded;
    final old = _analyses[a.imageId];
    if (old != null && old.reviewed) return;
    _analyses[a.imageId] = a;
    await _changed();
  }

  /// Guarda la revisión del analista.
  Future<void> reviewed(VhrAnalysis a) async {
    await _loaded;
    _analyses[a.imageId] = a;
    await _changed();
  }

  /// Lectura para las pantallas: si una candidata del catálogo de un sitio es
  /// gratuita (datos abiertos o de una fuente sin pedidos); null si no está.
  bool? isFree(String siteId, String candidateId) {
    final item = _catalog[siteId]?.items.where((i) => i.candidate.id == candidateId).firstOrNull;
    return item == null ? null : _free(item);
  }

  /// El análisis guardado de una imagen.
  Future<VhrAnalysis?> analysisFor(String imageId) async {
    await _loaded;
    return _analyses[imageId];
  }

  // ───────────────────────────────────────────────────── Ajustes ──

  /// Cambia el tope mensual (USD, 0 = no se compra nada) o la compra
  /// automática (con tope 0 se queda apagada).
  Future<void> settings({double? capMonthUsd, bool? autoBuy}) async {
    await _loaded;
    if (capMonthUsd != null && capMonthUsd.isFinite) _cap = capMonthUsd < 0 ? 0 : capMonthUsd;
    if (autoBuy != null) _auto = autoBuy;
    if (_cap <= 0) _auto = false;
    _note = _cap <= 0 ? 'Tope mensual a 0 USD: no se compra nada.' : 'Tope mensual de ${money(_cap)}.';
    await _changed();
  }

  // ───────────────────────────────────────────────────── Tablero ──

  Future<bool> _hasKey() async {
    for (final s in sources) {
      if (s is! VhrOrderSource) continue;
      try {
        if (await s.ready()) return true;
      } catch (_) {
        // Sin clave legible: como si no la hubiera.
      }
    }
    return false;
  }

  /// El tablero de ahora.
  Future<VhrBoard> board() async {
    await _loaded;
    final hasKey = await _hasKey();
    final images = _images.values.toList()..sort((a, b) => b.capturedAt.compareTo(a.capturedAt));
    return VhrBoard(
      source: source,
      at: _now(),
      catalog: {
        for (final MapEntry(:key, :value) in _catalog.entries) key: [for (final i in value.items) i.candidate],
      },
      orders: {for (final MapEntry(:key, :value) in _orders.entries) key: _updateOf(value)},
      images: images,
      analyses: Map.of(_analyses),
      spentMonthUsd: spentMonthUsd,
      capMonthUsd: _cap,
      autoBuy: _auto,
      hasKey: hasKey,
      note: [?_note, _policy(hasKey)].join(' '),
    );
  }

  String _policy(bool hasKey) {
    const free = 'Primero lo gratuito: Esri Wayback y datos abiertos.';
    if (!hasKey) return '$free La compra en SkyFi está apagada: no hay clave (es opcional y de pago).';
    if (_cap <= 0) return '$free SkyFi solo para ver su catálogo: con el tope mensual a 0 USD no se compra nada.';
    final auto = _auto
        ? 'Compra automática encendida, pero nada se paga sin una orden de compra.'
        : 'Compra automática apagada: cada compra se confirma en pantalla.';
    return '$free SkyFi: tope de ${money(_cap)} al mes, ${money(spentMonthUsd)} gastados. $auto';
  }

  Future<void> _emit() async {
    final bus = _bus;
    if (bus == null) return;
    bus.publish(await board());
  }

  VhrOrderUpdate _updateOf(_Order o) => VhrOrderUpdate(
    source: source,
    at: o.at,
    siteId: o.siteId,
    candidateId: o.candidate.id,
    status: o.status,
    orderId: o.orderId,
    costUsd: o.costUsd,
    note: o.note,
  );

  void _update(_Order o) {
    o.at = _now();
    _bus?.publish(_updateOf(o));
  }

  /// Guarda y publica el tablero.
  Future<void> _changed() async {
    await _save();
    await _emit();
  }

  // ───────────────────────────────────────────────────── Archivo ──

  Map<String, Object?> _toJson() => {
    'v': 1,
    'cap': _cap,
    'auto': _auto,
    'catalog': {for (final MapEntry(:key, :value) in _catalog.entries) key: value.toJson()},
    'searched': {for (final MapEntry(:key, :value) in _searched.entries) key: value.toUtc().toIso8601String()},
    'orders': {for (final MapEntry(:key, :value) in _orders.entries) key: value.toJson()},
    'images': [for (final i in _images.values) i.toJson()],
    'analyses': {for (final MapEntry(:key, :value) in _analyses.entries) key: value.toJson()},
    'spend': _spend,
  };

  Future<void> _load() async {
    Directory? d;
    try {
      d = await _dirFn();
    } catch (_) {
      d = null;
    }
    _dir = d;
    if (d == null) return;
    try {
      final f = File('${d.path}/$fileName');
      if (!await f.exists()) return;
      final Object? j = jsonDecode(await f.readAsString());
      if (j is! Map) return;
      _cap = (j['cap'] as num?)?.toDouble() ?? 0;
      _auto = j['auto'] == true && _cap > 0;
      final Object? cat = j['catalog'], searched = j['searched'], orders = j['orders'];
      final Object? images = j['images'], analyses = j['analyses'], spend = j['spend'];
      if (cat is Map) {
        for (final MapEntry(:key, :value) in cat.entries) {
          if (_Catalog.fromJson(value) case final c?) _catalog['$key'] = c;
        }
      }
      if (searched is Map) {
        for (final MapEntry(:key, :value) in searched.entries) {
          if (DateTime.tryParse('$value') case final t?) _searched['$key'] = t;
        }
      }
      if (orders is Map) {
        for (final MapEntry(:key, :value) in orders.entries) {
          final o = _Order.fromJson(value);
          if (o == null) continue;
          // Una descarga directa cortada al cerrar la app no sigue sola.
          if (o.open && o.orderId == null) {
            o
              ..status = failed
              ..note = 'Se cortó la descarga: vuelve a pedirla.';
          }
          _orders['$key'] = o;
        }
      }
      if (images is List) {
        for (final i in images) {
          if (VhrImage.fromJson(i) case final im?) _images[im.id] = im;
        }
      }
      if (analyses is Map) {
        for (final MapEntry(:key, :value) in analyses.entries) {
          if (VhrAnalysis.fromJson(value) case final a?) _analyses['$key'] = a;
        }
      }
      if (spend is Map) {
        for (final MapEntry(:key, :value) in spend.entries) {
          if (value is num) _spend['$key'] = value.toDouble();
        }
      }
    } catch (_) {
      // Archivo roto: se empieza de cero y se reescribe en el próximo cambio.
    }
  }

  /// Escribe el JSON (de uno en uno; un fallo de disco no para el centro).
  Future<void> _save() {
    final next = _saving.then((_) async {
      final d = _dir;
      if (d == null) return;
      final f = File('${d.path}/$fileName');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(_toJson()), flush: true);
      await tmp.rename(f.path);
    }).catchError((Object _) {});
    _saving = next;
    return next;
  }

  // ────────────────────────────────────────────────────── Textos ──

  /// «12,50 USD».
  static String money(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} USD';

  static const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sept', 'oct', 'nov', 'dic'];

  static String _day(DateTime t) {
    final u = t.toUtc();
    return '${u.day} ${_months[u.month - 1]} ${u.year}';
  }

  static String _short(Object e) {
    final s = '$e'.trim();
    return s.length > 200 ? '${s.substring(0, 200)}…' : s;
  }
}
