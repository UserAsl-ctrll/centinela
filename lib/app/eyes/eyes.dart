import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/plants.dart';
import '../../core/saber/label.dart';
import '../../core/saber/plant_eye.dart';
import '../../core/safety.dart';

/// Los ojos del móvil: hacer o elegir una foto, qué planta puede ser y qué
/// pone en una etiqueta. Todo sin conexión. En las pruebas se cambia entero.
class Eyes {
  const Eyes();

  static const _channel = MethodChannel('centinela/ojos');
  static Future<PlantLabels>? _labels;

  /// La cámara o la galería. Null si se cancela. No pide el permiso de cámara:
  /// abre la del móvil. Reducida: sobra para mirarla y cabe en la memoria.
  Future<File?> pick({required bool camera}) async {
    final x = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2400,
      maxHeight: 2400,
      imageQuality: 92,
    );
    return x == null ? null : File(x.path);
  }

  /// Si Android cerró la app mientras estaba abierta la cámara, la foto que
  /// se hizo sigue ahí.
  Future<File?> lost() async {
    try {
      final r = await ImagePicker().retrieveLostData();
      final f = r.files?.firstOrNull;
      return f == null ? null : File(f.path);
    } on Object {
      return null;
    }
  }

  /// Qué planta puede ser, con una o varias fotos de la misma.
  Future<PlantSight> plant(List<File> photos, {PlantBook? book, Safety? safety}) async {
    final labels = await (_labels ??= rootBundle.loadString('assets/saber/iris/especies.json').then(PlantLabels.parse));
    final all = <List<double>>[];
    for (final f in photos) {
      final (rgba, w, h) = await _pixels(f);
      for (final zoom in PlantEye.zooms) {
        final input = await Isolate.run(() => PlantEye.tensor(rgba, w, h, zoom: zoom));
        final out = await _channel.invokeMethod<Float32List>('plant', {'input': input});
        if (out != null) all.add(out);
      }
    }
    return PlantEye.read(all, labels, book: book, safety: safety);
  }

  Future<LabelRead> label(File photo) async {
    final lines = await _channel.invokeListMethod<String>('text', {'path': photo.path});
    return LabelReader.read((lines ?? const []).join('\n'));
  }

  /// La foto para la IA: derecha y pequeña, que tarda menos y ve lo mismo.
  Future<Uint8List> small(File photo) async {
    final codec = await _codec(photo, 896);
    try {
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      return png!.buffer.asUint8List();
    } finally {
      codec.dispose();
    }
  }

  /// Con el lado corto a [short] como mucho y ya girada como se hizo.
  static Future<ui.Codec> _codec(File f, int short) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(await f.readAsBytes());
    return ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final k = short / (w < h ? w : h);
        return k >= 1 ? ui.TargetImageSize(width: w, height: h) : ui.TargetImageSize(width: (w * k).round(), height: (h * k).round());
      },
    );
  }

  static Future<(Uint8List, int, int)> _pixels(File f) async {
    final codec = await _codec(f, 960);
    try {
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final data = await img.toByteData();
      final out = (data!.buffer.asUint8List(), img.width, img.height);
      img.dispose();
      return out;
    } finally {
      codec.dispose();
    }
  }
}
