import '../../../core/countries.dart';
import '../../../core/watch.dart';
import '../../../core/watch_east.dart';

/// Lo que dice un texto sobre el flanco: tipo, país, atribución y daños.
typedef EastReading = ({
  EastDim dim,
  EventType type,
  String country,
  EastAttribution attribution,
  String? blamed,
  bool damage,
});

/// Clasificador determinista y multilingüe (EN, PL, LT, LV, ET, FI, DE, RO,
/// SV, NO, BG, UK, RU) para titulares y resúmenes. Sin IA: reglas que se pueden auditar.
abstract final class EastClassifier {
  /// Por dimensión, raíces que la delatan (en minúsculas, sin tildes). El
  /// orden importa: gana la primera que encaja.
  static final rules = <(EastDim, EventType, RegExp)>[
    (
      EastDim.seabed,
      EventType.sabotage,
      RegExp(
        r'(undersea|subsea|submarine|seabed|data|power|telecom|fib(re|er)) cables?|cable (damage|cut|severed|break)|'
        r'pipeline (damage|leak)|anchor(s)? drag|dragg(ed|ing) (its |an )?anchor|balticconnector|estlink|c-lion|'
        r'shadow fleet|flota fantasma|kabel podmorski|uszkodzon\S* kabl|jūros kabel|kaabli kahjustus|kaapelivauri|'
        r'merikaapeli|seekabel|unterseekabel|cablu submarin|sjökabel|undervattenskabel|sjøkabel|undersjøisk kabel|'
        r'подводн\S* кабел|теневой флот|тіньов\S* флот|подводен кабел',
      ),
    ),
    (
      EastDim.gnss,
      EventType.jamming,
      RegExp(
        r'gps (jamm|spoof|interfer|disrupt|outage)|gnss (jamm|spoof|interfer)|jamming|spoofing|'
        r'zakłóce\S* (sygnału )?gps|gps trikd|gps traucēj|gps-häir|gps-häiri|gps-st[oö]r|bruiaj|'
        r'gps-störning|gps-forstyrr|störsändning|глушени\S* gps|подавлени\S* gps|рэб|заглушаване',
      ),
    ),
    (
      EastDim.incursion,
      EventType.incursion,
      RegExp(
        r'(drone|drones|missile|uav|aircraft|helicopter|balloon)s? (entered|crossed|violat|incursion|intrusion|shot down|crashed|landed|fell)|'
        r'airspace (violation|breach|incursion)|violat\S* (the )?airspace|incursion|scrambl\S* (jets|fighters)|'
        r'narusz\S* przestrze\S* powietrzn|dron\S* (nad|w) polsk|obiekt\S* wlecia|bezzałogow|'
        r'oro erdv\S* pažeid|dronas|gaisa telp\S* pārkāp|droon|õhuruumi rikkumi|ilmatilaloukkau|drooni|'
        r'luftraumverletzung|drohne|spațiul aerian|spațiului aerian|survol neautorizat|dronă|drona|'
        r'drönare|luftrumskränkning|kränkning av \S+ luftrum|droner|dronen|luftromskrenkelse|krenkelse av \S+ luftrom|'
        r'нарушени\S* воздушн|беспилотник|дрон|бпла|повітрян\S* прост|безпилот|въздушното пространство',
      ),
    ),
    (
      EastDim.sabotage,
      EventType.sabotage,
      RegExp(
        r'sabotag|saboteur|arson|explosion at|blast at|fire at (a |the )?(military|munitions|ammunition|arms|defen[cs]e|depot|plant|factory)|'
        r'derail|dywersj|sabotaż|podpaleni|wybuch|diversij|padegim|sprogim|sabotāž|dedzināšan|sprādzien|'
        r'sabotaaž|süütami|plahvatus|sabotaasi|tuhopoltto|räjähdy|brandanschlag|explosion|sabotaj|incendiere|explozie|'
        r'sabotage|mordbrand|sprängning|eksplosjon|brannstiftelse|диверси|поджог|саботаж|взрыв|вибух|підпал|диверсия|експлозия',
      ),
    ),
    (
      EastDim.cyber,
      EventType.cyber,
      RegExp(
        r'cyber ?attack|cyber-attack|ddos|hacker|ransomware|cyberatak|atak hakerski|kibernetin\S* atak|kiberuzbrukum|'
        r'küberrünna|kyberhyökkäy|cyberangriff|hackerangriff|atac cibernetic|cyberattack|dataangrep|кибератак|хакер|кібератак|кибератака',
      ),
    ),
    (
      EastDim.military,
      EventType.mobilize,
      RegExp(
        r'troops|military exercise|drills|wargames|mobili[sz]ation|reservists|deploy(s|ed|ment)|buildup|build-up|'
        r'brigade|battalion|zapad|ćwiczeni|wojsk|mobilizac|pratyb|kariuomen|mācīb|karaspēk|õppus|vägede|harjoitu|'
        r'joukko|truppen|manöver|übung|exerciți|trupe|militärövning|trupper|militærøvelse|øvelse|учени|войск|мобилизац|'
        r'навчання|військ|учение|войски',
      ),
    ),
    (
      EastDim.rhetoric,
      EventType.threaten,
      RegExp(
        r'warns?|threat(en)?s?|ultimatum|legitimate target|nuclear|escalat|retaliat|ostrzeg|grozi|groži|draud|'
        r'ähvard|uhka|droht|warnt|amenin|avertiz|hotar|varnar|truer|advarer|угрож|предупреди|законн\S* цел|ответн\S* мер|'
        r'погрож|заплаш',
      ),
    ),
  ];

