import 'package:connectivity_plus/connectivity_plus.dart';

/// ¿Sale la conexión por una red sin medir (wifi o cable)? Lo usa el vigía
/// por satélite para su tope diario de datos: 300 MB con wifi y 25 MB con
/// datos móviles.
///
/// Con connectivity_plus (BSD-3), que solo dice por qué radio sale: un móvil
/// compartiendo datos por wifi cuenta como wifi. Si no se sabe, se da por
/// medida (el tope pequeño).
class NetworkKind {
  NetworkKind({Future<List<ConnectivityResult>> Function()? check})
    : _check = check ?? (() => Connectivity().checkConnectivity());

  final Future<List<ConnectivityResult>> Function() _check;

  Future<bool> unmetered() async {
    try {
      return isUnmetered(await _check());
    } catch (_) {
      return false;
    }
  }

  /// Wifi o cable, y no a la vez datos móviles.
  static bool isUnmetered(List<ConnectivityResult> r) =>
      (r.contains(ConnectivityResult.wifi) || r.contains(ConnectivityResult.ethernet)) &&
      !r.contains(ConnectivityResult.mobile);
}
