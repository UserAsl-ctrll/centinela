/// La central: el mismo motor de la app, corriendo en un servidor las 24 h.
///
/// Lee las fuentes, traduce, analiza y publica un paquete igual para todos. El
/// móvil lo recoge y sigue desde ahí. Nada de la persona sale del teléfono: la
/// central no sabe quién la lee, ni dónde vive, ni qué le importa.
///
/// Si la central calla, el móvil vuelve a leer las fuentes él mismo
/// ([CentralState.alive]).
library;

import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashing;

import 'events.dart';

/// Un módulo que sabe dar y recibir lo que sabe.
abstract interface class CentralShare {
  /// Su nombre dentro del paquete.
  String get centralKey;

  /// Lo que cambia a cada rato ([memory] false) o lo que pesa y cambia poco:
  /// lo normal de cada serie ([memory] true). Solo datos públicos.
  Object? centralExport(DateTime now, {required bool memory});

  /// Suma lo de la central a lo propio, sin perder lo que solo sabe el móvil.
  Future<void> centralImport(Object? json, DateTime made, {required bool memory});
}

/// Una pieza del paquete.
class CentralFile {
  const CentralFile({required this.name, required this.size, required this.sha256, required this.made});
  final String name;
  final int size;
  final String sha256;
  final DateTime made;

  Map<String, Object?> toJson() => {'n': name, 's': size, 'h': sha256, 'at': made.toIso8601String()};
  static CentralFile? fromJson(Object? j) {
    if (j is! Map || j['n'] is! String || j['h'] is! String) return null;
    final at = DateTime.tryParse('${j['at']}');
    final name = j['n'] as String;
    if (at == null || !RegExp(r'^[a-z0-9.\-]{3,40}$').hasMatch(name)) return null;
    return CentralFile(name: name, size: (j['s'] as num?)?.toInt() ?? 0, sha256: j['h'] as String, made: at);
  }
}

/// La portada del paquete: es lo único que se baja para saber si hay novedades.
class CentralIndex {
  const CentralIndex({
    required this.made,
    required this.now,
    required this.memory,
    this.news,
    this.since,
    this.sourcesOk = 0,
    this.sourcesTotal = 0,
    this.headlines = 0,
    this.byAi = false,
    this.line = '',
  });
  static const version = 1;
  static const fileName = 'indice.json';

  final DateTime made;

  /// Lo de ahora, y la memoria larga.
  final CentralFile now;
  final CentralFile memory;

  /// Solo lo que ha cambiado desde [since]: vale para quien ya tenga eso, y pesa
  /// la quinta parte.
  final CentralFile? news;
  final DateTime? since;

  /// Lo que le hace falta a quien tiene lo de [had].
  CentralFile pick(DateTime? had) =>
      news != null && since != null && had != null && !had.isBefore(since!) ? news! : now;
  final int sourcesOk;
  final int sourcesTotal;
  final int headlines;

  /// Los análisis los ha escrito la IA de la central.
  final bool byAi;

  /// El día en una frase.
  final String line;

  Map<String, Object?> toJson() => {
    'v': version,
    'at': made.toIso8601String(),
    'ahora': now.toJson(),
    'memoria': memory.toJson(),
    'novedades': ?news?.toJson(),
    'desde': ?since?.toIso8601String(),
    'ok': sourcesOk,
    'de': sourcesTotal,
    'titulares': headlines,
    'ia': byAi,
    'linea': line,
  };

  static CentralIndex? parse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['v'] != version) return null;
      final at = DateTime.tryParse('${j['at']}');
      final now = CentralFile.fromJson(j['ahora']), memory = CentralFile.fromJson(j['memoria']);
      if (at == null || now == null || memory == null) return null;
      return CentralIndex(
        made: at,
        now: now,
        memory: memory,
        news: CentralFile.fromJson(j['novedades']),
        since: DateTime.tryParse('${j['desde']}'),
        sourcesOk: (j['ok'] as num?)?.toInt() ?? 0,
        sourcesTotal: (j['de'] as num?)?.toInt() ?? 0,
        headlines: (j['titulares'] as num?)?.toInt() ?? 0,
        byAi: j['ia'] == true,
        line: '${j['linea'] ?? ''}',
      );
    } on FormatException {
      return null;
    }
  }
}

/// Empaquetar y abrir: JSON comprimido con su huella.
abstract final class CentralPack {
  /// Un paquete abierto no pasa de aquí: nadie puede llenar la memoria.
  static const maxOpen = 60 << 20;

  static List<int> close(Map<String, Object?> parts) => gzip.encode(utf8.encode(jsonEncode(parts)));

  static String hash(List<int> bytes) => '${hashing.sha256.convert(bytes)}';

  /// Lanza [FormatException] si no es lo que dice ser.
  static Map<String, Object?> open(List<int> bytes, {required String sha256}) {
    if (hash(bytes) != sha256) throw const FormatException('El paquete llegó distinto del original.');
    final out = BytesBuilder(copy: false);
    final sink = gzip.decoder.startChunkedConversion(_Capped(out));
    for (var i = 0; i < bytes.length; i += 65536) {
      sink.add(bytes.sublist(i, i + 65536 > bytes.length ? bytes.length : i + 65536));
    }
    sink.close();
    final j = jsonDecode(utf8.decode(out.takeBytes()));
    if (j is! Map) throw const FormatException('El paquete no se entiende.');
    return {for (final e in j.entries) '${e.key}': e.value};
  }
}

class _Capped implements Sink<List<int>> {
  _Capped(this.out);
  final BytesBuilder out;
  @override
  void add(List<int> data) {
    out.add(data);
    if (out.length > CentralPack.maxOpen) throw const FormatException('El paquete es demasiado grande.');
  }

  @override
  void close() {}
}

/// Cómo va la central, para enseñarlo y para saber si hay que leer sin ella.
class CentralState extends AppEvent {
  const CentralState({
    required super.source,
    required super.at,
    this.on = true,
    this.made,
    this.checkedAt,
    this.sourcesOk = 0,
    this.sourcesTotal = 0,
    this.headlines = 0,
    this.byAi = false,
    this.problem,
    this.busy = false,
  });

  /// La persona no la ha apagado.
  final bool on;

  /// De cuándo es lo último recibido.
  final DateTime? made;

  /// Última vez que se le preguntó y contestó.
  final DateTime? checkedAt;
  final int sourcesOk;
  final int sourcesTotal;
  final int headlines;
  final bool byAi;
  final String? problem;
  final bool busy;

  /// Con lo suyo más viejo que esto, el móvil lee por su cuenta.
  static const patience = Duration(minutes: 50);

  bool alive(DateTime now) => on && made != null && now.difference(made!) < patience;

  @override
  bool get keepHistory => false;
}

/// Pide preguntar ya a la central.
class CentralRefresh extends AppEvent {
  const CentralRefresh({required super.source, required super.at});
}

/// Enciende o apaga la central (apagada, todo se lee desde el móvil).
class CentralSwitch extends AppEvent {
  const CentralSwitch({required super.source, required super.at, required this.on});
  final bool on;
}
