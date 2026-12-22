/// Una fuente de alta resolución: un marketplace de pago (SkyFi) o un
/// programa de datos abiertos (Umbra, Capella, Satellogic EarthView).
///
/// La misma interfaz que define el centro de alta resolución; se declara aquí
/// hasta que llegue a esta rama y luego se une con la suya.
library;

import '../../../core/imint.dart';
import '../../../core/vhr.dart';

abstract interface class VhrSource {
  /// Identificador corto («skyfi», «open»…).
  String get id;

  /// true si la fuente cobra por imagen.
  bool get paid;

  /// Las imágenes de archivo que cubren el sitio (consulta gratuita).
  Future<List<VhrCandidate>> search(ImintSite site);

  /// Baja (o compra) la imagen, la recorta al recuadro y la guarda en el móvil.
  Future<VhrImage> fetch(VhrCandidate candidate, VhrAoi aoi);
}
