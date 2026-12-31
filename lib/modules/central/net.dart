import 'dart:async';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// De dónde se baja el paquete.
abstract class CentralNet {
  Future<List<int>> get(String name, {required int maxBytes});
}

/// La central vive en la rama `datos` del repositorio: archivos sueltos detrás
/// de la red de reparto de GitHub, sin cuenta ni clave.
class HttpCentralNet implements CentralNet {
  HttpCentralNet({Uri? base, this.timeout = const Duration(seconds: 15)}) : base = base ?? home;

  static final home = Uri.parse('https://raw.githubusercontent.com/UserAsl-ctrll/centinela/datos/');
  final Uri base;
  final Duration timeout;

  @override
  Future<List<int>> get(String name, {required int maxBytes}) async {
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'Centinela/1.0';
    try {
      final req = await client.getUrl(base.resolve(name)).timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        await res.drain<void>().catchError((_) {});
        throw HttpException('La central ha contestado ${res.statusCode}.');
      }
      final out = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(timeout)) {
        out.add(chunk);
        if (out.length > maxBytes) throw const HttpException('La central ha mandado algo demasiado grande.');
      }
      return out.takeBytes();
    } on SocketException {
      throw const HttpException('Sin conexión con la central.');
    } on TimeoutException {
      throw const HttpException('La central tarda en contestar.');
    } finally {
      client.close(force: true);
    }
  }
}

/// Lo último recibido, para abrir al momento y sin red.
abstract class CentralDisk {
  Future<List<int>?> read(String name);
  Future<void> write(String name, List<int> bytes);
}

class MemoryCentralDisk implements CentralDisk {
  final files = <String, List<int>>{};
  @override
  Future<List<int>?> read(String name) async => files[name];
  @override
  Future<void> write(String name, List<int> bytes) async => files[name] = bytes;
}

class FileCentralDisk implements CentralDisk {
  Future<File> _file(String name) async => File('${(await getApplicationSupportDirectory()).path}/central/$name');

  @override
  Future<List<int>?> read(String name) async {
    final f = await _file(name);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> write(String name, List<int> bytes) async {
    final f = await _file(name);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }
}
