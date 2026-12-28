import 'dart:io';

import 'package:centinela/core/rule_quality.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/osint/engine/casebook.dart';
import 'package:centinela/modules/osint/engine/quietbook.dart';
import 'package:centinela/modules/osint/engine/retro.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hay épocas tranquilas de sobra, cada una con su fuente', () {
    expect(Quietbook.all.length, greaterThanOrEqualTo(20));
    expect({for (final q in Quietbook.all) q.id}.length, Quietbook.all.length);
    for (final q in Quietbook.all) {
      expect(q.sources, isNotEmpty, reason: q.id);
      expect(q.sources.every((s) => s.url!.startsWith('https://')), isTrue, reason: q.id);
      expect(q.how, isNotEmpty, reason: q.id);
    }
    expect(Casebook.cases.length, greaterThanOrEqualTo(14));
  });

  test('los números de RuleQuality son los que da el motor', () {
    final got = {for (final r in Retro.table()) r.ruleId: (hits: r.hits, n: r.alarms)};
    expect(got, RuleQuality.measured);
  });

  test('ninguna regla por debajo del 95 % puede sonar', () {
    for (final q in RuleQuality.all) {
      if (q.maySound) {
        expect(q.precision, greaterThanOrEqualTo(RuleQuality.target), reason: q.ruleId);
        expect(q.n, greaterThanOrEqualTo(RuleQuality.minN), reason: q.ruleId);
      }
      expect(q.low! <= q.precision! && q.precision! <= q.high!, isTrue, reason: q.ruleId);
    }
    expect(RuleQuality.of('foresight:very_likely').maySound, isFalse, reason: '1 de 1 no demuestra nada');
    expect(RuleQuality.of('foresight:possible').maxTier, ActionTier.watch);
    expect(RuleQuality.of('family:4').maySound, isFalse);
    expect(RuleQuality.of('tension:BE').summary, contains('sin medir'));
    expect(RuleQuality.of('world:near:cap:1').maxTier, ActionTier.official);
    expect(RuleQuality.of('watch:news:1').maySound, isTrue, reason: 'cuenta un hecho; el mostrador pide dos orígenes');
  });

  test('docs/RETROCESO.md está al día', () {
    final file = File('docs/RETROCESO.md');
    final want = Retro.markdown();
    final have = file.existsSync() ? file.readAsStringSync() : '';
    // Para copiarlo del registro de la CI cuando cambie el motor.
    if (have.trim() != want.trim()) {
      stdout
        ..writeln('RETROCESO>>>')
        ..writeln(want)
        ..writeln('<<<RETROCESO');
    }
    expect(have.trim(), want.trim(), reason: 'copia el texto que sale arriba en docs/RETROCESO.md');
  });
}
