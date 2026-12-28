/// De qué va un problema, para saber qué aconsejar: «apagón», «brote que se
/// contagia por el aire», «crecida»… Sale de la capa y de las palabras del
/// título; un titular suelto entre muchos no cambia de tema una situación.
library;

import 'personal.dart';
import 'situation.dart';

enum CrisisTopic {
  outbreakAir(
    {SituationDomain.health, SituationDomain.cbrn},
    ['gripe', 'influenza', 'covid', 'coronavirus', 'sars', 'mers|', 'respirator', 'neumon', 'sarampi', 'measles', 'tos ferina', 'h5n1', 'aviar', 'tuberculos', 'grippe', 'griep', 'rougeole', 'mazelen', 'meningitis'],
    {Dependency.elderly, Dependency.children, Dependency.publicTransport, Dependency.medication},
  ),
  outbreakGut(
    {SituationDomain.health, SituationDomain.cbrn, SituationDomain.natural},
    ['norovirus', 'cólera', 'cholera', 'salmonel', 'e. coli', 'listeri', 'gastroenter', 'hepatitis a|', 'botulis', 'agua contaminada', 'intoxicaci'],
    {Dependency.elderly, Dependency.children},
  ),
  outbreakTouch(
    {SituationDomain.health, SituationDomain.cbrn},
    ['ébola', 'ebola', 'mpox', 'viruela', 'marburg', 'lassa', 'hemorrág', 'hemorrhag'],
    {Dependency.children, Dependency.elderly},
  ),
  outbreakBite(
    {SituationDomain.health},
    ['dengue', 'chikung', 'zika', 'virus del nilo', 'west nile', 'garrapat', 'mosquito', 'malaria', 'paludis'],
    {Dependency.children, Dependency.elderly},
  ),
  hospital(
    {SituationDomain.cyber, SituationDomain.health, SituationDomain.social},
    ['hospital', 'ambulanc', 'ziekenhuis', 'hôpita', 'quirófano', 'urgencias médicas'],
    {Dependency.medication, Dependency.elderly, Dependency.children},
  ),
  medicines(
    {SituationDomain.health, SituationDomain.economic},
    ['medicament', 'medicin', 'antibiótic', 'antibiotic', 'farmac', 'farmacé', 'principios activos', 'insulina'],
    {Dependency.medication, Dependency.elderly, Dependency.children, Dependency.pet},
  ),
  blackout(
    {SituationDomain.energy, SituationDomain.natural, SituationDomain.cyber, SituationDomain.hybrid, SituationDomain.space},
    ['apagón', 'apagones', 'sin luz', 'sin electricidad', 'corte de luz', 'cortes de luz', 'corte eléctrico', 'red eléctrica', 'subestaci', 'transformador', 'blackout', 'power outage', 'power grid', 'stroomuitval', 'stroompanne', 'panne de courant'],
    {Dependency.electricHeating, Dependency.medicalPower, Dependency.highFloor, Dependency.remoteWork, Dependency.children, Dependency.elderly},
  ),
  heating(
    {SituationDomain.energy, SituationDomain.economic},
    ['gas|', 'gas natural', 'gnl|', 'lng|', 'gasoduct', 'calefacc', 'almacenamiento de gas', 'pipeline'],
    {Dependency.gasHeating, Dependency.electricHeating, Dependency.children, Dependency.elderly},
  ),
  fuel(
    {SituationDomain.energy, SituationDomain.economic, SituationDomain.military},
    ['gasolina', 'gasóleo', 'diésel', 'diesel', 'combustible', 'petróleo', 'queroseno', 'ormuz', 'hormuz', 'refiner', 'petrolero', 'crude oil'],
    {Dependency.car},
  ),
  internet(
    {SituationDomain.cyber, SituationDomain.hybrid, SituationDomain.energy},
    ['corte de internet', 'cortes de internet', 'sin internet', 'cable submarin', 'cables submarin', 'undersea cable', 'subsea', 'cloudflare', 'nube|', 'amazon web', 'aws|', 'azure', 'centro de datos', 'internet outage'],
    {Dependency.remoteWork, Dependency.cardPayments, Dependency.familyAbroad},
  ),
  telecom(
    {SituationDomain.cyber, SituationDomain.hybrid, SituationDomain.energy, SituationDomain.natural},
    ['telecom', 'red móvil', 'telefonía', 'operador de telefon', 'proximus', 'telenet', 'orange belg', 'sin cobertura', 'llamadas de emergencia'],
    {Dependency.elderly, Dependency.familyAbroad, Dependency.children},
  ),
  payments(
    {SituationDomain.cyber, SituationDomain.economic, SituationDomain.energy},
    ['banco|', 'bancos|', 'banca|', 'bancari', 'tarjeta', 'bancontact', 'worldline', 'payconiq', 'cajero', 'medios de pago', 'sistema de pago', 'pagos electr', 'swift', 'bank|', 'banks|'],
    {Dependency.cardPayments, Dependency.pension},
  ),
  cyber({SituationDomain.cyber}, [], {Dependency.remoteWork, Dependency.cardPayments}),
  shortage(
    {SituationDomain.economic, SituationDomain.energy, SituationDomain.social, SituationDomain.natural, SituationDomain.military},
    ['desabastec', 'escasez', 'estanter', 'supermercado', 'alimentos', 'fertiliz', 'trigo', 'cereal', 'mar rojo', 'canal de suez', 'contenedores', 'cadena de suministro'],
    {Dependency.children, Dependency.pet, Dependency.pension},
  ),
  water(
    {SituationDomain.natural, SituationDomain.energy, SituationDomain.cbrn, SituationDomain.cyber, SituationDomain.hybrid, SituationDomain.health},
    ['agua potable', 'corte de agua', 'cortes de agua', 'restricciones de agua', 'sequía', 'drought', 'drinking water', 'drinkwater', 'eau potable', 'potabiliza'],
    {Dependency.children, Dependency.highFloor, Dependency.pet},
  ),
  nuclear(
    {SituationDomain.cbrn, SituationDomain.energy, SituationDomain.military},
    ['nuclear', 'radiaci', 'radioact', 'radiológ', 'zaporiyia', 'zaporizh', 'doel', 'tihange', 'yodo'],
    {Dependency.children, Dependency.pet},
  ),
  chemical(
    {SituationDomain.cbrn, SituationDomain.hybrid, SituationDomain.natural},
    ['químic', 'quimic', 'cloro', 'amoniaco', 'amoníaco', 'nube tóxica', 'tóxic', 'gases|', 'seveso', 'incendio industrial', 'chemical', 'fuga de gas'],
    {Dependency.children, Dependency.elderly, Dependency.pet},
  ),
  war(
    {SituationDomain.military, SituationDomain.political, SituationDomain.hybrid},
    ['otan', 'nato|', 'moviliza', 'artículo 4', 'artículo 5', 'misil', 'invasión', 'guerra', 'tropas', 'ataque aéreo', 'bombarde', 'ofensiva', 'maniobras'],
    {Dependency.familyAbroad, Dependency.children, Dependency.variableDebt},
  ),
  terror(
    {SituationDomain.hybrid, SituationDomain.political, SituationDomain.social},
    ['atentad', 'terroris', 'tiroteo', 'apuñala', 'atropello', 'attentat', 'aanslag', 'shooting', 'stabbing'],
    {Dependency.publicTransport, Dependency.children},
  ),
  sabotage(
    {SituationDomain.hybrid, SituationDomain.energy, SituationDomain.military},
    ['sabotaj', 'sabotage', 'incendio provocado', 'incendiari', 'paquete bomba', 'explosi'],
    {Dependency.publicTransport},
  ),
  transport(
    {SituationDomain.hybrid, SituationDomain.social, SituationDomain.energy, SituationDomain.cyber, SituationDomain.natural, SituationDomain.military},
    ['tren|', 'trenes', 'ferrocarril', 'ferrovi', 'metro|', 'aeropuerto', 'vuelos', 'sncb', 'nmbs', 'infrabel', 'railway', 'airport', 'aerolínea', 'drones sobre', 'espacio aéreo'],
    {Dependency.publicTransport},
  ),
  strike(
    {SituationDomain.social, SituationDomain.political, SituationDomain.economic},
    ['huelga', 'grève', 'staking', 'strike', 'paro nacional', 'sindicat'],
    {Dependency.publicTransport, Dependency.children},
  ),
  unrest(
    {SituationDomain.social, SituationDomain.political, SituationDomain.hybrid},
    ['disturbio', 'altercad', 'saqueo', 'riot', 'protesta', 'manifestaci', 'émeute', 'rellen', 'toque de queda', 'golpe de estado'],
    {Dependency.publicTransport, Dependency.car},
  ),
  flood(
    {SituationDomain.natural},
    ['inundaci', 'crecida', 'riada', 'desborda', 'flood', 'overstrom', 'inondation', 'lluvias torrencial', 'lluvia intensa', 'presa'],
    {Dependency.house, Dependency.car, Dependency.pet, Dependency.children},
  ),
  storm(
    {SituationDomain.natural},
    ['tormenta', 'temporal', 'viento', 'borrasca', 'huracán', 'storm', 'tornado', 'granizo', 'tempête', 'ciclón', 'tifón'],
    {Dependency.publicTransport, Dependency.car, Dependency.house},
  ),
  heat(
    {SituationDomain.natural, SituationDomain.health},
    ['ola de calor', 'calor extremo', 'heatwave', 'heat wave', 'canicul', 'hittegolf', 'altas temperaturas'],
    {Dependency.elderly, Dependency.children, Dependency.highFloor, Dependency.pet, Dependency.medication},
  ),
  cold(
    {SituationDomain.natural, SituationDomain.energy, SituationDomain.health},
    ['ola de frío', 'frío extremo', 'nieve', 'nevada', 'helada', 'hielo', 'cold snap', 'snow'],
    {Dependency.elderly, Dependency.children, Dependency.electricHeating, Dependency.car},
  ),
  wildfire({SituationDomain.natural}, ['incendio forestal', 'incendios forestales', 'wildfire', 'humo'], {Dependency.house, Dependency.elderly}),
  quake({SituationDomain.natural}, ['terremoto', 'sismo', 'seísmo', 'earthquake', 'tsunami', 'volc'], {Dependency.familyAbroad}),
  gnss(
    {SituationDomain.space, SituationDomain.hybrid, SituationDomain.military, SituationDomain.cyber},
    ['gps', 'gnss', 'interferencia', 'jamming', 'navegación por satélite'],
    {Dependency.car},
  ),
  space({SituationDomain.space}, [], {Dependency.medicalPower}),
  money(
    {SituationDomain.economic, SituationDomain.political},
    ['crisis financiera', 'bolsa|', 'bolsas|', 'deuda', 'inflaci', 'divisa', 'recesión', 'arancel', 'tipos de interés', 'euroclear', 'quiebra', 'corralito'],
    {Dependency.variableDebt, Dependency.pension, Dependency.privateJob},
  ),

