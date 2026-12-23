import 'package:centinela/core/origins.dart';
import 'package:centinela/core/watch.dart';
import 'package:flutter_test/flutter_test.dart';

OriginText t(String id, String outlet, String title, {String summary = '', Bloc bloc = Bloc.euNato, String lang = 'en', String? url}) =>
    (id: id, title: title, summary: summary, outlet: outlet, url: url, lang: lang, bloc: bloc);

void main() {
  test('diez copias de una agencia son un origen', () {
    final o = Origins.of([
      t('0', 'Medio 0', 'Finnish power cable to Estonia damaged by anchor', summary: 'HELSINKI (Reuters) - ...'),
      for (var i = 1; i < 10; i++)
        t('$i', 'Medio $i', 'Finnish power cable to Estonia damaged by anchor${i.isEven ? ', police say' : ''}', bloc: Bloc.values[i % 5]),
    ]);
    expect(o.values.toSet(), {'agencia:reuters'});
    expect(Origins.label('agencia:reuters'), 'Agencia Reuters');
  });

  test('la copia hereda el origen aunque llegue antes que quien cita la agencia', () {
    final o = Origins.of([
      t('a', 'X', 'Tanker hit by drone near Turkish coast overnight', bloc: Bloc.us),
      t('b', 'Y', 'Tanker hit by drone near Turkish coast overnight', summary: 'AFP', bloc: Bloc.arab),
    ]);
    expect(o['a'], 'agencia:afp');
  });

  test('mismo dueño, mismo origen; bloques distintos, orígenes distintos', () {
    final same = Origins.of([
      t('a', 'Euronews Español', 'Explosión en una fábrica de armas en Serbia', lang: 'es'),
      t('b', 'Euronews', 'Blast rips through munitions plant, twenty dead near Belgrade'),
    ]);
    expect(same['a'], same['b']);
    final far = Origins.of([
      t('a', 'NPR', 'Embassy staff told to leave Baghdad', bloc: Bloc.us),
      t('b', 'The Hindu', 'India watches Gulf tension grow after new strikes', bloc: Bloc.india),
    ]);
    expect(far.values.toSet(), hasLength(2));
  });

  test('un medio estatal ruso es parte interesada sobre Rusia, Ucrania o la OTAN', () {
    expect(Origins.interested('TASS', 'https://tass.com/x', {'UA'}), isTrue);
    expect(Origins.interested('Canal', 'https://t.me/mod_russia/1', {'NATO'}), isTrue);
    expect(Origins.interested('TASS', 'https://tass.com/x', {'BR'}), isFalse);
    expect(Origins.interested('BBC', 'https://bbc.com', {'RU'}), isFalse);
    expect(Origins.interested('El Pintoresco', null, {'RU'}), isFalse, reason: '«ria» o «trt» dentro de otra palabra no cuentan');
    expect(Origins.of([t('a', 'TASS', 'x y z')])['a'], 'estado:RU');
  });

  test('el catálogo dice en nombre de quién habla cada uno, sea del bando que sea', () {
    final items = [t('a', 'Casa Blanca', 'uno dos tres'), t('b', 'OMS', 'cuatro cinco seis'), t('c', 'Fluxys', 'siete ocho nueve')];
    final o = Origins.of(items, hints: const {
      'a': OriginHint(stake: 'US'),
      'b': OriginHint(owner: 'who', body: true),
      'c': OriginHint(stake: 'company'),
    });
    expect(o, {'a': 'estado:US', 'b': 'organismo:who', 'c': 'empresa:Fluxys'});
    expect(Origins.label('estado:NATO'), 'Voz oficial: OTAN');
    expect(Origins.label('estado:US'), startsWith('Voz del Estado: '));
    expect(Origins.interestedStake('US', {'RU'}), isTrue);
    expect(Origins.interestedStake('UA', {'RU'}), isTrue);
    expect(Origins.interestedStake('NATO', {'RU'}), isTrue);
    expect(Origins.interestedStake('RU', {'BR'}), isFalse);
    expect(Origins.interestedStake('company', const {}), isTrue);
  });

  test('Interfax-Ukraine no es la Interfax de Moscú', () {
    expect(Origins.stateOf('Interfax', 'https://interfax.ru/1'), 'RU');
    expect(Origins.stateOf('Interfax-Ukraine', 'https://en.interfax.com.ua/news/1'), isNull);
  });
}
