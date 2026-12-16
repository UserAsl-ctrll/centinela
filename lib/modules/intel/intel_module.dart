import 'dart:async';

import '../../core/events.dart';
import '../../core/module.dart';
import 'rules.dart';

/// Centro de inteligencia: escucha todo el bus, aplica las reglas y publica
/// [Alert]. Es el punto donde los módulos "cooperan".
class IntelModule implements SurvivalModule {
  IntelModule({List<Rule>? rules}) : _rules = rules ?? defaultRules();

  final List<Rule> _rules;
  final _lastFired = <String, DateTime>{};
  StreamSubscription<AppEvent>? _sub;

  @override
  String get id => 'intel';
  @override
  String get name => 'Inteligencia';
  @override
  String get description => 'Cruza las señales de todos los módulos y genera alertas.';
  @override
  EnergyCost get energyCost => EnergyCost.low;

  @override
  Future<Availability> checkAvailability() async => const Availability.ok();

  @override
  Future<void> start(ModuleContext ctx) async {
    _sub = ctx.bus.all.where((e) => e is! Alert).listen((e) {
      final now = ctx.now();
      for (final rule in _rules) {
        final alert = rule.evaluate(e, ctx.blackboard, now);
        if (alert == null) continue;
        final last = _lastFired[alert.ruleId];
        if (last != null && now.difference(last) < rule.cooldown) continue;
        _lastFired[alert.ruleId] = now;
        ctx.bus.publish(alert);
      }
    });
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
  }
}
