import 'dart:async';
import 'dart:convert';

import '../../core/backup.dart';
import '../../core/events.dart';
import '../../core/key_value_store.dart';
import '../../core/module.dart';
import '../../core/sealed_prefs.dart';
import 'public_folder.dart';

/// Hace una copia al día en Descargas/Centinela y la recupera.
///
/// Tiene que ser el primero en arrancar: lo que se recupera se deja apuntado
/// y se escribe en el siguiente arranque, antes de que ningún otro módulo lea
/// lo suyo. Si no, el que ya lo tuviera en memoria lo pisaría.
class BackupModule implements SurvivalModule {
  BackupModule({
    KeyValueStore? plain,
    KeyValueStore? sealed,
    BackupDevice? device,
    Future<bool> Function()? safeStorage,
    this.memory = BackupLock.defaultMemory,
    this.every = const Duration(hours: 1),
    this.autoStart = true,
  }) : _plain = plain ?? PrefsStore(),
       _sealed = sealed ?? SealedPrefsStore.device,
       _device = device ?? PublicFolder(),
       _safeStorage = safeStorage ?? (() async => await DeviceVault.get() != null);

  final KeyValueStore _plain;
  final KeyValueStore _sealed;
  final BackupDevice _device;

  /// ¿Hay almacén seguro? Sin él, la clave de la copia no se guarda en el móvil.
  final Future<bool> Function() _safeStorage;
  final int memory;
  final Duration every;
  final bool autoStart;

  static const stateKey = 'copia.v1';
  static const lockKey = 'copia.clave.v1';
  static const pendingKey = 'copia.pendiente.v1';

  /// Copias que se quedan.
  static const keep = 7;

  /// Recién instalada no hay nada que copiar.
  static const settle = Duration(hours: 3);

  /// Durante este tiempo tras instalar, los ajustes sueltos son los de serie.
  static const freshFor = Duration(days: 2);
  static const _patience = Duration(seconds: 12);

  late ModuleContext _ctx;
  final _subs = <StreamSubscription<AppEvent>>[];
  Timer? _tick;
  Future<void> _tail = Future.value();

  DateTime? _installed;
  DateTime? _last;
  String? _lastName;
  bool _encrypted = false;
  bool _offer = false;
  BackupLock? _lock;

  /// Desde cuándo está así cada apartado: `clave: (huella, fecha)`.
  final _changed = <String, ({int hash, DateTime at})>{};

  /// La última copia elegida, por si hay que pedir contraseña.
  List<int>? _held;
  BackupContent? _open;

