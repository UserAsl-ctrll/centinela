/// Contratos de eventos compartidos entre módulos.
///
/// Regla de arquitectura: los módulos NO se importan entre sí. Cooperan
/// publicando y escuchando estos eventos a través del [EventBus].
/// Un evento nuevo que vaya a consumir otro módulo se añade aquí.
library;

import 'dart:math';

import 'emergency.dart';
import 'geo.dart';
import 'intel.dart';

export 'emergency.dart' show EmergencyContact;
export 'geo.dart' show GeoPoint;
export 'intel.dart';

/// Base de todo evento. Inmutable, con origen y marca de tiempo.
abstract class AppEvent {
  const AppEvent({required this.source, required this.at});

  /// Id del módulo que lo publicó.
  final String source;
  final DateTime at;

  /// false = estado grande que sustituye al anterior (p. ej. el camino
  /// completo): la pizarra guarda solo el último, no un historial.
  bool get keepHistory => true;
}

// ---------------------------------------------------------------- entorno --

/// Lectura cruda de presión atmosférica.
class PressureSample extends AppEvent {
  const PressureSample({required super.source, required super.at, required this.hPa});
  final double hPa;
}

/// Tendencia de presión extrapolada a 3 horas (convención meteorológica).
class PressureTrend extends AppEvent {
  const PressureTrend({
    required super.source,
    required super.at,
    required this.currentHPa,
    required this.changePer3h,
    required this.windowMinutes,
  });
  final double currentHPa;

  /// hPa por 3 h. Negativo = la presión cae.
  final double changePer3h;

  /// Minutos de datos que respaldan la tendencia.
  final int windowMinutes;
}

// ---------------------------------------------------------------- energía --

class BatteryStatus extends AppEvent {
  const BatteryStatus({required super.source, required super.at, required this.level, required this.charging});

  /// 0–100.
  final int level;
  final bool charging;
}

class BatteryForecast extends AppEvent {
  const BatteryForecast({
    required super.source,
    required super.at,
    required this.level,
    required this.percentPerHour,
    required this.minutesToEmpty,
  });
  final int level;

  /// Ritmo de descarga observado (positivo = se descarga).
  final double percentPerHour;

  /// Minutos hasta el 5 %. Null si no se descarga o faltan datos.
  final int? minutesToEmpty;
}

// ------------------------------------------------------------------ radar --

/// Un emisor de radio cercano (p. ej. un móvil o reloj por Bluetooth).
class ProximityDetected extends AppEvent {
  const ProximityDetected({
    required super.source,
    required super.at,
    required this.key,
    required this.rssi,
    required this.distanceM,
    required this.approaching,
    this.label,
  });

  /// Identificador anónimo (hash con sal de sesión), nunca la MAC real.
  final String key;
  final int rssi;

  /// Estimación aproximada; el RSSI es ruidoso (±50 %).
  final double distanceM;
  final bool approaching;
  final String? label;
}

// ------------------------------------------------------------ inteligencia --

enum AlertLevel { info, warning, critical }

class Alert extends AppEvent {
  const Alert({
    required super.source,
    required super.at,
    required this.ruleId,
    required this.level,
    required this.title,
    required this.body,
    this.confidence = 1.0,
    this.why = const [],
    this.official = false,
    this.origins = 1,
    this.country,
    this.bypass = false,
    this.originKeys = const {},
    this.refs = const [],
    this.topic,
    this.reach,
    this.wordsOnly = false,
    this.authority = false,
    this.retracts = false,
  });

  /// Quién lo dice de verdad («gdelt», «usgs», «agencia:reuters»…): al juntar
  /// el mismo hecho llegado por dos caminos se suman los distintos.
  final Set<String> originKeys;

  /// Ids o enlaces de lo que lo sostiene: si dos avisos comparten uno, son el
  /// mismo hecho.
  final List<String> refs;

  /// Tema, con el nombre de una capa (`SituationDomain.name`).
  final String? topic;

  /// 0 lejos, 1 Europa, 2 tu país o tu zona (null: no se sabe).
  final int? reach;

  /// Solo hay palabras (redes, declaraciones): nunca suena.
  final bool wordsOnly;

  /// Aviso de las autoridades para el sitio donde estás.
  final bool authority;

  /// Desmiente algo de lo que ya se avisó.
  final bool retracts;

  /// En qué se basa, con sus fuentes.
  final List<String> why;

  /// Lo dice una fuente oficial.
  final bool official;

  /// Orígenes independientes que lo sostienen.
  final int origins;
  final String? country;

  /// Seguridad inmediata (SOS, batería crítica, caída): suena siempre, sin
  /// cupo ni espera.
  final bool bypass;
  final String ruleId;
  final AlertLevel level;
  final String title;
  final String body;

  /// 0–1. Sube cuando varias fuentes independientes coinciden.
  final double confidence;
}

// -------------------------------------------------------------- vigilancia --

/// Android ha despertado a la app para que mire si toca una vuelta (con la
/// pantalla apagada los temporizadores se paran).
class VigilTick extends AppEvent {
  const VigilTick({required super.source, required super.at});

  @override
  bool get keepHistory => false;
}

/// Un módulo empieza ([busy]) o acaba una vuelta: mientras dura, el móvil no
/// debe dormirse a medias.
class VigilWork extends AppEvent {
  const VigilWork({required super.source, required super.at, required this.busy});
  final bool busy;

  @override
  bool get keepHistory => false;
}

// ------------------------------------------------------------------- malla --

/// Orden: enviar un texto al grupo (la publica la interfaz).
class MeshSendText extends AppEvent {
  const MeshSendText({required super.source, required super.at, required this.text});
  final String text;
}

