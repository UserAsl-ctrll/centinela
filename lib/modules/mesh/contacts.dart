import 'dart:convert';
import 'dart:typed_data';

import 'personal_keys.dart';

/// Resultado de comprobar la identidad de quien firma un paquete.
enum Trust {
  /// Primera vez que se ve este nodo: se fija su clave (TOFU, como SSH o Signal).
  fresh,

  /// Coincide con la clave fijada.
  known,

  /// El nodo firma con OTRA clave: o ha reinstalado la app, o alguien se hace
  /// pasar por él. Se avisa y no se cambia nada hasta que el usuario lo acepte.
  changed,
}

class Contact {
  Contact({
    required this.nodeId,
    required this.signingKey,
    required this.lastSeen,
    required this.hops,
    this.name,
    this.agreementKey,
  });

  final String nodeId;
  Uint8List signingKey;
  Uint8List? agreementKey;
  String? name;
  DateTime lastSeen;
  int hops;

  /// Clave distinta vista después de fijar la buena (pendiente de aceptar).
  Uint8List? pendingKey;

  bool get keyChanged => pendingKey != null;
  String get code => PersonalKeys.fingerprint(signingKey);
  String get displayName => name ?? 'Nodo-${nodeId.substring(0, 4).toUpperCase()}';
}

/// Libreta de contactos de la malla: quién es quién y cuándo se le vio.
class ContactBook {
  final _byNode = <String, Contact>{};
  bool dirty = false;

  Contact? operator [](String nodeId) => _byNode[nodeId];

  /// Del visto más recientemente al más antiguo.
  List<Contact> get all => _byNode.values.toList()..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));

  /// Registra un paquete firmado de [nodeId]. [name] y [agreementKey] solo se
  /// actualizan si la firma es de la clave fijada.
  Trust observe(
    String nodeId,
    Uint8List signingKey, {
    required DateTime at,
    required int hops,
    String? name,
    Uint8List? agreementKey,
  }) {
    dirty = true;
    final c = _byNode[nodeId];
    if (c == null) {
      _byNode[nodeId] = Contact(
        nodeId: nodeId,
        signingKey: signingKey,
        lastSeen: at,
        hops: hops,
        name: _cleanName(name),
        agreementKey: agreementKey,
      );
      return Trust.fresh;
    }
    if (!_same(c.signingKey, signingKey)) {
      c.pendingKey = signingKey;
      return Trust.changed;
    }
    if (!at.isBefore(c.lastSeen)) {
      c
        ..lastSeen = at
        ..hops = hops;
    }
    c.name = _cleanName(name) ?? c.name;
    c.agreementKey = agreementKey ?? c.agreementKey;
    return Trust.known;
  }

  /// El usuario acepta la clave nueva (tras comprobar el código en persona).
  void acceptNewKey(String nodeId) {
    final c = _byNode[nodeId];
    final k = c?.pendingKey;
    if (c == null || k == null) return;
    c
      ..signingKey = k
      ..pendingKey = null
      ..agreementKey = null; // llegará firmada con la clave nueva en el próximo anuncio
    dirty = true;
  }

  static String? _cleanName(String? n) {
    final t = n?.trim();
    if (t == null || t.isEmpty) return null;
    return t.length > 24 ? t.substring(0, 24) : t;
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  String toJson() => jsonEncode({
    for (final c in _byNode.values)
      c.nodeId: {
        'k': base64.encode(c.signingKey),
        if (c.agreementKey != null) 'x': base64.encode(c.agreementKey!),
        if (c.name != null) 'n': c.name,
        's': c.lastSeen.millisecondsSinceEpoch,
        'h': c.hops,
        if (c.pendingKey != null) 'p': base64.encode(c.pendingKey!),
      },
  });

  static ContactBook fromJson(String? json) {
    final book = ContactBook();
    if (json == null) return book;
    try {
      final m = jsonDecode(json) as Map<String, dynamic>;
      for (final MapEntry(key: id, value: v) in m.entries) {
        final e = v as Map<String, dynamic>;
        book._byNode[id] = Contact(
          nodeId: id,
          signingKey: base64.decode(e['k'] as String),
          agreementKey: e['x'] == null ? null : base64.decode(e['x'] as String),
          name: e['n'] as String?,
          lastSeen: DateTime.fromMillisecondsSinceEpoch(e['s'] as int),
          hops: e['h'] as int,
        )..pendingKey = e['p'] == null ? null : base64.decode(e['p'] as String);
      }
    } catch (_) {
      // Datos dañados: se empieza de cero (se volverán a fijar las claves).
    }
    return book;
  }
}
