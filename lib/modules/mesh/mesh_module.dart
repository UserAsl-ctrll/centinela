import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:characters/characters.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/ble_scan_hub.dart';
import '../../core/events.dart';
import '../../core/geo.dart';
import '../../core/module.dart';
import 'ble_transport.dart';
import 'composite_transport.dart';
import 'contacts.dart';
import 'group_cipher.dart';
import 'lora/ble_radio_connector.dart';
import 'lora/lora_transport.dart';
import 'packet.dart';
import 'packet_store.dart';
import 'personal_keys.dart';
import 'router.dart';
import '../../core/sealed_prefs.dart';
import 'storage.dart';
import 'wifi_aware_transport.dart';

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
    final v = await SealedPrefsStore.device.read(_k);
    return v == null ? null : base64.decode(v);
  }

  @override
  Future<void> save(List<int>? key) => SealedPrefsStore.device.write(_k, key == null ? null : base64.encode(key));
}

/// Red entre móviles sin internet. Reúne lo mejor de bitchat, Knit,
/// Meshtastic, Briar y Reticulum:
///
/// - Mensajes al grupo y **privados** (solo los lee el destinatario).
/// - **Identidad firmada** por persona: nadie puede hacerse pasar por otro.
/// - **Confirmaciones** de recepción (✓✓).
/// - **Guardar y llevar**: los mensajes viajan con quien se mueve de un grupo
///   a otro y llegan aunque no haya una cadena de móviles en medio.
/// - **SOS** repetido hasta cancelarlo.
/// - **Presencia**: quién está, hace cuánto y a cuántos saltos.
class MeshModule implements SurvivalModule {
  MeshModule({
    BleScanHub? hub,
    MeshTransport? transport,
    IdentityStore? identity,
    KeyStore? keys,
    LoraTransport? lora,
    KeyValueStore? storage,
    this.deriveKey = GroupCipher.deriveKey,
    this.announceEvery = const Duration(minutes: 3),
    this.syncEvery = const Duration(minutes: 2),
    this.retryEvery = const Duration(seconds: 30),
    this.sosEvery = const Duration(minutes: 2),
    this.saveEvery = const Duration(seconds: 30),
    Duration? relayJitter,
  }) : _transportOverride = transport,
       _loraOverride = lora,
       _hub = hub ?? UniversalBleScanHub(),
       _identity = identity ?? _PrefsIdentity(),
       _keys = keys ?? _PrefsKeyStore(),
       // Semilla de identidad, contactos y mensajes: cifrados en el móvil.
       _storage = storage ?? SealedPrefsStore.device,
       // En la radio real se espera un poco antes de reenviar (y a veces no
       // hace falta); en los tests, al instante.
       _relayJitter = relayJitter ?? (transport == null ? const Duration(milliseconds: 600) : Duration.zero);

  /// Inyectable para que los tests no esperen 100 000 rondas.
  final Future<List<int>> Function(String passphrase) deriveKey;
  final Duration announceEvery;
  final Duration syncEvery;
  final Duration retryEvery;
  final Duration sosEvery;
  final Duration saveEvery;

  final KeyStore _keys;
  final KeyValueStore _storage;
  final Duration _relayJitter;
  GroupCipher? _cipher;
  PersonalKeys? _me;
  ContactBook _book = ContactBook();
  PacketStore _store = PacketStore();

  /// Paquetes ignorados: cifrados con otra clave, manipulados, sin firma
  /// válida o sin cifrar cuando el grupo tiene clave.
  int rejectedCount = 0;

  final MeshTransport? _transportOverride;
  final LoraTransport? _loraOverride;
  final BleScanHub _hub;
  final IdentityStore _identity;
  MeshRouter? _router;
  ModuleContext? _ctx;
  final _subs = <StreamSubscription<dynamic>>[];
  final _timers = <Timer>[];
  Timer? _sosTimer;
  Timer? _announceSoon;
  DateTime? _lastAnnounce;
  String _name = '';
  String _nodeId = '';
  final _rng = Random();
  final _sharedWorld = <String>[];

  /// Ids de mis mensajes (para reconocer sus confirmaciones).
  final _mine = <String>{};

  /// Mensajes privados sin confirmar: se reintentan.
  final _outbox = <String, _Pending>{};
  int _sosSent = 0;
  bool _sosActive = false;
  String? _sosNote;

  /// Última posición propia (del módulo de navegación) y lo último enviado.
  LocationFix? _fix;
  bool _shareLocation = false;
  GeoPoint? _lastSentPoint;
  DateTime? _lastSentAt;

  /// Compartiendo ubicación: se envía si me he movido [moveToSend] o cada
  /// [positionHeartbeat], y nunca más de una vez cada [positionMinGap].
  static const moveToSend = 25.0;
  static const positionHeartbeat = Duration(minutes: 10);
  static const positionMinGap = Duration(seconds: 30);

  /// Una posición más vieja que esto no se comparte (el GPS se ha perdido).
  static const maxFixAge = Duration(minutes: 15);

