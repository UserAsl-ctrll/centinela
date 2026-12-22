import 'dart:io';

import 'package:centinela/modules/watch/net.dart';
import 'package:flutter_test/flutter_test.dart';

/// Una cabecera HTTP con caracteres fuera de ASCII hace que Dart rechace la
/// petición antes de enviarla. Así se quedó el vigía sin datos: que no vuelva.
void main() {
  bool ascii(String s) => s.codeUnits.every((c) => c >= 0x20 && c < 0x7f);

  test('el User-Agent del vigía es ASCII', () {
    expect(ascii(HttpWatchNet.userAgent), isTrue);
  });

  test('ningún User-Agent del código lleva acentos', () {
    final re = RegExp(r'''userAgent\s*=\s*'([^']*)'|userAgentHeader,\s*'([^']*)'|'User-Agent':\s*'([^']*)'|userAgent\s*=\s*"([^"]*)"''');
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in re.allMatches(f.readAsStringSync())) {
        final v = m.group(1) ?? m.group(2) ?? m.group(3) ?? m.group(4) ?? '';
        if (!ascii(v)) bad.add('${f.path}: $v');
      }
    }
    expect(bad, isEmpty);
  });

  test('una petición real del vigía sale con su cabecera', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? seen;
    server.listen((r) {
      seen = r.headers.value(HttpHeaders.userAgentHeader);
      r.response
        ..write('ok')
        ..close();
    });
    final got = await HttpWatchNet().text(Uri.parse('http://127.0.0.1:${server.port}/'));
    await server.close(force: true);
    expect(got, 'ok');
    expect(seen, HttpWatchNet.userAgent);
  });
}
