import '../../core/imagery.dart';
import '../../core/warning.dart';
import 'engine/series.dart';

/// Mide cuánta luz hay en un recorte de satélite (0 a 1), o null si el
/// satélite no pasó o la imagen viene vacía. La pone la app (decodifica la
/// imagen con el motor gráfico); en las pruebas, una falsa.
abstract class NightProbe {
  Future<double?> brightness(Uri image);
}

/// Luces de noche de las capitales de los países que el tablero vigila.
abstract final class NightWatch {
  static const maxCities = 8;
  static const nights = 16;

  static String seriesId(String cc) => 'nl:$cc';

  /// Qué capitales mirar: las de los países con atención o más, y la de casa.
  static List<String> targets(WarningBoard? board, String home) => {
    home,
    ...?board?.countries.where((c) => c.level.index >= WarningLevel.attention.index).map((c) => c.code),
  }.where(Capitals.all.containsKey).take(maxCities).toList();

  /// Lado de la caja: 60 km cubren el área metropolitana y, a 750 m por
  /// píxel (VIIRS ENCC), dan ~80 píxeles reales.
  static const boxKm = 60.0;

  /// Para medir se usa la capa diaria casi en tiempo real (ENCC): siempre la
  /// misma, para que la línea base sea comparable. La de huecos rellenos
  /// (Black Marble) llega con días de retraso y solo se usa para mirar.
  static const layer = Gibs.nightLightsRaw;

  /// La imagen de anoche (VIIRS pasa de madrugada; el día de ayer en UTC),
  /// pedida a su resolución nativa: más píxeles no añaden detalle.
  static Uri image(String cc, DateTime now) {
    final (_, lat, lon) = Capitals.all[cc]!;
    final px = Gibs.pixels(layer, boxKm, min: 64) ?? 64;
    return Gibs.wms(layer, lat, lon, now.subtract(const Duration(days: 1)), km: boxKm, size: px, png: true);
  }

  static void record(SeriesBook book, String cc, DateTime now, double value) => book.put(
    SeriesMeta(id: seriesId(cc), label: 'Luces de noche: ${Capitals.all[cc]?.$1 ?? cc}', feed: 'night', country: cc),
    now.subtract(const Duration(days: 1)),
    value,
  );

  /// Indicadores: ciudades a oscuras dos noches seguidas.
  static Map<String, WarningIndicator> indicators(SeriesBook book, DateTime now) {
    final out = <String, WarningIndicator>{};
    final today = SeriesBook.dayOf(now) - 1;
    for (final MapEntry(key: cc, value: (city, lat, lon)) in Capitals.all.entries) {
      final v = book.aligned(seriesId(cc), today - nights + 1, today);
      final f = NightLights.darkening(v);
      if (f == null) continue;
      out[cc] = WarningIndicator(
        dim: WarningDim.internal,
        label: 'Luces de $city al ${(f * 100).round()} % de lo normal dos noches seguidas',
        detail: 'Visto desde el satélite VIIRS: apagón (ataques a la red, cortes) o nubes. Compruébalo en la imagen.',
        url: Gibs.worldview(lat, lon, now.subtract(const Duration(days: 1)), layer: layer).toString(),
      );
    }
    return out;
  }
}
