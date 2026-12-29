/// La copia de seguridad: un solo fichero con lo que se perdería al
/// reinstalar (pronósticos y resultados, avisos, situaciones, valoraciones,
/// perfil, plan familiar, contactos, ajustes y lo hecho).
///
/// - Se puede cifrar con una contraseña que escribe la persona. La contraseña
///   no se guarda en ningún sitio: si se olvida, esa copia no se puede abrir.
/// - Nunca lleva claves de API ni la clave privada de la malla.
/// - Al recuperar, lo nuevo no se pisa con lo viejo: se juntan.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart' show Argon2id;

import 'event_bus.dart';
import 'events.dart';
import 'vault.dart';

// ─────────────────────────────────────────────────────────── Qué se copia ──

/// Cómo se junta lo de la copia con lo del móvil.
typedef BackupMerge = Object? Function(Object? local, Object? saved);

class BackupKey {
  const BackupKey(this.key, {this.sealed = false, this.merge, this.count});

  /// La clave en el almacén del móvil.
  final String key;

  /// Va cifrada en el móvil.
  final bool sealed;

  /// Null: es un valor suelto y gana el más reciente.
  final BackupMerge? merge;

  /// Cuántas cosas lleva, para enseñarlo («214 pronósticos»).
  final ({String label, int Function(Object? json) of})? count;
}

abstract final class BackupPlan {
  /// Lo único que entra en la copia. Lo que no está aquí no sale del móvil.
  static final List<BackupKey> keys = [
    BackupKey('forecast.book.v1', merge: _book, count: (label: 'pronósticos', of: (j) => _list(j, 'all').length)),
    BackupKey('desk.v1', merge: _desk, count: (label: 'avisos', of: (j) => _list(j, 'ledger').length)),
    const BackupKey('situaciones.v1', merge: _situations),
    BackupKey('situaciones.correcciones.v1', merge: _corrections, count: (label: 'valoraciones', of: (j) => j is List ? j.length : 0)),
    const BackupKey('amenazas.v1', merge: _threats),
    const BackupKey('osint.personal.v1', sealed: true, merge: _personal),
    const BackupKey('ui.familyPlan.v1'),
    BackupKey('mesh.contacts', sealed: true, merge: _contacts, count: (label: 'contactos', of: (j) => j is Map ? j.length : 0)),
    const BackupKey('nav.waypoints', sealed: true, merge: _waypoints),
    const BackupKey('nav.zones', sealed: true, merge: _waypoints),
    const BackupKey('preparar.hecho.v1', merge: _marks),
    const BackupKey('consejos.hechos.v1', merge: _marks),
    const BackupKey('avisos.preferencias.v1'),
    const BackupKey('emergency.country'),
    const BackupKey('channels.config.v1'),
    const BackupKey('ui.appearance'),
  ];

  static BackupKey? of(String key) => keys.where((k) => k.key == key).firstOrNull;

  /// Por si algún día una parte guardara una clave donde no debe.
  static final _secret = RegExp(r'(sk-[A-Za-z0-9_\-]{16,}|AIza[0-9A-Za-z_\-]{20,}|gh[pousr]_[A-Za-z0-9]{20,}|-----BEGIN [A-Z ]*PRIVATE KEY)');
  static bool looksSecret(String value) => _secret.hasMatch(value);

  // Lo del móvil manda; de la copia se suma lo que falta.

  static List<Object?> _list(Object? j, String k) => j is Map && j[k] is List ? j[k] as List<Object?> : const [];
  static Map<Object?, Object?> _map(Object? j) => j is Map ? j : const {};

  static List<Object?> _union(List<Object?> local, List<Object?> saved, Object? Function(Map<Object?, Object?> x) id, {bool Function(Map<Object?, Object?> saved, Map<Object?, Object?> local)? better}) {
    final byId = <Object?, Map<Object?, Object?>>{for (final x in local) if (x is Map) id(x): x};
    for (final x in saved) {
      if (x is! Map) continue;
      final had = byId[id(x)];
      if (had == null || (better?.call(x, had) ?? false)) byId[id(x)] = x;
    }
    return byId.values.toList();
  }

  static bool _closed(Map<Object?, Object?> f) => f['o'] != null || f['v'] == true;