  /// Mis pases de lista (para reconocer sus respuestas).
  final _myRollCalls = <String>{};

  /// Un pase de lista más viejo que esto ya no pide respuesta.
  static const rollCallMaxAge = Duration(hours: 1);

  /// Aviso si no respondo: plazo, intervalo y si ya avisé de que se acaba.
  DateTime? _checkInDeadline;
  Duration? _checkInInterval;
  bool _checkInWarned = false;
  static const checkInWarnBefore = Duration(minutes: 10);

  static const maxTextLength = 280;

  /// Tope en bytes (UTF-8): 280 emojis ocuparían 1120 bytes y no cabrían.
  static const maxTextBytes = 300;

  /// Reintentos de un mensaje privado sin confirmar (como bitchat).
  static const maxAttempts = 8;

  static const _seedKey = 'mesh.identitySeed';
  static const _contactsKey = 'mesh.contacts';
  static const _packetsKey = 'mesh.packets';
  static const _shareKey = 'mesh.shareLocation';
  static const _checkInKey = 'mesh.checkIn';
  static const _sharedWorldKey = 'mesh.sharedWorld';

  /// Como mucho, cuántos avisos del Vigía se reparten por vuelta.
  static const maxWorldPerSnapshot = 5;

  /// Aviso del Vigía ya repartido (`id|nivel`): solo se vuelve a mandar si empeora.

