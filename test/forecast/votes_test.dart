import 'dart:convert';

import 'package:centinela/core/events.dart';
import 'package:centinela/core/rule_quality.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/core/watch.dart' show AlertFeedback;
import 'package:centinela/modules/desk/desk_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var now = DateTime.utc(2026, 12, 23, 10);
  setUp(() => RuleQuality.loweredFamilies = const {});
  tearDown(() => RuleQuality.loweredFamilies = const {});

  Alert a(String rule, {AlertLevel level = AlertLevel.warning, int origins = 2, bool authority = false, bool official = false}) => Alert(
    source: 't',
    at: now,
    ruleId: rule,
    level: level,
    title: rule,
    body: '',
    origins: origins,
    authority: authority,
    official: official,
  );
  DeskLogic desk() => DeskLogic(now: () => now, local: (t) => t, perDay: 50);

  test('una deducción sin demostrar no suena aunque junte dos orígenes', () {
    final d = desk().onAlert(a('family:4', level: AlertLevel.critical)).single;
    expect(d.sound, isFalse);
    expect(d.tier, ActionTier.prepare);
    expect(d.why.join(), contains('deducción'));
  });

  test('lo oficial y lo corroborado suenan como siempre', () {
    final l = desk();
    expect(l.onAlert(a('family:4', level: AlertLevel.critical, official: true, authority: true)).single.sound, isTrue);
    expect(l.onAlert(a('watch:news:1')).single.sound, isTrue);
  });

  test('cinco votos con mayoría de ruido bajan la regla; se guarda, y a los 90 días se olvida', () {
    final l = desk();
    for (var i = 0; i < 5; i++) {
      expect(l.onAlert(a('watch:news:$i')).single.sound, isTrue, reason: 'aún no');
      l.onFeedback('news:$i', i == 0 ? AlertFeedback.useful : AlertFeedback.noise);
    }
    expect(RuleQuality.loweredFamilies, {'watch:news'});
    expect(RuleQuality.of('watch:news:9').maxTier, ActionTier.prepare);
    final quiet = l.onAlert(a('watch:news:9')).single;
    expect(quiet.sound, isFalse);
    expect(quiet.why.join(), contains('ruido'));
    expect(l.onAlert(a('watch:east:1')).single.sound, isTrue, reason: 'las demás, igual');

    RuleQuality.loweredFamilies = const {};
    desk().load(jsonDecode(jsonEncode(l.toJson())));
    expect(RuleQuality.loweredFamilies, {'watch:news'}, reason: 'sobrevive a un reinicio');

    now = now.add(const Duration(days: 91));
    l.tick();
    expect(RuleQuality.loweredFamilies, isEmpty);
  });

  test('votar cinco veces lo mismo es un voto', () {
    final l = desk()..onAlert(a('watch:news:1'));
    for (var i = 0; i < 6; i++) {
      l.onFeedback('news:1', AlertFeedback.noise);
    }
    expect(RuleQuality.loweredFamilies, isEmpty);
  });

  test('a una autoridad no la callan los votos', () {
    RuleQuality.loweredFamilies = {'world:cap'};
    expect(RuleQuality.of('world:cap:1').maxTier, ActionTier.official);
    expect(desk().onAlert(a('world:cap:1', level: AlertLevel.critical, official: true, authority: true)).single.sound, isTrue);
  });
}
