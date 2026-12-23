import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/imagery.dart';
import '../../modules/watch/net.dart';
import '../keys/user_keys.dart';

/// Una imagen o por qué no la hay.
class SatImage {
  const SatImage({this.bytes, this.issue, this.detail, this.caption = '', this.units = 0});
  final Uint8List? bytes;
  final ImageryIssue? issue;

  /// Texto del servidor, si lo dio (para entender el fallo).
  final String? detail;
  final String caption;

  /// Unidades de Copernicus gastadas.
  final double units;

  bool get ok => bytes != null && issue == null;
}

/// Antes y después elegidos para un punto, o por qué no los hay.
class SatPair {
  const SatPair({
    this.before,
    this.after,
    this.issue,
    this.detail,
    this.checked = 0,
    this.latest,
    this.localChecked = true,
    required this.window,
  });
  final SatScene? before;
  final SatScene? after;

  /// Por qué no hay «después» (o nada).
  final ImageryIssue? issue;
  final String? detail;

  /// Pasadas cuyas nubes se miraron justo en el punto.
  final int checked;

  /// La pasada más reciente, con nubes o sin ellas.
  final SatScene? latest;

  /// false si el servidor no dejó mirar las nubes en el punto y se eligió
  /// por las nubes de toda la escena.
  final bool localChecked;
  final SatWindows window;

  bool get ok => before != null && after != null;
}

/// Las fechas que se comparan.
class SatWindows {
  const SatWindows({
    required this.beforeFrom,
    required this.beforeTo,
    required this.afterFrom,
    required this.afterTo,
    required this.recent,
  });
  final DateTime beforeFrom;
  final DateTime beforeTo;
  final DateTime afterFrom;
  final DateTime afterTo;

  /// Sin suceso concreto (abierto desde el mapa): lo último frente a unos
  /// meses antes.
  final bool recent;

  /// Con un suceso: después = desde el suceso hasta hoy; antes = los 60 días
  /// previos. Sin suceso (o de hoy): después = los últimos 45 días; antes =
  /// los 105 anteriores a esos (en invierno, en el norte, hace falta
  /// margen para encontrar un día despejado).
  static SatWindows of(DateTime event, DateTime now, {bool radar = false}) {
    final recent = now.difference(event) < const Duration(hours: 48);
    if (recent) {
      final split = now.subtract(Duration(days: radar ? 24 : 45));
      return SatWindows(
        beforeFrom: split.subtract(Duration(days: radar ? 60 : 105)),
        beforeTo: split,
        afterFrom: split,
        afterTo: now,
        recent: true,
      );
    }
    return SatWindows(
      beforeFrom: event.subtract(Duration(days: radar ? 36 : 60)),
      beforeTo: event,
      afterFrom: event,
      afterTo: now,
      recent: false,
    );
  }
}

/// Dónde se apunta lo gastado de Copernicus.
abstract class PuStore {
  Future<PuMeter> load();
  Future<void> save(PuMeter m);
}

class PrefsPuStore implements PuStore {
  const PrefsPuStore();
  static const _key = 'sat.cdse.units';

  @override
  Future<PuMeter> load() async {
    try {
      final s = (await SharedPreferences.getInstance()).getString(_key);
      return s == null ? PuMeter() : PuMeter.fromJson(jsonDecode(s));
    } catch (_) {
      return PuMeter();
    }
  }

  @override
  Future<void> save(PuMeter m) async => (await SharedPreferences.getInstance()).setString(_key, jsonEncode(m.toJson()));
}

class MemoryPuStore implements PuStore {
  PuMeter meter = PuMeter();
  @override
  Future<PuMeter> load() async => meter;
  @override
  Future<void> save(PuMeter m) async => meter = m;
}

/// Habla con los servicios de imágenes: Planetary Computer (sin clave),
/// Copernicus (con la cuenta del usuario) y GIBS (vista amplia).
class SatService {
  SatService({WatchNet? net, UserKeys? keys, PuStore? units, DateTime Function()? clock})
    : net = net ?? HttpWatchNet(timeout: const Duration(seconds: 40)),
      keys = keys ?? UserKeys(),
      units = units ?? const PrefsPuStore(),
      clock = clock ?? DateTime.now;

  final WatchNet net;
  final UserKeys keys;
  final PuStore units;
  final DateTime Function() clock;

  ({String token, DateTime expires})? _token;
  String? _tokenFor;

  Future<bool> hasCopernicus() async => (await keys.copernicus()) != null;

  /// Escenas recientes de Sentinel-2 sobre el punto (sin clave).
  Future<List<SatScene>> scenes(double lat, double lon, DateTime from, DateTime to) async =>
      PlanetaryComputer.parse(await net.json(PlanetaryComputer.items(lat, lon, from, to)));

  /// Pasadas de radar Sentinel-1 sobre el punto (sin clave).
  Future<List<SatScene>> radarScenes(double lat, double lon, DateTime from, DateTime to) async =>
      PlanetaryComputer.parse(await net.json(PlanetaryComputer.radarItems(lat, lon, from, to)));

