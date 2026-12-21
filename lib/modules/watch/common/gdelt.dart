import '../net.dart';
import '../part.dart';
import 'routes.dart';

/// Respaldo de último recurso: lo que GDELT ha visto publicado en unos
/// dominios. Su API DOC corta con 429 si se le pide mucho, así que se hace
/// UNA consulta combinada por hora como mucho (dominios por tandas, por
/// turnos), se guarda lo visto una semana y, ante un 429, se espera cada vez más.
class GdeltDomainPool {
  GdeltDomainPool({this.every = const Duration(hours: 1), this.chunk = 5, this.keep = const Duration(days: 7)});

  /// Mínimo entre consultas.
  final Duration every;

  /// Dominios por consulta (la API limita lo largo de la consulta).
  final int chunk;
  final Duration keep;

  static const storeKey = 'gdelt-domains';
  static final api = Uri.parse('https://api.gdeltproject.org/api/v2/doc/doc');

  final _domains = <String>[];
  Future<void>? _running;

  /// Lo apunta cada vía al crearse: así las tandas son siempre las mismas.
  void register(String domain) {
    final d = domain.toLowerCase();
    if (!_domains.contains(d)) _domains.add(d);
  }

  List<List<String>> get chunks => [
    for (var i = 0; i < _domains.length; i += chunk) _domains.sublist(i, i + chunk > _domains.length ? _domains.length : i + chunk),
  ];

  static Uri queryFor(List<String> domains) {
    final terms = [for (final d in domains) 'domain:$d'];
    final q = terms.length == 1 ? terms.single : '(${terms.join(' OR ')})';
    // A mano: GDELT quiere %20, no el '+' de los formularios.
    return Uri.parse('$api?query=${Uri.encodeComponent(q)}&mode=artlist&format=json&maxrecords=100&timespan=7d&sort=datedesc');
  }

  /// "20261220T101500Z" → fecha.
  static DateTime? seen(Object? s) {
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$').firstMatch('${s ?? ''}');
    if (m == null) return null;
    return DateTime.utc(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      int.parse(m.group(4)!),
      int.parse(m.group(5)!),
      int.parse(m.group(6)!),
    );
  }

  /// Artículos de la respuesta de la API, por dominio registrado.
  Map<String, List<SourceItem>> parse(Object? json) {
    final arts = json is Map ? json['articles'] : null;
    final out = <String, List<SourceItem>>{};
    if (arts is! List) return out;
    for (final a in arts) {
      if (a is! Map) continue;
      final url = '${a['url'] ?? ''}';
      final host = (Uri.tryParse(url)?.host ?? '${a['domain'] ?? ''}').toLowerCase();
      final d = _domains.where((d) => host == d || host.endsWith('.$d')).firstOrNull;
      final title = PageText.clean('${a['title'] ?? ''}', max: 220);
      if (d == null || url.isEmpty || title.length < 8) continue;
      (out[d] ??= []).add(SourceItem(title: title, url: url, at: seen(a['seendate'])));
    }
    return out;
  }

  /// Lo guardado de [domain], tras consultar si toca. Lanza [RouteEmpty]
  /// si aún no hay nada.
  Future<List<SourceItem>> items(CollectContext c, String domain) async {
    final d = domain.toLowerCase();
    register(d);
    await (_running ??= _maybeQuery(c, d).whenComplete(() => _running = null));
    final st = _state(c);
    final raw = (st['items'] as Map?)?[d];
    final list = [
      for (final x in (raw is List ? raw : const []))
        if (x is Map)
          SourceItem(
            title: '${x['t']}',
            url: '${x['u']}',
            at: DateTime.tryParse('${x['at']}'),
          ),
    ];
    if (list.isEmpty) {
      final err = st['error'];
      throw RouteEmpty(err == null ? 'GDELT aún no ha visto nada de $d (consulta una vez por hora)' : 'GDELT: $err');
    }
    return list;
  }

