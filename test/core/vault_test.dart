import 'package:centinela/core/events.dart';
import 'package:centinela/core/vault.dart';
import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/modules/navigation/track.dart';
import 'package:centinela/core/sealed_prefs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final key = List.generate(32, (i) => i * 7 % 256);

  test('cifra y descifra; no deja ver el texto ni se repite', () async {
    final v = Vault(key);
    const camp = '{"name":"Campamento","lat":36.79123,"lon":-2.09456}';
    final a = await v.seal(camp);
    final b = await v.seal(camp);
    expect(Vault.isSealed(a), isTrue);
    expect(a, isNot(contains('Campamento')));
    expect(a, isNot(contains('36.79')));
    expect(a, isNot(b)); // nonce al azar: el mismo dato no se reconoce dos veces
    expect(await v.open(a), camp);
    expect(await v.open(b), camp);
  });

  test('otra clave, un byte cambiado o basura: null; dato antiguo en claro: tal cual', () async {
    final v = Vault(key);
    final s = await v.seal('mensaje privado');
    expect(await Vault(Vault.newKey()).open(s), isNull);
    final body = s.substring(4).split('');
    body[20] = body[20] == 'A' ? 'B' : 'A';
    expect(await v.open('cv1:${body.join()}'), isNull);
    expect(await v.open('cv1:no-es-base64'), isNull);
    expect(await v.open('{"antiguo":true}'), '{"antiguo":true}');
    expect(() => Vault([1, 2, 3]), throwsArgumentError);
  });

  test('un camino de 5000 puntos se cifra rápido', () async {
    final v = Vault(key);
    final track = NavCodec.encodeTrack([for (var i = 0; i < 5000; i++) GeoPoint(36 + i / 1e4, -2 - i / 1e4)], 9000);
    final t = Stopwatch()..start();
    final s = await v.seal(track);
    expect(await v.open(s), track);
    expect(t.elapsedMilliseconds, lessThan(2000));
  });

  group('preferencias cifradas', () {
    test('lo antiguo en claro se cifra al leerlo; lo nuevo se guarda cifrado', () async {
      final disk = MemoryStore()..data['nav.waypoints'] = 'puntos en claro';
      final v = Vault(key);
      final s = SealedPrefsStore(inner: disk, vault: () async => v);
      expect(await s.read('nav.waypoints'), 'puntos en claro');
      expect(Vault.isSealed(disk.data['nav.waypoints']!), isTrue);
      expect(await s.read('nav.waypoints'), 'puntos en claro');

      await s.write('mesh.identitySeed', 'semilla');
      expect(disk.data['mesh.identitySeed'], isNot(contains('semilla')));
      expect(await s.read('mesh.identitySeed'), 'semilla');
      await s.write('mesh.identitySeed', null);
      expect(disk.data.containsKey('mesh.identitySeed'), isFalse);
    });

    test('si el almacén seguro no responde no se pierde nada', () async {
      final v = Vault(key);
      final disk = MemoryStore()..data['nav.waypoints'] = await v.seal('mis puntos');
      Vault? now;
      final s = SealedPrefsStore(inner: disk, vault: () async => now);
      final before = disk.data['nav.waypoints'];
      // Sin clave: no se lee y, sobre todo, no se pisa con una lista vacía.
      expect(await s.read('nav.waypoints'), isNull);
      await s.write('nav.waypoints', 'solo el punto nuevo');
      expect(disk.data['nav.waypoints'], before);
      // Lo que no estaba cifrado se sigue guardando (en claro: mejor que perderlo).
      await s.write('nav.track', 'camino');
      expect(disk.data['nav.track'], 'camino');
      // Vuelve la clave: se lee y se puede guardar.
      now = v;
      expect(await s.read('nav.waypoints'), 'mis puntos');
      await s.write('nav.waypoints', 'mis puntos y uno más');
      expect(await v.open(disk.data['nav.waypoints']!), 'mis puntos y uno más');
    });

    test('cifrado con una clave perdida: se da por vacío y se puede volver a guardar', () async {
      final disk = MemoryStore()..data['nav.track'] = await Vault(Vault.newKey()).seal('camino viejo');
      final v = Vault(key);
      final s = SealedPrefsStore(inner: disk, vault: () async => v);
      expect(await s.read('nav.track'), isNull);
      await s.write('nav.track', 'camino nuevo');
      expect(await s.read('nav.track'), 'camino nuevo');
    });
  });
}
