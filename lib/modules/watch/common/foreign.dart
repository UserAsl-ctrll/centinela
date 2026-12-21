import '../../../core/watch.dart';
import 'chain.dart';
import 'routes.dart';

/// Ministerios de Exteriores para Voces (lo que dice cada gobierno), con
/// las mismas cadenas de vías que los ministerios de Defensa.
abstract final class ForeignMinistries {
  static const ruMfa = IntelSource(
    id: 'voice-mid-ru',
    name: 'Ministerio de Exteriores de Rusia (canal oficial)',
    bloc: Bloc.russia,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://t.me/s/MID_Russia',
    country: 'RU',
    lang: 'ru',
  );
  static const byMfa = IntelSource(
    id: 'voice-mfa-by',
    name: 'Ministerio de Exteriores de Bielorrusia (canal oficial)',
    bloc: Bloc.russia,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://t.me/s/BelarusMFA',
    country: 'BY',
    lang: 'ru',
  );
  static const plMfa = IntelSource(
    id: 'voice-msz-pl',
    name: 'Ministerio de Exteriores de Polonia',
    bloc: Bloc.euNato,
    kind: WatchSourceKind.official,
    reliability: Reliability.b,
    url: 'https://www.gov.pl/web/dyplomacja',
    country: 'PL',
    lang: 'pl',
  );

  static List<ChainCollector> collectors() => [
    ChainCollector(
      source: ruMfa,
      dimension: Dimension.voices,
      tags: const {'voices'},
      idPrefix: 'voice',
      routes: [const TelegramRoute('MID_Russia')],
    ),
    ChainCollector(
      source: byMfa,
      dimension: Dimension.voices,
      tags: const {'voices'},
      idPrefix: 'voice',
      routes: [const TelegramRoute('BelarusMFA')],
    ),
    ChainCollector(
      source: plMfa,
      dimension: Dimension.voices,
      tags: const {'voices'},
      idPrefix: 'voice',
      routes: [
        HtmlListRoute(
          Uri.parse('https://www.gov.pl/web/dyplomacja'),
          link: RegExp(r'^https://www\.gov\.pl/web/dyplomacja/[a-z0-9]+(?:-[a-z0-9]+){2,}$'),
          needDate: true,
        ),
      ],
    ),
  ];
}
