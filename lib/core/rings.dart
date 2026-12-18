import 'events.dart';
import 'geo.dart';

/// Las tres capas de lo que pasa, de dentro afuera: cerca de ti, tu bloque
/// (Europa para quien vive en Bélgica; EE. UU. para quien vive allí) y el
/// mundo. Cada capa se revisa a su ritmo y se lee por separado.
enum Ring {
  near('Cerca de ti'),
  region('Tu región'),
  world('Mundo');

  const Ring(this.label);
  final String label;
}

/// Cómo se reparten las capas para quien vive en cada país.
class RingConfig {
  const RingConfig({required this.nearKm, required this.regionName, required this.region, this.homeIsNear = false});

  /// En un país pequeño, lo de todo el país cuenta como cerca.
  final bool homeIsNear;

  /// Radio de "cerca de ti" (una ciudad y sus alrededores; un estado grande).
  final double nearKm;
  final String regionName;

  /// Países de la capa intermedia.
  final Set<String> region;
}

abstract final class Rings {
  static const _europe = {
    'AT', 'BE', 'BG', 'HR', 'CY', 'CZ', 'DK', 'EE', 'FI', 'FR', 'DE', 'GR', 'HU', 'IE', 'IT', 'LV', 'LT', 'LU', //
    'MT', 'NL', 'PL', 'PT', 'RO', 'SK', 'SI', 'ES', 'SE', 'GB', 'NO', 'CH', 'IS', 'LI', 'UA', 'MD', 'BY', 'RS', //
    'BA', 'ME', 'MK', 'AL', 'XK', 'TR', 'RU', 'MC', 'SM', 'AD', 'VA',
  };

  static const configs = {
    'BE': RingConfig(nearKm: 150, regionName: 'Europa', region: _europe, homeIsNear: true),
    'US': RingConfig(nearKm: 400, regionName: 'Estados Unidos', region: {'US'}),
  };

  /// Sin perfil: el propio país como capa intermedia.
  static RingConfig of(String home) =>
      configs[home] ?? RingConfig(nearKm: 200, regionName: home, region: {home});

  /// Capa de un suceso. Lo que te afecta o está a menos de [RingConfig.nearKm]
  /// es "cerca"; lo de un país de tu bloque (o de tu país) es "región".
  static Ring ringOf(WorldItem i, String home, {GeoPoint? here}) {
    final c = of(home);
    if (i.affectsYou) return Ring.near;
    final km = i.distanceKm ?? (here != null && i.point != null ? Geo.distanceM(here, i.point!) / 1000 : null);
    if (km != null && km <= c.nearKm) return Ring.near;
    if (c.homeIsNear && i.country == home) return Ring.near;
    if (i.country != null && (i.country == home || c.region.contains(i.country))) return Ring.region;
    return Ring.world;
  }
}