/// Orden: cambiar el nombre visible en el grupo.
class MeshSetName extends AppEvent {
  const MeshSetName({required super.source, required super.at, required this.name});
  final String name;
}

/// Identidad de este móvil en la malla.
class MeshIdentity extends AppEvent {
  const MeshIdentity({
    required super.source,
    required super.at,
    required this.nodeId,
    required this.name,
    this.keyFingerprint,
    this.personalCode,
    this.sharingLocation = false,
  });
  final String nodeId;
  final String name;

  /// Código corto de la clave del grupo ("A1B2-C3D4") para comprobarla en voz
  /// alta. Null = los mensajes van sin cifrar.
  final String? keyFingerprint;

  /// Código de MI identidad ("A1B2-C3D4-E5F6"): los demás lo comprueban en
  /// persona para saber que mis mensajes son míos.
  final String? personalCode;

  /// Envío mi posición al grupo cada poco (opcional; el SOS la lleva siempre).
  final bool sharingLocation;
}

/// Orden: compartir (o dejar de compartir) mi posición con el grupo.
class MeshShareLocation extends AppEvent {
  const MeshShareLocation({required super.source, required super.at, required this.enabled});
  final bool enabled;
}

/// Orden: pasar lista al grupo ("¿Estáis bien?").
class MeshRollCall extends AppEvent {
  const MeshRollCall({required super.source, required super.at});
}

/// Mi pase de lista en curso: a quién se le preguntó (vistos en las últimas 24 h).
class MeshRollCallState extends AppEvent {
  const MeshRollCallState({required super.source, required super.at, required this.requestId, required this.asked});
  final String requestId;
  final List<MeshContact> asked;
}

/// Alguien del grupo pasa lista: hay que contestar.
class MeshRollCallRequest extends AppEvent {
  const MeshRollCallRequest({
    required super.source,
    required super.at,
    required this.requestId,
    required this.fromNode,
    required this.fromName,
  });
  final String requestId;
  final String fromNode;
  final String fromName;
}

/// Orden: contestar a un pase de lista.
class MeshRollCallAnswer extends AppEvent {
  const MeshRollCallAnswer({
    required super.source,
    required super.at,
    required this.requestId,
    required this.toNode,
    required this.ok,
  });
  final String requestId;
  final String toNode;

  /// true = "Estoy bien"; false = "Necesito ayuda".
  final bool ok;
}

/// Respuesta a MI pase de lista.
class MeshRollCallReply extends AppEvent {
  const MeshRollCallReply({
    required super.source,
    required super.at,
    required this.requestId,
    required this.byNode,
    required this.byName,
    required this.ok,
  });
  final String requestId;
  final String byNode;
  final String byName;
  final bool ok;
}

/// Orden: "aviso si no respondo". Con [interval], (re)arma el plazo desde
/// ahora ("Estoy bien"); con null, lo desactiva.
class MeshCheckIn extends AppEvent {
  const MeshCheckIn({required super.source, required super.at, this.interval});
  final Duration? interval;
}

/// Estado del aviso si no respondo.
class MeshCheckInState extends AppEvent {
  const MeshCheckInState({required super.source, required super.at, this.deadline, this.interval, this.fired = false});

  /// Antes de esta hora hay que confirmar; null = desactivado.
  final DateTime? deadline;
  final Duration? interval;

  /// Se acabó el plazo y se envió el SOS automático.
  final bool fired;

  bool get armed => deadline != null;
}

/// Última posición conocida de un miembro del grupo. [at] es cuándo la tomó.
class PeerPosition extends AppEvent {
  const PeerPosition({
    required super.source,
    required super.at,
    required this.fromNode,
    required this.fromName,
    required this.point,
    required this.accuracyM,
    required this.hops,
    this.sos = false,
  });
  final String fromNode;
  final String fromName;
  final GeoPoint point;
  final double accuracyM;
  final int hops;

  /// Posición enviada con un SOS.
  final bool sos;
}

/// Orden: poner (o quitar, con null) la clave del grupo.
class MeshSetKey extends AppEvent {
  const MeshSetKey({required super.source, required super.at, required this.passphrase});
  final String? passphrase;
}

/// Mensaje de texto enviado o recibido por la malla.
class MeshMessage extends AppEvent {
  const MeshMessage({
    required super.source,
    required super.at,
    required this.id,
    required this.fromNode,
    required this.fromName,
    required this.text,
    required this.hops,
    required this.outgoing,
    this.toNode,
    this.toName,
    this.verified = true,
    this.historic = false,
  });
  final String id;
  final String fromNode;
  final String fromName;
  final String text;

  /// Saltos recorridos (1 = directo).
  final int hops;
  final bool outgoing;

  /// Mensaje privado: destinatario. Null = al grupo.
  final String? toNode;
  final String? toName;

  /// False si el autor firma con una identidad distinta de la conocida.
  final bool verified;

  /// Recuperado del historial al abrir la app (no avisar otra vez).
  final bool historic;

  bool get isPrivate => toNode != null;
}

/// Orden: enviar un mensaje privado a un contacto.
class MeshSendDirect extends AppEvent {
  const MeshSendDirect({required super.source, required super.at, required this.toNode, required this.text});
  final String toNode;
  final String text;
}

/// Confirmación: [byNode] ha recibido mi mensaje [messageId].
class MeshDelivered extends AppEvent {
  const MeshDelivered({
    required super.source,
    required super.at,
    required this.messageId,
    required this.byNode,
    required this.byName,
  });
  final String messageId;
  final String byNode;
  final String byName;
}

