import 'package:centinela/core/events.dart';
import 'package:centinela/core/module_host.dart';
import 'package:centinela/core/personal.dart';
import 'package:centinela/core/tension.dart';
import 'package:centinela/modules/osint/engine/recorders.dart';
import 'package:centinela/modules/osint/engine/tension.dart';
import 'package:centinela/modules/osint/store.dart';
import 'package:centinela/modules/osint/fetcher.dart';
import 'package:centinela/modules/osint/osint_module.dart';
import 'package:flutter_test/flutter_test.dart';

import 'osint_test.dart' show FakeFetcher;

final now = DateTime.utc(2026, 12, 19, 14);

TensionPost post(String text, {int hoursAgo = 1, String url = ''}) => TensionPost(
  text: text,
  at: now.subtract(Duration(hours: hoursAgo)),
  url: url.isEmpty ? 'https://bsky.app/x/${text.hashCode}_$hoursAgo' : url,
  source: 'Bluesky',
  tags: TensionWords.tags(text),
);

Map<String, Object?> bskyPost(String text, DateTime at, {String handle = 'a.bsky.social', String rkey = '3abc'}) => {
  'uri': 'at://did:plc:x/app.bsky.feed.post/$rkey',
  'author': {'handle': handle, 'did': 'did:plc:x'},
  'record': {'text': text, 'createdAt': at.toIso8601String()},
};