  @override
  String get id => 'backup';
  @override
  String get name => 'Copia de seguridad';
  @override
  String get description => 'Guarda cada día una copia en Descargas/Centinela y la recupera si reinstalas';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _ctx = ctx;
    await _loadState();
    await _applyPending();
    _subs
      ..add(ctx.bus.on<BackupRequest>().listen((r) => _tail = _tail.then((_) => _backup(r))))
      ..add(ctx.bus.on<RestoreRequest>().listen((r) => _tail = _tail.then((_) => _restore(r))));
    _publish(BackupPhase.idle, line: _lastLine());
    if (!autoStart) return;
    _tick = Timer.periodic(every, (_) => _tail = _tail.then((_) => daily()));
  }

  KeyValueStore _storeOf(BackupKey k) => k.sealed ? _sealed : _plain;

  Future<void> _loadState() async {
    Object? j;
    try {
      final raw = await _plain.read(stateKey).timeout(_patience);
      j = raw == null ? null : jsonDecode(raw);
    } catch (_) {
      // Sin estado guardado: se empieza de cero.
    }
    final s = j is Map ? j : const <Object?, Object?>{};
    _last = DateTime.tryParse('${s['last']}');
    _lastName = s['name'] as String?;
    _encrypted = s['enc'] == true;
    _offer = s['offer'] == true;
    _installed = DateTime.tryParse('${s['installed']}');
    if (s['changed'] case final Map<Object?, Object?> m) {
      for (final e in m.entries) {
        if (e.value case [final int hash, final String at]) {
          if (DateTime.tryParse(at) case final d?) _changed['${e.key}'] = (hash: hash, at: d);
        }
      }
    }
    if (_encrypted) {
      try {
        final raw = await _sealed.read(lockKey).timeout(_patience);
        _lock = raw == null ? null : BackupLock.fromJson(jsonDecode(raw));
      } catch (_) {
        // Se dice al hacer la copia: nunca se guarda sin cifrar a escondidas.
      }
    }
    if (_installed == null) {
      _installed = _ctx.now();
      // Sin nada guardado de antes: es una instalación nueva.
      _offer = (await _read()).isEmpty;
      await _saveState();
    }
  }

  Future<void> _saveState() async {
    try {
      await _plain
          .write(
            stateKey,
            jsonEncode({
              'installed': ?_installed?.toIso8601String(),
              'last': ?_last?.toIso8601String(),
              'name': ?_lastName,
              'enc': _encrypted,
              'offer': _offer,
              'changed': {for (final e in _changed.entries) e.key: [e.value.hash, e.value.at.toIso8601String()]},
            }),
          )
          .timeout(_patience);
    } catch (_) {
      // Se reintenta con la próxima copia.
    }
  }

  /// Una huella estable entre arranques (la de Dart cambia).
  static int _hash(String s) => s.codeUnits.fold(17, (h, c) => (h * 31 + c) & 0x3fffffff);

  /// Lo que hay ahora, con la fecha desde la que está así.
  Future<Map<String, BackupPart>> _read() async {
    final now = _ctx.now();
    final out = <String, BackupPart>{};
    for (final k in BackupPlan.keys) {
      try {
        final v = await _storeOf(k).read(k.key).timeout(_patience);
        if (v == null || v.isEmpty) continue;
        final h = _hash(v);
        final had = _changed[k.key];
        if (had == null || had.hash != h) _changed[k.key] = (hash: h, at: now);
        out[k.key] = BackupPart(v, _changed[k.key]!.at);
      } catch (_) {
        // Un apartado que no se lee no impide copiar los demás.
      }
    }
    return out;
  }

  // ─────────────────────────────────────────────────────────────── Copiar ──

  /// La copia del día, si toca.
  Future<void> daily() async {
    final now = _ctx.now();
    final l = now.toLocal(), p = _last?.toLocal();
    if (p != null && p.year == l.year && p.month == l.month && p.day == l.day) return;
    if (_last == null && now.difference(_installed ?? now) < settle) return;
    await _write('');
  }

  Future<void> _backup(BackupRequest r) async {
    _publish(BackupPhase.working, id: r.id, line: 'Haciendo la copia…');
    try {
      if (r.removePassword) {
        _lock = null;
        _encrypted = false;
        await _sealed.write(lockKey, null);
      }
      if (r.password?.take() case final p? when p.isNotEmpty) {
        final lock = await BackupLock.of(p, memory: memory);
        _lock = lock;
        _encrypted = true;
        // La clave derivada, solo en el almacén seguro; la contraseña, nunca.
        if (await _safeStorage()) await _sealed.write(lockKey, jsonEncode(lock.toJson()));
      }
    } catch (_) {
      _publish(BackupPhase.failed, id: r.id, line: 'No se ha podido preparar la contraseña. No se ha hecho la copia.');
      return;
    }
    await _write(r.id);
  }

  Future<void> _write(String id) async {
    if (_encrypted && _lock == null) {
      _publish(BackupPhase.failed, id: id, line: 'Tus copias llevan contraseña y el móvil no la recuerda. Vuelve a escribirla para seguir copiando.');
      return;
    }
    try {
      final now = _ctx.now();
      final parts = await _read();
      for (final h in BackupHooks.list) {
        try {
          final v = await h.read().timeout(_patience);
          if (v != null && v.isNotEmpty) parts['fuera:${h.id}'] = BackupPart(v, now);
        } catch (_) {
          // Igual que un apartado: el resto se copia.
        }
      }
      if (parts.isEmpty) {
        _publish(BackupPhase.failed, id: id, line: 'Todavía no hay nada que copiar.');
        return;
      }
      final bytes = await BackupFile.encode(BackupContent(made: now, parts: parts), lock: _lock);
      final name = BackupFile.nameFor(now);
      final where = await _device.save(name, bytes, keep: keep);
      _last = now;
      _lastName = name;
      await _saveState();
      _publish(
        BackupPhase.saved,
        id: id,
        line: 'Copia guardada en $where. ${_encrypted ? 'Lleva contraseña: sin ella no se puede abrir.' : 'Va sin contraseña: quien abra el fichero puede leerla.'}',
      );
    } catch (_) {
      _publish(BackupPhase.failed, id: id, line: 'No se ha podido guardar la copia en Descargas. ${_lastLine()}');
    }
  }

  // ──────────────────────────────────────────────────────────── Recuperar ──

  Future<void> _restore(RestoreRequest r) async {
    if (r.dismiss) {
      _offer = false;
      _held = null;
      _open = null;
      await _saveState();
      _publish(BackupPhase.cancelled, id: r.id);
      return;
    }
    final password = r.password?.take();
    try {
      if (r.bytes != null) {
        _held = r.bytes;
        _open = null;
      } else if (password == null && _open == null) {
        _held = await _device.pick();
      }
      final bytes = _held;
      if (bytes == null) {
        _publish(BackupPhase.cancelled, id: r.id, line: 'No has elegido ningún fichero.');
        return;
      }
      _publish(BackupPhase.working, id: r.id, line: 'Comprobando la copia…');
      final c = _open ?? await BackupFile.decode(bytes, password: password);
      if (!r.apply) {
        _open = c;
        _publish(BackupPhase.preview, id: r.id, line: 'Lleva ${c.summary}.', made: c.made);
        return;
      }
      await _stage(c);
      _held = null;
      _open = null;
      _offer = false;
      await _saveState();
      _publish(BackupPhase.restored, id: r.id, line: 'Recuperado: ${c.summary}. Centinela se vuelve a abrir para leerlo; si no, ciérrala y ábrela.', made: c.made);
      if (autoStart) Timer(const Duration(seconds: 3), () => unawaited(_device.restart()));
    } on BackupException catch (e) {
      final again = e.problem == BackupProblem.needsPassword || e.problem == BackupProblem.badPassword;
      if (!again) _held = null;
      _publish(again ? BackupPhase.needsPassword : BackupPhase.failed, id: r.id, line: e.problem.text);
    } catch (_) {
      _held = null;
      _open = null;
      _publish(BackupPhase.failed, id: r.id, line: 'No se ha podido abrir el fichero. No se ha tocado nada.');
    }
  }

  /// Deja la copia apuntada para el siguiente arranque.
  Future<void> _stage(BackupContent c) async {
    for (final h in BackupHooks.list) {
      if (c.parts['fuera:${h.id}'] case final p?) {
        try {
          await h.restore(p.value).timeout(_patience);
        } catch (_) {
          // Los demás apartados se recuperan igual.
        }
      }
    }
    await _sealed.write(pendingKey, utf8.decode(await BackupFile.encode(c)));
  }

  Future<void> _applyPending() async {
    try {
      final raw = await _sealed.read(pendingKey).timeout(_patience);
      if (raw == null) return;
      final BackupContent c;
      try {
        c = await BackupFile.decode(utf8.encode(raw));
      } on BackupException {
        await _sealed.write(pendingKey, null);
        return;
      }
      final fresh = _installed != null && _installed!.isAfter(c.made) && _ctx.now().difference(_installed!) < freshFor;
      final plan = BackupFile.plan(await _read(), c, fresh: fresh);
      for (final e in plan.entries) {
        await _storeOf(BackupPlan.of(e.key)!).write(e.key, e.value).timeout(_patience);
        // Con la fecha de la copia: no es un cambio de ahora.
        _changed[e.key] = (hash: _hash(e.value), at: c.parts[e.key]!.at);
      }
      // Lo último: si se corta a medias, se repite entero y da lo mismo.
      await _sealed.write(pendingKey, null);
      await _saveState();
    } catch (_) {
      // Sigue apuntada: se vuelve a probar en el próximo arranque.
    }
  }

  // ──────────────────────────────────────────────────────────────── Decir ──

  String _lastLine() {
    final l = _last?.toLocal();
    if (l == null) return 'Aún no hay ninguna copia.';
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Última copia: ${l.day}/${l.month} a las ${two(l.hour)}:${two(l.minute)}.';
  }

  void _publish(BackupPhase phase, {String id = '', String line = '', DateTime? made}) => _ctx.bus.publish(
    BackupState(
      source: this.id,
      at: _ctx.now(),
      phase: phase,
      line: line,
      requestId: id,
      lastAt: _last,
      lastName: _lastName,
      encrypted: _encrypted,
      offer: _offer,
      madeAt: made,
    ),
  );

  /// Espera a que termine lo pendiente (pruebas).
  Future<void> get idle => _tail;

  @override
  Future<void> stop() async {
    _tick?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _tail;
  }
}