/// Un miembro del grupo, tal como lo conoce este móvil.
class MeshContact {
  const MeshContact({
    required this.nodeId,
    required this.name,
    required this.code,
    required this.lastSeen,
    required this.hops,
    required this.canMessage,
    required this.keyChanged,
  });
  final String nodeId;
  final String name;

  /// Código de su identidad, para comprobarlo en persona.
  final String code;
  final DateTime lastSeen;

  /// Saltos a los que estaba la última vez (1 = al lado).
  final int hops;

  /// Se le pueden enviar mensajes privados (ya anunció su clave).
  final bool canMessage;

  /// ¡Firma con otra identidad! Puede ser una reinstalación o un impostor.
  final bool keyChanged;
}

/// Contactos de la malla (del visto más recientemente al más antiguo).
class MeshContacts extends AppEvent {
  const MeshContacts({required super.source, required super.at, required this.contacts});
  final List<MeshContact> contacts;
}

/// Orden: aceptar la nueva identidad de un contacto (tras comprobarla en persona).
class MeshTrustContact extends AppEvent {
  const MeshTrustContact({required super.source, required super.at, required this.nodeId});
  final String nodeId;
}

/// Orden: activar o cancelar el SOS. Activo, se repite hasta cancelarlo.
class MeshSos extends AppEvent {
  const MeshSos({required super.source, required super.at, required this.active, this.note});
  final bool active;
  final String? note;
}

/// Estado del SOS de este móvil.
class MeshSosState extends AppEvent {
  const MeshSosState({required super.source, required super.at, required this.active, this.sentCount = 0});
  final bool active;

  /// Veces que se ha emitido desde que se activó.
  final int sentCount;
}

/// Aviso oficial (o suceso grave cercano) que otro móvil del grupo descargó
/// de su fuente y repartió por la malla. Lo recoge el Vigía.
class MeshWorldItem extends AppEvent {
  const MeshWorldItem({
    required super.source,
    required super.at,
    required this.item,
    required this.fromNode,
    required this.fromName,
    required this.hops,
  });

  /// Tal como lo publicó la fuente, sin distancia (cada móvil calcula la suya).
  final WorldItem item;
  final String fromNode;
  final String fromName;
  final int hops;
}

/// Alerta generada en el móvil de otro miembro del grupo.
class PeerAlert extends AppEvent {
  const PeerAlert({
    required super.source,
    required super.at,
    required this.fromName,
    required this.level,
    required this.title,
    required this.body,
    required this.hops,
    this.fromNode,
    this.sos = false,
    this.point,
  });
  final String fromName;
  final AlertLevel level;
  final String title;
  final String body;
  final int hops;
  final String? fromNode;

  /// Dónde estaba (si lo envió).
  final GeoPoint? point;

  /// Petición de auxilio (o su cancelación).
  final bool sos;
}

/// Nodos de la malla al alcance directo.
class MeshPeers extends AppEvent {
  const MeshPeers({required super.source, required super.at, required this.count});
  final int count;
}

/// Estado de un enlace de la malla distinto del Bluetooth directo
/// (p. ej. el puente LoRa a través de un nodo Meshtastic).
class MeshLink extends AppEvent {
  const MeshLink({
    required super.source,
    required super.at,
    required this.transport,
    required this.connected,
    required this.detail,
  });
  final String transport;
  final bool connected;
  final String detail;
}

// ------------------------------------------------------------ emergencias --

/// A quién llamar donde estás. Se publica al arrancar y al cruzar una frontera.
class EmergencyInfo extends AppEvent {
  const EmergencyInfo({required super.source, required super.at, required this.contact, this.fromMemory = false});
  final EmergencyContact contact;

  /// true = país de la última posición conocida (aún sin GPS en esta sesión).
  final bool fromMemory;

  @override
  bool get keepHistory => false;
}

// ------------------------------------------------------------- navegación --

/// Posición GPS (funciona sin cobertura ni datos).
class LocationFix extends AppEvent {
  const LocationFix({
    required super.source,
    required super.at,
    required this.point,
    required this.accuracyM,
    this.altitudeM,
    this.speedMps,
  });
  final GeoPoint point;

  /// Radio de error estimado (m).
  final double accuracyM;
  final double? altitudeM;
  final double? speedMps;
}

/// Qué es un sitio o una zona del mapa de la persona.
enum WaypointKind {
  camp,
  water,
  vehicle,
  shelter,
  danger,
  other,
  home,
  meeting,
  friend,
  food,
  health,
  emergency,
  supplies,
}

class Waypoint {
  const Waypoint({
    required this.id,
    required this.kind,
    required this.name,
    required this.point,
    required this.at,
    this.note = '',
  });

  /// Id corto y único para un punto nuevo.
  static String newId(DateTime now) =>
      '${now.millisecondsSinceEpoch.toRadixString(36)}${Random().nextInt(1296).toRadixString(36)}';
  final String id;
  final WaypointKind kind;
  final String name;
  final GeoPoint point;
  final DateTime at;

  /// Lo que la persona quiera recordar: quién vive ahí, qué hay, cuándo abre.
  final String note;
}

/// Una zona dibujada en el mapa: peligro, encuentro, comida…
class MapZone {
  const MapZone({
    required this.id,
    required this.kind,
    required this.name,
    required this.ring,
    required this.at,
    this.note = '',
  });
  final String id;
  final WaypointKind kind;
  final String name;

  /// Las esquinas, en orden. El último lado cierra solo.
  final List<GeoPoint> ring;
  final DateTime at;
  final String note;
}

/// Lista completa de zonas (sustituye a la anterior).
class ZonesChanged extends AppEvent {
  const ZonesChanged({required super.source, required super.at, required this.zones});
  final List<MapZone> zones;

  @override
  bool get keepHistory => false;
}

