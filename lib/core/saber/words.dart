/// Las palabras de quien pregunta y las de los libros no son las mismas:
/// aquí se igualan (plurales, conjugaciones y sinónimos), sin modelo ninguno.
library;

import '../ask.dart';
import '../plants.dart' show fold;

abstract final class Words {
  static const _suffixes = [
    'amientos', 'imientos', 'amiento', 'imiento', 'aciones', 'iciones', 'acion', 'icion', 'adores', 'adoras', //
    'ador', 'adora', 'andolo', 'andola', 'iendo', 'ando', 'arlo', 'arla', 'erlo', 'erla', 'irlo', 'irla', 'arse',
    'erse', 'irse', 'arme', 'erme', 'irme', 'mente', 'ados', 'adas', 'idos', 'idas', 'ado', 'ada', 'ido', 'ida',
    'aron', 'ieron', 'ar', 'er', 'ir',
  ];

  /// Raíz de una palabra española: basta con que las formas de la misma
  /// palabra acaben igual, no hace falta que sea la raíz de verdad.
  static String stem(String word) {
    var w = word;
    if (w.length > 5 && w.endsWith('ces')) w = '${w.substring(0, w.length - 3)}z';
    for (final s in _suffixes) {
      if (w.endsWith(s) && w.length - s.length >= 4) return w.substring(0, w.length - s.length);
    }
    if (w.length > 5 && w.endsWith('es')) {
      w = w.substring(0, w.length - 2);
    } else if (w.length > 4 && w.endsWith('s')) {
      w = w.substring(0, w.length - 1);
    }
    if (w.length > 4 && 'aeo'.contains(w[w.length - 1])) w = w.substring(0, w.length - 1);
    return w;
  }

  /// Letra minúscula y sin tilde de cada código (0: separa palabras).
  static final List<int> _plain = [
    for (var c = 0; c < 0x180; c++)
      switch (fold(String.fromCharCode(c))) {
        final s when s.length == 1 && RegExp('[a-z0-9ñ]').hasMatch(s) => s.codeUnitAt(0),
        _ => 0,
      },
  ];
  static final _known = <String, String>{};