  static Object? _book(Object? local, Object? saved) => {
    'v': 1,
    // Un pronóstico ya resuelto gana al mismo sin resolver, esté donde esté.
    'all': _union(_list(local, 'all'), _list(saved, 'all'), (x) => x['id'], better: (s, l) => _closed(s) && !_closed(l)),
    'seen': {
      for (final k in {..._map(_map(local)['seen']).keys, ..._map(_map(saved)['seen']).keys})
        '$k': {..._list(_map(local)['seen'], '$k'), ..._list(_map(saved)['seen'], '$k')}.toList(),
    },
  };

  static Object? _desk(Object? local, Object? saved) => {
    ..._map(saved),
    ..._map(local),
    'facts': _union(_list(local, 'facts'), _list(saved, 'facts'), (x) => x['id']),
    'ledger': _union(_list(local, 'ledger'), _list(saved, 'ledger'), (x) => '${x['id']}|${x['at']}')
      ..sort((a, b) => '${_map(b)['at']}'.compareTo('${_map(a)['at']}')),
    'vo': {for (final v in [..._list(local, 'vo'), ..._list(saved, 'vo')]) jsonEncode(v): v}.values.toList(),
    // Un aviso que esperaba en la copia ya no viene a cuento.
    'out': _list(local, 'out'),
  };

  static Object? _situations(Object? local, Object? saved) {
    if (local is! Map) return saved;
    final mine = _list(local['engine'], 'g');
    final keys = {for (final g in mine) _map(g)['k']};
    return {
      ...local,
      'engine': {
        ..._map(local['engine']),
        'g': _union(mine, [for (final g in _list(_map(saved)['engine'], 'g')) if (!keys.contains(_map(g)['k'])) g], (x) => x['id']),
      },
    };
  }

  static Object? _corrections(Object? local, Object? saved) =>
      (_union(local is List ? local : const [], saved is List ? saved : const [], (x) => '${x['id']}|${x['at']}')
            ..sort((a, b) => ((_map(b)['at'] as num?) ?? 0).compareTo((_map(a)['at'] as num?) ?? 0)))
          .take(100)
          .toList();

  static Object? _threats(Object? local, Object? saved) => {
    'v': 1,
    // Desde cuándo se sabe: la fecha más vieja.
    'first': {
      ..._map(saved)['first'] is Map ? _map(_map(saved)['first']) : const {},
      for (final e in _map(_map(local)['first']).entries)
        if (_map(_map(saved)['first'])[e.key] == null || '${e.value}'.compareTo('${_map(_map(saved)['first'])[e.key]}') < 0) e.key: e.value,
    },
    'awake': {..._map(_map(saved)['awake']), ..._map(_map(local)['awake'])},
    'ia': _union(_list(local, 'ia'), _list(saved, 'ia'), (x) => x['id']),
    'checks': _union(_list(local, 'checks'), _list(saved, 'checks'), (x) => x['id']),
  };

  static bool _blankProfile(Object? p) =>
      p is! Map || p.entries.every((e) => e.value == null || e.value == false || (e.value is List && (e.value as List).isEmpty));

  static Object? _personal(Object? local, Object? saved) {
    if (local is! Map) return saved;
    final s = _map(saved);
    String id(Map<Object?, Object?> x) => jsonEncode([x['c'], x['h'], x['at']]);
    return {
      ...s,
      ...local,
      'profile': _blankProfile(local['profile']) ? (s['profile'] ?? local['profile']) : local['profile'],
      'forecasts': _union(_list(local, 'forecasts'), _list(s, 'forecasts'), id, better: (x, l) => l['o'] == 'open' && x['o'] != 'open'),
    };
  }

  static Object? _contacts(Object? local, Object? saved) => {..._map(saved), ..._map(local)};

  static Object? _waypoints(Object? local, Object? saved) =>
      _union(local is List ? local : const [], saved is List ? saved : const [], (x) => x['i']);

  /// Lo hecho, con la fecha más reciente.
  static Object? _marks(Object? local, Object? saved) => {
    for (final k in {..._map(local).keys, ..._map(saved).keys})
      '$k': max((_map(local)[k] as num?) ?? 0, (_map(saved)[k] as num?) ?? 0),
  };
}

// ─────────────────────────────────────────────────────────────── El fichero ──

