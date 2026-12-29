import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/atlas.dart';
import '../core/blackboard.dart';
import '../core/brain.dart';
import '../core/depot.dart';
import '../core/event_bus.dart';
import '../core/events.dart';
import '../core/geo.dart';
import '../core/saber/videos.dart';
import 'library/downloads.dart';
import 'library/library.dart';
import 'library/saber.dart';
import 'map/map_packs.dart';
import 'map/map_tiles.dart';
import 'screens/library_screen.dart' show loadBookCatalog;

/// En qué está cada parte de lo que hace falta para quedarse sin internet.
enum KitStep { ready, going, waiting, todo, unable }

class KitPart {
  const KitPart({required this.id, required this.title, required this.about, required this.step, this.bytes = 0, this.value, this.note});
  final String id;
  final String title;
  final String about;
  final KitStep step;

  /// Lo que falta por bajar.
  final int bytes;

  /// De 0 a 1.
  final double? value;
  final String? note;

  /// Parada solo por no gastar datos: se puede decir que siga.
  bool get wantsWifi => step == KitStep.waiting && (note?.contains('wifi') ?? false);
}

extension VideoItem on SkillVideo {
  OfflineItem get item =>
      OfflineItem(name: '$id.${url.path.split('.').last}', title: 'Vídeo: $title', url: url, sha256: sha256, bytes: bytes);
}

/// «Deja el móvil listo»: lo imprescindible para funcionar sin internet, con
/// un solo botón. La inteligencia, los libros de salud y supervivencia, los
/// vídeos que salvan y el mapa de alrededor.
class OfflineKit extends ChangeNotifier {
  OfflineKit({
    required this.board,
    required this.bus,
    required this.library,
    OfflineShelf? shelf,
    MapPacks? packs,
    Future<List<CatalogBook>>? catalog,
    Future<List<SkillVideo>>? videos,
    Future<AerialBook>? aerial,
    this.now = DateTime.now,
  }) : shelf = shelf ?? OfflineShelf.shared,
       packs = packs ?? MapPacks.shared {
    unawaited(_load(catalog ?? loadBookCatalog(), videos ?? SaberAssets.videos(), aerial ?? AerialAsset.load()));
    _all = Listenable.merge([board, library, this.shelf, this.packs])..addListener(notifyListeners);
  }

  final Blackboard board;
  final EventBus bus;
  final BookLibrary library;
  final OfflineShelf shelf;
  final MapPacks packs;
  final DateTime Function() now;
  late final Listenable _all;

  /// Supervivencia, medicina y las fotos para reconocer plantas, en español.
  static const bookIds = ['centinela_supervivencia', 'wikipedia_es_medicine', 'centinela_plantas_fotos'];

  /// Los que enseñan algo que no se aprende leyendo cuando ya pasa: cortar una
  /// hemorragia, la hipotermia, el fuego, el agua, que te encuentren.
  static const videoIds = [
    'torniquete-sof',
    'faa-survival-4',
    'ntis-ava11657vnb1',
    'faa-survival-3',
    'bidon-lluvia',
    'espejo-senales',
    'faa-survival-6',
    'ntis-ava21190vnb1',
    'ak-fnh-01285-1',
  ];

  /// Lado del mapa que se guarda alrededor, en km.
  static const mapKm = 6.0;

  List<CatalogBook> _books = const [];
  List<SkillVideo> _videos = const [];
  AerialBook? _aerial;
  (GeoPoint, MapPlan)? _plan;
  bool _gone = false;

  Future<void> _load(Future<List<CatalogBook>> c, Future<List<SkillVideo>> v, Future<AerialBook> a) async {
    try {
      final (books, videos, aerial) = await (c, v, a).wait;
      _books = [for (final id in bookIds) ...books.where((b) => b.id == id)];
      _videos = [for (final id in videoIds) ...videos.where((x) => x.id == id)];
      _aerial = aerial;
    } on Object {
      // Sin catálogo no hay nada que ofrecer; lo demás sigue.
    }
    await Future.wait([library.load(), shelf.load(), packs.load()]);
    if (!_gone) notifyListeners();
  }

  bool get loaded => _aerial != null;

  /// Alrededor de casa, si está marcada; si no, de donde esté el móvil.
  GeoPoint? get center =>
      board.latest<WaypointsChanged>()?.waypoints.where((w) => w.kind == WaypointKind.home).firstOrNull?.point ??
      board.latest<LocationFix>()?.point;

  List<KitPart> get parts => [_brain(), _library(), _shelf(), _map()];

  int get ready => parts.where((p) => p.step == KitStep.ready).length;

  /// Lo que este móvil puede tener.
  int get total => parts.where((p) => p.step != KitStep.unable).length;
  bool get done => ready >= total;
  bool get going => parts.any((p) => p.step == KitStep.going || p.step == KitStep.waiting);
  int get missing => parts.where((p) => p.step == KitStep.todo).fold(0, (s, p) => s + p.bytes);

  KitPart _brain() {
    final s = board.latest<BrainState>();
    final step = switch (s?.phase) {
      BrainPhase.ready || BrainPhase.working => KitStep.ready,
      BrainPhase.paused => s!.progress >= 100 ? KitStep.ready : KitStep.waiting,
      BrainPhase.downloading || BrainPhase.preparing => KitStep.going,
      BrainPhase.unsupported => KitStep.unable,
      BrainPhase.failed => KitStep.waiting,
      BrainPhase.off || null => KitStep.todo,
    };
    return KitPart(
      id: 'ia',
      title: 'La inteligencia',
      about: 'Contesta, mira fotos y resume, dentro del móvil.',
      step: step,
      bytes: s?.downloadBytes ?? 0,
      value: step == KitStep.going || step == KitStep.waiting ? (s!.progress / 100) : null,
      note: step == KitStep.going || step == KitStep.waiting || step == KitStep.unable ? s!.line : null,
    );
  }

