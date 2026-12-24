import 'events.dart';
import 'track_record.dart';

/// Inteligencia personal: qué vigilas y de qué depende tu día a día. Vive
/// solo en el móvil y nunca sale de él: no se manda a ninguna fuente ni por
/// la malla. Con ello el motor pesa más lo que te toca a ti y te avisa una
/// vez, con la explicación, en vez de cuatro veces sueltas.

/// Servicios de los que depende la vida diaria, y de qué dependen ellos.
enum LifeService {
  power('Electricidad', 'Batería externa cargada, linterna y radio a pilas, mantas.'),
  internet('Internet en casa', 'Datos del móvil como respaldo; mapas, documentos y libros descargados.'),
  mobile('Red móvil', 'Un punto de encuentro acordado de antemano y la malla de Centinela.'),
  payments('Pagos con tarjeta y móvil', 'Efectivo para una o dos semanas, en billetes pequeños.'),
  transport('Transporte público', 'Una ruta alternativa a pie o en bici y un acuerdo con tu trabajo.'),
  fuel('Gasolina y gasóleo', 'El depósito siempre por encima de la mitad.'),
  gas('Gas', 'Ropa de abrigo y una habitación que se pueda calentar con poco.'),
  water('Agua corriente', 'Tres litros por persona y día, para al menos tres días.'),
  pharmacy('Farmacia y medicamentos', 'Reserva de dos semanas de la medicación diaria (pregúntalo a tu médico).'),
  care('Colegios, guarderías y cuidados', 'Otro adulto de confianza que pueda recoger o cuidar si tú no llegas.'),
  bank('Banco, nómina y pensión', 'Algo de ahorro accesible y los papeles importantes copiados sin conexión.');

  const LifeService(this.label, this.backup);
  final String label;

  /// Qué tener preparado por si falla.
  final String backup;

  /// Ámbitos del impacto en tu país que dicen si este servicio está en riesgo.
  Set<ImpactDomain> get domains => switch (this) {
    power => {ImpactDomain.energy, ImpactDomain.infrastructure},
    fuel || gas => {ImpactDomain.energy},
    pharmacy || care => {ImpactDomain.health},
    bank => {ImpactDomain.prices, ImpactDomain.pensions},
    internet || mobile || payments || transport || water => {ImpactDomain.infrastructure},
  };

  /// De qué otros servicios depende este para funcionar.
  Set<LifeService> get needs => switch (this) {
    internet => {power},
    mobile => {power},
    payments => {power, internet, mobile},
    transport => {power},
    gas => {power},
    water => {power},
    pharmacy => {transport, payments},
    care => {transport},
    bank => {internet},
    power || fuel => const {},
  };
}

