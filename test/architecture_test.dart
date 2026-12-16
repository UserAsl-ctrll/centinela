import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Hace cumplir la regla que mantiene la app fácil de mantener:
///   - un módulo solo importa `core/` y su propia carpeta;
///   - `core/` no importa módulos ni la interfaz.
void main() {
  final importRe = RegExp(r'''^import\s+['"]([^'"]+)['"]''', multiLine: true);

  Iterable<(File, String)> importsIn(String dir) sync* {
    for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final m in importRe.allMatches(f.readAsStringSync())) {
        yield (f, m.group(1)!);
      }
    }
  }

  test('los módulos no se importan entre sí', () {
    final violations = <String>[];
    for (final module in Directory('lib/modules').listSync().whereType<Directory>()) {
      final name = module.uri.pathSegments.where((s) => s.isNotEmpty).last;
      for (final (file, imp) in importsIn(module.path)) {
        final crossesModule = imp.contains('modules/') && !imp.contains('modules/$name/');
        final upToOtherModule = imp.startsWith('../') && !imp.startsWith('../../core/');
        final intoApp = imp.contains('/app/');
        if (crossesModule || upToOtherModule || intoApp) violations.add('${file.path} → $imp');
      }
    }
    expect(violations, isEmpty, reason: 'Los módulos cooperan por eventos (core/events.dart), no por imports.');
  });

  test('el núcleo no depende de módulos ni de la interfaz', () {
    final violations = [
      for (final (file, imp) in importsIn('lib/core'))
        if (imp.contains('modules/') || imp.contains('app/')) '${file.path} → $imp',
    ];
    expect(violations, isEmpty);
  });
}