void main() {
  group('lectores', () {
    test('etiqueta protestas, huelgas, choques y detonantes, y los sitios', () {
      expect(TensionWords.tags('Grève nationale et manifestation à la Gare du Nord'), {'strike', 'protest'});
      expect(TensionWords.tags('Rellen in Brussel, waterkanon ingezet'), {'violence'});
      expect(TensionWords.tags('Jongen overleden na achtervolging'), {'trigger'});
      expect(TensionWords.placesIn('Rassemblement place du Luxembourg puis Schuman'), ['Place du Luxembourg', 'Schuman']);
    });

    test('Bluesky: búsqueda y cuenta, con enlace a la publicación y sin guardar el autor', () {
      final posts = BlueskySource.parseSearch({
        'posts': [
          bskyPost('Manifestation ce samedi gare du Nord', now, rkey: 'r1'),
          {'basura': true},
        ],
      });
      expect(posts.single.url, 'https://bsky.app/profile/a.bsky.social/post/r1');
      expect(posts.single.tags, {'protest'});
      final feed = BlueskySource.parseAuthor({
        'feed': [
          {'post': bskyPost('Affrontements à Bruxelles', now, rkey: 'r2')},
        ],
      }, 'vigia.bsky.social');
      expect(feed.single.source, 'Bluesky · vigia.bsky.social');
      expect(BlueskySource.searchUri('grève Belgique').host, 'api.bsky.app', reason: 'public.api.bsky.app ya no deja buscar sin cuenta');
    });

    test('Telegram: lee la vista pública del canal', () {
      const html = '''
<div class="tgme_widget_message_wrap js-widget_message_wrap"><div class="tgme_widget_message" data-post="vigia/120">
<div class="tgme_widget_message_text js-message_text" dir="auto">Émeutes à <b>Anderlecht</b>&nbsp;ce soir<br/>police sur place</div>
<a class="tgme_widget_message_date"><time datetime="2026-12-19T12:30:00+00:00" class="time">12:30</time></a></div></div>
<div class="tgme_widget_message_wrap js-widget_message_wrap"><div data-post="vigia/121"><div class="tgme_widget_message_text">sin hora</div></div></div>''';
      final p = TelegramSource.parse(html, '@vigia').single;
      expect(p.text, 'Émeutes à Anderlecht ce soir\npolice sur place');
      expect(p.url, 'https://t.me/vigia/120');
      expect(p.source, 'Telegram · vigia');
      expect(p.at, DateTime.utc(2026, 12, 19, 12, 30));
      expect(p.tags, {'violence'});
    });

    test('tren: huelgas y avisos de iRail (lista o uno solo)', () {
      final list = RailSource.parse({
        'disturbance': [
          {'title': 'Grève nationale', 'description': 'Préavis de grève le 12 janvier', 'timestamp': '1766145600', 'type': 'planned', 'link': 'https://x'},
          {'title': 'Panne de signalisation', 'description': 'Retards', 'timestamp': '1766145600', 'type': 'disturbance'},
        ],
      });
      expect(list.map((r) => r.strike), [true, false]);
      expect(list.first.planned, isTrue);
      expect(RailSource.parse({'disturbance': {'title': 'Staking', 'description': '', 'timestamp': '0'}}).single.strike, isTrue);
    });

    test('amenaza: lee el nivel y no se inventa nada si la página no lo dice claro', () {
      expect(ThreatSource.parse('<p>Currently:</p><span>3</span>'), 3);
      expect(ThreatSource.parse('<p>The threat ... is assessed as serious.</p>'), 3);
      expect(
        ThreatSource.parse('is assessed as low. is assessed as medium. is assessed as serious. is assessed as very serious.'),
        isNull,
        reason: 'la página describe los cuatro niveles',
      );
    });

    test('tiempo: máximas y lluvia por día', () {
      final w = WeatherSource.parse({
        'daily': {
          'time': ['2026-12-19', '2026-12-20'],
          'temperature_2m_max': [6.5, 28.0],
          'precipitation_sum': [12.0, 0.0],
        },
      });
      expect([w.first.day, w.last.tmax, w.first.rain], [DateTime.utc(2026, 12, 19), 28.0, 12.0]);
    });

    test('fechas anunciadas: solo junto a una convocatoria o una huelga, y el año que toca', () {
      expect(AnnouncedDates.extract('Grève nationale le 12 janvier !', now).single.day, DateTime.utc(2027, 1, 12));
      expect(AnnouncedDates.extract('Nationale betoging op 3 februari in Brussel', now).single.kind, 'manifestación');
      expect(AnnouncedDates.extract('Mon anniversaire le 12 janvier', now), isEmpty);
      expect(AnnouncedDates.extract('Manif demain à 14h', now).single.day, DateTime.utc(2026, 12, 20));
    });

    test('vigías: normaliza lo que escribe la persona', () {
      expect(PersonalProfile.watcherOf('https://t.me/s/canalbx'), 'tg:canalbx');
      expect(PersonalProfile.watcherOf('@canalbx'), 'tg:canalbx');
      expect(PersonalProfile.watcherOf('vigia.bsky.social'), 'bsky:vigia.bsky.social');
      expect(PersonalProfile.watcherOf('https://bsky.app/profile/vigia.bsky.social'), 'bsky:vigia.bsky.social');
      expect(PersonalProfile.watcherOf('x'), isNull);
      final p = PersonalProfile.fromJson(const PersonalProfile(watchers: ['tg:canalbx']).toJson());
      expect(p.watchers, ['tg:canalbx']);
    });
  });

  group('evaluación', () {
    test('calle tranquila: calma, nada que hacer', () {
      final r = Tension.assess(home: 'BE', homeName: 'Bélgica', now: now, threat: 2);
      expect(r.stage, TensionStage.calm);
      expect(r.level, 0);
      expect(r.days, hasLength(7));
      expect(Tension.item(r), isNull);
    });

    test('convocatorias, huelga del tren y choques dos días: disturbios, con fechas, sitios y antecedentes', () {
      final posts = [
        for (var i = 0; i < 18; i++) post('Grève et manifestation nationale le 12 janvier, rendez-vous Gare du Nord #$i', hoursAgo: 1 + i % 20),
        for (var i = 0; i < 5; i++) post('Affrontements et canon à eau à la Gare du Nord #$i', hoursAgo: 2 + i),
        for (var i = 0; i < 3; i++) post('Hier soir: émeutes, casseurs et lacrymogènes #$i', hoursAgo: 30 + i),
        post('Les agriculteurs annoncent des tracteurs au sommet européen'),
      ];
      final r = Tension.assess(
        home: 'BE',
        homeName: 'Bélgica',
        now: now,
        posts: posts,
        rail: [RailNotice(title: 'Grève nationale', description: 'Préavis de grève le 12 janvier', at: now, planned: true)],
        threat: 3,
        pastDailyCounts: const [4, 5, 6, 5, 4],
      );
      expect(r.stage, TensionStage.clashes, reason: 'choques dos días, pero pocos hoy: aún no son disturbios extendidos');
      expect(r.level, greaterThanOrEqualTo(2));
      expect(r.places.keys.first, 'Gare du Nord');
      expect(r.advice.first, contains('Gare du Nord'));
      final jan12 = r.dates.firstWhere((d) => d.day == DateTime.utc(2027, 1, 12));
      expect(jan12.origin, 'Aviso del tren');
      expect(jan12.mentions, greaterThan(2));
      expect(r.factors.first.id, anyOf('mobilization', 'violence'));
      expect(r.factors.firstWhere((f) => f.id == 'mobilization').detail, contains('lo normal: 5'));
      expect(r.precedents.map((p) => p.title), contains('Agricultores en la cumbre europea'));
      final it = Tension.item(r)!;
      expect([it.feed, it.country, it.hazard], ['tension', 'BE', WorldHazard.unrest]);
      expect(r.posts.length, lessThanOrEqualTo(30));
    });

    test('Nochevieja: el 31 sale como el día más delicado aunque todo esté tranquilo', () {
      final dec29 = DateTime.utc(2026, 12, 29, 10);
      final r = Tension.assess(home: 'BE', homeName: 'Bélgica', now: dec29);
      final nye = r.days.firstWhere((d) => d.day == DateTime.utc(2026, 12, 31));
      expect(nye.risk, 3);
      expect(nye.why.single, contains('Nochevieja'));
      expect(r.precedents.map((p) => p.title), contains('La noche de Nochevieja en Bruselas'));
    });

    test('la lluvia baja el riesgo de un día anunciado; el calor lo sube', () {
      final posts = [
        post('Manifestation le 21 décembre à Bruxelles', url: 'u1'),
        post('Rassemblement le 21 décembre, Bourse', url: 'u2'),
      ];
      DayWeather wx(double t, double rain) => DayWeather(day: DateTime.utc(2026, 12, 21), tmax: t, rain: rain);
      int risk(List<DayWeather> w) => Tension.assess(home: 'BE', homeName: 'Bélgica', now: now, posts: posts, weather: w)
          .days
          .firstWhere((d) => d.day == DateTime.utc(2026, 12, 21))
          .risk;
      expect(risk([wx(10, 15)]), lessThan(risk([wx(29, 0)])));
    });
  });

  test('el vigía junta redes, tren, amenaza y tiempo y publica la tensión', () async {
    final f = FakeFetcher();
    f.responses['api.bsky.app'] = {
      'posts': [
        for (var i = 0; i < 8; i++)
          bskyPost('Émeutes gare du Midi, canon à eau: jeune mort après une course-poursuite #$i', now.subtract(Duration(hours: i + 1)), rkey: 'r$i'),
        for (var i = 0; i < 14; i++) bskyPost('Manifestation ce soir gare du Midi #$i', now.subtract(Duration(hours: i + 1)), rkey: 'm$i'),
        for (var i = 0; i < 6; i++) bskyPost('Grève et manifestation demain #$i', now.subtract(Duration(hours: 26 + i)), rkey: 's$i'),
      ],
    };
    f.responses['api.irail.be'] = {'disturbance': <Object>[]};
    f.responses['cuta.belgium.be'] = '<p>Currently</p><b>3</b>';
    f.responses['api.open-meteo.com'] = {
      'daily': {'time': ['2026-12-19'], 'temperature_2m_max': [5], 'precipitation_sum': [0]},
    };
    final m = OsintModule(
      fetcher: f,
      store: MemoryWorldStore(),
      history: MemoryIntelStore(),
      engineStore: MemoryEngineStore(),
      personalStore: MemoryWorldStore(),
      gdeltGap: Duration.zero,
      retryWait: Duration.zero,
      autoSchedule: false,
    );
    final host = ModuleHost(modules: [m], clock: () => now);
    final reports = <TensionReport>[];
    final alerts = <Alert>[];
    host.bus.on<TensionReport>().listen(reports.add);
    host.bus.on<Alert>().listen(alerts.add);
    await host.startAll();
    await m.sweep();
    await pumpEventQueue();
    final r = reports.last;
    expect(r.threatLevel, 3);
    expect(r.stage, TensionStage.clashes);
    expect(r.level, 3);
    expect(r.places.keys.first, 'Gare du Midi');
    expect(r.precedents.map((p) => p.title), contains('Disturbios en Anderlecht tras la muerte de Adil'));
    final snap = host.blackboard.latest<WorldSnapshot>()!;
    final infra = snap.impacts.firstWhere((i) => i.domain == ImpactDomain.infrastructure);
    expect(infra.chains.map((c) => c.origin), contains('Más noticias de huelgas y protestas'));
    expect(alerts.where((a) => a.ruleId == 'tension:BE'), hasLength(1));
    await host.stopAll();
  });
}
