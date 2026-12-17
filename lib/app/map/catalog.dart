import 'dart:convert';
import 'dart:typed_data';

import '../../core/geo.dart';
import 'world_map.dart';

/// Catálogo público de paquetes de zona (`catalogo.json`), servido desde
/// Cloudflare junto a los propios `.cwp`. Lo genera
/// `tool/trailpack/build_catalog.py` y se publica con `tool/trailpack/publicar.md`.
///
/// ```json
/// {"version": 1, "packs": [
///   {"id": "cabo_de_gata", "name": "Cabo de Gata", "bbox": [w, s, e, n],
///    "bytes": 427845, "date": "2026-12-17", "url": "packs/cabo_de_gata.cwp"}
/// ]}
/// ```
///
/// `url` puede ser relativa al catálogo. Solo se aceptan enlaces https.
class PackCatalog {
  const PackCatalog(this.entries);

  /// Dirección del catálogo oficial.
  static final defaultUrl = Uri.parse('https://centinela-mapas.omkdevelopers.workers.dev/catalogo.json');

  final List<CatalogEntry> entries;

  /// Nunca lanza otra cosa que [FormatException]. Ignora las entradas
  /// incompletas (un catálogo nuevo con campos de más sigue funcionando).
  static PackCatalog parse(Uint8List bytes, Uri base) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on Object {
      throw const FormatException('El catálogo no se puede leer.');
    }
    if (json is! Map || json['packs'] is! List) throw const FormatException('El catálogo no se puede leer.');
    final out = <CatalogEntry>[];
    for (final e in json['packs'] as List) {
      if (e is! Map) continue;
      try {
        final url = base.resolve(e['url'] as String);
        if (url.scheme != 'https') continue;
        out.add(
          CatalogEntry(
            id: e['id'] as String,
            info: PackInfo.fromJson(e.cast<String, Object?>()),
            bytes: (e['bytes'] as num).toInt(),
            url: url,
          ),
        );
      } on Object {
        continue;
      }
    }
    return PackCatalog(out);
  }

  /// Las zonas donde estoy primero; después, de la más cercana a la más lejana.
  List<CatalogEntry> sortedFor(GeoPoint? here) {
    final list = [...entries];
    if (here == null) return list..sort((a, b) => a.info.name.compareTo(b.info.name));
    double score(CatalogEntry e) => e.info.covers(here) ? -1 : Geo.distanceM(here, e.info.center);
    return list..sort((a, b) => score(a).compareTo(score(b)));
  }
}

class CatalogEntry {
  const CatalogEntry({required this.id, required this.info, required this.bytes, required this.url});
  final String id;
  final PackInfo info;
  final int bytes;
  final Uri url;
}