  /// Recorta a [maxTextLength] caracteres y [maxTextBytes] bytes sin partir
  /// ningún carácter (emojis incluidos).
  static String clip(String text, [int maxChars = maxTextLength]) {
    final out = StringBuffer();
    var bytes = 0;
    var count = 0;
    for (final ch in text.characters) {
      final b = utf8.encode(ch).length;
      if (count == maxChars || bytes + b > maxTextBytes) break;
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
  String get description => 'Mensajes, privados y SOS entre móviles sin cobertura, saltando de móvil en móvil.';
  @override
  EnergyCost get energyCost => EnergyCost.medium;

  /// Mi identidad personal (null antes de arrancar).
  PersonalKeys? get personalKeys => _me;
  MeshRouter? get router => _router;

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
    _ctx = ctx;
    final me = await _identity.load();
    _nodeId = me.nodeId;
    _name = me.name;
    _me = await _loadPersonalKeys();
    _book = ContactBook.fromJson(await _storage.read(_contactsKey));
    _store = PacketStore.fromJson(await _storage.read(_packetsKey), ctx.now());
    final stored = await _keys.load();
    _cipher = stored == null ? null : GroupCipher.fromKey(stored);
    _shareLocation = await _storage.read(_shareKey) == '1';
    _loadCheckIn(await _storage.read(_checkInKey));
    _fix = ctx.blackboard.latest<LocationFix>();

    // Bluetooth directo + Wi-Fi Aware si el móvil lo tiene + puente LoRa
    // opcional (nodo Meshtastic emparejado). Lo que llega por uno sale por todos.
    final real = _transportOverride == null;
    final lora = _loraOverride ?? (real ? LoraTransport(BleRadioConnector(_hub)) : null);
    final aware = real && await WifiAwareTransport.isSupported() ? WifiAwareTransport() : null;
    final direct = _transportOverride ?? BleMeshTransport(_hub);
    final transport = lora == null && aware == null
        ? direct
        : CompositeTransport({'ble': direct, 'wifi': ?aware, 'lora': ?lora});
    final router = MeshRouter(
      transport,
      nodeId: _nodeId,
      store: _store,
      // Solo lo que se puede comprobar (grupo + firma) va al almacén que se
      // guarda en disco; lo demás se lleva a ciegas en un cupo aparte.
      isTrusted: (p) async => await _unwrap(p, ctx.now()) != null,
      relayJitter: _relayJitter,
      clock: ctx.now,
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
    if (aware != null) {
      _subs.add(
        aware.status.listen(
          (detail) => ctx.bus.publish(
            MeshLink(source: id, at: ctx.now(), transport: 'wifi', connected: aware.active, detail: detail),
          ),
        ),
      );
    }
    _router = router;
    _publishIdentity();
    _publishContacts();

    _subs
      ..add(router.delivered.listen((p) => unawaited(_deliver(p))))
      ..add(router.transport.peerCount.listen((n) => ctx.bus.publish(MeshPeers(source: id, at: ctx.now(), count: n))))
      ..add(ctx.bus.on<MeshSendText>().listen((c) => unawaited(_sendText(c.text))))
      ..add(ctx.bus.on<MeshSendDirect>().listen((c) => unawaited(_sendDirect(c.toNode, c.text))))
      ..add(
        ctx.bus.on<MeshSetName>().listen((c) async {
          final n = c.name.trim();
          if (n.isEmpty) return;
          _name = n.length > 24 ? n.substring(0, 24) : n;
          await _identity.saveName(_name);
          _publishIdentity();
          await announce();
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
          _publishIdentity();
          await announce(); // que el grupo me reconozca con la clave nueva
        }),
      )
      ..add(ctx.bus.on<MeshSos>().listen((c) => unawaited(_setSos(c.active, c.note))))
      ..add(ctx.bus.on<MeshRollCall>().listen((_) => unawaited(_startRollCall())))
      ..add(
        ctx.bus.on<MeshRollCallAnswer>().listen(
          (c) => unawaited(
            _send(PacketType.rollCallReply, {'n': _name, 'r': c.requestId, 'ok': c.ok}, to: c.toNode),
          ),
        ),
      )
      ..add(ctx.bus.on<MeshCheckIn>().listen((c) => unawaited(_setCheckIn(c.interval))))
      ..add(
        ctx.bus.on<LocationFix>().listen((f) {
          _fix = f;
          unawaited(_maybeSendPosition());
        }),
      )
      ..add(
        ctx.bus.on<MeshShareLocation>().listen((c) async {
          _shareLocation = c.enabled;
          _lastSentAt = null; // al activarlo, enviar ya
          _lastSentPoint = null;
          await _storage.write(_shareKey, c.enabled ? '1' : null);
          _publishIdentity();
          await _maybeSendPosition();
        }),
      )
      ..add(
        ctx.bus.on<MeshTrustContact>().listen((c) {
          _book.acceptNewKey(c.nodeId);
          _publishContacts();
        }),
      )
      // Comparte con el grupo las alertas importantes de ESTE móvil.
      ..add(
        ctx.bus
            .on<Alert>()
            .where(
              (a) =>
                  a.level != AlertLevel.info &&
                  !a.ruleId.startsWith('peer') &&
                  !a.ruleId.startsWith('mesh:') &&
                  // El nivel familiar sale de hipótesis de este móvil: no se reparte.
                  !a.ruleId.startsWith('family:') &&
                  // Lo del Vigía va aparte, con su fuente y su punto (ver _shareWorld):
                  // como texto, "en tu zona" sería la zona de quien lo manda.
                  !a.ruleId.startsWith('world:'),
            )
            .listen(
              (a) => unawaited(
                _send(PacketType.alert, {'n': _name, 'l': a.level.name, 'ti': clip(a.title, 80), 'b': clip(a.body)}),
              ),
            ),
      );
    _subs.add(
      ctx.bus.on<WorldSnapshot>().where((s) => !s.fromCache).listen((s) => unawaited(_shareWorld(s.items))),
    );
    final pa = transport is PeerAwareTransport ? transport : null;
    if (pa != null) _subs.add(pa.peerJoined.listen((_) => _scheduleAnnounce()));

    await router.start();
    await announce();
    _timers
      ..add(Timer.periodic(announceEvery, (_) => unawaited(announce())))
      ..add(Timer.periodic(syncEvery, (_) => unawaited(router.requestSync())))
      ..add(Timer.periodic(retryEvery, (_) => _retryOutbox()))
      ..add(Timer.periodic(saveEvery, (_) => unawaited(_persist())))
      ..add(Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_maybeSendPosition())))
      ..add(Timer.periodic(const Duration(seconds: 30), (_) => unawaited(checkInTick())));
    if (_sosActive) {
      // Se paró el módulo con el SOS puesto: sigue pidiendo ayuda.
      _sosTimer = Timer.periodic(sosEvery, (_) => unawaited(_emitSos()));
      unawaited(_emitSos());
    }
    _publishCheckIn();
    await checkInTick(); // el plazo pudo vencer con la app cerrada
  }

  Future<PersonalKeys> _loadPersonalKeys() async {
    final saved = await _storage.read(_seedKey);
    List<int>? seed;
    if (saved != null) {
      try {
        seed = base64.decode(saved);
      } catch (_) {}
    }
    if (seed == null || seed.length != PersonalKeys.seedLength) {
      seed = PersonalKeys.newSeed();
      await _storage.write(_seedKey, base64.encode(seed));
    }
    return PersonalKeys.fromSeed(seed);
  }

  void _publishIdentity() {
    final ctx = _ctx;
    if (ctx == null) return;
    ctx.bus.publish(
      MeshIdentity(
        source: id,
        at: ctx.now(),
        nodeId: _nodeId,
        name: _name,
        keyFingerprint: _cipher?.fingerprint,
        personalCode: _me?.code,
        sharingLocation: _shareLocation,
      ),
    );
  }

  void _publishContacts() {
    final ctx = _ctx;
    if (ctx == null) return;
    ctx.bus.publish(
      MeshContacts(
        source: id,
        at: ctx.now(),
        contacts: [
          for (final c in _book.all) _contactOf(c),
        ],
      ),
    );
  }

  static MeshContact _contactOf(Contact c) => MeshContact(
    nodeId: c.nodeId,
    name: c.displayName,
    code: c.code,
    lastSeen: c.lastSeen,
    hops: c.hops,
    canMessage: c.agreementKey != null,
    keyChanged: c.keyChanged,
  );

