import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../modules/osint/night.dart';

/// Descarga el recorte nocturno y mide su luz con el motor gráfico del
/// móvil (sin dependencias nuevas).
class FlutterNightProbe implements NightProbe {
  FlutterNightProbe({this.timeout = const Duration(seconds: 25)});
  final Duration timeout;

  @override
  Future<double?> brightness(Uri image) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(image).timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200 || !(res.headers.contentType?.primaryType == 'image')) {
        await res.drain<void>().catchError((_) {});
        return null;
      }
      final b = BytesBuilder(copy: false);
      await res.forEach(b.add).timeout(timeout);
      final codec = await ui.instantiateImageCodec(b.takeBytes());
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      codec.dispose();
      return data == null ? null : luminance(data.buffer.asUint8List());
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Luz media (0–1) de los píxeles con dato; null si más de la mitad
  /// viene vacía (el satélite no pasó por ahí).
  static double? luminance(Uint8List rgba) {
    var sum = 0.0;
    var seen = 0;
    final n = rgba.length ~/ 4;
    for (var i = 0; i < n; i++) {
      final o = i * 4;
      if (rgba[o + 3] == 0) continue;
      seen++;
      sum += (0.299 * rgba[o] + 0.587 * rgba[o + 1] + 0.114 * rgba[o + 2]) / 255;
    }
    if (n == 0 || seen < n / 2) return null;
    return sum / seen;
  }
}
