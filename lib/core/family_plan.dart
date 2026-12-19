import 'events.dart';

/// Plan familiar: dónde os juntáis si no hay red, a quién llamáis fuera de la
/// zona y cuándo ir. Se guarda en el móvil y se reparte por la malla como
/// texto, para que todos lo tengan aunque luego no haya cobertura.
class FamilyPlan {
  const FamilyPlan({
    this.meeting = '',
    this.backup = '',
    this.outsideContact = '',
    this.when = MeetRule.onTheHour,
    this.lastDrill,
  });

  /// Punto de encuentro principal y de reserva (si el primero no es seguro).
  final String meeting;
  final String backup;

  /// Alguien fuera de la zona a quien todos llaman o escriben: a veces se
  /// llega antes a otra ciudad que al vecino.
  final String outsideContact;
  final MeetRule when;

  /// Último simulacro hecho con el grupo.
  final DateTime? lastDrill;

  bool get isEmpty => meeting.trim().isEmpty && backup.trim().isEmpty && outsideContact.trim().isEmpty;

  /// Pasados tres meses sin simulacro, toca repetirlo.
  static const drillEvery = Duration(days: 90);
  bool drillDue(DateTime now) => lastDrill == null || now.difference(lastDrill!) > drillEvery;

  /// El texto que se manda al grupo.
  String toText() => [
    'PLAN FAMILIAR',
    if (meeting.trim().isNotEmpty) 'Encuentro: ${meeting.trim()}',
    if (backup.trim().isNotEmpty) 'Si no se puede: ${backup.trim()}',
    'Cuándo: ${when.text}',
    if (outsideContact.trim().isNotEmpty) 'Contacto fuera de la zona: ${outsideContact.trim()}',
  ].join('\n');

  FamilyPlan copyWith({String? meeting, String? backup, String? outsideContact, MeetRule? when, DateTime? lastDrill}) => FamilyPlan(
    meeting: meeting ?? this.meeting,
    backup: backup ?? this.backup,
    outsideContact: outsideContact ?? this.outsideContact,
    when: when ?? this.when,
    lastDrill: lastDrill ?? this.lastDrill,
  );

  Map<String, Object?> toJson() => {
    'meeting': meeting,
    'backup': backup,
    'outside': outsideContact,
    'when': when.name,
    'drill': ?lastDrill?.millisecondsSinceEpoch,
  };

  static FamilyPlan fromJson(Object? raw) {
    if (raw is! Map) return const FamilyPlan();
    return FamilyPlan(
      meeting: '${raw['meeting'] ?? ''}',
      backup: '${raw['backup'] ?? ''}',
      outsideContact: '${raw['outside'] ?? ''}',
      when: MeetRule.values.firstWhere((r) => r.name == raw['when'], orElse: () => MeetRule.onTheHour),
      lastDrill: raw['drill'] is int ? DateTime.fromMillisecondsSinceEpoch(raw['drill'] as int, isUtc: true) : null,
    );
  }
}

/// Cuándo ir al punto de encuentro si no hay forma de hablar.
enum MeetRule {
  onTheHour('Ir en cuanto se pueda y esperar; si no llega nadie, volver a cada hora en punto'),
  noon('Ir a las 12:00 y a las 18:00 cada día hasta juntarnos'),
  afterSos('Ir solo si alguien manda un SOS o no contesta al pase de lista');

  const MeetRule(this.text);
  final String text;
}

/// Resultado de un simulacro: el pase de lista que lo abrió y sus respuestas.
class DrillResult {
  const DrillResult({required this.asked, required this.answered, required this.needHelp, this.slowest, this.missing = const []});
  final int asked;
  final int answered;
  final int needHelp;

  /// Lo que tardó la última respuesta.
  final Duration? slowest;

  /// Quién no contestó.
  final List<String> missing;

  static DrillResult of(MeshRollCallState call, List<MeshRollCallReply> replies) {
    final mine = {
      for (final r in replies)
        if (r.requestId == call.requestId) r.byNode: r,
    };
    Duration? slowest;
    for (final r in mine.values) {
      final d = r.at.difference(call.at);
      if (slowest == null || d > slowest) slowest = d;
    }
    return DrillResult(
      asked: call.asked.length,
      answered: mine.length,
      needHelp: mine.values.where((r) => !r.ok).length,
      slowest: slowest,
      missing: [
        for (final c in call.asked)
          if (!mine.containsKey(c.nodeId)) c.name,
      ],
    );
  }
}

/// El plan familiar ha cambiado (o se ha cargado al arrancar). Lo leen las
/// reglas de inteligencia para responder a un SOS con el plan a mano.
class FamilyPlanChanged extends AppEvent {
  const FamilyPlanChanged({required super.source, required super.at, required this.plan});
  final FamilyPlan plan;

  @override
  bool get keepHistory => false;
}