  // ------------------------------------------------------------------ enviar --

  /// Firma, cifra para el destinatario si es privado, sella con la clave del
  /// grupo si la hay y lo envía. Devuelve el paquete interior (en claro).
  Future<MeshPacket?> _send(
    PacketType type,
    Map<String, dynamic> body, {
    String? to,
    Uint8List? toKey,
    int ttl = MeshPacket.defaultTtl,
    bool? ephemeral,
  }) async {
    final ctx = _ctx, router = _router, me = _me;
    if (ctx == null || router == null || me == null) return null;
    var p = MeshPacket.create(
      type,
      _nodeId,
      body,
      now: ctx.now(),
      recipient: to,
      ttl: ttl,
      ephemeral: ephemeral ?? type == PacketType.announce,
      latestOnly: type == PacketType.position, // solo la última de cada uno se lleva a otros
    );
    if (toKey != null) {
      p = p.withPayload(await PersonalKeys.sealFor(toKey, p.payload, p.addressedHeader()));
    }
    p = await me.sign(p);
    final cipher = _cipher;
    final wire = cipher == null ? p : await cipher.seal(p);
    await router.sendPacket(wire);
    if (type == PacketType.direct) {
      _outbox[p.id] = _Pending(wire, ctx.now());
    }
    return p;
  }

  Future<void> _sendText(String raw) async {
    final ctx = _ctx;
    final text = raw.trim();
    if (ctx == null || text.isEmpty) return;
    final clipped = clip(text);
    final p = await _send(PacketType.text, {'n': _name, 't': clipped});
    if (p == null) return;
    _mine.add(p.id);
    ctx.bus.publish(
      MeshMessage(
        source: id,
        at: ctx.now(),
        id: p.id,
        fromNode: _nodeId,
        fromName: _name,
        text: clipped,
        hops: 0,
        outgoing: true,
      ),
    );
  }

  Future<void> _sendDirect(String toNode, String raw) async {
    final ctx = _ctx;
    final text = raw.trim();
    final contact = _book[toNode];
    final key = contact?.agreementKey;
    if (ctx == null || text.isEmpty || contact == null || key == null) return;
    final clipped = clip(text);
    final p = await _send(PacketType.direct, {'n': _name, 't': clipped}, to: toNode, toKey: key);
    if (p == null) return;
    _mine.add(p.id);
    ctx.bus.publish(
      MeshMessage(
        source: id,
        at: ctx.now(),
        id: p.id,
        fromNode: _nodeId,
        fromName: _name,
        text: clipped,
        hops: 0,
        outgoing: true,
        toNode: toNode,
        toName: contact.displayName,
      ),
    );
  }

  /// Anuncia nombre y clave para mensajes privados. Alcance corto (3 saltos):
  /// la presencia lejana llega con los propios mensajes.
  Future<void> announce() async {
    final me = _me;
    if (me == null) return;
    _lastAnnounce = _ctx?.now();
    await _send(PacketType.announce, {'n': _name, 'x': base64.encode(me.agreementKey)}, ttl: 3);
  }

  /// Al aparecer un vecino, anunciarse (como mucho una vez cada 20 s).
  void _scheduleAnnounce() {
    final last = _lastAnnounce;
    final now = _ctx?.now();
    if (now == null || _announceSoon?.isActive == true) return;
    if (last != null && now.difference(last) < const Duration(seconds: 20)) return;
    _announceSoon = Timer(Duration(milliseconds: 500 + _rng.nextInt(2500)), () => unawaited(announce()));
  }

  Future<void> _setSos(bool active, String? note) async {
    final ctx = _ctx;
    if (ctx == null) return;
    _sosTimer?.cancel();
    _sosTimer = null;
    if (!active && !_sosActive) return;
    _sosActive = active;
    _sosNote = note?.trim().isEmpty == true ? null : note?.trim();
    if (active) {
      _sosSent = 0;
      await _emitSos();
      _sosTimer = Timer.periodic(sosEvery, (_) => unawaited(_emitSos()));
    } else {
      await _send(PacketType.sos, {'n': _name, 'on': false});
      ctx.bus.publish(MeshSosState(source: id, at: ctx.now(), active: false, sentCount: _sosSent));
    }
  }

  Future<void> _emitSos() async {
    final ctx = _ctx;
    if (ctx == null || !_sosActive) return;
    await _send(PacketType.sos, {'n': _name, 'on': true, if (_sosNote != null) 'm': _sosNote, ..._freshPosition()});
    _sosSent++;
    ctx.bus.publish(MeshSosState(source: id, at: ctx.now(), active: true, sentCount: _sosSent));
  }

  /// Mi posición para un paquete (`la`, `lo`, `ac`), si es reciente.
  Map<String, dynamic> _freshPosition() {
    final f = _fix;
    final now = _ctx?.now();
    if (f == null || now == null || now.difference(f.at) > maxFixAge) return const {};
    return {
      'la': double.parse(f.point.lat.toStringAsFixed(5)), // ≈ 1 m: de sobra y ahorra bytes
      'lo': double.parse(f.point.lon.toStringAsFixed(5)),
      'ac': f.accuracyM.round(),
    };
  }

