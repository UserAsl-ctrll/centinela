/// Países: nombre en español e inglés y un punto central (del mapa de fronteras de la app,
/// `assets/emergency/paises.bin`, centro del trozo más grande). Generado con
/// `tool/countries/build_countries.py`; no editar a mano.
///
/// Sirve para situar en el mapa y medir la distancia a lo que las fuentes dan por país
/// (avisos de embajadas, zonas de conflicto, monedas), no para fronteras exactas.
library;

import 'geo.dart';

typedef Country = ({String code, String name, String english, GeoPoint center});

abstract final class Countries {
  static const _data = <String, (String, String, double, double)>{
/*DATA*/
  };

  /// Códigos FIPS 10-4 (los del Departamento de Estado) a ISO 3166.
  static const _fips = <String, String>{
/*FIPS*/
  };

  static Country? byCode(String iso2) {
    final c = iso2.toUpperCase();
    final v = _data[c];
    return v == null ? null : (code: c, name: v.$1, english: v.$2, center: GeoPoint(v.$3, v.$4));
  }

  static Country? byFips(String fips) {
    final iso = _fips[fips.toUpperCase()];
    return iso == null ? null : byCode(iso);
  }

  static final _byEnglish = {for (final e in _data.entries) _norm(e.value.$2): e.key};

  /// Por el nombre en inglés ("Saudi Arabia", "the Russian Federation").
  static Country? byEnglishName(String name) {
    final n = _norm(name);
    final c = _byEnglish[n] ?? _aliases[n];
    return c == null ? null : byCode(c);
  }

  /// Países que nombra un texto en inglés ("Will the U.S. invade Iran…?"), sin repetir.
  static List<Country> mentionedIn(String text) {
    final t = ' ${_norm(text).replaceAll(RegExp(r"[^a-z ]"), ' ')} ';
    final out = <String>{};
    for (final e in [..._byEnglish.entries, ..._aliases.entries]) {
      if (e.key.length >= 4 && t.contains(' ${e.key} ')) out.add(e.value);
    }
    if (t.contains(' u s ')) out.add('US');
    return [for (final c in out) ?byCode(c)];
  }

  static const _aliases = <String, String>{
    'russian federation': 'RU',
    'russia': 'RU',
    'iran': 'IR',
    'syria': 'SY',
    'burma': 'MM',
    'turkey': 'TR',
    'turkiye': 'TR',
    'north korea': 'KP',
    'south korea': 'KR',
    'gaza': 'PS',
    'west bank': 'PS',
    'palestine': 'PS',
    'vietnam': 'VN',
    'laos': 'LA',
    'czech republic': 'CZ',
    'ivory coast': 'CI',
    'democratic republic of congo': 'CD',
    'republic of congo': 'CG',
    'united states': 'US',
    'usa': 'US',
    'uk': 'GB',
    'united kingdom': 'GB',
    'taiwan': 'TW',
    'israel': 'IL',
    'china': 'CN',
  };

  static String _norm(String s) =>
      s.toLowerCase().trim().replaceFirst(RegExp(r'^the '), '').replaceAll(RegExp(r'\s+'), ' ');
}
