import 'package:centinela/app/screens/world_warning.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/events.dart';
import 'package:centinela/core/search.dart';
import 'package:centinela/core/warning.dart';
import 'package:centinela/modules/osint/engine/series.dart';
import 'package:centinela/modules/osint/warning.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime.utc(2026, 12, 20, 10);

Map<String, Object?> gdelt(List<String> titles) => {
  'articles': [for (final (i, t) in titles.indexed) {'title': t, 'url': 'https://n.example/$i'}],
};

WorldItem item(String feed, String id, String cc, {WorldLevel level = WorldLevel.high}) =>
    WorldItem(id: id, feed: feed, hazard: WorldHazard.unrest, level: level, title: '$feed en $cc', at: now, country: cc);

WarningIndicator ind(WarningDim d) => WarningIndicator(dim: d, label: d.label);

void main() {
  group('prensa por dimensión', () {
    test('cuenta por país con nombres y gentilicios, una vez por titular', () {
      final m = WarningQueries.mentions(
        gdelt([
          'Russian reservists called up near border',
          'Russian reservists called up near border', // la misma en otro medio
          'Ukraine and Poland sign defense pact',
          'North Korean troops drill',
          'Weather is nice',
        ]),
      );
      expect(m['RU'], hasLength(1));
      expect(m['UA'], hasLength(1));
      expect(m['PL'], hasLength(1));
      expect(m['KP'], hasLength(1));
      expect(m.containsKey('KR'), isFalse);
    });

    test('las consultas son frases concretas, en inglés y de una semana', () {
      final u = WarningQueries.uri(WarningDim.legal);
      expect(u.queryParameters['query'], contains('"martial law"'));
      expect(u.queryParameters['query'], contains('sourcelang:english'));
      expect(u.queryParameters['timespan'], '7d');
      expect(WarningQueries.byDim.keys, hasLength(8), reason: 'economía y estructura salen de datos, no de prensa');
    });

    test('cuenta solo si sale de lo normal', () {
      final arts = [for (var i = 0; i < 6; i++) (title: 't$i', url: 'u')];
      expect(Warning.fromPress(WarningDim.military, arts, null), isNull, reason: 'sin historia hacen falta 8');
      expect(Warning.fromPress(WarningDim.military, arts, 5), isNull, reason: 'como siempre');
      final i = Warning.fromPress(WarningDim.military, arts, 2)!;
      expect(i.label, contains('lo normal, ~2'));
      expect(i.strong, isFalse);
      expect(Warning.fromPress(WarningDim.military, arts, 1.5)!.strong, isTrue);
    });

    test('la línea base sale de lo guardado día a día', () {
      final book = SeriesBook();
      for (var d = 1; d <= 10; d++) {
        Warning.record(book, WarningDim.military, {
          'RU': [for (var i = 0; i < 3; i++) (title: 't', url: 'u')],
        }, now.subtract(Duration(days: d)));
      }
      expect(Warning.baseline(book, WarningDim.military, 'RU', now), 3);
      expect(Warning.baseline(book, WarningDim.military, 'FR', now), isNull);
    });
  });

  group('convergencia', () {
    test('una sola es vigilar; solo palabras no pasan de atención; hechos y tres, convergencia; cinco con dos hechos, alerta', () {
      WarningLevel lvl(List<WarningDim> d) => WarningCountry(code: 'XX', name: 'X', indicators: [for (final x in d) ind(x)]).level;
      expect(lvl([]), WarningLevel.quiet);
      expect(lvl([WarningDim.information]), WarningLevel.watch);
      expect(lvl([WarningDim.information, WarningDim.social, WarningDim.alliances, WarningDim.economic]), WarningLevel.attention);
      expect(lvl([WarningDim.military, WarningDim.social, WarningDim.information]), WarningLevel.convergence);
      expect(
        lvl([WarningDim.military, WarningDim.legal, WarningDim.social, WarningDim.information, WarningDim.alliances]),
        WarningLevel.alert,
      );
    });

    test('dice cuándo VIEWS y las señales no coinciden', () {
      const v = ViewsForecast(probability: 0.95, fatalities: 300, year: 2027, month: 1);
      expect(WarningCountry(code: 'A', name: 'A', views: v).disagreement, contains('no las estemos viendo'));
      final busy = WarningCountry(
        code: 'B',
        name: 'B',
        indicators: [ind(WarningDim.military), ind(WarningDim.legal), ind(WarningDim.social)],
        views: const ViewsForecast(probability: 0.02, fatalities: 0, year: 2027, month: 1),
      );
      expect(busy.disagreement, contains('aún no lo recoge'));
    });

    test('junta hechos del vigía, prensa, desgaste y VIEWS en un tablero ordenado', () {
      final book = SeriesBook();
      final b = Warning.assess(
        now: now,
        items: [
          item('state', 'state:XA:od', 'XA'), // evacuación: diplomacia
          item('adsb', 'adsb:1', 'XA'), // militar
          item('ioda', 'ioda:1', 'XB'), // interna
        ],
        sets: const [],
        press: {
          WarningDim.legal: {
            'XA': [for (var i = 0; i < 9; i++) (title: 'Martial law in XA $i', url: 'u$i')],
          },
        },
        book: book,
        cycle: const [
          CycleCountry(
            code: 'XB',
            name: 'B',
            checks: [
              CycleCheck(label: 'deuda', value: '1', stressed: true),
              CycleCheck(label: 'déficit', value: '1', stressed: true),
              CycleCheck(label: 'peso', value: '1', stressed: true),
            ],
          ),
        ],
        views: const {'XA': ViewsForecast(probability: 0.93, fatalities: 1200, year: 2027, month: 1)},
      );
      final a = b.countries.first;
      expect(a.code, 'XA');
      expect(a.dims, {WarningDim.diplomatic, WarningDim.military, WarningDim.legal, WarningDim.structural});
      expect(a.level, WarningLevel.convergence);
      expect(a.indicators.firstWhere((i) => i.dim == WarningDim.structural).label, contains('93 %'));
      expect(b.of('XB')!.dims, {WarningDim.internal, WarningDim.economic});
    });

    test('recuerda cuándo se encendió cada dimensión (sincronía)', () {
      final b1 = WarningBoard(source: 't', at: now, countries: [WarningCountry(code: 'A', name: 'A', indicators: [ind(WarningDim.military)])]);
      final s1 = Warning.updateSeen(const {}, b1, now.subtract(const Duration(days: 40)));
      final b2 = WarningBoard(
        source: 't',
        at: now,
        countries: [WarningCountry(code: 'A', name: 'A', indicators: [ind(WarningDim.military), ind(WarningDim.legal)])],
      );
      final s2 = Warning.updateSeen(s1, b2, now);
      final c = WarningCountry(code: 'A', name: 'A', indicators: b2.countries.first.indicators, firstSeen: s2['A']!);
      expect(c.synchrony(now), 1, reason: 'lo militar lleva 40 días; lo legal es nuevo');
    });
  });

  group('VIEWS', () {
    test('prueba las ediciones de la más nueva a la más vieja y pide el mes siguiente', () {
      final c = ViewsSource.candidates(DateTime.utc(2026, 12, 20));
      expect(c.first.run, 'fatalities004_2026_11_t01');
      expect(c[1].run, 'fatalities003_2026_11_t01');
      expect((c.first.year, c.first.month), (2026, 12));
      expect(c.last.run, 'fatalities003_2026_08_t01');
      final u = ViewsSource.uri('fatalities003_2026_10_t01', 2026, 11);
      expect(u.path, '/fatalities003_2026_10_t01/cm/sb');
      expect(u.queryParameters['date_start'], '2026-11-01');
    });

    test('lee las filas por nombre de país', () {
      final f = ViewsSource.parse({
        'next_page': '',
        'data': [
          {'name': 'Ukraine', 'isoab': 'UKR', 'year': 2026, 'month': 11, 'main_mean': 4350.73, 'main_dich': 1.0},
          {'name': 'Belgium', 'year': 2026, 'month': 11, 'main_mean': 0.0, 'main_dich': 0.001},
          {'name': 'Nowhere', 'main_dich': 0.5},
        ],
      });
      expect(f['UA']!.probability, 1.0);
      expect(f['UA']!.fatalities, closeTo(4350.7, 0.1));
      expect(f['BE']!.probability, 0.001);
      expect(f, hasLength(2));
      expect(ViewsSource.nextPage({'next_page': ''}), isNull);
    });
  });

  test('el buscador encuentra las convergencias', () {
    final b = WarningBoard(
      source: 't',
      at: now,
      countries: [
        WarningCountry(code: 'A', name: 'Ruritania', indicators: [ind(WarningDim.military), ind(WarningDim.legal)]),
        WarningCountry(code: 'B', name: 'Solo', indicators: [ind(WarningDim.social)]),
      ],
    );
    final docs = Search.warnings(b);
    expect(docs.single.title, contains('Ruritania'));
    expect(Search.lexical(docs, 'Ruritania guerra'), isNotEmpty);
  });

  testWidgets('la tarjeta y el detalle enseñan países, dimensiones y puntos ciegos', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final b = WarningBoard(
      source: 't',
      at: now,
      viewsRun: 'fatalities003_2026_11_t01',
      countries: [
        WarningCountry(
          code: 'UA',
          name: 'Ucrania',
          indicators: [
            const WarningIndicator(dim: WarningDim.military, label: 'Reservistas', strong: true),
            ind(WarningDim.legal),
            ind(WarningDim.information),
          ],
          views: const ViewsForecast(probability: 0.99, fatalities: 4000, year: 2026, month: 12),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: ListView(children: [WarningCard(board: b, now: now)])),
      ),
    );
    expect(find.text('Ucrania'), findsOneWidget);
    expect(find.textContaining('VIEWS 99 %'), findsOneWidget);
    expect(find.text('CONVERGENCIA'), findsOneWidget);
    await tester.tap(find.text('Ver las diez dimensiones'));
    await tester.pumpAndSettle();
    expect(find.textContaining('▲ Reservistas'), findsOneWidget);
    expect(find.text('MILITAR · HECHO'), findsOneWidget);
  });
}