  Future<void> _maybeSendPosition() async {
    final ctx = _ctx, f = _fix;
    if (ctx == null || f == null || !_shareLocation) return;
    final pos = _freshPosition();
    if (pos.isEmpty) return;
    final now = ctx.now();
    final last = _lastSentAt, lastPoint = _lastSentPoint;
    if (last != null && now.difference(last) < positionMinGap) return;
    final moved = lastPoint == null || Geo.distanceM(lastPoint, f.point) >= moveToSend;
    final stale = last == null || now.difference(last) >= positionHeartbeat;
    if (!moved && !stale) return;
    _lastSentAt = now;
    _lastSentPoint = f.point;
    await _send(PacketType.position, {'n': _name, ...pos});
  }

  /// Punto de un paquete recibido; null si no trae o es absurdo.
  static GeoPoint? pointOf(Map<String, dynamic> body) {
    final la = body['la'], lo = body['lo'];
    if (la is! num || lo is! num) return null;
    if (la.abs() > 90 || lo.abs() > 180) return null;
    return GeoPoint(la.toDouble(), lo.toDouble());
  }

  // ------------------------------------------------------- pase de lista --

  Future<void> _startRollCall() async {
    final ctx = _ctx;
    if (ctx == null) return;
    final p = await _send(PacketType.rollCall, {'n': _name});
    if (p == null) return;
    _myRollCalls.add(p.id);
    final now = ctx.now();
    ctx.bus.publish(
      MeshRollCallState(
        source: id,
        at: now,
        requestId: p.id,
        asked: [
          for (final c in _book.all)
            if (now.difference(c.lastSeen) < const Duration(hours: 24)) _contactOf(c),
        ],
      ),
    );
  }

  // ---------------------------------------------- aviso si no respondo --

  void _loadCheckIn(String? raw) {
    final parts = raw?.split('|');
    if (parts == null || parts.length != 2) return;
    final deadline = int.tryParse(parts[0]), minutes = int.tryParse(parts[1]);
    if (deadline == null || minutes == null) return;
    _checkInDeadline = DateTime.fromMillisecondsSinceEpoch(deadline);
    _checkInInterval = Duration(minutes: minutes);
  }

  Future<void> _setCheckIn(Duration? interval) async {
    final ctx = _ctx;
    if (ctx == null) return;
    _checkInWarned = false;
    if (interval == null || interval <= Duration.zero) {
      _checkInDeadline = null;
      _checkInInterval = null;
      await _storage.write(_checkInKey, null);
    } else {
      _checkInInterval = interval;
      _checkInDeadline = ctx.now().add(interval);
      await _storage.write(_checkInKey, '${_checkInDeadline!.millisecondsSinceEpoch}|${interval.inMinutes}');
    }
    _publishCheckIn();
  }

  void _publishCheckIn({bool fired = false}) {
    final ctx = _ctx;
    if (ctx == null) return;
    ctx.bus.publish(
      MeshCheckInState(
        source: id,
        at: ctx.now(),
        deadline: _checkInDeadline,
        interval: _checkInInterval,
        fired: fired,
      ),
    );
  }

  static String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Comprueba el plazo: avisa 10 min antes y, si vence, envía el SOS.
  /// Se llama cada 30 s (y al arrancar, por si venció con la app cerrada).
  Future<void> checkInTick() async {
    final ctx = _ctx, deadline = _checkInDeadline;
    if (ctx == null || deadline == null) return;
    final now = ctx.now();
    if (!now.isBefore(deadline)) {
      final since = deadline.subtract(_checkInInterval ?? Duration.zero);
      _checkInDeadline = null;
      _checkInInterval = null;
      await _storage.write(_checkInKey, null);
      await _setSos(true, 'Aviso automático: no ha confirmado que está bien desde las ${_clock(since)}.');
      _publishCheckIn(fired: true);
      return;
    }
    if (!_checkInWarned && now.isAfter(deadline.subtract(checkInWarnBefore))) {
      _checkInWarned = true;
      ctx.bus.publish(
        Alert(
          source: id,
          at: now,
          ruleId: 'mesh:checkin',
          // Quedan diez minutos para un SOS automático: que se oiga de verdad.
          level: AlertLevel.critical,
          title: 'Confirma que estás bien',
          body: 'Si no confirmas antes de las ${_clock(deadline)}, se enviará un SOS automático al grupo.',
          bypass: true,
        ),
      );
    }
  }

  void _retryOutbox() {
    final ctx = _ctx, router = _router;
    if (ctx == null || router == null) return;
    final now = ctx.now();
    _outbox.removeWhere((_, p) => p.attempts >= maxAttempts || now.difference(p.firstSent) > GroupCipher.maxAge);
    for (final p in _outbox.values) {
      p.attempts++;
      unawaited(router.resend(p.wire));
    }
  }

