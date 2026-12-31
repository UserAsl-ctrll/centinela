// Que las fuentes no dependan de que alguien las cuide. Cuando una lleva días
// sin contestar, la central entra en su web, busca la dirección nueva de sus
// titulares y, si funciona, la usa desde la vuelta siguiente.
import 'dart:convert';
import 'dart:io';

import 'package:centinela/core/key_value_store.dart';
import 'package:centinela/core/sanctions.dart';
import 'package:centinela/modules/watch/feeds/catalog.dart';
import 'package:centinela/modules/watch/feeds/scan.dart';
import 'package:centinela/modules/watch/store.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:html/parser.dart' as html;

class FeedRepair {
  FeedRepair(this.store);
  final KeyValueStore store;
  static const _key = 'fuentes.arregladas';
  static const _tried = 'fuentes.intentos';

  /// Fallos seguidos antes de buscarle otra dirección.
  static const patience = 5;

  /// Cuántas se miran por vuelta, y cada cuánto se vuelve a probar una.
  static const perRound = 4;
  static const again = Duration(days: 3);

  Map<String, String> fixed = {};
  FeedCatalog _all = FeedCatalog.empty;

  /// El catálogo de la app con las direcciones arregladas.
  Future<String> catalog(String asset) async {
    final text = await rootBundle.loadString(asset);
    try {
      fixed = (jsonDecode(await store.read(_key) ?? '{}') as Map).cast<String, String>();
    } catch (_) {
      fixed = {};
    }
    final j = jsonDecode(text) as Map<String, dynamic>;
    for (final x in j['items'] as List) {
      if (fixed[(x as Map)['id']] case final u?) x['url'] = u;
    }
    final out = jsonEncode(j);
    _all = FeedCatalog.parse(out);
    return out;
  }

  static String _site(String host) {
    final p = host.toLowerCase().split('.');
    return p.length <= 2 ? p.join('.') : p.sublist(p.length - (p[p.length - 2].length <= 3 ? 3 : 2)).join('.');
  }

  Future<void> run(WatchStore watch) async {
    Map<String, Object?> tried;
    try {
      tried = (jsonDecode(await store.read(_tried) ?? '{}') as Map).cast<String, Object?>();
    } catch (_) {
      tried = {};
    }
    final now = DateTime.now().toUtc();
    final sick = [
      for (final f in _all.sources)
        if ((watch.health[f.sourceId]?.failures ?? 0) >= patience)
          if (DateTime.tryParse('${tried[f.id]}') case final t when t == null || now.difference(t) > again) f,
    ];
    for (final f in sick.take(perRound)) {
      tried[f.id] = now.toIso8601String();
      try {
        final u = await _find(f);
        if (u != null && u != f.url) {
          fixed[f.id] = u;
          stdout.writeln('CENTRAL arreglada ${f.id}: $u');
        }
      } catch (_) {
        // Otra vez será.
      }
    }
    await store.write(_key, jsonEncode(fixed));
    await store.write(_tried, jsonEncode(tried));
  }

  Future<String?> _find(FeedSource f) async {
    final web = Uri.parse(f.web);
    final page = html.parse(await _get(web));
    final links = {
      for (final l in page.querySelectorAll('link[rel="alternate"]'))
        if (RegExp('rss|atom|xml').hasMatch(l.attributes['type'] ?? ''))
          if (l.attributes['href'] case final h?) web.resolve(h),
      for (final p in const ['/feed/', '/rss', '/rss.xml', '/feed.xml', '/index.xml']) web.resolve(p),
    };
    for (final u in links.take(8)) {
      // Solo dentro de su propia web: nadie se hace pasar por otro.
      if (u.scheme != 'https' || _site(u.host) != _site(web.host) || EuSanctions.isBlocked(u) || u.path.contains('comments')) continue;
      try {
        final got = FeedScan.parse(await _get(u), max: 20);
        final fresh = got.where((e) => e.at != null && DateTime.now().difference(e.at!).inDays < 10).length;
        if (fresh >= 2) return '$u';
      } catch (_) {}
    }
    return null;
  }

  static Future<String> _get(Uri u) async {
    final c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'Centinela/1.0 (+https://github.com/UserAsl-ctrll/centinela)';
    try {
      final res = await (await c.getUrl(u)).close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) throw HttpException('${res.statusCode}');
      final out = <int>[];
      await for (final x in res.timeout(const Duration(seconds: 10))) {
        out.addAll(x);
        if (out.length > 3 << 20) break;
      }
      return utf8.decode(out, allowMalformed: true);
    } finally {
      c.close(force: true);
    }
  }
}
