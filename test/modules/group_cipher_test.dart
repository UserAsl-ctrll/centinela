import 'dart:convert';
import 'dart:typed_data';

import 'package:centinela/modules/mesh/group_cipher.dart';
import 'package:centinela/modules/mesh/mesh_module.dart';
import 'package:centinela/modules/mesh/packet.dart';
import 'package:centinela/modules/mesh/personal_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 16, 20);
  final keyA = List<int>.generate(32, (i) => i);
  final keyB = List<int>.generate(32, (i) => 255 - i);
  MeshPacket plain([String text = 'Nos vemos en el collado']) =>
      MeshPacket.create(PacketType.text, 'a1b2c3d4', {'n': 'Ana', 't': text}, now: now);

  test('sellar y abrir devuelve el mismo paquete, firma incluida', () async {
    final c = GroupCipher.fromKey(keyA);
    final me = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
    final p = await me.sign(plain());
    final sealed = await c.seal(p);
    expect(sealed.type, PacketType.sealed);
    expect(utf8.decode(sealed.encode(), allowMalformed: true), isNot(contains('collado')));
    // Por el aire: se codifica, se reenvía (un salto) y se decodifica.
    final arrived = MeshPacket.decode(sealed.encode())!.relayed();
    final opened = (await c.open(arrived, now))!;
    expect(opened.type, PacketType.text);
    expect(opened.body, p.body);
    expect(opened.id, p.id);
    expect(opened.hops, 1);
    expect(await PersonalKeys.verify(opened), isTrue);
  });

  test('otra clave no puede leerlo', () async {
    final sealed = await GroupCipher.fromKey(keyA).seal(plain());
    expect(await GroupCipher.fromKey(keyB).open(sealed, now), isNull);
  });

  test('cambiar origen u hora, o un solo bit del contenido, lo invalida', () async {
    final c = GroupCipher.fromKey(keyA);
    final wire = (await c.seal(plain())).encode();
    MeshPacket flip(int index) => MeshPacket.decode(Uint8List.fromList(wire)..[index] ^= 1)!;
    expect(await c.open(flip(13), now), isNull); // origen
    expect(await c.open(flip(20), now), isNull); // hora
    expect(await c.open(flip(wire.length - 20), now), isNull); // contenido
    expect(await c.open(flip(wire.length - 1), now), isNull); // MAC
    expect(await c.open(MeshPacket.decode(wire)!, now), isNotNull); // el original sí
  });

  test('cambiar fuera del sobre "efímero" o "solo el último" lo invalida', () async {
    final c = GroupCipher.fromKey(keyA);
    final wire = (await c.seal(plain())).encode();
    for (final flag in [MeshPacket.flagEphemeral, MeshPacket.flagLatestOnly]) {
      final forged = MeshPacket.decode(Uint8List.fromList(wire)..[4] |= flag)!;
      expect(await c.open(forged, now), isNull, reason: 'flag $flag');
    }
    // Uno sellado con "solo el último" de verdad se abre bien.
    final pos = MeshPacket.create(PacketType.position, 'a1b2c3d4', {'la': 1, 'lo': 2}, now: now, latestOnly: true);
    final sealed = MeshPacket.decode((await c.seal(pos)).encode())!;
    expect(sealed.latestOnly, isTrue);
    expect(await c.open(sealed, now), isNotNull);
  });

  test('rechaza capturas de hace más de 24 h', () async {
    final c = GroupCipher.fromKey(keyA);
    final s = await c.seal(plain());
    expect(await c.open(s, now.add(const Duration(hours: 23))), isNotNull);
    expect(await c.open(s, now.add(const Duration(hours: 25))), isNull);
  });

  test('el texto más largo permitido, firmado, privado y cifrado, cabe en un paquete', () async {
    final longest = MeshModule.clip('😀' * 400); // 300 bytes
    final me = await PersonalKeys.fromSeed(List.generate(64, (i) => i));
    final other = await PersonalKeys.fromSeed(List.generate(64, (i) => 99 - i));
    var p = MeshPacket.create(
      PacketType.direct,
      'a1b2c3d4',
      {'n': 'ñ' * 24, 't': longest},
      now: now,
      recipient: 'b0b0b0b0',
    );
    p = p.withPayload(await PersonalKeys.sealFor(other.agreementKey, p.payload, p.addressedHeader()));
    final s = await GroupCipher.fromKey(keyA).seal(await me.sign(p));
    expect(s.encode().length, lessThanOrEqualTo(MeshPacket.headerSize + MeshPacket.maxPayloadBytes));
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
