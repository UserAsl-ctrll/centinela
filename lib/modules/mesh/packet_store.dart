import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashing;

import 'packet.dart';

/// Paquete guardado para llevarlo a quien no lo tenga (store-and-forward).
class StoredPacket {
  const StoredPacket(this.id, this.wire, this.receivedAt);
  final String id;
  final Uint8List wire;
  final DateTime receivedAt;
}

/// Almacén de los paquetes recientes (24 h). Sirve para dos cosas:
///
/// 1. **Llevar mensajes**: al encontrarse dos móviles se pasan lo que le
///    falta al otro. Quien camina de un grupo a otro hace de cartero.
/// 2. **Historial**: al reabrir la app se recupera la conversación.
///
/// Se guardan tal cual llegaron (cifrados si el grupo tiene clave).
class PacketStore {
  PacketStore({
    this.capacity = 300,
    this.maxAge = const Duration(hours: 24),
    int? perOrigin,
    this.honorLatestOnly = true,
  }) : perOrigin = perOrigin ?? capacity;

  final int capacity;
  final Duration maxAge;

  /// Tope por autor (por defecto, sin tope aparte). Si lo supera, sale lo
  /// más viejo suyo, no lo de los demás.
  final int perOrigin;

  /// false en el cupo de lo ajeno: sin poder comprobar quién lo firma, un
  /// "solo el último" falso podría borrar paquetes de otro.
  final bool honorLatestOnly;
  final _items = <String, StoredPacket>{}; // conserva el orden: del más viejo al más nuevo
  bool dirty = false;

  int get length => _items.length;
  bool contains(String id) => _items.containsKey(id);
  Iterable<String> get ids => _items.keys;

  /// Del más viejo al más nuevo.
  Iterable<StoredPacket> get oldestFirst => _items.values;
  Iterable<StoredPacket> get newestFirst => _items.values.toList().reversed;

  void add(String id, Uint8List wire, DateTime at) {
    if (_items.containsKey(id) || wire.length < MeshPacket.headerSize) return;
    final latest = honorLatestOnly ? latestKeyOf(wire) : null;
    if (latest != null) {
      // Solo el último de este autor: fuera el anterior (si este es más nuevo).
      final older = _items.values.where((p) => latestKeyOf(p.wire) == latest).toList();
      if (older.any((p) => _sentAt(p.wire) > _sentAt(wire))) return;
      for (final p in older) {
        _items.remove(p.id);
      }
    }
    final origin = originOf(wire);
    final mine = [for (final p in _items.values) if (originOf(p.wire) == origin) p.id];
    for (var i = 0; i <= mine.length - perOrigin; i++) {
      _items.remove(mine[i]); // lo más viejo de este autor
    }
    _items[id] = StoredPacket(id, wire, at);
    while (_items.length > capacity) {
      _items.remove(_items.keys.first);
    }
    dirty = true;
  }

  /// Autor de un paquete marcado "solo el último" (null si no lo está).
  /// Se lee de la cabecera, que va a la vista aunque el contenido vaya cifrado.
  static String? latestKeyOf(Uint8List wire) {
    if (wire.length < MeshPacket.headerSize || wire[4] & MeshPacket.flagLatestOnly == 0) return null;
    return MeshPacket.bytesToHex(wire.sublist(13, 17));
  }

  /// Autor (4 bytes hex) leído de la cabecera.
  static String originOf(Uint8List wire) => MeshPacket.bytesToHex(wire.sublist(13, 17));

  static int _sentAt(Uint8List wire) => ByteData.sublistView(wire, 17, 21).getUint32(0);

  void prune(DateTime now) {
    final before = _items.length;
    _items.removeWhere((_, p) => now.difference(p.receivedAt) > maxAge);
    if (_items.length != before) dirty = true;
  }

  String toJson() => jsonEncode([
    for (final p in _items.values) [p.id, p.receivedAt.millisecondsSinceEpoch, base64.encode(p.wire)],
  ]);

  static PacketStore fromJson(String? json, DateTime now, {int capacity = 300}) {
    final s = PacketStore(capacity: capacity);
    if (json == null) return s;
    try {
      for (final e in jsonDecode(json) as List<dynamic>) {
        final l = e as List<dynamic>;
        s.add(
          l[0] as String,
          Uint8List.fromList(base64.decode(l[2] as String)),
          DateTime.fromMillisecondsSinceEpoch(l[1] as int),
        );
      }
    } catch (_) {
      // Datos dañados: se empieza vacío.
    }
    s
      ..prune(now)
      ..dirty = false;
    return s;
  }
}

/// Filtro Bloom de ids de paquete: "esto ya lo tengo". Cabe en un paquete
/// (512 bytes) y, con 300 ids, falla menos del 1 % de las veces. Cada
/// petición usa una sal nueva, así que un falso positivo no se repite.
class IdBloom {
  IdBloom(this.salt) : bits = Uint8List(sizeBytes);
  IdBloom._(this.salt, this.bits);

  static const sizeBytes = 512;
  static const hashes = 4;
  static const saltLength = 4;
  static const _m = sizeBytes * 8;

  final Uint8List salt;
  final Uint8List bits;

  void add(String id) {
    for (final i in _indexes(id)) {
      bits[i >> 3] |= 1 << (i & 7);
    }
  }

  bool mightContain(String id) => _indexes(id).every((i) => bits[i >> 3] & (1 << (i & 7)) != 0);

  Iterable<int> _indexes(String id) {
    final h = hashing.sha256.convert([...salt, ...MeshPacket.hexToBytes(id, 8)]).bytes;
    return [for (var k = 0; k < hashes; k++) ((h[2 * k] << 8) | h[2 * k + 1]) % _m];
  }

  Uint8List toBytes() => (BytesBuilder()
        ..add(salt)
        ..add(bits))
      .toBytes();

  static IdBloom? fromBytes(Uint8List b) {
    if (b.length != saltLength + sizeBytes) return null;
    return IdBloom._(Uint8List.fromList(b.sublist(0, saltLength)), Uint8List.fromList(b.sublist(saltLength)));
  }
}