/// Un valor guardado y desde cuándo está así.
class BackupPart {
  const BackupPart(this.value, this.at);
  final String value;
  final DateTime at;
}

class BackupContent {
  const BackupContent({required this.made, required this.parts});
  final DateTime made;
  final Map<String, BackupPart> parts;

  /// «214 pronósticos, 12 avisos, 3 contactos».
  String get summary {
    final out = <String>[];
    for (final k in BackupPlan.keys) {
      final c = k.count, p = parts[k.key];
      if (c == null || p == null) continue;
      try {
        final n = c.of(jsonDecode(p.value));
        if (n > 0) out.add('$n ${n == 1 ? _one(c.label) : c.label}');
      } catch (_) {
        // Una parte ilegible no se cuenta.
      }
    }
    return out.isEmpty ? '${parts.length} apartados' : out.join(', ');
  }

  static String _one(String plural) => plural.endsWith('ones') ? '${plural.substring(0, plural.length - 4)}ón' : plural.substring(0, plural.length - 1);
}

enum BackupProblem {
  notOurs('Este fichero no es una copia de Centinela.'),
  damaged('La copia está dañada o incompleta. No se ha tocado nada.'),
  newer('Esta copia es de una versión más nueva de Centinela. Actualiza la app y vuelve a probar.'),
  needsPassword('Esta copia tiene contraseña.'),
  badPassword('La contraseña no es esa, o la copia está dañada. No se ha tocado nada.');

  const BackupProblem(this.text);
  final String text;
}

class BackupException implements Exception {
  const BackupException(this.problem);
  final BackupProblem problem;
  @override
  String toString() => problem.text;
}

/// La clave que sale de una contraseña. Se puede guardar en el almacén seguro
/// del móvil para la copia diaria; la contraseña, no.
class BackupLock {
  const BackupLock({required this.key, required this.salt, this.memory = defaultMemory, this.rounds = defaultRounds});

  /// Argon2id con 19 MiB y dos pasadas: el mínimo que recomienda OWASP.
  static const defaultMemory = 19456;
  static const defaultRounds = 2;
  final List<int> key;
  final List<int> salt;
  final int memory;
  final int rounds;

  static Future<BackupLock> of(String password, {List<int>? salt, int memory = defaultMemory, int rounds = defaultRounds}) async {
    final r = Random.secure();
    final s = salt ?? List.generate(16, (_) => r.nextInt(256));
    final k = await Argon2id(parallelism: 1, memory: memory, iterations: rounds, hashLength: 32).deriveKeyFromPassword(password: password, nonce: s);
    return BackupLock(key: await k.extractBytes(), salt: s, memory: memory, rounds: rounds);
  }

  Map<String, Object?> toJson() => {'k': base64.encode(key), 's': base64.encode(salt), 'm': memory, 't': rounds};
  static BackupLock? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return BackupLock(key: base64.decode('${j['k']}'), salt: base64.decode('${j['s']}'), memory: j['m'] as int, rounds: j['t'] as int);
    } catch (_) {
      return null;
    }
  }
}

abstract final class BackupFile {
  static const format = 1;

  /// Una copia de verdad no pasa de esto.
  static const maxBytes = 64 * 1024 * 1024;

  static String nameFor(DateTime now) {
    final l = now.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'centinela-${l.year}-${two(l.month)}-${two(l.day)}.json';
  }

  static String _sum(Object? parts) => sha256.convert(utf8.encode(jsonEncode(parts))).toString();

  static Future<List<int>> encode(BackupContent c, {BackupLock? lock}) async {
    final parts = {
      for (final e in c.parts.entries)
        if (!BackupPlan.looksSecret(e.value.value)) e.key: {'at': e.value.at.toUtc().toIso8601String(), 'v': e.value.value},
    };
    final made = c.made.toUtc().toIso8601String();
    final plain = {'app': 'centinela', 'format': format, 'made': made, 'sum': _sum(parts), 'parts': parts};
    if (lock == null) return utf8.encode(jsonEncode(plain));
    return utf8.encode(
      jsonEncode({
        'app': 'centinela',
        'format': format,
        'made': made,
        'lock': {'n': 'argon2id', 's': base64.encode(lock.salt), 'm': lock.memory, 't': lock.rounds},
        'box': await Vault(lock.key).seal(jsonEncode(plain)),
      }),
    );
  }

