import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/saber/chat.dart';
import 'package:centinela/core/saber/grounding.dart';
import 'package:centinela/modules/ai/search_prompt.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test/core/saber/saber_test.dart' as s;

const extra = ['¿cuántas gotas de lejía echo por litro?', '¿cuánto tiempo pongo la quemadura bajo el agua?', '¿a qué temperatura cocino el pollo?', '¿cuándo planto patatas?', '¿puedo aflojar el torniquete?', '¿cuántos días espero para salir tras una bomba nuclear?', '¿cuánta agua necesito al día?', '¿cuántos metros dejo entre el pozo y la fosa?', '¿se puede comer nieve?', '¿cómo hago un nudo corredizo?', '¿cómo me protejo de los mosquitos?', '¿cómo hago una hamaca?', '¿cuánto pesa una mochila para una mujer?', '¿por qué no hay que beber agua de mar?', 'cómo hago unas raquetas de nieve', 'cómo se castra una colmena', 'cómo se construye un gallinero', '¿cómo se construye una balsa?', '¿cuánto dura el agua embotellada?', '¿puedo comer esta seta roja?', 'cuánta sal lleva el jamón',
  '¿qué hago si me quedo sin comida en el monte?', '¿puedo beber mi orina?', 'cuántas gallinas necesito para una familia',
  '¿cómo sé si un hielo aguanta?', 'mi vecino tiene fiebre y tos', 'cómo se hace una camilla con una manta', 'qué temperatura mata las bacterias de la carne'];

void main() {
  test('eval', () {
    final f = File('/tmp/resp.json');
    final qs = [...s.questions.keys.toList().asMap().entries.where((e) => e.key % 3 == 0).map((e) => e.value), ...extra];
    if (!f.existsSync()) {
      final out = [
        for (final q in qs)
          if (SkillAnswer.of(s.index, q) case final a when a.wantsAi)
            {'q': q, 'system': SearchPrompt.strictSystem, 'user': SearchPrompt.user(q, SearchPrompt.evidence(a.docs, query: q, strict: true))},
      ];
      File('/tmp/preg.json').writeAsStringSync(jsonEncode(out));
      return;
    }
    final b = StringBuffer();
    var lines = 0, dropped = 0, nulls = 0;
    for (final r in (jsonDecode(f.readAsStringSync()) as List).cast<Map<String, dynamic>>()) {
      final a = SkillAnswer.of(s.index, r['q'] as String);
      final text = r['a'] as String;
      final g = Grounding.check(text, [for (final d in a.evidence) '${d.title}. ${d.text}']);
      lines += g.lines.length;
      dropped += g.dropped.length;
      final v = a.verify(text);
      if (v == null) nulls++;
      b.writeln('## ${r['q']}  [${a.evidence.map((d) => d.title).join(' | ')}] ${r['s']} s');
      b.writeln(text);
      b.writeln('--- queda (${v == null ? 'NO SE ENSEÑA' : v.lines.length}):');
      for (final l in v?.lines ?? const <GroundedLine>[]) {
        b.writeln('  + ${l.text} ${l.refs}');
      }
      for (final d in g.dropped) {
        b.writeln('  - ${d.text}  «${d.why}»');
      }
    }
    b.writeln('TOTAL frases=$lines quitadas=$dropped sin resumen=$nulls');
    File('/tmp/out/eval.txt').writeAsStringSync('$b');
  });
}