/// Algo de lo que depende tu día a día. Sube el peso de los ámbitos que te
/// tocan y dice de qué servicios cuelga.
enum Dependency {
  electricHeating('Calefacción eléctrica', {ImpactDomain.energy: 1.4}, {LifeService.power}),
  gasHeating('Calefacción de gas', {ImpactDomain.energy: 1.4, ImpactDomain.prices: 1.1}, {LifeService.gas}),
  publicTransport('Me muevo en transporte público', {ImpactDomain.infrastructure: 1.4}, {LifeService.transport}),
  car('Dependo del coche', {ImpactDomain.energy: 1.2, ImpactDomain.prices: 1.1}, {LifeService.fuel}),
  remoteWork('Trabajo por internet', {ImpactDomain.infrastructure: 1.5, ImpactDomain.jobs: 1.1}, {LifeService.internet}),
  cardPayments('Pago casi todo con tarjeta o móvil', {ImpactDomain.infrastructure: 1.3}, {LifeService.payments}),
  medication('Alguien en casa toma medicación a diario', {ImpactDomain.health: 1.6}, {LifeService.pharmacy}),
  children('Hay niños en casa', {ImpactDomain.health: 1.3, ImpactDomain.security: 1.1}, {LifeService.care}),
  elderly('Cuido de personas mayores', {ImpactDomain.health: 1.5, ImpactDomain.pensions: 1.2}, {LifeService.care, LifeService.pharmacy}),
  pension('Cobro pensión o ayudas', {ImpactDomain.pensions: 1.6, ImpactDomain.prices: 1.1}, {LifeService.bank}),
  variableDebt('Tengo hipoteca o deudas a tipo variable', {ImpactDomain.prices: 1.4, ImpactDomain.jobs: 1.1}, {LifeService.bank}),
  privateJob('Trabajo en una empresa privada o que exporta', {ImpactDomain.jobs: 1.3}, {}),
  familyAbroad('Tengo familia en otro país', {ImpactDomain.security: 1.2, ImpactDomain.migration: 1.1}, {LifeService.mobile, LifeService.internet}),
  highFloor('Vivo en un piso alto (agua y ascensor con bomba)', {ImpactDomain.infrastructure: 1.2}, {LifeService.water, LifeService.power}),
  house('Vivo en una casa con planta baja, sótano o jardín', {ImpactDomain.infrastructure: 1.1}, {LifeService.water}),
  pet('Hay mascotas en casa', {}, {}),
  medicalPower(
    'Alguien depende de un aparato eléctrico (oxígeno, nevera para medicinas…)',
    {ImpactDomain.energy: 1.6, ImpactDomain.health: 1.3},
    {LifeService.power},
  );

  const Dependency(this.label, this.weights, this.services);
  final String label;
  final Map<ImpactDomain, double> weights;
  final Set<LifeService> services;
}

/// Un punto débil de tu día a día: un servicio del que cuelgan varias cosas.
class WeakPoint {
  const WeakPoint({required this.service, required this.dependents, required this.via});
  final LifeService service;

  /// Lo tuyo que se cae si falla.
  final List<Dependency> dependents;

  /// Servicios intermedios por los que cae (p. ej. luz → internet → pagos).
  final Set<LifeService> via;
}

/// Tu perfil: lo que vigilas y de qué dependes.
class PersonalProfile {
  const PersonalProfile({
    this.domains = const {},
    this.countries = const {},
    this.deps = const {},
    this.onlyMine = false,
    this.watchers = const [],
  });

  /// Vigías que sigues: canales públicos de Telegram (`tg:canal`) o cuentas
  /// de Bluesky (`bsky:usuario.bsky.social`). Gente que vigila redes y avisa;
  /// sus publicaciones entran en la tensión social.
  final List<String> watchers;

  /// Ámbitos que quieres vigilar (vacío = todos por igual).
  final Set<ImpactDomain> domains;

  /// Países que vigilas además del tuyo (códigos ISO de dos letras).
  final Set<String> countries;

  /// De qué depende tu día a día.
  final Set<Dependency> deps;

  /// Solo avisar de lo tuyo: lo que pasa cerca, en tus países o en tus
  /// ámbitos. Lo crítico avisa siempre.
  final bool onlyMine;

  bool get isEmpty => domains.isEmpty && countries.isEmpty && deps.isEmpty;

  /// Cuánto más te toca un ámbito por lo que vigilas y de qué dependes
  /// (1 = como a cualquiera; como mucho ×2).
  double factor(ImpactDomain d) {
    var f = domains.contains(d) ? 1.25 : 1.0;
    for (final dep in deps) {
      f *= dep.weights[d] ?? 1.0;
    }
    return f > 2 ? 2 : f;
  }

  /// Ámbitos que te importan: los que vigilas y los que suben tus dependencias.
  Set<ImpactDomain> get caresAbout => {
    ...domains,
    for (final d in deps) ...d.weights.keys,
  };

  /// Por qué un ámbito te toca más a ti.
  List<String> because(ImpactDomain d) => [
    if (domains.contains(d)) 'Lo vigilas',
    for (final dep in deps)
      if ((dep.weights[d] ?? 1) > 1) dep.label,
  ];