/// Orden: guardar una zona (si ya hay una con ese id, la cambia).
class SaveZone extends AppEvent {
  const SaveZone({required super.source, required super.at, required this.zone});
  final MapZone zone;
}

/// Orden: borrar una zona.
class RemoveZone extends AppEvent {
  const RemoveZone({required super.source, required super.at, required this.id});
  final String id;
}

/// Lista completa de puntos marcados (sustituye a la anterior).
class WaypointsChanged extends AppEvent {
  const WaypointsChanged({required super.source, required super.at, required this.waypoints});
  final List<Waypoint> waypoints;

  @override
  bool get keepHistory => false;
}

/// Camino recorrido completo (sustituye al anterior), del más viejo al actual.
class TrackChanged extends AppEvent {
  const TrackChanged({required super.source, required super.at, required this.points, required this.lengthM});
  final List<GeoPoint> points;
  final double lengthM;

  @override
  bool get keepHistory => false;
}

/// Orden: marcar un punto. Sin [point], en la posición actual. Con [id], el
/// punto se guarda con ese id (para marcarlo y guiar hacia él a la vez); si ya
/// había uno con ese id, lo cambia.
class MarkWaypoint extends AppEvent {
  const MarkWaypoint({
    required super.source,
    required super.at,
    required this.kind,
    this.name,
    this.point,
    this.id,
    this.note = '',
  });
  final String note;
  final WaypointKind kind;
  final String? name;
  final GeoPoint? point;
  final String? id;
}

/// Orden de la interfaz: guiar hacia este punto marcado. Null: hacia el
/// campamento, si lo hay.
class NavTargetChanged extends AppEvent {
  const NavTargetChanged({required super.source, required super.at, this.waypointId});
  final String? waypointId;

  @override
  bool get keepHistory => false;
}

/// Orden: borrar un punto marcado.
class RemoveWaypoint extends AppEvent {
  const RemoveWaypoint({required super.source, required super.at, required this.id});
  final String id;
}

/// Orden: empezar un camino nuevo (borra el grabado).
class ClearTrack extends AppEvent {
  const ClearTrack({required super.source, required super.at});
}

/// Hacia dónde apunta la parte de arriba del móvil.
class HeadingChanged extends AppEvent {
  const HeadingChanged({
    required super.source,
    required super.at,
    required this.deg,
    required this.declinationDeg,
    required this.trueNorth,
    this.accuracyDeg,
  });

  /// 0 = norte, 90 = este. Norte geográfico si [trueNorth]; si no, magnético.
  final double deg;
  final double declinationDeg;

  /// false hasta tener una posición GPS con la que corregir la declinación.
  final bool trueNorth;

  /// Error estimado (grados). null = el sistema no lo da.
  final double? accuracyDeg;

  /// Con más de 25° de error la flecha no sirve: hay que calibrar.
  bool get needsCalibration => (accuracyDeg ?? 0) > 25;

  @override
  bool get keepHistory => false;
}

/// La interfaz pide (true) o suelta (false) la brújula. Sin nadie que la
/// pida, el sensor se apaga para no gastar batería.
class CompassWanted extends AppEvent {
  const CompassWanted({required super.source, required super.at, required this.on});
  final bool on;
}

// ----------------------------------------------------------- mundo (OSINT) --

/// Tipo de amenaza de un suceso del mundo.
/// Los cinco últimos vienen de los avisos oficiales de tu zona (CAP).
enum WorldHazard {
  earthquake,
  tsunami,
  cyclone,
  flood,
  volcano,
  wildfire,
  drought,
  storm,
  space,
  unrest,
  heat,
  cold,
  snow,
  wind,
  other,

  /// Un indicador que se sale de lo normal (lo detecta Centinela, no una fuente).
  signal,
}

/// Gravedad común a todas las fuentes: verde, amarillo, naranja y rojo.
enum WorldLevel { low, elevated, high, critical }

/// Qué ha pasado con un suceso desde la vuelta anterior (motor de cambios).
enum WorldChange { none, fresh, escalated }

/// Hacia dónde va el mundo respecto a la vuelta anterior.
enum WorldTrend { better, steady, worse }

/// Un suceso del mundo ya normalizado, venga de la fuente que venga.
class WorldItem {
  const WorldItem({
    required this.id,
    required this.feed,
    required this.hazard,
    required this.level,
    required this.title,
    required this.at,
    this.detail = '',
    this.place,
    this.point,
    this.url,
    this.change = WorldChange.none,
    this.distanceKm,
    this.via,
    this.layer = IntelLayer.environment,
    this.verification = Verification.confirmed,
    this.claim = Claim.fact,
    this.country,
    this.refs = const [],
  });

  /// Estable entre vueltas (p. ej. `gdacs:EQ:1503321`): así se sabe si es nuevo.
  final String id;

  /// Id de la fuente (`gdacs`, `usgs`, `eonet`, `swpc`, `gdelt`, `cap`,
  /// `emsc`, `firms`).
  final String feed;
  final WorldHazard hazard;
  final WorldLevel level;
  final String title;

  /// Una o dos frases: magnitud, efectos, qué hacer.
  final String detail;
  final String? place;
  final GeoPoint? point;

  /// Ficha de la fuente original, para comprobarlo.
  final String? url;
  final DateTime at;
  final WorldChange change;

  /// Distancia a mi última posición conocida (null sin GPS o sin punto).
  final double? distanceKm;

  /// Si no lo ha descargado este móvil sino que llegó por la malla: quién lo
  /// repartió (p. ej. `Ana · 2 saltos`). Null = de la fuente, directo.
  final String? via;
  bool get relayed => via != null;

