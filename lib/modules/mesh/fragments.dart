import 'dart:math';
import 'dart:typed_data';

/// Trocea una trama en escrituras Bluetooth (que caben en MTU − 3 bytes)
/// y la recompone al otro lado.
///
/// Cabecera de cada trozo (6 bytes): | 0–3 id de trama | 4 índice | 5 total |
class Fragments {
  static const headerSize = 6;
  static const maxChunks = 255;
  static final _rng = Random();

  /// [maxWrite] = bytes útiles por escritura (MTU − 3).
  static List<Uint8List> split(Uint8List frame, int maxWrite) {
    final chunkData = maxWrite - headerSize;
    if (chunkData < 1) throw ArgumentError('MTU demasiado pequeño');
    final count = (frame.length / chunkData).ceil().clamp(1, maxChunks);
    if (frame.length > chunkData * maxChunks) throw ArgumentError('Trama demasiado grande');
    final frameId = [for (var i = 0; i < 4; i++) _rng.nextInt(256)];
    return [
      for (var i = 0; i < count; i++)
        Uint8List.fromList([
          ...frameId,
          i,
          count,
          ...frame.sublist(i * chunkData, min((i + 1) * chunkData, frame.length)),
        ]),
    ];
  }
}

/// Recompone tramas a partir de trozos que pueden llegar de varios emisores.
class Reassembler {
  Reassembler({this.timeout = const Duration(seconds: 30)});
  final Duration timeout;
  final _partial = <String, _Partial>{};

  /// Devuelve la trama completa cuando llega su último trozo.
  Uint8List? add(String sender, Uint8List chunk, DateTime now) {
    _partial.removeWhere((_, p) => now.difference(p.started) > timeout);
    if (chunk.length <= Fragments.headerSize) return null;
    final index = chunk[4], count = chunk[5];
    if (count == 0 || index >= count) return null;
    final key = '$sender:${chunk[0]}.${chunk[1]}.${chunk[2]}.${chunk[3]}';
    final p = _partial.putIfAbsent(key, () => _Partial(count, now));
    if (p.count != count) return null;
    p.parts[index] = chunk.sublist(Fragments.headerSize);
    if (p.parts.length < count) return null;
    _partial.remove(key);
    final out = BytesBuilder();
    for (var i = 0; i < count; i++) {
      out.add(p.parts[i]!);
    }
    return out.toBytes();
  }
}

class _Partial {
  _Partial(this.count, this.started);
  final int count;
  final DateTime started;
  final parts = <int, Uint8List>{};
}
