import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Hace cumplir la regla que mantiene la app fácil de mantener:
///   - un módulo solo importa `core/` y su propia carpeta (y subcarpetas);
///   - `core/` no importa módulos ni la interfaz.
void main() {
  final importRe = RegExp(r'''^import\s+['"]([^'"]+)['"]''', multiLine: true);
  final libDir = Directory('lib').absolute.uri;

  /// Ruta del import relativa a lib/ (p. ej. `modules/mesh/router.dart`), o
  /// null si es un paquete externo o de Dart.
  String? resolve(File from, String imp) {
    if (imp.startsWith('dart:')) return null;
    if (imp.startsWith('package:')) {
      return imp.startsWith('package:centinela/') ? imp.substring('package:centinela/'.length) : null;
    }
    final target = from.absolute.uri.resolve(imp);
    return target.path.substring(libDir.path.length);
  }

  Iterable<(File, String, String)> importsIn(String dir) sync* {
    for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final m in importRe.allMatches(f.readAsStringSync())) {
        final target = resolve(f, m.group(1)!);
        if (target != null) yield (f, m.group(1)!, target);
      }
    }
  }

  test('los módulos no se importan entre sí ni importan la interfaz', () {
    final violations = <String>[];
    for (final module in Directory('lib/modules').listSync().whereType<Directory>()) {
      final name = module.uri.pathSegments.where((s) => s.isNotEmpty).last;
      for (final (file, imp, target) in importsIn(module.path)) {
        final ok = target.startsWith('core/') || target.startsWith('modules/$name/');
        if (!ok) violations.add('${file.path} → $imp');
      }
    }
    expect(violations, isEmpty, reason: 'Los módulos cooperan por eventos (core/events.dart), no por imports.');
  });

  test('el núcleo no depende de módulos ni de la interfaz', () {
    final violations = [
      for (final (file, imp, target) in importsIn('lib/core'))
        if (!target.startsWith('core/')) '${file.path} → $imp',
    ];
    expect(violations, isEmpty);
  });

  test('la regla detecta una violación (control del propio test)', () {
    final probe = File('lib/modules/mesh/x.dart');
    expect(resolve(probe, '../radar_ble/radar_ble_module.dart'), 'modules/radar_ble/radar_ble_module.dart');
    expect(resolve(probe, 'lora/lora_transport.dart'), 'modules/mesh/lora/lora_transport.dart');
  });
}