  /// Capa de inteligencia a la que pertenece.
  final IntelLayer layer;

  /// Grado de verificación (A–E).
  final Verification verification;

  /// Hecho, indicio, hipótesis o previsión: la interfaz nunca presenta una
  /// posibilidad como si fuera un hecho.
  final Claim claim;

  /// País al que se refiere (ISO 3166, "IR"), si la fuente lo dice. Sirve para
  /// juntar señales de un mismo país en hipótesis.
  final String? country;

  /// Fuentes concretas (artículos, documentos) además de [url].
  final List<SourceRef> refs;

  /// A menos de esta distancia un suceso se considera "cerca de ti".
  static const nearKm = 300.0;
  bool get isNear => distanceKm != null && distanceKm! <= nearKm;

  /// Estás dentro de la zona del aviso (solo avisos oficiales con zona).
  bool get affectsYou => distanceKm == 0;

  WorldItem copyWith({
    WorldLevel? level,
    WorldChange? change,
    double? distanceKm,
    String? via,
    Verification? verification,
    IntelLayer? layer,
  }) => WorldItem(
    id: id,
    feed: feed,
    hazard: hazard,
    level: level ?? this.level,
    title: title,
    at: at,
    detail: detail,
    place: place,
    point: point,
    url: url,
    change: change ?? this.change,
    distanceKm: distanceKm ?? this.distanceKm,
    via: via ?? this.via,
    layer: layer ?? this.layer,
    verification: verification ?? this.verification,
    claim: claim,
    country: country,
    refs: refs,
  );
}

/// Titular de prensa (GDELT).
class WorldHeadline {
  const WorldHeadline({required this.title, required this.url, required this.at, this.domain, this.country});
  final String title;
  final String url;
  final DateTime at;
  final String? domain;
  final String? country;
}

/// Pulso de las noticias de conflicto: cuánto se habla ahora frente a lo normal.
/// Cómo va un indicador frente a su línea base («lo normal»).
class WorldBaseline {
  const WorldBaseline({
    required this.indicatorId,
    required this.name,
    required this.unit,
    required this.points,
    required this.needed,
    this.latest,
    this.median,
    this.low,
    this.high,
    this.score,
  });
  final String indicatorId;
  final String name;
  final String unit;

  /// Medidas guardadas y las que hacen falta para fiarse de la línea base.
  final int points;
  final int needed;
  bool get ready => median != null;

  final double? latest;
  final double? median;

  /// Franja habitual (mediana ± 2 desviaciones robustas).
  final double? low;
  final double? high;

  /// Puntuación robusta del último valor (|z| ≥ 3,5 = fuera de lo normal).
  final double? score;
}

/// Qué tipo de señal es, para pesar los hechos más que las palabras.
enum SignalKind {
  /// Un gobierno saca a su personal (evacuación de embajada).
  evacuation('Evacuación de embajada', 3, true),

  /// Espacio aéreo declarado zona de conflicto.
  airspace('Espacio aéreo en conflicto', 2.5, true),

  /// Aviso de viaje en el nivel máximo.
  travelBan('No viajar (nivel 4)', 1.5, true),

  /// La moneda del país se hunde.
  currency('Caída de la moneda', 1.5, true),

  /// Se cae internet en buena parte del país (apagón, cable cortado o corte ordenado).
  blackout('Corte de internet', 2, true),

  /// Las navieras evitan un estrecho o canal (caen los tránsitos).
  shipping('Barcos que evitan la zona', 2, true),

  /// Mucha más actividad aérea militar de apoyo (cisternas, vigilancia,
  /// transporte pesado) de lo normal en una zona.
  militaryAir('Actividad aérea militar inusual', 2, true),

  /// Desastre natural o suceso físico grave.
  disaster('Desastre o suceso grave', 2, true),

  /// Lo que apuesta la gente con dinero (mercados de predicción).
  forecast('Previsión de los mercados', 1, false),

  /// Lo que se dice: prensa, declaraciones.
  words('Prensa y declaraciones', 0.5, false);

  const SignalKind(this.label, this.weight, this.isAction);
  final String label;

  /// Peso en las hipótesis: lo que se hace pesa más que lo que se dice.
  final double weight;
  final bool isAction;
}

/// Grado de confianza en palabras (escala ICD 203), nunca un porcentaje inventado.
enum Likelihood {
  veryUnlikely('Muy improbable'),
  unlikely('Improbable'),
  evenChance('Posible'),
  likely('Probable'),
  veryLikely('Muy probable');

  const Likelihood(this.label);
  final String label;
}

/// Una explicación posible, con lo que la apoya, lo que la contradice y lo
/// que falta para confirmarla.
class WorldHypothesis {
  const WorldHypothesis({
    required this.id,
    required this.title,
    required this.mechanism,
    required this.likelihood,
    this.forIt = const [],
    this.against = const [],
    this.missing = const [],
    this.refutedBy = const [],
  });
  final String id;
  final String title;

  /// Lo que la descartaría: qué tendría que pasar (o no pasar) para dejar de creerla.
  final List<String> refutedBy;

  /// Por qué pasaría: "escalada militar", "crisis económica", "precaución".
  final String mechanism;
  final Likelihood likelihood;
  final List<String> forIt;
  final List<String> against;
  final List<String> missing;
}

/// Las hipótesis competitivas de un país, de la más a la menos sólida.
class WorldHypothesisSet {
  const WorldHypothesisSet({
    required this.country,
    required this.countryName,
    required this.signals,
    required this.hypotheses,
    this.evidence = const [],
    this.distanceKm,
    this.press,
  });
  final String country;
  final String countryName;