  /// Las raíces de un texto. Son millones de palabras al montar el buscador:
  /// se recorre letra a letra y cada raíz se calcula una vez.
  static List<String> stems(String text) {
    final out = <String>[];
    final word = <int>[];
    void close() {
      if (word.length > 1) {
        final w = String.fromCharCodes(word);
        out.add(_known[w] ??= stem(w));
      }
      word.clear();
    }

    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      final p = c < 0x180 ? _plain[c] : 0;
      if (p == 0) {
        close();
      } else {
        word.add(p);
      }
    }
    close();
    return out;
  }

  /// Grupos de palabras que valen lo mismo al buscar. La primera de cada
  /// grupo no manda: si preguntas por una, se buscan todas.
  static const _groups = [
    ['curar', 'curo', 'cura', 'curarme', 'curarse'],
    ['potabilizar', 'purificar', 'desinfectar', 'potable', 'depurar', 'hervir', 'hiervo', 'hierve', 'hiervela', 'hervido', 'clorar'],
    ['mechero', 'encendedor', 'cerilla', 'cerillas', 'fosforo', 'pedernal', 'chispa'],
    ['fuego', 'hoguera', 'fogata', 'lumbre', 'encender', 'enciendo', 'enciende', 'yesca'],
    ['herida', 'corte', 'llaga', 'tajo'],
    ['infeccion', 'infectada', 'infectado', 'pus', 'infectar'],
    ['sangrar', 'sangra', 'sangrado', 'hemorragia', 'sangre', 'desangra'],
    ['refugio', 'cobijo', 'cabaña', 'abrigo', 'albergue', 'vivac', 'chabola'],
    ['trampa', 'lazo', 'cepo', 'trampas'],
    ['pescar', 'pesca', 'pez', 'peces', 'anzuelo', 'pescado'],
    ['cazar', 'caza', 'presa'],
    ['orientarse', 'orientar', 'orientacion', 'rumbo', 'norte', 'brujula', 'perdido', 'perdida'],
    ['congelacion', 'congelado', 'congelada', 'congelar', 'sabañon'],
    ['hipotermia', 'frio', 'helado', 'helada', 'tiritar'],
    ['fractura', 'fracturado', 'roto', 'rota', 'hueso', 'ferula', 'entablillar'],
    ['quemadura', 'quemado', 'quemarse', 'quemar'],
    ['diarrea', 'cagalera', 'descomposicion'],
    ['conservar', 'conserva', 'conservas', 'almacenar', 'guardar'],
    ['ahumar', 'ahumado', 'ahumador'],
    ['secar', 'desecar', 'deshidratar', 'secado', 'desecado', 'deshidratacion'],
    ['huerto', 'huerta', 'cultivar', 'cultivo', 'plantar', 'sembrar', 'siembra', 'siembro', 'planto'],
    ['patata', 'papa', 'patatas'],
    ['abono', 'compost', 'estiercol', 'fertilizante', 'compostaje', 'abonar'],
    ['semilla', 'semillas', 'simiente'],
    ['gallina', 'gallinas', 'pollo', 'pollos', 'aves', 'corral'],
    ['abeja', 'abejas', 'colmena', 'miel', 'apicultura'],
    ['nudo', 'nudos', 'amarre', 'atar', 'amarrar'],
    ['cuerda', 'cabo', 'soga', 'cordel', 'cordaje'],
    ['letrina', 'retrete', 'aseo', 'vater', 'heces'],
    ['señal', 'señales', 'señalizar', 'socorro', 'rescate'],
    ['nieve', 'alud', 'avalancha', 'nevada'],
    ['radiacion', 'nuclear', 'radiactivo', 'radiactiva', 'lluvia radiactiva', 'atomica'],
    ['pozo', 'perforar', 'sondeo'],
    ['luz', 'electricidad', 'corriente', 'apagon', 'energia'],
    ['jabon', 'lejia', 'lavar', 'higiene', 'limpieza'],
    ['garrapata', 'garrapatas'],
    ['picadura', 'mordedura', 'mordida', 'picado', 'mordido'],
    ['vibora', 'serpiente', 'culebra'],
    ['parto', 'parir', 'embarazo', 'nacimiento'],
    ['esguince', 'torcer', 'torcido', 'torci', 'torcedura', 'tobillo'],
    ['balsa', 'almadia'],
    ['construir', 'construye', 'construyo', 'construccion', 'fabricar'],
    ['moho', 'podrido', 'estropeado', 'caducado', 'pudrir'],
    ['cuchillo', 'navaja', 'hacha', 'filo', 'afilar'],
    ['babosa', 'caracol', 'caracoles', 'plaga', 'pulgon', 'oruga'],
    ['calefaccion', 'calentar', 'estufa', 'abrigarse'],
    ['quimico', 'quimica', 'fuga', 'gas', 'toxico', 'nube'],
    ['transportar', 'camilla', 'trasladar', 'evacuar', 'herido', 'victima'],
    ['rio', 'arroyo', 'corriente', 'vadear', 'cruzar'],
    ['campamento', 'acampar', 'campar', 'acampada'],
    ['ampolla', 'ampollas', 'rozadura'],
    ['lluvia', 'llueve', 'mojado', 'mojada', 'humedo', 'humeda', 'lloviendo'],
    ['cocinar', 'cocina', 'guisar', 'asar', 'cocer', 'cuezo', 'cuece'],
    ['animal', 'bicho', 'carne', 'despiece', 'desollar', 'matanza'],
  ];

  static final Map<String, Set<String>> _syn = () {
    final out = <String, Set<String>>{};
    for (final g in _groups) {
      final s = {for (final w in g) stem(fold(w))};
      for (final w in s) {
        (out[w] ??= {}).addAll(s);
      }
    }
    return out;
  }();

  /// Lo que se busca de una pregunta: por cada palabra con sustancia, su
  /// raíz y las de sus sinónimos.
  static List<({String word, String stem, Set<String> also})> query(String question) => [
    for (final w in Ask.terms(question))
      if (!_filler.contains(w)) (word: w, stem: stem(w), also: {...?_syn[stem(w)]}..remove(stem(w))),
  ];

  /// Dicen que algo duele, no qué: solas no llevan a ninguna guía. «Le duele
  /// el pecho» no es un esguince porque los esguinces duelan.
  static final _symptoms = {
    for (final w in const ['duele', 'duelen', 'dolia', 'dolor', 'dolores', 'molestia', 'molesta']) stem(w),
  };
  static bool isSymptom(String stem) => _symptoms.contains(stem);

  /// Palabras que casi todas las preguntas llevan y no dicen de qué van.
  static const _filler = {
    // De quién se habla no cambia lo que hay que hacer.
    'padre', 'padres', 'madre', 'mama', 'hijo', 'hija', 'hijos', 'hijas', 'hermano', 'hermana', 'abuelo', 'abuela',
    'abuelos', 'marido', 'mujer', 'esposa', 'esposo', 'novio', 'novia', 'pareja', 'tio', 'tia', 'primo', 'prima', 'amigo',
    'amiga', 'vecino', 'vecina', 'senor', 'senora', 'alguien', 'companero', 'companera',
    'puedo', 'podria', 'explicame', 'explica', 'dime', 'cuentame', 'consejo', 'consejos', 'ayuda', 'ayudame', //
    'pongo', 'poner', 'pone', 'hago', 'haria', 'hacemos', 'pasa', 'pasos', 'paso', 'facil', 'rapido', 'casa', 'alguna', 'algunas', 'vez',
    'dia', 'dias', 'gente', 'persona', 'quiero', 'querria', 'gustaria', 'tipo', 'tipos', 'mejores', 'pueda',
    'supervivencia', 'sobrevivir', 'bien', 'aprender', 'enseñame', 'manual',
  };
}