  Map<String, Object?> _state(CollectContext c) {
    final j = c.store.part(storeKey);
    return j is Map ? {for (final e in j.entries) '${e.key}': e.value} : <String, Object?>{};
  }

  Future<void> _maybeQuery(CollectContext c, String want) async {
    final st = _state(c);
    final now = c.now;
    final last = DateTime.tryParse('${st['last'] ?? ''}');
    final until = DateTime.tryParse('${st['until'] ?? ''}');
    if (last != null && now.difference(last) < every) return;
    if (until != null && now.isBefore(until)) return;
    final all = chunks;
    if (all.isEmpty) return;
    final items = <String, Object?>{
      for (final e in ((st['items'] as Map?) ?? const {}).entries) '${e.key}': e.value,
    };
    // Por turnos; pero si el dominio pedido no se ha consultado nunca, su tanda va antes.
    var turn = ((st['turn'] as num?)?.toInt() ?? 0) % all.length;
    final asked = ((st['asked'] as List?) ?? const []).map((e) => '$e').toSet();
    if (!asked.contains(want)) {
      final k = all.indexWhere((ch) => ch.contains(want));
      if (k >= 0) turn = k;
    }
    final batch = all[turn];
    st['last'] = now.toIso8601String();
    st['turn'] = turn + 1;
    st['asked'] = {...asked, ...batch}.toList();
    try {
      final got = parse(await c.net.json(queryFor(batch)));
      final cut = now.subtract(keep);
      for (final d in batch) {
        final fresh = [
          for (final i in got[d] ?? const <SourceItem>[])
            if (i.at == null || i.at!.isAfter(cut)) {'t': i.title, 'u': i.url, 'at': i.at?.toIso8601String()},
        ];
        final old = [
          for (final x in (items[d] is List ? items[d] as List : const []))
            if (x is Map && (DateTime.tryParse('${x['at']}')?.isAfter(cut) ?? false) && !fresh.any((f) => f['u'] == x['u'])) x,
        ];
        items[d] = [...fresh, ...old].take(40).toList();
      }
      st['items'] = items;
      st['error'] = null;
      st['fails'] = 0;
    } on WatchNetError catch (e) {
      final fails = ((st['fails'] as num?)?.toInt() ?? 0) + 1;
      st['fails'] = fails;
      st['error'] = e.status == 429 ? 'pide esperar (429)' : e.message;
      if (e.status == 429 || e.message.contains('JSON')) {
        final hours = fails >= 4 ? 12 : (1 << fails);
        st['until'] = now.add(Duration(hours: hours)).toIso8601String();
      }
    }
    c.store.setPart(storeKey, st);
  }
}

/// La vía GDELT de un dominio (`domain:` de GDELT incluye los subdominios,
/// p. ej. shape.nato.int dentro de nato.int).
class GdeltRoute extends SourceRoute {
  GdeltRoute(this.pool, this.domain, {this.only, this.keep}) {
    pool.register(domain);
  }
  final GdeltDomainPool pool;
  final String domain;

  /// Solo las direcciones que encajan (un subdominio, una sección).
  final RegExp? only;

  /// Solo lo que interesa de un dominio con mucho más (p. ej. un portal de
  /// todo el gobierno).
  final bool Function(SourceItem i)? keep;

  @override
  String get kind => 'gdelt';
  @override
  String get label => 'GDELT (lo que ha visto publicado)';
  @override
  String get where => 'https://api.gdeltproject.org (domain:$domain)';

  @override
  Future<List<SourceItem>> fetch(CollectContext c) async {
    final all = await pool.items(c, domain);
    final out = [
      for (final i in all)
        if ((only == null || only!.hasMatch(i.url)) && (keep == null || keep!(i))) i,
    ];
    if (out.isEmpty) throw RouteEmpty('GDELT no ha visto nada que encaje en $domain');
    return out;
  }
}