  /// Cuánto habla la prensa mundial de conflicto en este país frente a lo
  /// normal (×1 = como siempre). Null = sin medir.
  final double? press;

  /// Hechos (acciones) frente a palabras: ¿van por delante los actos?
  PressReading? get reading => press == null ? null : PressReading.of(signals, press!);

  /// Tipos de señal distintos que hay (al menos dos para que haya hipótesis).
  final Set<SignalKind> signals;
  final List<WorldHypothesis> hypotheses;

  /// Las señales concretas que se cruzan (para enseñar de dónde sale todo).
  final List<WorldItem> evidence;

  /// Distancia del centro del país a tu posición.
  final double? distanceKm;

  WorldHypothesis get top => hypotheses.first;
}

/// Nivel de alerta para tu familia: 1 normal … 4 actuar.
class FamilyAlert {
  const FamilyAlert({required this.level, required this.reasons, required this.actions});

  /// 1 Normal, 2 Atención, 3 Preparación, 4 Actuar.
  final int level;
  final List<String> reasons;
  final List<String> actions;

  String get label => const ['Normal', 'Atención', 'Preparación', 'Actuar'][level - 1];
}

/// Orden: borrar el historial de inteligencia guardado en el móvil.
class WorldClearHistory extends AppEvent {
  const WorldClearHistory({required super.source, required super.at});
}

/// Hecho el borrado.
class WorldHistoryCleared extends AppEvent {
  const WorldHistoryCleared({required super.source, required super.at});
}

class WorldPulse {
  const WorldPulse({required this.ratio, required this.level, required this.bars});

  /// Cobertura de las últimas horas / cobertura normal (1 = lo de siempre).
  final double ratio;
  final WorldLevel level;

  /// Cobertura por tramos, del más viejo al actual (para la gráfica).
  final List<double?> bars;
}

/// Estado de una fuente en la última vuelta.
class WorldFeedStatus {
  const WorldFeedStatus({required this.id, required this.name, required this.ok, this.count = 0, this.error});
  final String id;
  final String name;
  final bool ok;
  final int count;
  final String? error;
}

/// La última vuelta al mundo no salió bien: por qué.
class WorldTrouble extends AppEvent {
  const WorldTrouble({required super.source, required super.at, required this.why});
  final String why;

  @override
  bool get keepHistory => false;
}

/// Foto del mundo tras cada vuelta del módulo OSINT. Sustituye a la anterior.
class WorldSnapshot extends AppEvent {
  const WorldSnapshot({
    required super.source,
    required super.at,
    required this.items,
    required this.feeds,
    required this.index,
    required this.trend,
    required this.checkedAt,
    this.headlines = const [],
    this.pulse,
    this.calmed = 0,
    this.fromCache = false,
    this.nextCheckAt,
    this.here,
    this.baselines = const [],
    this.hypotheses = const [],
    this.family,
    this.impacts = const [],
    this.discoveries = const [],
    this.home,
    this.calibration = const [],
    this.trends = const [],
    this.cycle = const [],
    this.risk = const [],
  });

  /// De más a menos grave y, a igual gravedad, del más reciente al más viejo.
  final List<WorldItem> items;
  final List<WorldFeedStatus> feeds;
  final List<WorldHeadline> headlines;
  final WorldPulse? pulse;

  /// Índice de alerta mundial 0–100 (calma < 15 ≤ vigilancia < 35 ≤ tensión < 60 ≤ crisis).
  final int index;
  final WorldTrend trend;

  /// Sucesos que han bajado de nivel o se han cerrado desde la vuelta anterior.
  final int calmed;

  /// Cuándo se obtuvieron los datos (con caché, la hora de la última vuelta buena).
  final DateTime checkedAt;

  /// true = datos guardados de una vuelta anterior (sin conexión).
  final bool fromCache;
  final DateTime? nextCheckAt;

  /// Posición usada para lo regional (null = sin ubicación todavía).
  final GeoPoint? here;

  /// Cómo van los indicadores vigilados frente a lo normal.
  final List<WorldBaseline> baselines;

  /// Explicaciones posibles de lo que está pasando en cada país con varias
  /// señales a la vez (las calcula el Vigía).
  final List<WorldHypothesisSet> hypotheses;

  /// Nivel de alerta para tu familia, con qué hacer. Null = sin datos.
  final FamilyAlert? family;

  /// Qué puede suponer lo que pasa en el mundo para tu país, por ámbitos.
  final List<HomeImpact> impacts;

  /// Relaciones entre series que la máquina ha encontrado sola.
  final List<DiscoveredLink> discoveries;

  /// País donde vives (ISO 3166-1 alfa-2) y su nombre.
  final ({String code, String name})? home;

  /// Cómo habría respondido el motor en crisis pasadas (calibración).
  final List<CaseResult> calibration;

  /// Tendencias lentas de tu país (población, envejecimiento, asilo…).
  final List<SlowTrend> trends;

  /// Ciclo largo de las grandes potencias y de tu país: señales de desgaste.
  final List<CycleCountry> cycle;

  /// Índice de inestabilidad por país (0–100), de más a menos inestable.
  final List<CountryRisk> risk;

  /// Lo que puede afectarte: dentro de un aviso oficial o a menos de
  /// [WorldItem.nearKm]. Primero lo que te afecta, luego lo más grave.
  List<WorldItem> get nearby {
    final out = items.where((i) => i.affectsYou || i.isNear).toList()
      ..sort((a, b) {
        if (a.affectsYou != b.affectsYou) return a.affectsYou ? -1 : 1;
        if (a.level != b.level) return b.level.index - a.level.index;
        return a.distanceKm!.compareTo(b.distanceKm!);
      });
    return out;
  }