  PersonalProfile copyWith({
    Set<ImpactDomain>? domains,
    Set<String>? countries,
    Set<Dependency>? deps,
    bool? onlyMine,
    List<String>? watchers,
  }) => PersonalProfile(
    domains: domains ?? this.domains,
    countries: countries ?? this.countries,
    deps: deps ?? this.deps,
    onlyMine: onlyMine ?? this.onlyMine,
    watchers: watchers ?? this.watchers,
  );

  /// Normaliza lo que escribe la persona: «t.me/canal», «@canal» o
  /// «usuario.bsky.social» → `tg:canal` / `bsky:usuario.bsky.social`.
  static String? watcherOf(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    s = s.replaceAll(RegExp(r'^https?://'), '');
    if (s.startsWith('t.me/')) s = 'tg:${s.substring(5).replaceFirst('s/', '')}';
    if (s.startsWith('bsky.app/profile/')) s = 'bsky:${s.substring(17)}';
    if (s.startsWith('@')) s = s.substring(1);
    if (!s.startsWith('tg:') && !s.startsWith('bsky:')) s = s.contains('.') ? 'bsky:$s' : 'tg:$s';
    final name = s.split(':').last.split('/').first;
    if (!RegExp(r'^[A-Za-z0-9_.\-]{3,64}$').hasMatch(name)) return null;
    return '${s.split(':').first}:$name';
  }

  Map<String, Object?> toJson() => {
    'domains': [for (final d in domains) d.name],
    'countries': [...countries],
    'deps': [for (final d in deps) d.name],
    'onlyMine': onlyMine,
    if (watchers.isNotEmpty) 'watchers': watchers,
  };

  static PersonalProfile fromJson(Object? raw) {
    if (raw is! Map) return const PersonalProfile();
    T? byName<T extends Enum>(List<T> values, Object? n) {
      for (final v in values) {
        if (v.name == n) return v;
      }
      return null;
    }

    return PersonalProfile(
      domains: {for (final n in (raw['domains'] as List? ?? const [])) ?byName(ImpactDomain.values, n)},
      countries: {for (final c in (raw['countries'] as List? ?? const [])) '$c'.toUpperCase()},
      deps: {for (final n in (raw['deps'] as List? ?? const [])) ?byName(Dependency.values, n)},
      onlyMine: raw['onlyMine'] == true,
      watchers: [
        for (final w in (raw['watchers'] as List? ?? const [])) ?watcherOf('$w'),
      ],
    );
  }

  /// El gemelo de tu día a día: qué servicios sostienen más cosas tuyas, con
  /// las caídas en cadena (sin luz no hay internet, sin internet no hay pagos).
  /// De más a menos grave.
  List<WeakPoint> weakPoints() {
    // Todo lo que necesita cada servicio, directa o indirectamente.
    Set<LifeService> closure(LifeService s) {
      final out = <LifeService>{};
      void walk(LifeService x) {
        for (final n in x.needs) {
          if (out.add(n)) walk(n);
        }
      }

      walk(s);
      return out;
    }

    final out = <WeakPoint>[];
    for (final s in LifeService.values) {
      final dependents = <Dependency>[];
      final via = <LifeService>{};
      for (final dep in deps) {
        for (final used in dep.services) {
          if (used == s) {
            dependents.add(dep);
            break;
          }
          if (closure(used).contains(s)) {
            dependents.add(dep);
            via.add(used);
            break;
          }
        }
      }
      if (dependents.isNotEmpty) out.add(WeakPoint(service: s, dependents: dependents, via: via));
    }
    out.sort((a, b) => b.dependents.length.compareTo(a.dependents.length));
    return out;
  }
}

/// Un punto débil tuyo que el mundo está poniendo en riesgo ahora.
class RiskNow {
  const RiskNow({required this.point, required this.impact});
  final WeakPoint point;
  final HomeImpact impact;
}

