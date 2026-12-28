import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import '../../core/plants.dart';
import '../../core/safety.dart';
import '../../core/saber/ailments.dart';
import '../../core/saber/docs.dart';
import '../../core/saber/garden.dart';
import '../../core/saber/guides.dart';
import '../../core/saber/manuals.dart';
import '../../core/saber/videos.dart';

/// La documentación que va dentro de la app, leída una vez.
abstract final class SaberAssets {
  static Future<ManualCatalog>? _catalog;
  static Future<GuideBook>? _guides;
  static Future<AilmentBook>? _ailments;
  static Future<List<SkillVideo>>? _videos;
  static Future<GardenBook>? _garden;
  static Future<DocsIndex>? _index;
  static final _manuals = <String, Future<Manual>>{};

  static Future<ManualCatalog> catalog() =>
      _catalog ??= rootBundle.loadString('assets/saber/manuales.json').then(ManualCatalog.parse);

  static Future<GuideBook> guides() => _guides ??= () async {
    final c = await catalog();
    return GuideBook.parse(await rootBundle.loadString('assets/saber/guias.json'), manualRef: c.refOf);
  }();

  static Future<AilmentBook> ailments() =>
      _ailments ??= rootBundle.loadString('assets/saber/dolencias.json').then(AilmentBook.parse);

  static Future<List<SkillVideo>> videos() =>
      _videos ??= rootBundle.loadString('assets/saber/videos.json').then(SkillVideo.parse);

  static Future<GardenBook> garden() =>
      _garden ??= rootBundle.loadString('assets/saber/huerto.json').then(GardenBook.parse);

  static Future<Subtitles?> subtitles(String video) async {
    try {
      return Subtitles.parse(utf8.decode(gzip.decode(_bytes(await rootBundle.load('assets/saber/subtitulos/$video.json.gz')))));
    } catch (_) {
      return null; // un vídeo sin voz no lleva subtítulos
    }
  }

  static Uint8List _bytes(ByteData d) => d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);

  static Future<Uint8List> _manualBytes(String id) async =>
      _bytes(await rootBundle.load('assets/saber/manuales/$id.json.gz'));

  static Manual _decode(Uint8List gz) => Manual.fromJson(jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>);

  static Future<Manual> manual(String id) => _manuals[id] ??= () async {
    final b = await _manualBytes(id);
    return Isolate.run(() => _decode(b));
  }();

  /// El buscador de toda la documentación. Se monta en otro hilo la primera
  /// vez (un par de segundos) y se queda.
  static Future<DocsIndex> index({PlantBook? plants, Safety? safety}) => _index ??= () async {
    final c = await catalog();
    final g = await guides();
    final a = await ailments();
    final all = [for (final m in c.cards) await _manualBytes(m.id)];
    return Isolate.run(() => DocsIndex.build(guides: g, ailments: a, manuals: [for (final b in all) _decode(b)], plants: plants, safety: safety));
  }();
}
