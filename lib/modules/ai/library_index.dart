import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../../core/search.dart';
import 'scheduler.dart';
import 'vector_cache.dart';

typedef Embedder = Future<List<List<double>>> Function(List<String> texts, {required bool query});

/// La biblioteca por significado: qué documentos hay (de Saber, del vigía,
/// de la historia), sus vectores y el trabajo de fondo que los calcula.
///
/// Nadie tiene que abrir el buscador para que se prepare: en cuanto hay
/// modelo y documentos nuevos, los vectoriza por detrás, en tandas pequeñas
/// y con la prioridad más baja; si llega una pregunta, pasa delante.
class LibraryIndex {
  LibraryIndex({
    required this.scheduler,
    required this.cache,
    required this.onState,
    this.batch = 8,
    this.saveEvery = 64,
  });

  final AiScheduler scheduler;
  final VectorCache cache;
  final void Function(LibraryProgress p) onState;

  /// Fichas por tanda: pocas, para que una pregunta no espere más que una tanda.
  final int batch;
  final int saveEvery;

  /// Documentos por origen (saber, mundo, tension, historia).
  final _corpus = <String, List<SearchDoc>>{};

  final store = VectorStore();
  String? _modelId;
  Embedder? _embed;
  bool _loaded = false;
  bool _building = false;
  String? _paused;
  int? _msPerDoc;

  /// Preguntas recientes y su vector (se repiten al escribir y borrar).
  final _queries = LinkedHashMap<String, Float32List>();
  static const _maxQueries = 64;

  String? get modelId => _modelId;

  List<SearchDoc> get docs => [for (final l in _corpus.values) ...l];

  /// Claves de todos los documentos (sin repetir).
  Set<String> get _keys => {for (final d in docs) d.key};

  LibraryProgress get progress {
    final keys = _keys;
    return LibraryProgress(
      modelId: _modelId,
      indexed: keys.where(store.has).length,
      total: keys.length,
      building: _building,
      paused: _paused,
      msPerDoc: _msPerDoc,
    );
  }

  /// Cambia el modelo (o lo quita con null). Los vectores son de un modelo:
  /// con otro se empiezan de cero (los guardados de cada uno se conservan).
  Future<void> useModel(String? modelId, Embedder? embed) async {
    if (modelId == _modelId) return;
    _modelId = modelId;
    _embed = embed;
    _loaded = false;
    _queries.clear();
    store.removeWhere((_) => true);
    if (modelId != null) {
      for (final e in (await cache.load(modelId)).entries) {
        store.put(e.key, e.value);
      }
      _loaded = true;
    }
    onState(progress);
    kick();
  }

  void setDocs(String origin, List<SearchDoc> docs) {
    _corpus[origin] = docs;
    onState(progress);
    kick();
  }

  /// Pausa el trabajo de fondo (modo ahorro) o lo reanuda con null.
  void pause(String? why) {
    if (_paused == why) return;
    _paused = why;
    onState(progress);
    if (why == null) kick();
  }

  /// Empieza a preparar lo que falte, si se puede.
  void kick() {
    if (_building || !_loaded || _embed == null || _paused != null) return;
    unawaited(_build());
  }

  Future<void> _build() async {
    _building = true;
    onState(progress);
    var sinceSave = 0;
    var failed = false;
    final model = _modelId;
    try {
      while (_paused == null && model == _modelId) {
        final missing = <String, SearchDoc>{
          for (final d in docs)
            if (!store.has(d.key)) d.key: d,
        }.values.take(batch).toList();
        if (missing.isEmpty) break;
        final started = DateTime.now();
        final vs = await scheduler.run(
          AiPriority.background,
          () => _embed!([for (final d in missing) d.embedText], query: false),
        );
        if (model != _modelId) break;
        for (final (i, d) in missing.indexed) {
          store.put(d.key, vs[i]);
        }
        final ms = DateTime.now().difference(started).inMilliseconds ~/ missing.length;
        _msPerDoc = _msPerDoc == null ? ms : (_msPerDoc! * 3 + ms) ~/ 4;
        sinceSave += missing.length;
        if (sinceSave >= saveEvery) {
          sinceSave = 0;
          await _save();
        }
        onState(progress);
      }
    } catch (_) {
      // Un fallo del modelo no tumba nada: se reintenta en la siguiente ocasión.
      failed = true;
    } finally {
      if (sinceSave > 0) await _save();
      _building = false;
      onState(progress);
      // Si llegaron documentos mientras se guardaba, otra vuelta.
      if (!failed && docs.any((d) => !store.has(d.key))) kick();
    }
  }

  Future<void> _save() async {
    final m = _modelId;
    if (m == null) return;
    // Se guardan solo los vectores de documentos que siguen existiendo
    // (los titulares viejos se van solos).
    final keys = _keys;
    await cache.save(m, {
      for (final e in store.all.entries)
        if (keys.contains(e.key)) e.key: e.value,
    });
  }

  /// Vector de la pregunta, con prioridad máxima (y de memoria si se repite).
  Future<Float32List> queryVector(String q) async {
    final hit = _queries.remove(q);
    if (hit != null) return _queries[q] = hit;
    final v = VectorStore.normalize((await scheduler.run(
      AiPriority.interactive,
      () => _embed!([q], query: true),
      key: 'query',
    )).first);
    _queries[q] = v;
    if (_queries.length > _maxQueries) _queries.remove(_queries.keys.first);
    return v;
  }

  /// Ordena por significado. Los documentos sueltos que traiga la pregunta
  /// (párrafos de libros) se vectorizan en el acto si son pocos; los de la
  /// biblioteca que aún no tienen vector los cubre la búsqueda por palabras.
  Future<List<String>> rank(String q, {List<SearchDoc> extra = const [], int limit = 30}) async {
    if (_embed == null) return const [];
    final known = _keys;
    final fresh = extra.where((d) => !known.contains(d.key) && !store.has(d.key)).take(24).toList();
    if (fresh.isNotEmpty) {
      final vs = await scheduler.run(
        AiPriority.interactive,
        () => _embed!([for (final d in fresh) d.embedText], query: false),
      );
      for (final (i, d) in fresh.indexed) {
        store.put(d.key, vs[i]);
      }
    }
    final qv = await queryVector(q);
    final all = [...docs, ...extra];
    final byKey = <String, String>{for (final d in all.reversed) d.key: d.id};
    return [
      for (final r in store.top(qv, byKey.keys, limit: limit, min: Search.minSimilarity)) ?byKey[r.key],
    ];
  }
}

/// Progreso de la biblioteca (lo que el módulo publica como [SearchIndexState]).
class LibraryProgress {
  const LibraryProgress({
    required this.modelId,
    required this.indexed,
    required this.total,
    required this.building,
    this.paused,
    this.msPerDoc,
  });
  final String? modelId;
  final int indexed;
  final int total;
  final bool building;
  final String? paused;
  final int? msPerDoc;
}
