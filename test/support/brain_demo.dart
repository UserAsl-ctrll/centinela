import 'package:centinela/core/brain.dart';
import 'package:centinela/core/forecast.dart';
import 'package:centinela/core/situation.dart';

/// Lo que daría la inteligencia, inventado para pruebas y capturas. Nada es real.
abstract final class BrainDemo {
  static BrainState state(DateTime now, BrainPhase phase, {String line = '', int progress = 0, int bytes = 0}) =>
      BrainState(source: 'demo', at: now, phase: phase, line: line, progress: progress, downloadBytes: bytes);

  static const outlook = SituationOutlook(
    forecastId: 'f:grid',
    question: '¿Habrá cortes de luz programados en Bélgica?',
    p: 0.12,
    low: 0.05,
    high: 0.22,
    baseRate: 0.04,
    horizon: Duration(days: 30),
    scored: 6,
  );

  static List<Advice> advice(DateTime now) => [
    const Advice(
      id: 'a:lights',
      text: 'Deja a mano una linterna y pilas',
      why: 'La red eléctrica va justa esta semana.',
      urgency: AdviceUrgency.today,
      source: 'Gestor de la red',
      threatId: 't:grid',
    ),
    const Advice(
      id: 'a:charge',
      text: 'Carga el móvil y la batería externa antes de esta noche',
      why: 'El temporal puede dejar sin luz algunas zonas.',
      urgency: AdviceUrgency.now,
      situationId: 'sit:storm',
    ),
    const Advice(id: 'a:water', text: 'Compra agua para tres días', why: 'Lo pide la guía oficial.', urgency: AdviceUrgency.week),
    const Advice(id: 'a:plan', text: 'Revisa el plan con los tuyos', why: 'Hace más de tres meses.'),
  ];

  static ThreatBoard threats(DateTime now) => ThreatBoard(
    source: 'demo',
    at: now.subtract(const Duration(minutes: 9)),
    threats: [
      Threat(
        id: 't:storm',
        title: 'Temporal de viento en la costa',
        domain: SituationDomain.natural,
        severity: 2,
        stage: ThreatStage.active,
        why: const ['Aviso naranja del instituto meteorológico.'],
        confidence: Confidence.high,
        situationId: 'sit:storm',
        updatedAt: now.subtract(const Duration(minutes: 20)),
        reach: 2,
      ),
      Threat(
        id: 't:grid',
        title: 'Cortes de luz por falta de reserva',
        domain: SituationDomain.energy,
        severity: 3,
        stage: ThreatStage.building,
        why: const ['Dos centrales paradas a la vez.', 'La previsión da frío para diez días.'],
        weakness: 'La red va justa en invierno, cuando sopla poco viento.',
        outlook: outlook,
        confidence: Confidence.medium,
        advice: [advice(now).first],
        updatedAt: now.subtract(const Duration(hours: 2)),
        reach: 2,
      ),
      Threat(
        id: 't:virus',
        title: 'Un virus respiratorio nuevo en el sur de Asia',
        domain: SituationDomain.health,
        severity: 2,
        stage: ThreatStage.horizon,
        why: const ['Tres hospitales lo cuentan por separado.'],
        updatedAt: now.subtract(const Duration(hours: 6)),
      ),
      Threat(
        id: 't:cyber',
        title: 'Ataques informáticos a hospitales europeos',
        domain: SituationDomain.cyber,
        severity: 2,
        stage: ThreatStage.horizon,
        why: const ['Un fallo sin arreglar en un programa muy usado.'],
        reach: 1,
      ),
    ],
  );

