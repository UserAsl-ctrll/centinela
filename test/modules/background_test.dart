import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/modules/background/background_module.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeKeepAlive implements KeepAlive {
  bool running = false;
  final notifications = <(String, String, bool)>[];
  @override
  Future<void> start(String status) async => running = true;
  @override
  Future<void> update(String status) async {}
  @override
  Future<void> notify(String title, String body, {required bool urgent}) async =>
      notifications.add((title, body, urgent));
  @override
  Future<void> stop() async => running = false;
  @override
  Future<bool> requestNotificationPermission() async => true;
}

void main() {
  test('arranca el servicio y notifica alertas importantes y mensajes recibidos', () async {
    final keep = _FakeKeepAlive();
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    await host.startAll();
    expect(keep.running, isTrue);

    final now = DateTime.now();
    host.bus
      ..publish(Alert(source: 't', at: now, ruleId: 'x', level: AlertLevel.info, title: 'info', body: ''))
      ..publish(Alert(source: 't', at: now, ruleId: 'y', level: AlertLevel.critical, title: 'Tormenta', body: 'b'))
      ..publish(
        MeshMessage(
          source: 't',
          at: now,
          id: '1',
          fromNode: 'n',
          fromName: 'Ana',
          text: 'hola',
          hops: 1,
          outgoing: false,
        ),
      )
      ..publish(
        MeshMessage(source: 't', at: now, id: '2', fromNode: 'n', fromName: 'Yo', text: 'mío', hops: 0, outgoing: true),
      );
    await pumpEventQueue();

    expect(keep.notifications, [('Tormenta', 'b', true), ('Ana', 'hola', false)]);

    await host.dispose();
    expect(keep.running, isFalse);
  });

  test('en iOS se marca como no disponible con el motivo', () async {
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: _FakeKeepAlive(), isAndroid: false)]);
    await host.startAll();
    expect(host.status.value['background']!.state, ModuleState.unavailable);
    await host.dispose();
  });
}
