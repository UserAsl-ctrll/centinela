import 'package:centinela/core/watch.dart';
import 'package:centinela/modules/watch/dims/cyber.dart';
import 'package:flutter_test/flutter_test.dart';

Observation _o(String id, String source, String title, DateTime at) => Observation(
  id: id,
  sourceId: source,
  at: at,
  title: title,
  url: 'https://example.org/$id',
  dimension: Dimension.cyber,
  tags: const {'cyberpress'},
);

void main() {
  final now = DateTime.utc(2026, 12, 22, 15);

  test('un hackeo masivo contado por varios medios encabeza lo de ciber', () {
    final s = CyberStories.of([
      _o('a', 'dims:cyber-record', 'Massive DDoS attack knocks Belgian government websites offline', now.subtract(const Duration(hours: 3))),
      _o('b', 'dims:cyber-bleeping', 'Pro-Russian hackers claim DDoS attack on Belgian government websites', now.subtract(const Duration(hours: 2))),
      _o('c', 'dims:cyber-thn', 'New phishing kit targets Microsoft 365 users', now.subtract(const Duration(hours: 1))),
      _o('d', 'dims:cyber-securityweek', 'Ransomware gang leaks data stolen from hospital', now.subtract(const Duration(days: 3))),
    ], now);

    expect(s.first.outlets, 2);
    expect(s.first.near, isTrue);
    expect(s.first.weight, greaterThanOrEqualTo(0.6), reason: 'entra en lo esencial del briefing');
    // Lo de hace tres días y lo que no es un incidente no cuentan.
    expect(s.where((x) => x.title.contains('hospital')), isEmpty);
    expect(s.where((x) => x.title.contains('phishing kit')), isEmpty);
  });
}
