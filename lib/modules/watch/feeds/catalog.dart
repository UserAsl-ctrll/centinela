import 'dart:convert';

import '../../../core/sanctions.dart';
import '../../../core/situation.dart';
import '../../../core/watch.dart';

/// Cada cuánto se mira una fuente.
enum FeedLevel {
  critical(Duration(minutes: 15), Duration(minutes: 45)),
  normal(Duration(minutes: 45), Duration(hours: 3)),
  slow(Duration(hours: 4), Duration(hours: 12));

  const FeedLevel(this.every, this.atMost);

  /// Su ritmo cuando trae cosas nuevas.
  final Duration every;

  /// Hasta dónde se estira si no las trae.
  final Duration atMost;
}

/// Una fuente del catálogo (`assets/intel/feeds.json`): titular, entradilla
/// corta y enlace; nunca el texto.
class FeedSource {
  const FeedSource({
    required this.id,
    required this.name,
    required this.url,
    required this.web,
    required this.lang,
    required this.bloc,
    required this.kind,
    this.reliability = Reliability.b,
    this.level = FeedLevel.normal,
    this.country,
    this.layers = const {},
    this.owner,
    this.stake,
    this.license = '',
    this.kb = 0,
    this.validators = false,
    this.newestFirst = false,
  });
  final String id;
  final String name;
  final String url;
  final String web;
  final String lang;
  final Bloc bloc;
  final WatchSourceKind kind;
  final Reliability reliability;
  final FeedLevel level;
  final String? country;

  /// Las capas que mira. La primera es la suya por defecto.
  final Set<SituationDomain> layers;

  /// Quién manda en ella, si comparte dueño con otras.
  final String? owner;

  /// En nombre de quién habla (un Estado, la OTAN, la propia empresa). Lo que
  /// dice sobre lo suyo son palabras, no una prueba.
  final String? stake;
  final String license;

  /// Lo que pesaba comprimida al comprobarla, en kB.
  final int kb;

  /// Contesta «sin cambios» (304) sin mandar nada.
  final bool validators;

  /// Va de lo más nuevo a lo más viejo: se puede dejar de leer al llegar a lo
  /// que ya se tiene.
  final bool newestFirst;

  String get sourceId => 'news:$id';

  /// Mira algo concreto (salud, ciber, defensa…), no la actualidad general.
  bool get specialist =>
      layers.isNotEmpty && layers.first != SituationDomain.political && layers.first != SituationDomain.social;

  IntelSource get source => IntelSource(
    id: sourceId,
    name: name,
    bloc: bloc,
    kind: kind,
    reliability: reliability,
    url: web,
    lang: lang,
    country: country,
    license: license.isEmpty ? 'Titular y enlace' : license,
    layers: layers,
  );
}

class FeedCatalog {
  FeedCatalog(this.sources) : byId = {for (final s in sources) s.sourceId: s};
  final List<FeedSource> sources;
  final Map<String, FeedSource> byId;

  static final empty = FeedCatalog(const []);
  static const asset = 'assets/intel/feeds.json';

  static const _kinds = {
    'media': WatchSourceKind.media,
    'agency': WatchSourceKind.agency,
    'official': WatchSourceKind.official,
    'company': WatchSourceKind.company,
    'thinktank': WatchSourceKind.thinkTank,
    'scientific': WatchSourceKind.scientific,
  };

  /// Lee el catálogo. Una fuente mal escrita o de un medio sancionado se
  /// salta; las demás siguen.
  static FeedCatalog parse(String text) {
    final j = jsonDecode(text);
    final licenses = j is Map && j['licenses'] is Map ? j['licenses'] as Map : const <String, Object?>{};
    final out = <FeedSource>[];
    for (final x in (j is Map ? j['items'] as List? : null) ?? const []) {
      if (x is! Map) continue;
      final bloc = Bloc.values.where((b) => b.name == x['bloc']).firstOrNull;
      final kind = _kinds[x['type']];
      final url = Uri.tryParse('${x['url']}');
      if (bloc == null || kind == null || url == null || !url.hasAuthority || x['id'] is! String) continue;
      if (EuSanctions.isBlocked(url) || EuSanctions.isBlockedUrl('${x['web']}')) continue;
      out.add(
        FeedSource(
          id: x['id'] as String,
          name: '${x['name']}',
          url: '${x['url']}',
          web: '${x['web']}',
          lang: '${x['lang'] ?? 'en'}',
          bloc: bloc,
          kind: kind,
          reliability: Reliability.values.where((r) => r.name == x['rel']).firstOrNull ?? Reliability.f,
          level: FeedLevel.values.where((l) => l.name == x['level']).firstOrNull ?? FeedLevel.slow,
          country: x['cc'] as String?,
          layers: {
            for (final l in (x['layers'] as List?) ?? const [])
              for (final d in SituationDomain.values)
                if (d.name == l) d,
          },
          owner: x['owner'] as String?,
          stake: x['stake'] as String?,
          license: '${licenses[x['lic']] ?? ''}',
          kb: (x['kb'] as num?)?.toInt() ?? 0,
          validators: x['c304'] == true,
          newestFirst: x['top'] == true,
        ),
      );
    }
    return FeedCatalog(out);
  }
}