extension PersonalRisk on PersonalProfile {
  /// Tus puntos débiles cuyo ámbito está ahora en impacto medio o alto, del
  /// más grave al menos. Une el gemelo (de qué dependes) con el motor (qué
  /// está pasando): es lo que convierte un aviso en «qué tener preparado».
  List<RiskNow> atRisk(List<HomeImpact> impacts, {int minLevel = 2}) {
    final out = <RiskNow>[];
    for (final w in weakPoints()) {
      HomeImpact? worst;
      for (final i in impacts) {
        if (!w.service.domains.contains(i.domain) || i.level < minLevel) continue;
        if (worst == null || i.score > worst.score) worst = i;
      }
      if (worst != null) out.add(RiskNow(point: w, impact: worst));
    }
    out.sort((a, b) => b.impact.score.compareTo(a.impact.score));
    return out;
  }
}

/// La interfaz cambia el perfil; el vigía lo guarda y vuelve a calcular.
class PersonalProfileChanged extends AppEvent {
  const PersonalProfileChanged({required super.source, required super.at, required this.profile});
  final PersonalProfile profile;
}

/// Lo personal que guarda el vigía: tu perfil y el historial de aciertos.
class PersonalState extends AppEvent {
  const PersonalState({required super.source, required super.at, required this.profile, this.forecasts = const []});
  final PersonalProfile profile;
  final List<CountryCall> forecasts;

  @override
  bool get keepHistory => false;
}

/// Un escenario de «¿Y si…?»: un nodo del mapa de causas que se enciende a
/// mano para ver hasta dónde llega. Hipótesis a la vista, no predicción.
class WhatIfScenario {
  const WhatIfScenario(this.id, this.label, this.node);
  final String id;
  final String label;
  final String node;
}

const whatIfScenarios = [
  WhatIfScenario('blackout', 'Apagón o caída de internet en tu país', 'home_blackout'),
  WhatIfScenario('gas', 'Se corta el gas de un gran proveedor', 'energy_supplier_crisis'),
  WhatIfScenario('hormuz', 'Se cierra el estrecho de Ormuz', 'gulf_crisis'),
  WhatIfScenario('redsea', 'Se cierra una ruta marítima clave (mar Rojo, Suez)', 'chokepoint_risk'),
  WhatIfScenario('east', 'Guerra a las puertas de la UE', 'conflict_near_eu'),
  WhatIfScenario('cyber', 'Oleada de ciberataques', 'cyber_wave'),
  WhatIfScenario('epidemic', 'Epidemia fuerte en tu país', 'outbreak_near'),
  WhatIfScenario('power', 'Se dispara el precio de la luz', 'home_power_price'),
  WhatIfScenario('finance', 'Crisis financiera internacional', 'financial_stress'),
  WhatIfScenario('taiwan', 'Bloqueo de Taiwán (chips y electrónica)', 'chip_risk'),
];

/// «¿Y si pasa?» desde un país con señales: el vigía busca en el mapa de
/// causas qué papel tiene ese país (proveedor de energía, Golfo, frontera
/// este…) y enciende ese nodo.
WhatIfScenario countryScenario(String code, String name) => WhatIfScenario('country:$code', 'Escalada en $name', '');

/// Pide al vigía que simule un escenario con una intensidad (0–1).
class WhatIfRequest extends AppEvent {
  const WhatIfRequest({required super.source, required super.at, required this.scenario, required this.strength});
  final WhatIfScenario scenario;
  final double strength;
}

/// Lo que saldría del escenario en tu país, por ámbitos.
class WhatIfResult extends AppEvent {
  const WhatIfResult({required super.source, required super.at, required this.scenario, required this.strength, required this.impacts});
  final WhatIfScenario scenario;
  final double strength;
  final List<HomeImpact> impacts;

  @override
  bool get keepHistory => false;
}