  static DayDigest digest(DateTime now) => DayDigest(
    source: 'demo',
    at: now.subtract(const Duration(minutes: 9)),
    line: 'Día normal, con viento fuerte esta noche',
    byAi: true,
    happened: [
      DigestItem(
        text: 'Aviso naranja por viento en toda la costa',
        effect: 'Trenes con retraso y algún corte de luz',
        situationId: 'sit:storm',
        at: now.subtract(const Duration(minutes: 20)),
        origins: 1,
      ),
      DigestItem(
        text: 'Paran dos centrales a la vez en Bélgica',
        effect: 'La luz puede subir de precio',
        at: now.subtract(const Duration(hours: 3)),
        origins: 3,
      ),
      DigestItem(
        text: 'Segundo cable submarino cortado en el Báltico',
        effect: 'Nada que notar en casa',
        situationId: 'sit:cables',
        at: now.subtract(const Duration(hours: 5)),
        origins: 2,
      ),
    ],
    advice: advice(now),
  );

  static ForecastBook forecasts(DateTime now) {
    Forecast f(String id, String q, double p, {bool? outcome}) => Forecast(
      id: id,
      question: q,
      criterion: 'Sí, si lo confirma una fuente oficial.',
      refClass: 'demo',
      createdAt: now.subtract(const Duration(days: 20)),
      resolveBy: now.add(const Duration(days: 10)),
      history: [(at: now.subtract(const Duration(days: 20)), p: p)],
      outcome: outcome,
      resolvedAt: outcome == null ? null : now.subtract(const Duration(days: 3)),
    );
    return ForecastBook(
      source: 'demo',
      at: now,
      all: [
        f('d1', '¿Habrá cortes de luz programados en Bélgica?', 0.12),
        f('d2', '¿Habrá otro corte de cable en el Báltico?', 0.2),
        f('d3', '¿Habrá una tormenta solar fuerte?', 0.7, outcome: true),
        f('d4', '¿Cerrará un aeropuerto belga por drones?', 0.15, outcome: true),
      ],
    );
  }

  static SituationAnalysis analysis(DateTime now, {int version = 3}) => SituationAnalysis(
    source: 'demo',
    at: now.subtract(const Duration(minutes: 30)),
    situationId: 'sit:cables',
    situationVersion: version,
    byAi: true,
    what: 'Se han roto dos cables de datos en el Báltico en tres días. El tráfico sigue por otras rutas.',
    matters: 'Internet puede ir algo más lento. No hay peligro para ti.',
    agreed: const [
      Finding(text: 'Los dos cables están cortados.', standing: ClaimStanding.proven, evidence: ['e1', 'e2']),
    ],
    disputed: const [
      Finding(
        text: 'Lo hizo un barco a propósito.',
        standing: ClaimStanding.unproven,
        evidence: ['x1'],
        why: 'Nadie ha enseñado pruebas de la intención.',
      ),
    ],
    versions: const [
      SideVersion(
        side: 'País A',
        says: 'Fue un sabotaje del país B.',
        interest: 'Más gasto en vigilancia marítima.',
        omits: 'Que su guardia costera no vio nada raro.',
        claims: [
          Finding(text: 'Un barco del país B estaba cerca.', standing: ClaimStanding.partly, evidence: ['x1']),
          Finding(
            text: 'La guardia costera vio la maniobra.',
            standing: ClaimStanding.contradicted,
            evidence: ['e3'],
            why: 'La propia guardia costera lo niega.',
          ),
        ],
      ),
      SideVersion(
        side: 'País B',
        says: 'Fue un ancla, como otras veces.',
        interest: 'Evitar sanciones a sus barcos.',
        claims: [Finding(text: 'Hubo temporal esa noche.', standing: ClaimStanding.proven, evidence: ['e1'])],
      ),
    ],
    next: const ['Los operadores reparan en dos semanas.', 'Un tercer corte haría pensar en algo organizado.'],
    advice: const [Advice(id: 'an:1', text: 'Descarga lo que vayas a necesitar sin conexión', why: 'Por si hay otro corte.')],
    gaps: const ['Qué barco tenía el ancla echada.'],
    evidence: [
      SituationEvidence(
        id: 'x1',
        kind: EvidenceKind.press,
        origin: 'Diario del puerto',
        title: 'Un carguero redujo la marcha sobre el cable',
        at: now.subtract(const Duration(hours: 4)),
        url: 'https://example.org/carguero',
      ),
    ],
    unverified: const ['El barco iba sin luces.'],
  );
}
