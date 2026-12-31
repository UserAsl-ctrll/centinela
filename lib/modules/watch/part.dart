import '../../core/blackboard.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/watch.dart';
import 'net.dart';
import 'store.dart';

/// Lo que necesita un recolector.
class CollectContext {
  const CollectContext({
    required this.net,
    required this.now,
    required this.store,
    required this.home,
    this.keys = const {},
    this.saving = false,
    this.vigilant = false,
    this.force = false,
  });

  /// Batería baja, modo vigilancia, o lo ha pedido la persona.
  final bool saving;
  final bool vigilant;
  final bool force;
  final WatchNet net;
  final DateTime now;
  final WatchStore store;

  /// País de casa (ISO2), p. ej. BE.
  final String home;

  /// Claves opcionales del usuario (Copernicus, Earthdata…), ya descifradas.
  final Map<String, String> keys;
}

/// Trae observaciones de una fuente (o de varias del mismo tipo).
abstract class Collector {
  /// Único; sirve también para la salud de la fuente.
  String get id;

  /// Fuentes que cubre (para créditos y salud).
  List<IntelSource> get sources;
  Speed get speed;

  /// Lo pesado solo con Wi-Fi o al cargar (no aplica aún: se respeta el ritmo).
  bool get heavy => speed == Speed.heavy;

  /// Devuelve observaciones; puede lanzar [WatchNetError] (se apunta como fallo).
  Future<List<Observation>> collect(CollectContext c);
}

/// Un recolector que lleva su propio reloj (el sondeo de cientos de fuentes):
/// decide él si tiene algo que hacer, sin esperas por fallos ajenos.
abstract class SelfTimed implements Collector {
  /// Va antes que todo lo demás, y se enseña en cuanto llega.
  bool get first;
  bool isDue(WatchStore store, DateTime now, {required bool saving});
}

/// Lo que recibe una parte al analizar, tras cada vuelta.
class WatchRun {
  WatchRun({
    required this.now,
    required this.store,
    required this.home,
    required this.board,
    required this.publish,
    required this.alert,
    this.fresh = const [],
    this.full = false,
  });
  final DateTime now;
  final WatchStore store;
  final String home;

  /// Para leer lo que publican otros módulos (WorldSnapshot, WarningBoard…).
  final Blackboard board;

  /// Publicar en el bus (tableros de cada parte).
  final void Function(AppEvent e) publish;

  /// Proponer una alerta: la mesa decide si se notifica (presupuesto,
  /// histéresis, deduplicación).
  final void Function(IntelAlert a) alert;

  /// Observaciones nuevas de esta vuelta (de todas las partes).
  final List<Observation> fresh;

  /// Vuelta completa (con lo pesado).
  final bool full;
}

/// Una parte del centro (barrido mundial, flanco este, voces, casos…):
/// sus recolectores y su análisis.
abstract class WatchPart {
  String get id;
  List<Collector> get collectors;

  /// Se llama al arrancar (con lo guardado) y tras cada vuelta.
  Future<void> analyze(WatchRun run);
}

/// Opcional para una parte que guarda cosas en memoria: el almacén ha cambiado
/// por fuera (llegó lo de la central) y hay que volver a leerlo.
abstract interface class WatchReload {
  void reload();
}

/// Lo que recibe una parte que escucha el bus.
class WatchListenContext {
  WatchListenContext({required this.bus, required this.readStore, required this.net, required this.now});
  final EventBus bus;

  /// Da el almacén vigente del centro (se lee cada vez: el módulo lo carga
  /// del disco al arrancar).
  final WatchStore Function() readStore;
  WatchStore get store => readStore();
  final WatchNet net;
  final DateTime Function() now;
}

/// Opcional para una parte: atender eventos del bus fuera de las vueltas
/// (peticiones de la pantalla, respuestas de la IA). El módulo llama a
/// [attach] al arrancar, con lo guardado ya cargado, y a [detach] al parar.
abstract class WatchListener {
  void attach(WatchListenContext c);
  Future<void> detach();
}
