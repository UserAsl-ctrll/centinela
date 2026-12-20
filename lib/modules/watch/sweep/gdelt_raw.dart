import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../core/countries.dart';

/// Una fila del fichero de eventos de GDELT 2.0 (61 columnas separadas por
/// tabulador, sin cabecera; ver el codebook de eventos 2.0).
class GdeltRow {
  const GdeltRow({
    required this.id,
    required this.root,
    required this.code,
    required this.fips,
    required this.url,
    this.quad = 0,
    this.goldstein = 0,
    this.mentions = 0,
    this.sources = 0,
    this.articles = 0,
    this.tone = 0,
    this.geoType = 0,
    this.place = '',
    this.lat,
    this.lon,
    this.added,
    this.actor1 = '',
    this.actor2 = '',
  });
  final String id;

  /// Raíz CAMEO de 2 cifras ("14") y código completo ("145").
  final String root;
  final String code;

  /// País del suceso en FIPS 10-4 (ActionGeo_CountryCode).
  final String fips;
  final String url;
  final int quad;
  final double goldstein;
  final int mentions;
  final int sources;
  final int articles;
  final double tone;

  /// 1 país, 2 estado de EE. UU., 3 ciudad de EE. UU., 4 ciudad mundial, 5 región.
  final int geoType;
  final String place;
  final double? lat;
  final double? lon;
  final DateTime? added;

  /// Países de los actores (CAMEO, 3 letras).
  final String actor1;
  final String actor2;

  String? get iso => GdeltRaw.isoOfFips(fips);
}

abstract final class GdeltRaw {
  /// HTTPS: Android no deja salir por HTTP sin cifrar.
  static const base = 'https://data.gdeltproject.org/gdeltv2/';
  static final lastUpdate = Uri.parse('${base}lastupdate.txt');

  /// Columnas (0-based) del export de eventos 2.0.
  static const colId = 0, colActor1Country = 7, colActor2Country = 17, colCode = 26, colRoot = 28;
  static const colQuad = 29, colGoldstein = 30, colMentions = 31, colSources = 32, colArticles = 33, colTone = 34;
  static const colGeoType = 51, colPlace = 52, colFips = 53, colLat = 56, colLon = 57, colAdded = 59, colUrl = 60;
  static const columns = 61;

  /// GDELT usa códigos FIPS propios que no están en la tabla general.
  static const _extraFips = {'WE': 'PS', 'GZ': 'PS', 'OS': 'XX'};

  static String? isoOfFips(String fips) {
    if (fips.isEmpty) return null;
    final f = fips.toUpperCase();
    final extra = _extraFips[f];
    if (extra != null) return extra == 'XX' ? null : extra;
    return Countries.byFips(f)?.code;
  }

  /// La URL del último fichero de eventos (en HTTPS), de lastupdate.txt.
  static Uri? exportFrom(String lastUpdateText) {
    for (final line in const LineSplitter().convert(lastUpdateText)) {
      final parts = line.trim().split(RegExp(r'\s+'));
      if (parts.isEmpty) continue;
      final url = parts.last;
      if (!url.endsWith('.export.CSV.zip')) continue;
      return Uri.tryParse(url.replaceFirst(RegExp(r'^http://'), 'https://'));
    }
    return null;
  }

  /// La hora de una rebanada a partir de su URL (YYYYMMDDHHMMSS.export.CSV.zip).
  static DateTime? sliceOf(String url) {
    final m = RegExp(r'(\d{14})\.export\.CSV\.zip').firstMatch(url);
    return m == null ? null : parseStamp(m.group(1)!);
  }

  static DateTime? parseStamp(String s) {
    if (s.length < 14) return null;
    final y = int.tryParse(s.substring(0, 4));
    final mo = int.tryParse(s.substring(4, 6));
    final d = int.tryParse(s.substring(6, 8));
    final h = int.tryParse(s.substring(8, 10));
    final mi = int.tryParse(s.substring(10, 12));
    final se = int.tryParse(s.substring(12, 14));
    if ([y, mo, d, h, mi, se].contains(null)) return null;
    return DateTime.utc(y!, mo!, d!, h!, mi!, se!);
  }

  /// Rebanada de 15 minutos que contiene [t] (redondeada hacia abajo).
  static DateTime floor(DateTime t) {
    final u = t.toUtc();
    return DateTime.utc(u.year, u.month, u.day, u.hour, u.minute - u.minute % 15);
  }

  static String stamp(DateTime t) {
    final u = t.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}${two(u.hour)}${two(u.minute)}${two(u.second)}';
  }

  static Uri slice(DateTime t) => Uri.parse('$base${stamp(floor(t))}.export.CSV.zip');

  /// Descomprime y lee las filas (el ZIP trae un único CSV).
  static List<GdeltRow> parseZip(Uint8List bytes) {
    final arch = ZipDecoder().decodeBytes(bytes);
    final out = <GdeltRow>[];
    for (final f in arch.files) {
      if (!f.isFile) continue;
      out.addAll(parseCsv(utf8.decode(f.content, allowMalformed: true)));
    }
    return out;
  }

  static List<GdeltRow> parseCsv(String text) {
    final out = <GdeltRow>[];
    for (final line in const LineSplitter().convert(text)) {
      if (line.isEmpty) continue;
      final c = line.split('\t');
      if (c.length < columns) continue;
      final root = c[colRoot].trim();
      final url = c[colUrl].trim();
      if (root.isEmpty || url.isEmpty) continue;
      out.add(
        GdeltRow(
          id: c[colId],
          root: root.padLeft(2, '0'),
          code: c[colCode].trim(),
          fips: c[colFips].trim(),
          url: url,
          quad: int.tryParse(c[colQuad]) ?? 0,
          goldstein: double.tryParse(c[colGoldstein]) ?? 0,
          mentions: int.tryParse(c[colMentions]) ?? 0,
          sources: int.tryParse(c[colSources]) ?? 0,
          articles: int.tryParse(c[colArticles]) ?? 0,
          tone: double.tryParse(c[colTone]) ?? 0,
          geoType: int.tryParse(c[colGeoType]) ?? 0,
          place: c[colPlace].trim(),
          lat: double.tryParse(c[colLat]),
          lon: double.tryParse(c[colLon]),
          added: parseStamp(c[colAdded].trim()),
          actor1: c[colActor1Country].trim(),
          actor2: c[colActor2Country].trim(),
        ),
      );
    }
    return out;
  }

  /// Dominio sin www.
  static String domain(String url) {
    final h = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  /// Un título legible a partir del enlace (el fichero no trae titulares):
  /// "/news/france-protests-turn-violent-in-paris-1234.html" →
  /// "France protests turn violent in paris".
  static String titleFromUrl(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
    var best = '';
    for (final s in segs.reversed) {
      var t = s.replaceAll(RegExp(r'\.(html?|php|aspx?|cms|shtml)$', caseSensitive: false), '');
      t = t.replaceAll(RegExp(r'[-_+]+'), ' ').replaceAll(RegExp(r'\b[0-9a-f]{6,}\b|\b\d+\b'), ' ');
      t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.split(' ').length >= 3) {
        best = t;
        break;
      }
      if (best.isEmpty && t.length > best.length) best = t;
    }
    if (best.split(' ').length < 2) return domain(url);
    return best[0].toUpperCase() + best.substring(1);
  }
}
