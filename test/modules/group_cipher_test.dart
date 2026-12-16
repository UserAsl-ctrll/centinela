import 'dart:convert';

import 'package:centinela/modules/mesh/group_cipher.dart';
import 'package:centinela/modules/mesh/mesh_module.dart';
import 'package:centinela/modules/mesh/packet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 16, 20);
  final keyA = List<int>.generate(32, (i) => i);
  final keyB = List<int>.generate(32, (i) => 255 - i);
  MeshPacket plain([String text = 'Nos vemos en el collado']) =>
      MeshPacket.create(PacketType.text, 'a1b2c3d4', {'n': 'Ana', 't': text}, now: now);

  test('sellar y abrir devuelve el mismo paquete', () async {
    final c = GroupCipher.fromKey(keyA);
    final p = plain();
    final sealed = await c.seal(p);
    expect(sealed.type, PacketType.sealed);
    expect(jsonEncode(sealed.body), isNot(contains('collado')));
    // Por el aire: se codifica, se reenvía (un salto) y se decodifica.
    final arrived = MeshPacket.decode(sealed.encode())!.relayed();
    final opened = (await c.open(arrived, now))!;
    expect(opened.type, PacketType.text);
    expect(opened.body, p.body);
    expect(opened.id, p.id);
    expect(opened.hops, 1);
  });

  test('otra clave no puede leerlo', () async {
    final sealed = await GroupCipher.fromKey(keyA).seal(plain());
    expect(await GroupCipher.fromKey(keyB).open(sealed, now), isNull);
  });

  test('cambiar origen u hora, o un solo bit del contenido, lo invalida', () async {
    final c = GroupCipher.fromKey(keyA);
    final s = await c.seal(plain());
    MeshPacket with_({String? origin, DateTime? at, String? c64}) => MeshPacket(
      typeCode: s.typeCode,
      ttl: s.ttl,
      hops: s.hops,
      id: s.id,
      origin: origin ?? s.origin,
      sentAt: at ?? s.sentAt,
      body: {'k': s.body['k'], 'c': c64 ?? s.body['c']},
    );
    final raw = base64.decode(s.body['c'] as String)..[20] ^= 1;
    expect(await c.open(with_(origin: 'ffffffff'), now), isNull);
    expect(await c.open(with_(at: now.subtract(const Duration(minutes: 1))), now), isNull);
    expect(await c.open(with_(c64: base64.encode(raw)), now), isNull);
    expect(await c.open(with_(c64: 'no es base64'), now), isNull);
  });

  test('rechaza capturas de hace más de 24 h', () async {
    final c = GroupCipher.fromKey(keyA);
    final s = await c.seal(plain());
    expect(await c.open(s, now.add(const Duration(hours: 23))), isNotNull);
    expect(await c.open(s, now.add(const Duration(hours: 25))), isNull);
  });

  test('el texto más largo permitido, cifrado, cabe en un paquete', () async {
    final longest = MeshModule.clip('😀' * 400); // 300 bytes
    final p = MeshPacket.create(PacketType.text, 'a1b2c3d4', {'n': 'ñ' * 24, 't': longest}, now: now);
    final s = await GroupCipher.fromKey(keyA).seal(p);
    expect(s.encode().length, lessThanOrEqualTo(MeshPacket.headerSize + MeshPacket.maxBodyBytes));
  });

  test('la clave depende solo de la frase normalizada', () async {
    final a = await GroupCipher.deriveKey('  Lobo  Río 7 ', rounds: 1000);
    final b = await GroupCipher.deriveKey('lobo río 7', rounds: 1000);
    final c = await GroupCipher.deriveKey('lobo río 8', rounds: 1000);
    expect(a, b);
    expect(a, isNot(c));
    expect(a.length, 32);
    expect(GroupCipher.fromKey(a).fingerprint, GroupCipher.fromKey(b).fingerprint);
    expect(GroupCipher.fromKey(a).fingerprint, matches(RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}$')));
  });

  test('derivación real: 100 000 rondas en un tiempo razonable', () async {
    final sw = Stopwatch()..start();
    await GroupCipher.deriveKey('K7QF-2MXA-9TRD');
    // En CI (JIT, sin optimizar) tarda más que en un móvil compilado.
    expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
    // ignore: avoid_print
    print('PBKDF2 100k: ${sw.elapsedMilliseconds} ms');
  });

  test('recorte: 280 caracteres o 300 bytes, sin partir emojis', () {
    expect(MeshModule.clip('a' * 400).length, 280);
    final e = MeshModule.clip('👍🏽' * 100); // emoji con tono: 8 bytes, un solo carácter visible
    expect(utf8.encode(e).length, lessThanOrEqualTo(300));
    expect(e, '👍🏽' * 37);
  });
}
