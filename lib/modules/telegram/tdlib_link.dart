import 'package:tdlib/td_raw.dart';

import 'telegram_module.dart';

/// [TgLink] sobre TDLib de verdad (paquete `tdlib`, que trae `libtdjson` para
/// Android). Un solo cliente: una cuenta.
class TdlibLink implements TgLink {
  TdlibLink._(this._client);
  final TdClient _client;

  static Future<TgLink> open() async {
    // Nivel de registro 1: solo errores (más gasta CPU y disco).
    final tdlib = await Tdlib.start(logVerbosityLevel: 1);
    return TdlibLink._(tdlib.createClient());
  }

  @override
  Stream<Map<String, dynamic>> get updates => _client.raw.updates;

  @override
  Future<Map<String, dynamic>> invoke(Map<String, dynamic> request) => _client.raw.invoke(request);

  @override
  Future<void> close() => _client.close();
}
