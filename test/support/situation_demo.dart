import 'package:centinela/core/situation.dart';

/// Situaciones inventadas para las pruebas y las capturas. Nada es real.
abstract final class SituationDemo {
  static List<LayerCoverage> coverage(DateTime now, {Set<SituationDomain> blind = const {}}) => [
    for (final d in SituationDomain.values)
      LayerCoverage(
        domain: d,
        expected: 6,
        alive: blind.contains(d) ? 1 : 6,
        blindSince: blind.contains(d) ? now.subtract(const Duration(hours: 2)) : null,
      ),
  ];

  static Situation cables(DateTime now) => Situation(
    id: 'sit:cables',
    title: 'Dos cables submarinos cortados en el Báltico en tres días',
    summary: 'Dos operadores han perdido servicio entre Finlandia y Alemania. Hay rutas de reserva y el tráfico sigue.',
    domain: SituationDomain.hybrid,
    also: const {SituationDomain.energy},
    tier: ActionTier.watch,
    firstAt: now.subtract(const Duration(days: 2)),
    updatedAt: now.subtract(const Duration(hours: 1)),
    places: const {'FI', 'DE'},
    reach: 1,
    trend: 1,
    version: 3,
    confidence: Confidence.medium,
    impact: const ['Internet puede ir algo más lento. No hay peligro físico para ti.'],
    hypotheses: const [
      SituationHypothesis(id: 'sabotage', label: 'Sabotaje', support: 1),
      SituationHypothesis(id: 'anchor', label: 'Un ancla o una red de pesca', support: 2, leading: true),
      SituationHypothesis(id: 'other', label: 'Otra cosa'),
    ],
    outlook: const SituationOutlook(
      forecastId: 'f:cables',
      question: '¿Habrá otro corte de cable en el Báltico?',
      p: 0.2,
      low: 0.1,
      high: 0.35,
      baseRate: 0.08,
      horizon: Duration(days: 30),
      scored: 4,
    ),
    unseen: const ['Quién estaba en la zona: los barcos pueden apagar su señal.'],
    raises: const ['aparece un tercer corte en dos semanas'],
    lowers: const ['un operador confirma una avería propia'],
    evidence: [
      SituationEvidence(
        id: 'e1',
        kind: EvidenceKind.measurement,
        origin: 'Medición de red',
        title: 'Cae el tráfico entre Helsinki y Rostock',
        at: now.subtract(const Duration(hours: 1)),
        url: 'https://example.org/medicion',
      ),
      SituationEvidence(
        id: 'e2',
        kind: EvidenceKind.press,
        origin: 'Agencia del norte',
        outlet: 'Diario de ejemplo',
        title: 'Un operador confirma el corte de su cable',
        at: now.subtract(const Duration(hours: 5)),
        url: 'https://example.org/corte',
      ),
      SituationEvidence(
        id: 'e3',
        kind: EvidenceKind.official,
        origin: 'Guardia costera',
        title: 'No se ha visto actividad sospechosa en la zona',
        at: now.subtract(const Duration(hours: 8)),
        against: true,
      ),
    ],
  );

  static Situation storm(DateTime now, {ActionTier tier = ActionTier.prepare}) => Situation(
    id: 'sit:storm',
    title: 'Temporal de viento en la costa belga la noche del jueves',
    domain: SituationDomain.natural,
    also: const {SituationDomain.energy},
    tier: tier,
    firstAt: now.subtract(const Duration(hours: 9)),
    updatedAt: now.subtract(const Duration(minutes: 20)),
    places: const {'BE'},
    reach: 2,
    trend: 1,
    confidence: Confidence.high,
    noOutlook: 'Es un aviso oficial con hora: no hace falta calcular una probabilidad nuestra.',
    impact: const ['Puede irse la luz unas horas y no pasar algunos trenes.'],
    actions: const ['Carga el móvil y la batería externa hoy.', 'Guarda lo que pueda volar del balcón.', 'No cojas el coche esa noche.'],
    evidence: [
      SituationEvidence(
        id: 's1',
        kind: EvidenceKind.official,
        origin: 'Instituto meteorológico',
        title: 'Aviso naranja por viento',
        at: now.subtract(const Duration(minutes: 20)),
        url: 'https://example.org/viento',
      ),
    ],
  );

  static Situation plume(DateTime now) => Situation(
    id: 'sit:plume',
    title: 'Incendio en una planta química cerca de Amberes',
    domain: SituationDomain.cbrn,
    tier: ActionTier.official,
    firstAt: now.subtract(const Duration(minutes: 40)),
    updatedAt: now.subtract(const Duration(minutes: 5)),
    places: const {'BE'},
    reach: 2,
    trend: 1,
    confidence: Confidence.high,
    noOutlook: 'Ya está pasando.',
    impact: const ['El humo puede llegar a tu zona.'],
    actions: const ['Entra en casa y cierra puertas y ventanas.', 'Apaga la ventilación.', 'Escucha la radio pública.'],
    evidence: [
      SituationEvidence(
        id: 'p1',
        kind: EvidenceKind.official,
        origin: 'BE-Alert',
        title: 'Quédese dentro y cierre las ventanas',
        at: now.subtract(const Duration(minutes: 5)),
        url: 'https://example.org/alerta',
      ),
    ],
  );

  static Situation simple(DateTime now, int i, {SituationDomain domain = SituationDomain.cyber}) => Situation(
    id: 'sit:$i',
    title: 'Campaña número $i contra proveedores informáticos',
    domain: domain,
    tier: ActionTier.watch,
    firstAt: now.subtract(const Duration(hours: 30)),
    updatedAt: now.subtract(Duration(hours: 1 + i)),
    evidence: [
      SituationEvidence(
        id: 'c$i',
        kind: EvidenceKind.press,
        origin: 'Agencia',
        title: 'Ataque a un proveedor',
        at: now.subtract(Duration(hours: 1 + i)),
      ),
    ],
  );

  static Situation rumour(DateTime now) => Situation(
    id: 'weak:1',
    title: 'Vecinos cuentan un ruido fuerte cerca de una base',
    domain: SituationDomain.military,
    tier: ActionTier.watch,
    firstAt: now.subtract(const Duration(hours: 3)),
    updatedAt: now.subtract(const Duration(hours: 3)),
    evidence: [
      SituationEvidence(
        id: 'w1',
        kind: EvidenceKind.social,
        origin: 'Redes',
        title: 'Un ruido fuerte',
        at: now.subtract(const Duration(hours: 3)),
      ),
    ],
  );

  static SituationBoard board(
    DateTime now, {
    List<Situation> situations = const [],
    List<Situation> weak = const [],
    List<Situation> closed = const [],
    Set<SituationDomain> blind = const {},
    DateTime? at,
  }) => SituationBoard(
    source: 'demo',
    at: at ?? now.subtract(const Duration(minutes: 12)),
    situations: situations,
    weak: weak,
    closed: closed,
    coverage: coverage(now, blind: blind),
    read: 1840,
    kept: 37,
  );
}