  /// Junta varias descargas en una sola parte.
  static KitPart _sum(String id, String title, String about, List<({bool have, int bytes, DepotJob? job})> all) {
    final left = [for (final x in all) if (!x.have) x];
    final jobs = [for (final x in left) ?x.job];
    final total = all.fold(0, (s, x) => s + x.bytes);
    final got = all.fold(0, (s, x) => s + (x.have ? x.bytes : (x.job?.received ?? 0)));
    final running = jobs.where((j) => j.running);
    final waits = running.where((j) => j.state == JobState.waiting);
    return KitPart(
      id: id,
      title: title,
      about: about,
      step: left.isEmpty && all.isNotEmpty
          ? KitStep.ready
          : running.isEmpty
          ? KitStep.todo
          : waits.length == running.length
          ? KitStep.waiting
          : KitStep.going,
      bytes: total - got < 0 ? 0 : total - got,
      value: total == 0 || running.isEmpty ? null : (got / total).clamp(0, 1).toDouble(),
      note: running.isNotEmpty
          ? (waits.length == running.length ? waits.first.note : null)
          : jobs.map((j) => j.error).nonNulls.firstOrNull,
    );
  }

  KitPart _library() => _sum('libros', 'Salud y supervivencia', '${_books.length} libros en español, enteros.', [
    for (final b in _books)
      (have: library.installed(b.id) != null, bytes: b.mb << 20, job: library.download(b.id)?.job),
  ]);

  KitPart _shelf() => _sum('videos', 'Vídeos que salvan', 'Torniquete, hipotermia, fuego, agua y que te encuentren.', [
    for (final v in _videos)
      (have: shelf.file(v.item.name) != null, bytes: v.bytes, job: shelf.progress(v.item.name)),
  ]);

  KitPart _map() {
    final c = center;
    final near = [
      for (final p in packs.packs)
        if (c == null || (p.box.south <= c.lat && p.box.north >= c.lat && p.box.west <= c.lon && p.box.east >= c.lon)) p,
    ];
    final whole = near.where((p) => p.complete).firstOrNull;
    final half = near.where((p) => !p.complete).firstOrNull;
    const about = 'Foto aérea y calles de 6 km alrededor.';
    if (whole != null) {
      return KitPart(id: 'mapa', title: 'El mapa de tu zona', about: '«${whole.name}», guardado.', step: KitStep.ready);
    }
    if (half != null) {
      final on = packs.job?.packId == half.id;
      return KitPart(
        id: 'mapa',
        title: 'El mapa de tu zona',
        about: about,
        step: on ? KitStep.going : (half.held ? KitStep.todo : KitStep.waiting),
        value: on ? packs.job!.value : half.done / half.total,
        note: on ? null : (half.held ? 'Lo paraste a medias.' : packs.waits ?? 'Faltan trozos: se piden solos en un rato.'),
      );
    }
    if (c == null) {
      return const KitPart(
        id: 'mapa',
        title: 'El mapa de tu zona',
        about: about,
        step: KitStep.todo,
        note: 'Aún no sé dónde estás: activa la ubicación o marca tu casa en el mapa.',
      );
    }
    return KitPart(id: 'mapa', title: 'El mapa de tu zona', about: about, step: KitStep.todo, bytes: _planAt(c)?.bytes ?? 0);
  }

  MapPlan? _planAt(GeoPoint c) {
    final a = _aerial;
    if (a == null) return null;
    if (_plan case (final p, final plan) when Geo.distanceM(p, c) < 300) return plan;
    final plan = MapPlan(a, GeoBox.around(c, mapKm * 1000), MapDetail.high, streets: Streets.source('https://tiles.openfreemap.org/{z}/{x}/{y}'));
    _plan = (c, plan);
    return plan;
  }

  /// Pone en marcha todo lo que falte. Con [anyNetwork], también con datos.
  Future<void> prepare({bool anyNetwork = false, String? only}) async {
    bool wants(String id) => only == null || only == id;
    final brain = _brain();
    if (wants('ia') && brain.step != KitStep.ready && brain.step != KitStep.unable) {
      bus.publish(BrainActivate(source: 'ui', at: now(), onMobileData: anyNetwork));
    }
    if (wants('libros')) {
      for (final b in _books) {
        if (library.installed(b.id) == null) unawaited(library.fetch(b, anyNetwork: anyNetwork));
      }
    }
    if (wants('videos')) {
      for (final v in _videos) {
        if (shelf.file(v.item.name) == null) unawaited(shelf.fetch(v.item, anyNetwork: anyNetwork));
      }
    }
    final map = _map();
    final c = center;
    if (wants('mapa') && c != null && packs.job == null && map.step != KitStep.ready) {
      try {
        final half = packs.packs.where((p) => !p.complete && p.box.south <= c.lat && p.box.north >= c.lat).firstOrNull;
        if (half != null) {
          unawaited(packs.download(await planOf(half), name: half.name, resume: half));
        } else {
          if (StreetTiles.source.template.isEmpty) await StreetTiles.resolve(MapCache.shared);
          final s = StreetTiles.source;
          if (s.template.isEmpty || _aerial == null) return;
          final plan = MapPlan(_aerial!, GeoBox.around(c, mapKm * 1000), MapDetail.high, streets: s);
          unawaited(packs.download(plan, name: 'Mi zona'));
        }
      } on Object {
        // Sin red: lo demás ya está en la cola; el mapa se pide otra vez.
      }
    }
  }

  @override
  void dispose() {
    _gone = true;
    _all.removeListener(notifyListeners);
    super.dispose();
  }
}
