import 'dart:async';
import 'dart:convert';

import 'package:characters/characters.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/ble_scan_hub.dart';
import '../../core/events.dart';
import '../../core/module.dart';
import 'ble_transport.dart';
import 'composite_transport.dart';
import 'group_cipher.dart';
import 'lora/ble_radio_connector.dart';
import 'lora/lora_transport.dart';
import 'packet.dart';
import 'router.dart';

/// Identidad persistente (id de nodo + nombre visible).
abstract class IdentityStore {
  Future<({String nodeId, String name})> load();
  Future<void> saveName(String name);
}

class _PrefsIdentity implements IdentityStore {
  @override
  Future<({String nodeId, String name})> load() async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString('mesh.nodeId');
    if (id == null) {
      id = MeshPacket.randomHex(4);
      await p.setString('mesh.nodeId', id);
    }
    return (nodeId: id, name: p.getString('mesh.name') ?? 'Nodo-${id.substring(0, 4).toUpperCase()}');
  }

  @override
  Future<void> saveName(String name) async => (await SharedPreferences.getInstance()).setString('mesh.name', name);
}

/// Clave del grupo ya derivada (32 bytes). Se guarda la clave, no la frase.
abstract class KeyStore {
  Future<List<int>?> load();
  Future<void> save(List<int>? key);
}

class _PrefsKeyStore implements KeyStore {
  static const _k = 'mesh.groupKey';

  @override
  Future<List<int>?> load() async {
    final v = (await SharedPreferences.getInstance()).getString(_k);
    return v == null ? null : base64.decode(v);
  }

  @override
  Future<void> save(List<int>? key) async {
    final p = await SharedPreferences.getInstance();
    key == null ? await p.remove(_k) : await p.setString(_k, base64.encode(key));
  }
}

/// Red entre móviles sin internet: mensajes de texto y alertas compartidas,
/// reenviados de móvil en móvil (hasta 7 saltos).
class MeshModule implements SurvivalModule {
  MeshModule({
    BleScanHub? hub,
    MeshTransport? transport,
    IdentityStore? identity,
    KeyStore? keys,
    LoraTransport? lora,
    this.deriveKey = GroupCipher.deriveKey,
  }) : _transportOverride = transport,
       _loraOverride = lora,
       _hub = hub ?? UniversalBleScanHub(),
       _identity = identity ?? _PrefsIdentity(),
       _keys = keys ?? _PrefsKeyStore();

  /// Inyectable para que los tests no esperen 100 000 rondas.
  final Future<List<int>> Function(String passphrase) deriveKey;
  final KeyStore _keys;
  GroupCipher? _cipher;

  /// Paquetes ignorados: cifrados con otra clave, manipulados o sin cifrar
  /// cuando el grupo tiene clave.
  int rejectedCount = 0;

  final MeshTransport? _transportOverride;
  final LoraTransport? _loraOverride;
  final BleScanHub _hub;
  final IdentityStore _identity;
  MeshRouter? _router;
  final _subs = <StreamSubscription<dynamic>>[];
  String _name = '';

  static const maxTextLength = 280;

  /// Tope en bytes (UTF-8): 280 emojis ocuparían 1120 bytes y no cabrían.
  static const maxTextBytes = 300;

  /// Recorta a [maxTextLength] caracteres y [maxTextBytes] bytes sin partir
  /// ningún carácter (emojis incluidos).
  static String clip(String text) {
    final out = StringBuffer();
    var bytes = 0;
    var count = 0;
    for (final ch in text.characters) {
      final b = utf8.encode(ch).length;
      if (count == maxTextLength || bytes + b > maxTextBytes) break;
      out.write(ch);
      bytes += b;
      count++;
    }
    return out.toString();
  }

  @override
  String get id => 'mesh';
  @override
  String get name => 'Grupo (malla)';
  @override
  String get description => 'Mensajes y alertas entre móviles sin cobertura, saltando de móvil en móvil.';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  @override
  Future<Availability> checkAvailability() async {
    if (_transportOverride != null) return const Availability.ok();
    final bt = await bluetoothAvailability();
    if (!bt.ok) return bt;
    if (!await BleMeshTransport.canAdvertise()) {
      return const Availability.unavailable('Este móvil no puede emitir por Bluetooth (modo periférico).');
    }
    return const Availability.ok();
  }