  /// Hay que viajar allí, o tienes gente allí. No sale del texto: lo pone
  /// quien compara el lugar con lo que sigues.
  travel({}, [], {Dependency.familyAbroad}),

  /// Lo que sirve para casi todo.
  general({}, [], {});

  const CrisisTopic(this.domains, this.words, this.deps);
  final Set<SituationDomain> domains;

  /// Principios de palabra; con «|» al final, la palabra entera. Vacío: basta
  /// la capa, si no encaja nada más.
  final List<String> words;

  /// A quién le toca más.
  final Set<Dependency> deps;

  static final _cache = <CrisisTopic, RegExp>{};
  RegExp get _re => _cache[this] ??= RegExp(
    '(?<![\\p{L}\\p{N}])(?:${words.map((w) => w.endsWith('|') ? '${RegExp.escape(w.substring(0, w.length - 1))}(?![\\p{L}\\p{N}])' : RegExp.escape(w)).join('|')})',
    unicode: true,
  );

  bool speaksOf(String text) => words.isNotEmpty && _re.hasMatch(text.toLowerCase());

  /// Los temas, del principal al secundario. Manda el título; luego el
  /// resumen, y los titulares solo si son la mayoría.
  static List<CrisisTopic> of({
    required Set<SituationDomain> domains,
    required String title,
    String summary = '',
    List<String> headlines = const [],
  }) {
    final fits = [
      for (final t in values)
        if (t.words.isNotEmpty && t.domains.any(domains.contains)) t,
    ];
    final first = [for (final t in fits) if (t.speaksOf(title)) t];
    final then = [
      for (final t in fits)
        if (!first.contains(t))
          if (t.speaksOf(summary) || headlines.where(t.speaksOf).length * 2 > headlines.length) t,
    ];
    final out = [...first, ...then];
    if (out.isEmpty) {
      if (domains.contains(SituationDomain.military)) out.add(war);
      if (domains.contains(SituationDomain.hybrid)) out.add(sabotage);
      if (domains.contains(SituationDomain.space)) out.add(space);
    }
    if (domains.contains(SituationDomain.cyber)) out.add(cyber);
    return out;
  }

  static CrisisTopic? named(Object? name) => values.where((t) => t.name == name).firstOrNull;
}