  /// Abre y comprueba una copia entera antes de tocar nada.
  static Future<BackupContent> decode(List<int> bytes, {String? password}) async {
    if (bytes.isEmpty || bytes.length > maxBytes) throw const BackupException(BackupProblem.notOurs);
    final j = _parse(bytes);
    final lock = j['lock'];
    if (lock == null) return _content(j);
    if (password == null || password.isEmpty) throw const BackupException(BackupProblem.needsPassword);
    final memory = lock is Map ? lock['m'] : null, rounds = lock is Map ? lock['t'] : null;
    // Con topes: un fichero trucado no puede pedir toda la memoria del móvil.
    if (lock is! Map || lock['n'] != 'argon2id' || memory is! int || rounds is! int || memory < 8 || memory > 131072 || rounds < 1 || rounds > 10) {
      throw const BackupException(BackupProblem.damaged);
    }
    final List<int> salt;
    try {
      salt = base64.decode('${lock['s']}');
    } catch (_) {
      throw const BackupException(BackupProblem.damaged);
    }
    if (salt.length < 8) throw const BackupException(BackupProblem.damaged);
    final key = await BackupLock.of(password, salt: salt, memory: memory, rounds: rounds);
    final box = '${j['box']}';
    final plain = Vault.isSealed(box) ? await Vault(key.key).open(box) : null;
    if (plain == null) throw const BackupException(BackupProblem.badPassword);
    return _content(_parse(utf8.encode(plain)));
  }

  static Map<Object?, Object?> _parse(List<int> bytes) {
    final Object? j;
    try {
      j = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      // Empieza como una copia nuestra: está cortada, no es de otro.
      final head = String.fromCharCodes(bytes.take(24));
      throw BackupException(head.contains('"app":"centinela"') ? BackupProblem.damaged : BackupProblem.notOurs);
    }
    if (j is! Map || j['app'] != 'centinela' || j['format'] is! int) throw const BackupException(BackupProblem.notOurs);
    if ((j['format'] as int) > format) throw const BackupException(BackupProblem.newer);
    return j;
  }

  static BackupContent _content(Map<Object?, Object?> j) {
    final made = DateTime.tryParse('${j['made']}');
    final parts = j['parts'];
    if (made == null || parts is! Map || j['sum'] != _sum(parts)) throw const BackupException(BackupProblem.damaged);
    return BackupContent(
      made: made,
      parts: {
        for (final e in parts.entries)
          if (e.value case {'v': final String v, 'at': final Object? at}) '${e.key}': BackupPart(v, DateTime.tryParse('$at') ?? made),
      },
    );
  }

  /// Lo que hay que escribir para recuperar [saved] sin perder lo del móvil.
  /// [fresh]: la app se acaba de instalar, así que en los ajustes sueltos gana
  /// la copia (lo del móvil es lo que viene de serie).
  static Map<String, String> plan(Map<String, BackupPart> local, BackupContent saved, {bool fresh = false}) {
    final out = <String, String>{};
    for (final k in BackupPlan.keys) {
      final s = saved.parts[k.key], l = local[k.key];
      if (s == null || BackupPlan.looksSecret(s.value)) continue;
      if (l == null) {
        out[k.key] = s.value;
        continue;
      }
      if (l.value == s.value) continue;
      final merge = k.merge;
      if (merge == null) {
        if (fresh || s.at.isAfter(l.at)) out[k.key] = s.value;
        continue;
      }
      try {
        Object? mine;
        try {
          mine = jsonDecode(l.value);
        } catch (_) {
          // Lo del móvil no se puede leer: vale lo de la copia.
        }
        final json = jsonEncode(merge(mine, jsonDecode(s.value)));
        if (json != l.value) out[k.key] = json;
      } catch (_) {
        // Una parte rara de la copia no estropea las demás ni lo que hay.
      }
    }
    return out;
  }
}

// ──────────────────────────────────────────────────────── Partes de fuera ──

/// Algo que no vive en el almacén común (los contactos de emergencia, que
/// guarda Android). Quien lo tenga lo apunta aquí al arrancar la app.
class BackupHook {
  const BackupHook({required this.id, required this.read, required this.restore});
  final String id;
  final Future<String?> Function() read;