  Future<void> _ack(MeshPacket p) async {
    // Vuelve por donde vino: basta con los saltos recorridos y uno de margen.
    final ttl = min(MeshPacket.defaultTtl, max(1, p.hops + 1));
    // Las confirmaciones de un mensaje al grupo (una por persona) no se
    // guardan; las de un privado sí, para que el ✓✓ vuelva aunque tarde.
    await _send(
      PacketType.ack,
      {
        'n': _name,
        'a': [p.id],
      },
      to: p.origin, // dirigido: vuelve por la ruta aprendida
      ttl: ttl,
      ephemeral: p.type != PacketType.direct,
    );
  }

  // ----------------------------------------------------------------- recibir --

  /// Abre el sobre del grupo (si lo hay) y comprueba la firma y la edad.
  Future<MeshPacket?> _unwrap(MeshPacket wire, DateTime now) async {
    final cipher = _cipher;
    final MeshPacket? p;
    if (wire.type == PacketType.sealed) {
      p = cipher == null ? null : await cipher.open(wire, now);
    } else {
      // Con clave puesta, lo que llega sin cifrar puede ser falso: se ignora.
      p = cipher == null ? wire : null;
    }
    if (p == null || p.type == PacketType.sealed) return null;
    final age = now.difference(p.sentAt);
    if (age > GroupCipher.maxAge || age < -GroupCipher.maxClockSkew) return null;
    if (!await PersonalKeys.verify(p)) return null; // sin firma o firma falsa
    return p;
  }

  Future<void> _deliver(MeshPacket wire) async {
    final ctx = _ctx;
    if (ctx == null) return;
    try {
      final p = await _unwrap(wire, ctx.now());
      if (p == null) {
        if (!wire.replayed) rejectedCount++;
        return;
      }
      if (p.origin == _nodeId) {
        if (p.replayed) _replayOwn(p);
        return;
      }
      await _deliverOther(ctx, p);
    } catch (_) {
      rejectedCount++; // nada de lo que llegue por el aire debe tumbar el módulo
    }
  }

  /// Historial: lo que yo envié antes de cerrar la app.
  void _replayOwn(MeshPacket p) {
    final ctx = _ctx;
    if (ctx == null) return;
    _mine.add(p.id);
    if (p.type == PacketType.rollCall) _myRollCalls.add(p.id);
    if (p.type != PacketType.text) return; // los privados van cifrados para el otro
    final text = p.body['t'];
    if (text is! String) return;
    ctx.bus.publish(
      MeshMessage(
        source: id,
        at: p.sentAt,
        id: p.id,
        fromNode: _nodeId,
        fromName: (p.body['n'] as String?) ?? _name,
        text: text,
        hops: 0,
        outgoing: true,
        historic: true,
      ),
    );
  }

  Future<void> _deliverOther(ModuleContext ctx, MeshPacket p) async {
    Uint8List? agreement;
    if (p.type == PacketType.announce) {
      final x = p.body['x'];
      if (x is String) {
        try {
          final k = base64.decode(x);
          if (k.length == 32) agreement = Uint8List.fromList(k);
        } catch (_) {}
      }
    }
    // En los privados el nombre va cifrado; se usa el de la libreta.
    final n = p.type == PacketType.direct ? null : p.body['n'];
    final trust = _book.observe(
      p.origin,
      p.signerKey!,
      at: p.sentAt,
      hops: p.hops,
      name: n is String ? n : null,
      agreementKey: agreement,
    );
    _publishContacts();
    final from = _book[p.origin]!.displayName;
    final verified = trust != Trust.changed;
    final at = p.replayed ? p.sentAt : ctx.now();

    switch (p.type) {
      case PacketType.text:
        await _onText(ctx, p, from, verified, at);
      case PacketType.direct:
        await _onDirect(ctx, p, from, verified, at);
      case PacketType.alert:
        _onAlert(ctx, p, from, verified, at);
      case PacketType.sos:
        _onSos(ctx, p, from, verified, at);
      case PacketType.ack:
        _onAck(ctx, p, from, at);
      case PacketType.official:
        // Un aviso "oficial" de alguien que no es quien dice no se cree.
        if (verified) _onOfficial(ctx, p, from, at);
      case PacketType.position:
        // Con la clave cambiada podría ser un impostor: no se mueve su punto.
        if (verified) _onPosition(ctx, p, from);
      case PacketType.rollCall:
        if (p.replayed || ctx.now().difference(p.sentAt) > rollCallMaxAge) return;
        ctx.bus.publish(
          MeshRollCallRequest(source: id, at: ctx.now(), requestId: p.id, fromNode: p.origin, fromName: from),
        );
      case PacketType.rollCallReply:
        final r = p.body['r'];
        if (p.recipient != _nodeId || r is! String || !_myRollCalls.contains(r)) return;
        ctx.bus.publish(
          MeshRollCallReply(
            source: id,
            at: at,
            requestId: r,
            byNode: p.origin,
            byName: from,
            ok: p.body['ok'] != false,
          ),
        );
      case PacketType.announce || PacketType.sealed || PacketType.sync || null:
        return; // la presencia ya está en la libreta de contactos
    }
  }

