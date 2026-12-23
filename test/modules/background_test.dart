import 'package:centinela/core/events.dart';
import 'package:centinela/core/module.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/situation.dart';
import 'package:centinela/modules/background/background_module.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeKeepAlive implements KeepAlive {
  bool running = false;
  bool refuse = false;
  bool failNotify = false;
  final notifications = <(String, String, NoticeChannel)>[];
  final ids = <String>[];
  final work = <String>[];
  void Function()? tick;

  @override
  Future<void> start(String status) async {
    if (refuse) throw PlatformException(code: 'keepalive', message: 'Android no deja');
    running = true;
  }

  @override
  Future<void> update(String status) async {}
  @override
  Future<void> notify(String title, String body, {required String id, required NoticeChannel channel, String? opens}) async {
    if (failNotify) throw PlatformException(code: 'x');
    ids.add(id);
    notifications.add((title, body, channel));
  }

  @override
  Future<void> stop() async => running = false;
  @override
  Future<bool> requestNotificationPermission() async => true;
  @override
  void onTick(void Function()? listener) => tick = listener;
  @override
  Future<void> hold() async => work.add('hold');
  @override
  Future<void> release() async => work.add('release');
}

final at = DateTime(2026, 12, 23, 12);

AlertDelivery delivery(String id, {ActionTier tier = ActionTier.watch, bool sound = false, bool immediate = false}) =>
    AlertDelivery(source: 'desk', at: at, id: id, tier: tier, title: id, body: 'b', sound: sound, immediate: immediate);

void main() {
  test('notifica solo lo que decide el mostrador y los mensajes, cada cosa por su canal', () async {
    final keep = FakeKeepAlive();
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    await host.startAll();
    expect(keep.running, isTrue);
    final shown = <DeliveryShown>[];
    host.bus.on<DeliveryShown>().listen(shown.add);

    host.bus
      // Un aviso suelto ya no suena: tiene que pasar por el mostrador.
      ..publish(Alert(source: 't', at: at, ruleId: 'y', level: AlertLevel.critical, title: 'Tormenta', body: 'b'))
      ..publish(delivery('actuar', tier: ActionTier.act, sound: true))
      ..publish(delivery('importante', tier: ActionTier.prepare, sound: true))
      ..publish(delivery('callado', tier: ActionTier.act))
      ..publish(delivery('sos', tier: ActionTier.act, sound: true, immediate: true))
      ..publish(
        MeshMessage(source: 't', at: at, id: '1', fromNode: 'n', fromName: 'Ana', text: 'hola', hops: 1, outgoing: false),
      )
      ..publish(MeshMessage(source: 't', at: at, id: '2', fromNode: 'n', fromName: 'Yo', text: 'mío', hops: 0, outgoing: true));
    await pumpEventQueue();

    expect(keep.notifications, [
      ('actuar', 'b', NoticeChannel.act),
      ('importante', 'b', NoticeChannel.important),
      ('callado', 'b', NoticeChannel.quiet),
      ('sos', 'b', NoticeChannel.act),
      ('Ana', 'hola', NoticeChannel.messages),
    ]);
    expect(keep.ids.first, 'actuar', reason: 'con el mismo id, la siguiente la sustituye');
    expect(shown.map((s) => s.id), ['actuar', 'importante', 'callado', 'sos']);

    await host.dispose();
    expect(keep.running, isFalse);
  });

  test('lo decidido antes de que arranque también sale, y una sola vez', () async {
    final keep = FakeKeepAlive();
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    final d = delivery('temprano', tier: ActionTier.act, sound: true);
    host.bus.publish(d);
    await pumpEventQueue();
    await host.startAll();
    host.bus.publish(d);
    await pumpEventQueue();
    expect(keep.ids, ['temprano']);
    await host.dispose();
  });

  test('si Android no deja arrancar el servicio, lo dice, pero sigue notificando', () async {
    final keep = FakeKeepAlive()..refuse = true;
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    await host.startAll();
    expect(host.status.value['background']!.state, ModuleState.error);
    host.bus.publish(delivery('a', tier: ActionTier.act, sound: true));
    await pumpEventQueue();
    expect(keep.ids, ['a']);
    await host.dispose();
  });

  test('una notificación que no se pudo poner no se da por enseñada', () async {
    final keep = FakeKeepAlive()..failNotify = true;
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    await host.startAll();
    final shown = <DeliveryShown>[];
    host.bus.on<DeliveryShown>().listen(shown.add);
    host.bus.publish(delivery('a'));
    await pumpEventQueue();
    expect(shown, isEmpty);
    await host.dispose();
  });

  test('el móvil no se duerme mientras alguien está en mitad de una vuelta, y el despertador llega al bus', () async {
    final keep = FakeKeepAlive();
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    await host.startAll();
    VigilWork w(String s, bool busy) => VigilWork(source: s, at: at, busy: busy);
    host.bus
      ..publish(w('watch', true))
      ..publish(w('osint', true))
      ..publish(w('watch', false))
      ..publish(w('osint', false));
    await pumpEventQueue();
    expect(keep.work, ['hold', 'release']);
    final ticks = <VigilTick>[];
    host.bus.on<VigilTick>().listen(ticks.add);
    keep.tick!();
    await pumpEventQueue();
    expect(ticks, hasLength(1));
    await host.dispose();
  });

  test('la notificación fija empieza por lo que no se ve', () async {
    final keep = FakeKeepAlive();
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: keep, isAndroid: true)]);
    host.bus.publish(
      CoverageBoard(
        source: 'desk',
        at: at,
        layers: [LayerCoverage(domain: SituationDomain.cyber, expected: 9, alive: 1, blindSince: DateTime(2026, 12, 23, 6, 10))],
        causes: const {SituationDomain.cyber: BlindCause.broken},
      ),
    );
    await pumpEventQueue();
    final ctx = ModuleContext(bus: host.bus, blackboard: host.blackboard, energyMode: host.energyMode);
    expect(BackgroundModule.statusLine(ctx), startsWith('Vigilando a ciegas'));
    await host.dispose();
  });

  test('en iOS se marca como no disponible con el motivo', () async {
    final host = ModuleHost(modules: [BackgroundModule(keepAlive: FakeKeepAlive(), isAndroid: false)]);
    await host.startAll();
    expect(host.status.value['background']!.state, ModuleState.unavailable);
    await host.dispose();
  });
}