  final _local = <String, double?>{};

  /// Nubes justo encima del punto en una escena (0–1), mirando la capa SCL
  /// en el centro y en cuatro puntos a ~300 m. null: la escena no cubre el
  /// punto. Lanza [WatchNetError] si el servidor no responde.
  Future<double?> localCloud(SatScene s, double lat, double lon) async {
    final id = s.id;
    if (id == null) return null;
    final key = '$id@${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)}';
    if (_local.containsKey(key)) return _local[key];
    Future<bool?> probe((double, double) p) async =>
        PlanetaryComputer.sclClear(PlanetaryComputer.pointValue(await net.json(PlanetaryComputer.point(id, p.$1, p.$2))));
    final probes = PlanetaryComputer.probes(lat, lon);
    final center = await probe(probes.first);
    double? v;
    if (center == false) {
      v = 1; // nube justo en el sitio: no hace falta mirar más
    } else {
      final rest = await Future.wait(probes.skip(1).map((p) => probe(p).catchError((Object _) => null)));
      final seen = [?center, ...rest.whereType<bool>()];
      v = seen.isEmpty ? null : seen.where((c) => !c).length / seen.length;
    }
    return _local[key] = v;
  }

  /// Nubes aceptables en el punto (como mucho 1 de 5 puntos).
  static const clearEnough = 0.2;

  /// La pasada más reciente sin nubes en el punto, mirando como mucho
  /// [maxChecks]. Si el servidor no deja mirar el punto, la más reciente con
  /// pocas nubes en la escena entera.
  Future<({SatScene? scene, int checked, bool local})> _firstClear(
    List<SatScene> scenes,
    double lat,
    double lon,
    int maxChecks,
  ) async {
    final sorted = scenes.where((s) => s.cloud < 98).toList()..sort((a, b) => (b.at ?? b.day).compareTo(a.at ?? a.day));
    var checked = 0;
    for (final s in sorted) {
      if (checked >= maxChecks) break;
      checked++;
      try {
        final c = await localCloud(s, lat, lon);
        if (c != null && c <= clearEnough) return (scene: s.withLocal(c), checked: checked, local: true);
      } on WatchNetError {
        final fallback = sorted.where((x) => x.cloud <= 30).firstOrNull;
        return (scene: fallback, checked: checked, local: false);
      }
    }
    return (scene: null, checked: checked, local: true);
  }

  /// Antes y después en Sentinel-2 (color, NDVI y NBR usan las mismas).
  Future<SatPair> opticalPair(double lat, double lon, DateTime event, DateTime now, {int maxChecks = 6}) async {
    final w = SatWindows.of(event, now);
    List<SatScene> after, before;
    try {
      final r = await Future.wait([
        net.json(PlanetaryComputer.items(lat, lon, w.afterFrom, w.afterTo)),
        net.json(PlanetaryComputer.items(lat, lon, w.beforeFrom, w.beforeTo)),
      ]);
      after = PlanetaryComputer.parse(r[0]);
      before = PlanetaryComputer.parse(r[1]);
    } on WatchNetError catch (e) {
      return SatPair(issue: e.status == null ? ImageryIssue.offline : ImageryIssue.server, detail: e.message, window: w);
    }
    final latest = [...after, ...before].fold<SatScene?>(
      null,
      (m, s) => m == null || (s.at ?? s.day).isAfter(m.at ?? m.day) ? s : m,
    );
    final a = await _firstClear(after, lat, lon, maxChecks);
    final b = await _firstClear(before, lat, lon, maxChecks);
    final issue = a.scene != null ? null : (after.isEmpty ? ImageryIssue.noPass : ImageryIssue.clouds);
    return SatPair(
      before: b.scene,
      after: a.scene,
      issue: issue,
      checked: a.checked + b.checked,
      latest: latest,
      localChecked: a.local && b.local,
      window: w,
    );
  }

  /// Antes y después en radar Sentinel-1, con la misma geometría de pasada.
  Future<SatPair> radarPair(double lat, double lon, DateTime event, DateTime now) async {
    final w = SatWindows.of(event, now, radar: true);
    try {
      final scenes = await radarScenes(lat, lon, w.beforeFrom, w.afterTo);
      final p = PlanetaryComputer.radarPair(scenes, w.afterFrom);
      return SatPair(
        before: p.before,
        after: p.after,
        issue: p.after == null ? ImageryIssue.noPass : null,
        latest: scenes.firstOrNull,
        window: w,
      );
    } on WatchNetError catch (e) {
      return SatPair(issue: e.status == null ? ImageryIssue.offline : ImageryIssue.server, detail: e.message, window: w);
    }
  }