  static final _damage = RegExp(
    r'damag|destroy|injur|kill|dead|casualt|wounded|explod|fire|burn|uszkodz|rann|zgin|sužeist|žuv|ievainot|bojāt|'
    r'vigastat|hukk|vaurio|kuoli|beschädig|verletz|tot\b|răni|morți|avari|поврежд|ранен|погиб|разруш',
  );

  static final _blameRussia = RegExp(
    r'(blam|accus|attribut|behind|responsib|suspect|linked to|on behalf of|ordered by|working for|recruited by)\S*[^.]{0,60}'
    r'(russia|russian|moscow|kremlin|gru|fsb|belarus|lukashenko|rosj|rosyj|rusij|krievij|venemaa|venäjä|russland|rusia|россия|российск)|'
    r'(russia|russian|moscow|kremlin|gru|fsb|rosj|rosyj|rusij|krievij|venemaa|venäjä|russland|россия)\S*[^.]{0,40}'
    r'(behind|responsib|orchestrat|sabotage|hybrid)',
  );

  static final _pattern = RegExp(
    r'hybrid|suspected|likely russian|shadow fleet|proxy|recruited (via|on|through) telegram|hybryd|hibrid|hübriid|hybridi|'
    r'гибридн',
  );

  static final _ukraine = RegExp(r'ukrain|украин|ukrai|ucrain');

  /// Gentilicios y nombres que [Countries.mentionedIn] no cubre.
  static const _names = <String, String>{
    'polish': 'PL', 'polsk': 'PL', 'lithuanian': 'LT', 'lietuv': 'LT', 'latvian': 'LV', 'latvij': 'LV',
    'estonian': 'EE', 'eesti': 'EE', 'finnish': 'FI', 'suomen': 'FI', 'swedish': 'SE', 'german': 'DE',
    'deutschland': 'DE', 'romanian': 'RO', 'români': 'RO', 'moldovan': 'MD', 'danish': 'DK', 'norwegian': 'NO',
    'russian': 'RU', 'росси': 'RU', 'belarusian': 'BY', 'беларус': 'BY', 'kaliningrad': 'RU', 'калининград': 'RU',
    'gotland': 'SE', 'bornholm': 'DK', 'gulf of finland': 'FI',
    'rzeszów': 'PL', 'rzeszow': 'PL', 'warsaw': 'PL', 'warszaw': 'PL', 'vilnius': 'LT', 'riga': 'LV',
    'tallinn': 'EE', 'helsinki': 'FI', 'bucharest': 'RO', 'constanța': 'RO', 'constanta': 'RO',
    'эстони': 'EE', 'латви': 'LV', 'литв': 'LT', 'польш': 'PL', 'финлянд': 'FI', 'румыни': 'RO', 'германи': 'DE',
    'молдави': 'MD', 'украин': 'UA',
    // Ucraniano, búlgaro, sueco y noruego
    'польщ': 'PL', 'румун': 'RO', 'молдов': 'MD', 'білорус': 'BY', 'угорщ': 'HU', 'словаччин': 'SK',
    'латві': 'LV', 'естоні': 'EE', 'україн': 'UA', 'българи': 'BG', 'sverige': 'SE', 'svensk': 'SE',
    'norge': 'NO', 'norsk': 'NO', 'finsk': 'FI',
  };

  /// País del flanco del que trata el texto, si lo hay. [known]: países
  /// que ya trae la observación. Prefiere un país de primera línea.
  static String? country(String text, {Set<String> known = const {}}) {
    // Solo al principio de palabra: «riga» no está en «brigade».
    final words = ' ${text.toLowerCase().replaceAll(RegExp(r'[^\p{L}]+', unicode: true), ' ')} ';
    final found = <String>{
      ...known,
      for (final c in Countries.mentionedIn(text)) c.code,
      for (final e in _names.entries)
        if (words.contains(' ${e.key}')) e.value,
    }.where(EastFlankBoard.countries.contains).toList();
    if (found.isEmpty) return null;
    return found.firstWhere(EastFlankBoard.frontline.contains, orElse: () => found.first);
  }

  /// Lee un titular (y su resumen). Null si no es del flanco.
  ///
  /// La guerra dentro de Ucrania no es el flanco: solo entra lo que toca a
  /// un país de la UE/OTAN, o la postura y las amenazas de Rusia y
  /// Bielorrusia.
  static EastReading? read(String title, {String summary = '', Set<String> countries = const {}, bool official = false}) {
    final text = '$title. $summary';
    final t = text.toLowerCase();
    final cc = country(text, known: countries);
    if (cc == null) return null;
    final hit = rules.where((r) => r.$3.hasMatch(t)).firstOrNull;
    if (hit == null) return null;
    final (dim, type, _) = hit;
    if (cc == 'UA') return null;
    if ((cc == 'RU' || cc == 'BY') && dim != EastDim.military && dim != EastDim.rhetoric && dim != EastDim.gnss) {
      return null;
    }
    // "Drones rusos" en territorio ucraniano no es una incursión en la OTAN.
    if (dim == EastDim.incursion && _ukraine.hasMatch(t) && !EastFlankBoard.frontline.contains(cc)) return null;
    final blamedRussia = _blameRussia.hasMatch(t);
    final attribution = blamedRussia && official
        ? EastAttribution.official
        : (blamedRussia || _pattern.hasMatch(t))
        ? EastAttribution.pattern
        : EastAttribution.unknown;
    final strikeLike = dim == EastDim.incursion && RegExp(r'struck|hit|fell|landed|debris|impact|wybuch|spadł|спал|упал').hasMatch(t);
    return (
      dim: dim,
      type: strikeLike ? EventType.strike : type,
      country: cc,
      attribution: attribution,
      blamed: blamedRussia ? 'Rusia' : null,
      damage: dim != EastDim.rhetoric && dim != EastDim.military && _damage.hasMatch(t),
    );
  }
}