  Iterable<WorldItem> get changed => items.where((i) => i.change != WorldChange.none);

  @override
  bool get keepHistory => false;
}

/// Orden: revisar las fuentes ya (la publica la interfaz).
class WorldRefresh extends AppEvent {
  const WorldRefresh({required super.source, required super.at});
}

// ------------------------------------------------------------------ núcleo --

enum EnergyMode {
  /// Todos los sensores a ritmo alto.
  patrol,

  /// Muestreo espaciado para durar más.
  saver,
}

class EnergyModeChanged extends AppEvent {
  const EnergyModeChanged({required super.source, required super.at, required this.mode});
  final EnergyMode mode;
}


// ------------------------------------------------- motor de correlaciones --

/// De dónde sale un dato: nombre de la fuente, enlace al original y hora.
class SourceRef {
  const SourceRef({required this.name, this.url, this.at, this.verification});
  final String name;
  final String? url;
  final DateTime? at;
  final Verification? verification;

  Map<String, Object?> toJson() => {
    'n': name,
    'u': ?url,
    't': ?at?.millisecondsSinceEpoch,
    'v': ?verification?.index,
  };

  static SourceRef? fromJson(Object? j) {
    if (j is! Map || j['n'] is! String) return null;
    final v = j['v'];
    return SourceRef(
      name: j['n'] as String,
      url: j['u'] as String?,
      at: j['t'] is int ? DateTime.fromMillisecondsSinceEpoch(j['t'] as int, isUtc: true) : null,
      verification: v is int && v >= 0 && v < Verification.values.length ? Verification.values[v] : null,
    );
  }
}

/// Ámbitos de la vida diaria donde se mide el impacto en tu país.
enum ImpactDomain {
  security('Seguridad'),
  energy('Energía y facturas'),
  prices('Precios y coste de vida'),
  jobs('Empleo y empresas'),
  pensions('Pensiones y ayudas'),
  laws('Leyes y derechos'),
  migration('Migración y población'),
  health('Salud y medicinas'),
  infrastructure('Transporte, internet y suministros');

  const ImpactDomain(this.label);
  final String label;
}

/// Un paso de una cadena causal: «sube el gas en Europa», con el porqué y el
/// retraso típico respecto al paso anterior.
class ImpactStep {
  const ImpactStep({required this.label, this.why = '', this.lag = '', this.learned = false});
  final String label;
  final String why;
  final String lag;

  /// Eslabón que la máquina ha aprendido de un patrón confirmado (no viene
  /// del conocimiento experto de partida).
  final bool learned;
}

/// Cómo llega un suceso del mundo hasta tu vida: origen → pasos → ámbito.
class ImpactChain {
  const ImpactChain({
    required this.origin,
    required this.steps,
    required this.strength,
    this.sources = const [],
    this.evidence = const [],
  });

  /// Lo que lo pone en marcha («Evacuación y cierre aéreo en Bielorrusia»).
  final String origin;
  final List<ImpactStep> steps;

  /// 0–1: fuerza de la señal por la de cada eslabón y tu exposición.
  final double strength;
  final List<SourceRef> sources;

  /// Ids de los sucesos que la originan.
  final List<String> evidence;
}

/// Impacto posible en un ámbito de tu país.
class HomeImpact {
  const HomeImpact({
    required this.domain,
    required this.score,
    required this.likelihood,
    required this.chains,
    required this.exposure,
    this.exposureSources = const [],
    this.personal = const [],
  });
  final ImpactDomain domain;

  /// Por qué te toca más a ti (lo vigilas, dependes de ello…).
  final List<String> personal;

  /// 0–1 (O lógico de todas las cadenas).
  final double score;
  final Likelihood likelihood;
  final List<ImpactChain> chains;

  /// Por qué tu país es sensible en este ámbito.
  final String exposure;
  final List<SourceRef> exposureSources;

  /// 0 nada · 1 bajo · 2 medio · 3 alto.
  int get level => score >= 0.5
      ? 3
      : score >= 0.25
      ? 2
      : score >= 0.1
      ? 1
      : 0;

  String get levelLabel => const ['Sin efecto visible', 'Bajo', 'Medio', 'Alto'][level];
}

/// Estado de una relación descubierta.
enum PatternStatus {
  /// Encontrada una vez; puede ser casualidad.
  fresh('Nuevo patrón'),

  /// Se ha vuelto a cumplir con datos posteriores al descubrimiento.
  confirmed('Confirmado'),

  /// Con datos nuevos ya no se cumple.
  refuted('Descartado');

  const PatternStatus(this.label);
  final String label;
}

/// Dos series que se mueven juntas: [a] se adelanta [lagDays] días a [b].
class DiscoveredLink {
  const DiscoveredLink({
    required this.a,
    required this.b,
    required this.aLabel,
    required this.bLabel,
    required this.lagDays,
    required this.r,
    required this.n,
    required this.q,
    required this.discoveredAt,
    this.status = PatternStatus.fresh,
    this.checkedR,
    this.checkedN = 0,
    this.explanation,
    this.activeNow = false,
  });
  final String a;
  final String b;
  final String aLabel;
  final String bLabel;
  final int lagDays;

  /// Correlación de los cambios diarios (−1…1).
  final double r;

  /// Días comparados.
  final int n;

  /// Probabilidad de que sea casualidad, corregida por todas las parejas probadas.
  final double q;
  final DateTime discoveredAt;
  final PatternStatus status;

  /// Correlación con los datos posteriores al descubrimiento.
  final double? checkedR;
  final int checkedN;

  /// Camino del grafo causal que lo explicaría (null = sin explicar).
  final String? explanation;

  /// [a] acaba de moverse de forma anómala: [b] podría seguirle.
  final bool activeNow;