  Future<void> _onText(ModuleContext ctx, MeshPacket p, String from, bool verified, DateTime at) async {
    final text = p.body['t'];
    if (text is! String) return;
    ctx.bus.publish(
      MeshMessage(
        source: id,
        at: at,
        id: p.id,
        fromNode: p.origin,
        fromName: from,
        text: text,
        hops: p.hops,
        outgoing: false,
        verified: verified,
        historic: p.replayed,
      ),
    );
    if (!p.replayed) await _ack(p);
  }

  Future<void> _onDirect(ModuleContext ctx, MeshPacket p, String from, bool verified, DateTime at) async {
    if (p.recipient != _nodeId) return; // va para otro: solo se reenvía
    final clear = await _me!.openForMe(p.payload, p.addressedHeader());
    if (clear == null) {
      if (!p.replayed) rejectedCount++;
      return;
    }
    final body = MeshPacket(
      typeCode: p.typeCode,
      ttl: 0,
      hops: 0,
      id: p.id,
      origin: p.origin,
      sentAt: p.sentAt,
      payload: clear,
    ).body;
    final text = body['t'];
    if (text is! String) return;
    ctx.bus.publish(
      MeshMessage(
        source: id,
        at: at,
        id: p.id,
        fromNode: p.origin,
        fromName: from,
        text: text,
        hops: p.hops,
        outgoing: false,
        toNode: _nodeId,
        toName: _name,
        verified: verified,
        historic: p.replayed,
      ),
    );
    if (!p.replayed) await _ack(p);
  }

  /// Aviso que se añade cuando la clave de alguien ha cambiado: puede ser que
  /// reinstalara la app… o un impostor.
  static const unverifiedNote = 'Identidad NO verificada: su clave ha cambiado. Compruébalo en persona.';

  void _onAlert(ModuleContext ctx, MeshPacket p, String from, bool verified, DateTime at) {
    if (p.replayed) return; // una alerta vieja no se vuelve a avisar
    final level = AlertLevel.values.where((l) => l.name == p.body['l']).firstOrNull ?? AlertLevel.warning;
    final body = '${p.body['b'] ?? ''}';
    ctx.bus.publish(
      PeerAlert(
        source: id,
        at: at,
        fromName: from,
        fromNode: p.origin,
        // Sin identidad comprobada, una alerta no puede sonar como crítica.
        level: verified || level != AlertLevel.critical ? level : AlertLevel.warning,
        title: '${verified ? '' : '¿? '}${p.body['ti'] ?? 'Alerta'}',
        body: verified ? body : '$unverifiedNote${body.isEmpty ? '' : ' $body'}',
        hops: p.hops,
      ),
    );
  }

  void _onSos(ModuleContext ctx, MeshPacket p, String from, bool verified, DateTime at) {
    final on = p.body['on'] != false;
    final point = pointOf(p.body);
    // Un SOS siempre se avisa (puede ser alguien que reinstaló la app), pero
    // sin identidad comprobada no mueve su punto en el mapa.
    if (on && point != null && verified) _publishPosition(ctx, p, from, point, sos: true);
    if (p.replayed) return;
    final note = p.body['m'];
    final mine = _fix?.point;
    final where = point == null
        ? ' Sin posición GPS.'
        : (mine == null ? ' Posición: $point.' : ' Está ${Geo.relative(mine, point)}.');
    ctx.bus.publish(
      PeerAlert(
        source: id,
        at: at,
        fromName: from,
        fromNode: p.origin,
        level: on ? AlertLevel.critical : AlertLevel.info,
        title: on ? 'SOS' : 'SOS cancelado',
        body:
            '${verified ? '' : '$unverifiedNote '}'
            '${on ? '${note is String && note.isNotEmpty ? note : 'Necesita ayuda urgente.'}$where' : 'Ya no necesita ayuda.'}',
        hops: p.hops,
        sos: true,
        point: on ? point : null,
      ),
    );
  }

  // ------------------------------------------------- avisos del Vigía --

  /// ¿Merece la pena repartirlo al grupo? Avisos oficiales de mi zona o de al
  /// lado, y sucesos naranjas o rojos cerca. Nunca lo que ya llegó por la malla
  /// (lo reenvía el router, no hace falta volver a firmarlo).
  static bool shouldShare(WorldItem i) {
    // Solo hechos: un indicio de este móvil no se presenta a otros como aviso.
    if (i.relayed || i.claim != Claim.fact || i.level.index < WorldLevel.elevated.index) return false;
    if (i.feed == 'cap') return i.affectsYou || i.isNear;
    return i.level.index >= WorldLevel.high.index && i.isNear;
  }

