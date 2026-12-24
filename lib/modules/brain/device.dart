import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/ai.dart';

/// Cómo es este móvil y cómo está ahora.
class DeviceFacts {
  const DeviceFacts({this.ramMb = 0, this.freeMb = 0, this.cores = 0, this.arm64 = true, this.hot = false, this.powerSave = false});

  /// Memoria total. 0: no se sabe.
  final int ramMb;

  /// Espacio libre. 0: no se sabe.
  final int freeMb;
  final int cores;
  final bool arm64;

  /// El sistema dice que está caliente.
  final bool hot;

  /// Ahorro de batería del sistema.
  final bool powerSave;
}

abstract class DeviceProbe {
  Future<DeviceFacts> read();
}

/// Pregunta a Android, con tope de tiempo. Si no contesta, lo mínimo que se
/// puede leer sin él.
class PlatformDeviceProbe implements DeviceProbe {
  static const _channel = MethodChannel('centinela/device');

  @override
  Future<DeviceFacts> read() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('facts').timeout(const Duration(seconds: 3));
      if (m != null) {
        int n(String k) => (m[k] as num?)?.toInt() ?? 0;
        return DeviceFacts(
          ramMb: n('ramMb'),
          freeMb: n('freeMb'),
          cores: n('cores'),
          arm64: m['arm64'] != false,
          hot: m['hot'] == true,
          powerSave: m['powerSave'] == true,
        );
      }
    } catch (_) {}
    return DeviceFacts(ramMb: await _ram(), cores: Platform.numberOfProcessors);
  }

  static Future<int> _ram() async {
    try {
      final t = await File('/proc/meminfo').readAsString();
      final kb = RegExp(r'MemTotal:\s+(\d+)').firstMatch(t)?.group(1);
      return kb == null ? 0 : int.parse(kb) ~/ 1024;
    } catch (_) {
      return 0;
    }
  }
}

/// Qué se instala en este móvil. La persona no lo ve: solo cuánto ocupa.
class BrainPlan {
  const BrainPlan({this.models = const [], this.problem});
  final List<AiModelSpec> models;

  /// Por qué no se puede, en claro.
  final String? problem;

  int get bytes => models.fold(0, (s, m) => s + m.sizeBytes);
  /// El que analiza. Null: en este móvil los análisis salen de las reglas.
  AiModelSpec? get writer => models.where((m) => m.task != AiTask.search).firstOrNull;

  /// Medido con los casos dorados (docs/INTELIGENCIA.md): el que mejor cita y
  /// redacta, y además el más rápido.
  static const strong = AiCatalog.visionModel;
  static const embeddings = 'embeddinggemma-270m';

  /// Los de 8 GB dicen ~7.300 MB; los de 6 GB, ~5.500; los de 4 GB, ~3.700.
  /// Solo en los de 8 GB: en la prueba pidió unos 2,5 GB suyos más el archivo.
  static const strongRamMb = 6800;
  static const lightRamMb = 2700;

  static AiModelSpec _spec(String id) => AiCatalog.byId(id)!;
  static int _mb(int bytes) => (bytes / (1 << 20)).ceil();

  /// [installed]: ya están en el móvil y no piden sitio.
  static BrainPlan choose(DeviceFacts d, {Set<String> installed = const {}}) {
    if (!d.arm64) return const BrainPlan(problem: 'El procesador de este móvil no puede con la inteligencia. Todo lo demás funciona igual, con reglas.');
    if (d.ramMb > 0 && d.ramMb < lightRamMb) {
      return const BrainPlan(problem: 'Este móvil tiene poca memoria para la inteligencia. Todo lo demás funciona igual, con reglas.');
    }
    // Hueco para que el móvil siga respirando.
    const spare = 1200;
    bool fits(List<String> ids) {
      if (d.freeMb == 0) return true;
      final need = ids.where((i) => !installed.contains(i)).fold(0, (s, i) => s + _mb(_spec(i).sizeBytes));
      return need == 0 || need + spare <= d.freeMb;
    }

    final able = d.ramMb == 0 ? false : d.ramMb >= strongRamMb && (d.cores == 0 || d.cores >= 6);
    if (able && fits([strong, embeddings])) return BrainPlan(models: [_spec(embeddings), _spec(strong)]);
    // Con menos memoria se probó un modelo cinco veces más pequeño y se
    // inventaba quién dijo qué: mejor reglas que una IA que confunde. Queda
    // la parte que busca y agrupa por significado.
    if (able || !fits([embeddings])) {
      final need = _mb(_spec(able ? strong : embeddings).sizeBytes) + (able ? _mb(_spec(embeddings).sizeBytes) : 0) + spare;
      return BrainPlan(problem: 'Falta espacio: libera unos ${need - d.freeMb} MB y vuelve a intentarlo.');
    }
    return BrainPlan(models: [_spec(embeddings)]);
  }
}