  @override
  Future<void> start(ModuleContext ctx) async {
    final me = await _identity.load();
    _name = me.name;
    final stored = await _keys.load();
    _cipher = stored == null ? null : GroupCipher.fromKey(stored);
    void publishIdentity() => ctx.bus.publish(
      MeshIdentity(source: id, at: ctx.now(), nodeId: me.nodeId, name: _name, keyFingerprint: _cipher?.fingerprint),
    );
    // Bluetooth directo + puente LoRa opcional (nodo Meshtastic emparejado).
    final lora = _loraOverride ?? (_transportOverride == null ? LoraTransport(BleRadioConnector(_hub)) : null);
    final direct = _transportOverride ?? BleMeshTransport(_hub);
    final router = MeshRouter(
      lora == null ? direct : CompositeTransport({'ble': direct, 'lora': lora}),
      nodeId: me.nodeId,
    );
    if (lora != null) {
      _subs.add(
        lora.status.listen(
          (s) => ctx.bus.publish(
            MeshLink(
              source: id,
              at: ctx.now(),
              transport: 'lora',
              connected: s.state == LinkState.connected,
              detail: switch (s.state) {
                LinkState.connected => 'Conectado a ${s.detail}',
                LinkState.connecting => 'Conectando con ${s.detail}…',
                _ => s.detail,
              },
            ),
          ),
        ),
      );
    }
    _router = router;
    publishIdentity();

    _subs
      ..add(router.delivered.listen((p) => _deliver(ctx, p)))
      ..add(router.transport.peerCount.listen((n) => ctx.bus.publish(MeshPeers(source: id, at: ctx.now(), count: n))))
      ..add(ctx.bus.on<MeshSendText>().listen((c) => _sendText(ctx, router, me.nodeId, c.text)))
      ..add(
        ctx.bus.on<MeshSetName>().listen((c) async {
          final n = c.name.trim();
          if (n.isEmpty) return;
          _name = n.length > 24 ? n.substring(0, 24) : n;
          await _identity.saveName(_name);
          publishIdentity();
        }),
      )
      ..add(
        ctx.bus.on<MeshSetKey>().listen((c) async {
          final phrase = c.passphrase?.trim() ?? '';
          if (phrase.isEmpty) {
            _cipher = null;
            await _keys.save(null);
          } else {
            final key = await deriveKey(GroupCipher.normalize(phrase));
            _cipher = GroupCipher.fromKey(key);
            await _keys.save(key);
          }
          publishIdentity();
        }),
      )
      // Comparte con el grupo las alertas importantes de ESTE móvil.
      ..add(
        ctx.bus
            .on<Alert>()
            .where((a) => a.level != AlertLevel.info && !a.ruleId.startsWith('peer'))
            .listen(
              (a) => _send(ctx, router, me.nodeId, PacketType.alert, {
                'n': _name,
                'l': a.level.name,
                'ti': a.title,
                'b': a.body,
              }).ignore(),
            ),
      );
    await router.start();
  }

  Future<void> _sendText(ModuleContext ctx, MeshRouter router, String nodeId, String raw) async {
    final text = raw.trim();
    if (text.isEmpty) return;
    final clipped = clip(text);
    final p = await _send(ctx, router, nodeId, PacketType.text, {'n': _name, 't': clipped});
    ctx.bus.publish(
      MeshMessage(
        source: id,
        at: ctx.now(),
        id: p.id,
        fromNode: nodeId,
        fromName: _name,
        text: clipped,
        hops: 0,
        outgoing: true,
      ),
    );
  }

  /// Con clave, todo sale cifrado; el paquete devuelto es el original en claro.
  Future<MeshPacket> _send(
    ModuleContext ctx,
    MeshRouter router,
    String nodeId,
    PacketType type,
    Map<String, dynamic> body,
  ) async {
    final plain = MeshPacket.create(type, nodeId, body, now: ctx.now());
    final cipher = _cipher;
    await router.sendPacket(cipher == null ? plain : await cipher.seal(plain));
    return plain;
  }

  Future<void> _deliver(ModuleContext ctx, MeshPacket wire) async {
    final cipher = _cipher;
    final MeshPacket? opened;
    if (wire.type == PacketType.sealed) {
      opened = cipher == null ? null : await cipher.open(wire, ctx.now());
    } else {
      // Con clave puesta, lo que llega sin cifrar puede ser falso: se ignora.
      opened = cipher == null ? wire : null;
    }
    if (opened == null) {
      rejectedCount++;
      return;
    }
    final p = opened;
    final from = (p.body['n'] as String?) ?? 'Nodo-${p.origin.substring(0, 4).toUpperCase()}';
    switch (p.type) {
      case PacketType.text:
        final text = p.body['t'];
        if (text is! String) return;
        ctx.bus.publish(
          MeshMessage(
            source: id,
            at: ctx.now(),
            id: p.id,
            fromNode: p.origin,
            fromName: from,
            text: text,
            hops: p.hops,
            outgoing: false,
          ),
        );
      case PacketType.alert:
        final level = AlertLevel.values.where((l) => l.name == p.body['l']).firstOrNull ?? AlertLevel.warning;
        ctx.bus.publish(
          PeerAlert(
            source: id,
            at: ctx.now(),
            fromName: from,
            level: level,
            title: '${p.body['ti'] ?? 'Alerta'}',
            body: '${p.body['b'] ?? ''}',
            hops: p.hops,
          ),
        );
      case PacketType.sealed || null:
        return; // un sobre dentro de otro no es válido
    }
  }

  @override
  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _router?.stop();
    _router = null;
  }
}
