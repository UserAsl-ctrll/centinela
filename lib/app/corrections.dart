import 'dart:convert';

import '../core/key_value_store.dart';

/// Lo que la persona corrige de una situación. Se guarda en el móvil y se
/// enseña en la ficha y en «¿Acierta Centinela?»; no cambia ningún nivel.
class Correction {
  const Correction({required this.situationId, required this.title, required this.text, required this.at});
  final String situationId;
  final String title;
  final String text;
  final DateTime at;
}

abstract final class CorrectionStore {
  static const _key = 'situaciones.correcciones.v1';
  static const _max = 100;

  static Future<List<Correction>> load({KeyValueStore? store}) async {
    try {
      final raw = await (store ?? PrefsStore()).read(_key);
      final j = raw == null ? const <Object?>[] : jsonDecode(raw) as List;
      return [
        for (final c in j)
          if (c is Map && c['at'] is int)
            Correction(
              situationId: '${c['id']}',
              title: '${c['title']}',
              text: '${c['text']}',
              at: DateTime.fromMillisecondsSinceEpoch(c['at'] as int, isUtc: true),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// La más nueva, primero.
  static Future<List<Correction>> add(Correction c, {KeyValueStore? store}) async {
    final all = [c, ...await load(store: store)].take(_max).toList();
    try {
      await (store ?? PrefsStore()).write(
        _key,
        jsonEncode([
          for (final x in all) {'id': x.situationId, 'title': x.title, 'text': x.text, 'at': x.at.millisecondsSinceEpoch},
        ]),
      );
    } catch (_) {
      // Sin almacenamiento: vale para esta pantalla.
    }
    return all;
  }
}