  String get key => '$a>$b@$lagDays';

  DiscoveredLink copyWith({
    PatternStatus? status,
    double? checkedR,
    int? checkedN,
    String? explanation,
    bool? activeNow,
  }) => DiscoveredLink(
    a: a,
    b: b,
    aLabel: aLabel,
    bLabel: bLabel,
    lagDays: lagDays,
    r: r,
    n: n,
    q: q,
    discoveredAt: discoveredAt,
    status: status ?? this.status,
    checkedR: checkedR ?? this.checkedR,
    checkedN: checkedN ?? this.checkedN,
    explanation: explanation ?? this.explanation,
    activeNow: activeNow ?? this.activeNow,
  );

  Map<String, Object?> toJson() => {
    'a': a,
    'b': b,
    'al': aLabel,
    'bl': bLabel,
    'lag': lagDays,
    'r': r,
    'n': n,
    'q': q,
    'at': discoveredAt.millisecondsSinceEpoch,
    's': status.index,
    'cr': ?checkedR,
    'cn': checkedN,
  };

  static DiscoveredLink? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      final s = j['s'] as int? ?? 0;
      return DiscoveredLink(
        a: j['a'] as String,
        b: j['b'] as String,
        aLabel: j['al'] as String,
        bLabel: j['bl'] as String,
        lagDays: j['lag'] as int,
        r: (j['r'] as num).toDouble(),
        n: j['n'] as int,
        q: (j['q'] as num).toDouble(),
        discoveredAt: DateTime.fromMillisecondsSinceEpoch(j['at'] as int, isUtc: true),
        status: PatternStatus.values[s.clamp(0, PatternStatus.values.length - 1)],
        checkedR: (j['cr'] as num?)?.toDouble(),
        checkedN: j['cn'] as int? ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}


/// Resultado de reproducir una crisis pasada con las señales que Centinela
/// habría visto, en sus fechas reales.
class CaseResult {
  const CaseResult({
    required this.id,
    required this.title,
    required this.country,
    required this.eventDate,
    required this.event,
    required this.firstWarning,
    required this.peakLikelihood,
    required this.lesson,
    this.homeDomains = const [],
    this.sources = const [],
    this.historical = false,
  });

  /// Caso anterior a Centinela: señales reconstruidas de fuentes históricas.
  final bool historical;
  final String id;
  final String title;
  final String country;
  final DateTime eventDate;

  /// Lo que pasó ese día.
  final String event;

  /// Primer día en que el motor avisaba (null = no avisó antes).
  final DateTime? firstWarning;
  final Likelihood? peakLikelihood;

  /// Qué enseña el caso sobre el motor (también sus fallos).
  final String lesson;

  /// Ámbitos de tu país que el motor marcaba (nivel ≥ 1) el día antes.
  final List<ImpactDomain> homeDomains;
  final List<SourceRef> sources;

  /// Días de antelación (negativo = avisó después de que pasara).
  int? get leadDays => firstWarning == null ? null : eventDate.difference(firstWarning!).inDays;
}

/// Una tendencia lenta (años, no días): contexto, no alarma.
class SlowTrend {
  const SlowTrend({
    required this.id,
    required this.label,
    required this.value,
    required this.unit,
    required this.period,
    this.before,
    this.beforePeriod,
    this.source,
  });
  final String id;
  final String label;
  final double value;
  final String unit;
  final String period;
  final double? before;
  final String? beforePeriod;
  final SourceRef? source;
}


/// Una señal lenta de desgaste (deuda, natalidad, peso en el mundo…).
class CycleCheck {
  const CycleCheck({required this.label, required this.value, required this.stressed, this.source});
  final String label;

  /// El dato en palabras ("105 % del PIB en 2025; 99 % en 2015").
  final String value;
  final bool stressed;
  final SourceRef? source;
}

/// Un país visto en ciclo largo.
class CycleCountry {
  const CycleCountry({required this.code, required this.name, required this.checks});
  final String code;
  final String name;
  final List<CycleCheck> checks;

  int get stress => checks.where((c) => c.stressed).length;
}


/// Lectura de hechos frente a palabras en un país.
enum PressReading {
  /// Varios hechos y la prensa casi no habla: los actos van por delante.
  silence('Los hechos van por delante de la prensa'),

  /// Hechos y prensa suben juntos.
  aligned('Hechos y prensa coinciden'),

  /// Mucho ruido y casi ningún hecho.
  noise('Mucho ruido, pocos hechos');

  const PressReading(this.label);
  final String label;

  static const silenceMax = 1.3;
  static const noiseMin = 2.5;

  static PressReading of(Set<SignalKind> kinds, double press) {
    final acts = kinds.where((k) => k.isAction).length;
    if (acts >= 2 && press < silenceMax) return silence;
    if (acts == 0 && press >= noiseMin) return noise;
    return aligned;
  }
}


/// Un componente del índice de inestabilidad: qué suma y por qué.
class RiskPart {
  const RiskPart({required this.label, required this.points, this.itemId});
  final String label;
  final double points;
  final String? itemId;
}

/// Índice de inestabilidad de un país (0–100), con su desglose y cuánto ha
/// cambiado en 24 h.
class CountryRisk {
  const CountryRisk({required this.code, required this.name, required this.score, required this.parts, this.delta});
  final String code;
  final String name;
  final double score;
  final List<RiskPart> parts;

  /// Cambio frente a hace unas 24 h (null = sin historia).
  final double? delta;

  String get band => score >= 70
      ? 'Crítico'
      : score >= 45
      ? 'Alto'
      : score >= 25
      ? 'Tenso'
      : 'Vigilado';
}