  /// Recibe lo guardado. Tiene que sumar, no pisar.
  final Future<void> Function(String saved) restore;
}

abstract final class BackupHooks {
  static final list = <BackupHook>[];
}

// ──────────────────────────────────────────────────────── Para la interfaz ──

/// Una contraseña de paso: se lee una vez y desaparece. No llega al historial
/// ni al disco.
class BackupSecret {
  BackupSecret(String value) : _value = value;
  String? _value;
  String? take() {
    final v = _value;
    _value = null;
    return v;
  }
}

/// Orden: haz una copia ahora.
class BackupRequest extends AppEvent {
  const BackupRequest({required super.source, required super.at, this.id = '', this.password, this.removePassword = false});
  final String id;

  /// Pone contraseña a esta copia y a las siguientes.
  final BackupSecret? password;

  /// Las siguientes van sin contraseña.
  final bool removePassword;

  @override
  bool get keepHistory => false;
}

/// Orden: recupera una copia. Sin [bytes] abre el selector de ficheros; si la
/// anterior pidió contraseña, basta con mandar otra con [password].
class RestoreRequest extends AppEvent {
  const RestoreRequest({required super.source, required super.at, this.id = '', this.bytes, this.password, this.apply = true, this.dismiss = false});
  final String id;
  final List<int>? bytes;
  final BackupSecret? password;

  /// false: solo mira qué lleva, sin tocar nada. Después, otra con [apply].
  final bool apply;

  /// No quiero recuperar nada: deja de ofrecerlo.
  final bool dismiss;

  @override
  bool get keepHistory => false;
}

enum BackupPhase { idle, working, saved, failed, needsPassword, preview, restored, cancelled }

class BackupState extends AppEvent {
  const BackupState({
    required super.source,
    required super.at,
    required this.phase,
    this.line = '',
    this.requestId = '',
    this.lastAt,
    this.lastName,
    this.encrypted = false,
    this.offer = false,
    this.madeAt,
  });
  final BackupPhase phase;

  /// En claro y corta, para enseñarla tal cual.
  final String line;
  final String requestId;

  /// La última copia hecha.
  final DateTime? lastAt;
  final String? lastName;
  final bool encrypted;

  /// Primer arranque sin datos: ofrece recuperar una copia.
  final bool offer;

  /// De cuándo es la copia que se está mirando.
  final DateTime? madeAt;

  @override
  bool get keepHistory => false;
}

/// Atajo para la interfaz: pide y espera el resultado en una frase.
abstract final class BackupClient {
  static int _n = 0;

  static Future<BackupState> _ask(EventBus bus, String id, AppEvent request, Duration patience) {
    final answer = bus
        .on<BackupState>()
        .firstWhere((s) => s.requestId == id && s.phase != BackupPhase.working)
        .timeout(patience, onTimeout: () => BackupState(source: 'ui', at: DateTime.now(), phase: BackupPhase.failed, line: 'No ha contestado. Prueba otra vez.'));
    bus.publish(request);
    return answer;
  }

  static Future<String> save(EventBus bus, {String? password, bool removePassword = false}) async {
    final id = 'copia-${_n++}';
    final r = BackupRequest(
      source: 'ui',
      at: DateTime.now(),
      id: id,
      password: password == null || password.isEmpty ? null : BackupSecret(password),
      removePassword: removePassword,
    );
    return (await _ask(bus, id, r, const Duration(minutes: 2))).line;
  }

  /// [askPassword] enseña la frase y devuelve lo que escriba (null: lo deja).
  static Future<String> restore(EventBus bus, {required Future<String?> Function(String line) askPassword}) async {
    final id = 'recuperar-${_n++}';
    var s = await _ask(bus, id, RestoreRequest(source: 'ui', at: DateTime.now(), id: id), const Duration(minutes: 10));
    while (s.phase == BackupPhase.needsPassword) {
      final p = await askPassword(s.line);
      if (p == null || p.isEmpty) return 'No se ha recuperado nada.';
      s = await _ask(bus, id, RestoreRequest(source: 'ui', at: DateTime.now(), id: id, password: BackupSecret(p)), const Duration(minutes: 2));
    }
    return s.line;
  }
}
