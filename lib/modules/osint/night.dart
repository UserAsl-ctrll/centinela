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

  /// Imágenes por vuelta, como mucho.
  static const perSweep = 48;

  static String seriesId(String cc) => 'nl:$cc';

  /// Qué capitales mirar: las de los países con atención o más, y la de casa.
  static List<String> targets(WarningBoard? board, String home) => {
    home,
    ...?board?.countries.where((c) => c.level.index >= WarningLevel.attention.index).map((c) => c.code),
  }.where(Capitals.all.containsKey).take(maxCities).toList();

  /// Lado de la caja: 60 km cubren el área metropolitana y, a 500 m por
  /// píxel, dan 120 píxeles reales.
  static const boxKm = 60.0;

  /// Siempre la misma capa, para que lo normal sea comparable: Black Marble
  /// de NOAA-21, sin nubes ni luna, que llega al día siguiente.
  static const layer = Gibs.nightLights;

  /// La imagen de hace [ago] noches (1: anoche; el día de ayer en UTC),
  /// pedida a su resolución nativa: más píxeles no añaden detalle.
  static Uri image(String cc, DateTime now, {int ago = 1}) {
    final (_, lat, lon) = Capitals.all[cc]!;
    final px = Gibs.pixels(layer, boxKm, min: 64) ?? 64;
    return Gibs.wms(layer, lat, lon, now.subtract(Duration(days: ago)), km: boxKm, size: px, png: true);
  }

  /// Noches que faltan por medir, de la más nueva a la más vieja: la NASA
  /// guarda las anteriores, así que lo normal se aprende el primer día.
  static List<int> missing(SeriesBook book, String cc, DateTime now) {
    final today = SeriesBook.dayOf(now) - 1;
    final v = book.aligned(seriesId(cc), today - nights + 1, today);
    return [
      for (var i = v.length - 1; i >= 0; i--)
        if (v[i] == null) v.length - i,
    ];
  }

  static void record(SeriesBook book, String cc, DateTime now, double value, {int ago = 1}) => book.put(
    SeriesMeta(id: seriesId(cc), label: 'Luces de noche: ${Capitals.all[cc]?.$1 ?? cc}', feed: 'night', country: cc),
    now.subtract(Duration(days: ago)),
    value,
  );

  /// Indicadores: ciudades a oscuras dos noches seguidas.
  static Map<String, WarningIndicator> indicators(SeriesBook book, DateTime now) {
    final out = <String, WarningIndicator>{};
    final today = SeriesBook.dayOf(now) - 1;
    for (final MapEntry(key: cc, value: (city, lat, lon)) in Capitals.all.entries) {
      // Acaba en la última noche publicada (hasta 3 de retraso).
      final end = [for (var d = today; d > today - 3; d--) d].where((d) => book.aligned(seriesId(cc), d, d).single != null).firstOrNull;
      if (end == null) continue;
      final v = book.aligned(seriesId(cc), end - nights + 1, end);
      final f = NightLights.darkening(v);
      if (f == null) continue;
      out[cc] = WarningIndicator(
        dim: WarningDim.internal,
        label: 'Luces de $city al ${(f * 100).round()} % de lo normal dos noches seguidas',
        detail: 'Visto desde el satélite VIIRS: puede ser un apagón (ataques a la red, cortes). Compruébalo en la imagen.',
        url: Gibs.worldview(lat, lon, now.subtract(Duration(days: today - end + 1)), layer: layer).toString(),
      );
    }
    return out;
  }
}