  /// Token de Copernicus (se reutiliza hasta que caduca).
  Future<String?> token({bool force = false}) async {
    final k = await keys.copernicus();
    if (k == null) return null;
    final now = clock();
    final t = _token;
    if (!force && t != null && _tokenFor == k.id && now.isBefore(t.expires)) return t.token;
    final res = await net.post(
      Cdse.tokenUrl,
      body: utf8.encode(Cdse.tokenBody(k.id, k.secret)),
      headers: const {'Content-Type': 'application/x-www-form-urlencoded', 'Accept': 'application/json'},
    );
    Object? json;
    try {
      json = jsonDecode(utf8.decode(res));
    } on FormatException {
      json = null;
    }
    final parsed = Cdse.parseToken(json, now);
    if (parsed == null) throw const WatchNetError('Respuesta de token no válida');
    _token = parsed;
    _tokenFor = k.id;
    return parsed.token;
  }

  /// Comprueba la cuenta: null si va bien; si no, el motivo.
  Future<ImageryIssue?> checkCopernicus() async {
    try {
      return await token(force: true) == null ? ImageryIssue.noKey : null;
    } on WatchNetError catch (e) {
      return e.status == 401 || e.status == 400 ? ImageryIssue.badKey : ImageryIssue.offline;
    }
  }

  /// Una imagen de la Process API de Copernicus.
  Future<SatImage> copernicus(
    CdseView view,
    double lat,
    double lon,
    DateTime from,
    DateTime to, {
    double km = 10,
    int size = 512,
    String caption = '',
  }) async {
    final cost = Cdse.units(view, size, size);
    final meter = await units.load();
    final now = clock();
    if (!meter.canSpend(now, cost)) return SatImage(issue: ImageryIssue.quota, caption: caption);
    try {
      final t = await token();
      if (t == null) return SatImage(issue: ImageryIssue.noKey, caption: caption);
      final bytes = await net.post(
        Cdse.processUrl,
        body: utf8.encode(jsonEncode(Cdse.processBody(view, lat, lon, from, to, km: km, size: size))),
        headers: {'Authorization': 'Bearer $t', 'Content-Type': 'application/json', 'Accept': 'image/png'},
      );
      meter.spend(now, cost);
      await units.save(meter);
      if (_looksLikeText(bytes)) {
        return SatImage(issue: ImageryIssue.server, detail: _short(utf8.decode(bytes, allowMalformed: true)), caption: caption);
      }
      return SatImage(bytes: bytes, caption: caption, units: cost);
    } on WatchNetError catch (e) {
      final issue = switch (e.status) {
        401 || 403 => ImageryIssue.badKey,
        429 => ImageryIssue.quota,
        null => ImageryIssue.offline,
        _ => ImageryIssue.server,
      };
      return SatImage(issue: issue, detail: e.message, caption: caption);
    }
  }

  /// Un recorte de GIBS, explicando el error si en vez de imagen llega XML.
  Future<SatImage> gibs(Uri uri, {String caption = ''}) async {
    try {
      final b = await net.bytes(uri, accept: 'image/*');
      if (_looksLikeText(b)) {
        final err = Gibs.serviceError(utf8.decode(b, allowMalformed: true));
        return SatImage(issue: ImageryIssue.server, detail: err, caption: caption);
      }
      // Un día sin publicar no da error: da una imagen negra entera.
      if (await blank(b)) return SatImage(issue: ImageryIssue.server, detail: notPublished, caption: caption);
      return SatImage(bytes: b, caption: caption);
    } on WatchNetError catch (e) {
      return SatImage(issue: e.status == null ? ImageryIssue.offline : ImageryIssue.server, detail: e.message, caption: caption);
    }
  }

  static const notPublished = 'La NASA aún no ha publicado la imagen de ese día.';

  /// La primera imagen que sirva de la lista (petición, pie). Sin conexión no
  /// se insiste: fallarían todas.
  Future<SatImage> firstOf(List<(Uri, String)> options) async {
    SatImage? last;
    for (final (uri, caption) in options) {
      last = await gibs(uri, caption: caption);
      if (last.ok || last.issue == ImageryIssue.offline) return last;
    }
    return SatImage(issue: ImageryIssue.server, detail: notPublished, caption: options.first.$2);
  }

  /// ¿Es una imagen negra entera? Si no se puede leer, se da por buena.
  static Future<bool> blank(Uint8List b) async {
    try {
      final codec = await ui.instantiateImageCodec(b, targetWidth: 64);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      codec.dispose();
      return data != null && isBlank(data.buffer.asUint8List());
    } catch (_) {
      return false;
    }
  }

  static bool isBlank(Uint8List rgba) {
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      if (rgba[i + 3] > 0 && (rgba[i] > 3 || rgba[i + 1] > 3 || rgba[i + 2] > 3)) return false;
    }
    return true;
  }

  Future<PuMeter> meter() => units.load();

  static bool _looksLikeText(Uint8List b) {
    if (b.isEmpty) return true;
    final head = String.fromCharCodes(b.take(64)).trimLeft();
    return head.startsWith('<') || head.startsWith('{');
  }

  static String _short(String s) => s.length > 200 ? '${s.substring(0, 200)}…' : s;
}