  static Map<String, dynamic> worldBody(String name, WorldItem i) {
    final url = i.url;
    return {
      'n': name,
      'i': clip(i.id, 80),
      'f': i.feed,
      'h': i.hazard.name,
      'l': i.level.name,
      'ti': clip(i.title, 100),
      if (i.detail.isNotEmpty) 'd': clip(i.detail, 200),
      if (i.place case final pl?) 'pl': clip(pl, 60),
      if (i.point case final pt?) ...{
        'la': double.parse(pt.lat.toStringAsFixed(4)),
        'lo': double.parse(pt.lon.toStringAsFixed(4)),
      },
      't': i.at.millisecondsSinceEpoch ~/ 1000,
      if (url != null && utf8.encode(url).length <= 160) 'u': url,
    };
  }

  /// Lo contrario de [worldBody]. Null si falta algo o no se entiende.
  static WorldItem? worldItemOf(Map<String, dynamic> b, {required String via}) {
    final id = b['i'], feed = b['f'], title = b['ti'], t = b['t'];
    if (id is! String || feed is! String || title is! String || t is! int) return null;
    final hazard = WorldHazard.values.where((h) => h.name == b['h']).firstOrNull ?? WorldHazard.other;
    final level = WorldLevel.values.where((l) => l.name == b['l']).firstOrNull;
    if (level == null) return null;
    final d = b['d'], pl = b['pl'], u = b['u'];
    return WorldItem(
      id: id,
      feed: feed,
      hazard: hazard,
      level: level,
      title: title,
      detail: d is String ? d : '',
      place: pl is String ? pl : null,
      point: pointOf(b),
      url: u is String && u.startsWith('https://') ? u : null,
      at: DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true),
      via: via,
    );
  }

  Future<void> _shareWorld(List<WorldItem> items) async {
    if (_sharedWorld.isEmpty) {
      final saved = await _storage.read(_sharedWorldKey);
      if (saved != null) _sharedWorld.addAll(saved.split('\n').where((l) => l.isNotEmpty));
    }
    final fresh = [
      for (final i in items)
        if (shouldShare(i) && !_sharedWorld.contains('${i.id}|${i.level.index}')) i,
    ]..sort((a, b) => b.level.index - a.level.index);
    if (fresh.isEmpty) return;
    for (final i in fresh.take(maxWorldPerSnapshot)) {
      final sent = await _send(PacketType.official, worldBody(_name, i));
      if (sent == null) return;
      _sharedWorld.add('${i.id}|${i.level.index}');
    }
    while (_sharedWorld.length > 300) {
      _sharedWorld.removeAt(0);
    }
    await _storage.write(_sharedWorldKey, _sharedWorld.join('\n'));
  }

  void _onOfficial(ModuleContext ctx, MeshPacket p, String from, DateTime at) {
    final hops = p.hops;
    final item = worldItemOf(p.body, via: '$from · $hops ${hops == 1 ? 'salto' : 'saltos'}');
    if (item == null) return;
    ctx.bus.publish(MeshWorldItem(source: id, at: at, item: item, fromNode: p.origin, fromName: from, hops: hops));
  }

  void _onPosition(ModuleContext ctx, MeshPacket p, String from) {
    final point = pointOf(p.body);
    if (point != null) _publishPosition(ctx, p, from, point);
  }

  void _publishPosition(ModuleContext ctx, MeshPacket p, String from, GeoPoint point, {bool sos = false}) {
    final ac = p.body['ac'];
    ctx.bus.publish(
      PeerPosition(
        source: id,
        at: p.sentAt, // cuándo estaba ahí, no cuándo llegó
        fromNode: p.origin,
        fromName: from,
        point: point,
        accuracyM: ac is num ? ac.toDouble() : 50,
        hops: p.hops,
        sos: sos,
      ),
    );
  }

  void _onAck(ModuleContext ctx, MeshPacket p, String from, DateTime at) {
    final ids = p.body['a'];
    if (ids is! List) return;
    for (final messageId in ids.whereType<String>()) {
      if (!_mine.contains(messageId)) continue;
      _outbox.remove(messageId);
      ctx.bus.publish(MeshDelivered(source: id, at: at, messageId: messageId, byNode: p.origin, byName: from));
    }
  }

  Future<void> _persist() async {
    if (_store.dirty) {
      _store.dirty = false;
      await _storage.write(_packetsKey, _store.toJson());
    }
    if (_book.dirty) {
      _book.dirty = false;
      await _storage.write(_contactsKey, _book.toJson());
    }
  }

  @override
  Future<void> stop() async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _sosTimer?.cancel();
    _sosTimer = null;
    _announceSoon?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _router?.dispose(); // cada arranque crea un router nuevo
    _router = null;
    await _persist();
    _ctx = null;
  }
}

class _Pending {
  _Pending(this.wire, this.firstSent);
  final MeshPacket wire;
  final DateTime firstSent;
  int attempts = 1;
}
