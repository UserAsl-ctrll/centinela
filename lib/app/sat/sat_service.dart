import 'dart:convert';
import 'dart:typed_data';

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
      return SatImage(bytes: b, caption: caption);
    } on WatchNetError catch (e) {
      return SatImage(issue: e.status == null ? ImageryIssue.offline : ImageryIssue.server, detail: e.message, caption: caption);
    }
  }

  Future<PuMeter> meter() => units.load();

  static bool _looksLikeText(Uint8List b) {
    if (b.isEmpty) return true;
    final head = String.fromCharCodes(b.take(64)).trimLeft();
    return head.startsWith('<') || head.startsWith('{');
  }

  static String _short(String s) => s.length > 200 ? '${s.substring(0, 200)}…' : s;
}
