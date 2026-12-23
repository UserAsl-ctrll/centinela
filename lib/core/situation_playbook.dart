/// Lo que se sabe de cada capa antes de que pase nada: explicaciones que
/// compiten, qué haría subir o bajar la valoración, qué no se ve, cuánto dura
/// sin novedades y cómo puede llegar a casa. Son plantillas fijas escritas a
/// mano: ni la IA ni el azar las cambian, y no llevan ningún porcentaje.
library;

import 'countries.dart';
import 'family_plan.dart';
import 'personal.dart';
import 'situation.dart';

/// Una explicación con las ideas que la apoyan.
typedef Guess = ({String id, String label, Set<String> cues});

class LayerPlaybook {
  const LayerPlaybook({
    required this.ttl,
    required this.guesses,
    required this.raises,
    required this.lowers,
    required this.unseen,
  });

  /// Sin novedades durante este tiempo, se cierra.
  final Duration ttl;
  final List<Guess> guesses;
  final List<String> raises;
  final List<String> lowers;
  final List<String> unseen;
}

abstract final class Playbook {
  static const other = 'Otra cosa, o no lo sabemos';

  static const _d = <SituationDomain, LayerPlaybook>{
    SituationDomain.military: LayerPlaybook(
      ttl: Duration(days: 5),
      guesses: [
        (id: 'exercise', label: 'Maniobras o rutina que se anuncia', cues: {'drills'}),
        (id: 'pressure', label: 'Presión para negociar desde más fuerza', cues: {'threat', 'truce', 'ultimatum', 'airspace'}),
        (id: 'operation', label: 'Operación militar en marcha o en preparación', cues: {'kinetic', 'battle', 'mobilize', 'weapon'}),
      ],
      raises: ['unidades que no vuelven a su base al acabar unas maniobras', 'embajadas que sacan a su gente o aerolíneas que dejan de volar', 'llamadas a filas o hospitales de campaña'],
      lowers: ['las tropas regresan y se comprueba desde fuera', 'se firma y se cumple una tregua', 'pasan cinco días sin hechos nuevos'],
      unseen: ['La decisión: se ven los medios, no la intención ni la fecha.', 'Movimientos que nadie publica.'],
    ),
    SituationDomain.hybrid: LayerPlaybook(
      ttl: Duration(days: 7),
      guesses: [
        (id: 'state', label: 'Acción encubierta de un Estado', cues: {'sabotage', 'spy', 'disinfo', 'gnss', 'shadowfleet'}),
        (id: 'accident', label: 'Accidente, avería o un ancla arrastrada', cues: {'accident'}),
        (id: 'crime', label: 'Delincuencia común o alguien por su cuenta', cues: {'ransom'}),
      ],
      raises: ['otro daño parecido en menos de dos semanas', 'una fiscalía o un servicio de inteligencia señala a un Estado con pruebas', 'se suma otra capa: ciber, GPS o vuelos'],
      lowers: ['el operador confirma una avería propia', 'la investigación descarta que fuera a propósito'],
      unseen: ['Quién está detrás: casi nunca hay pruebas públicas los primeros días.', 'Barcos con la señal apagada.'],
    ),
    SituationDomain.cyber: LayerPlaybook(
      ttl: Duration(days: 3),
      guesses: [
        (id: 'state', label: 'Campaña de un grupo ligado a un Estado', cues: {'spy', 'disinfo', 'sabotage', 'troops'}),
        (id: 'money', label: 'Delincuentes que buscan dinero', cues: {'ransom'}),
        (id: 'failure', label: 'Fallo propio o de un proveedor', cues: {'accident', 'vuln'}),
      ],
      raises: ['el centro de ciberseguridad del país lo confirma', 'cae otro servicio esencial: bancos, hospitales, transporte o luz', 'se ve el corte en mediciones de la red'],
      lowers: ['los servicios vuelven y se mantienen', 'tres días sin casos nuevos'],
      unseen: ['Ataques que las empresas aún no cuentan.', 'Quién lo hizo: la firma de un ataque se puede imitar.'],
    ),
    SituationDomain.political: LayerPlaybook(
      ttl: Duration(days: 5),
      guesses: [
        (id: 'break', label: 'Ruptura de verdad entre las partes', cues: {'dipbreak', 'sanction', 'borderclose', 'emergency', 'coup'}),
        (id: 'leverage', label: 'Presión para negociar mejor', cues: {'ultimatum', 'threat', 'trade'}),
        (id: 'deal', label: 'Acercamiento o acuerdo', cues: {'truce', 'treaty', 'interstate'}),
      ],
      raises: ['se retiran embajadores o se cierran fronteras', 'a las palabras les siguen sanciones o tropas'],
      lowers: ['las partes se sientan y publican un acuerdo', 'pasan cinco días solo con declaraciones'],
      unseen: ['Lo que se habla en privado.', 'Si es un mensaje para los de fuera o para los de casa.'],
    ),
    SituationDomain.social: LayerPlaybook(
      ttl: Duration(days: 3),
      guesses: [
        (id: 'labour', label: 'Conflicto laboral con fecha de fin', cues: {'laborstrike'}),
        (id: 'broad', label: 'Descontento amplio que puede crecer', cues: {'emergency', 'battle'}),
        (id: 'push', label: 'Agitación empujada desde fuera', cues: {'disinfo', 'spy'}),
      ],
      raises: ['se suman puertos, trenes o energía', 'la convocatoria pasa de un día a indefinida'],
      lowers: ['hay acuerdo o se desconvoca'],
      unseen: ['Lo que se organiza en grupos cerrados.'],
    ),
    SituationDomain.economic: LayerPlaybook(
      ttl: Duration(days: 7),
      guesses: [
        (id: 'policy', label: 'Decisión política para presionar a otro país', cues: {'trade', 'sanction', 'ultimatum'}),
        (id: 'shock', label: 'Falta real de producto o de paso', cues: {'ship', 'energysup', 'paralyse'}),
        (id: 'panic', label: 'Nervios del mercado que se pasan', cues: {'finance'}),
      ],
      raises: ['las navieras cambian de ruta o suben los seguros', 'el otro bloque responde con sus propias restricciones'],
      lowers: ['se aplaza o se negocia una excepción', 'los precios vuelven a lo normal'],
      unseen: ['Las reservas reales de empresas y países.'],
    ),
    SituationDomain.energy: LayerPlaybook(
      ttl: Duration(days: 4),
      guesses: [
        (id: 'fault', label: 'Avería o mantenimiento', cues: {'accident'}),
        (id: 'attack', label: 'Ataque o sabotaje', cues: {'sabotage', 'cyber', 'kinetic', 'weapon'}),
        (id: 'squeeze', label: 'Corte de suministro para presionar', cues: {'energysup', 'trade', 'threat'}),
      ],
      raises: ['el operador de la red anuncia cortes por zonas', 'cae otra línea, central o gasoducto'],
      lowers: ['el operador repone el servicio y explica la causa'],
      unseen: ['El margen real de la red en las horas de más consumo.'],
    ),
    SituationDomain.cbrn: LayerPlaybook(
      ttl: Duration(days: 3),
      guesses: [
        (id: 'leak', label: 'Fuga o accidente industrial', cues: {'accident', 'cbrn'}),
        (id: 'sensor', label: 'Error de medida, lluvia o una fuente natural', cues: {}),
        (id: 'deliberate', label: 'Uso deliberado', cues: {'kinetic', 'terror', 'sabotage'}),
      ],
      raises: ['la autoridad pide quedarse dentro o evacuar', 'suben a la vez varias estaciones vecinas'],
      lowers: ['la autoridad da por terminado el aviso', 'las medidas vuelven a lo suyo'],
      unseen: ['La química y la biológica no tienen sensores públicos: que no se vea nada no es calma.'],
    ),
    SituationDomain.health: LayerPlaybook(
      ttl: Duration(days: 14),
      guesses: [
        (id: 'contained', label: 'Casos sueltos que se contienen', cues: {}),
        (id: 'spread', label: 'Contagio sostenido entre personas', cues: {'healthsys'}),
        (id: 'seasonal', label: 'Lo normal de la época', cues: {}),
      ],
      raises: ['contagios entre personas sin relación con el origen', 'casos en un segundo país sin viaje de por medio'],
      lowers: ['dos semanas sin casos nuevos', 'la autoridad sanitaria cierra el brote'],
      unseen: ['Los casos leves que nadie analiza.', 'Los primeros días: los datos llegan tarde.'],
    ),
    SituationDomain.natural: LayerPlaybook(
      ttl: Duration(days: 2),
      guesses: [
        (id: 'local', label: 'Daños que se quedan en la zona', cues: {'quake', 'disaster'}),
        (id: 'chain', label: 'Llega a la luz, los transportes o el suministro', cues: {'outage', 'infra', 'energysup', 'paralyse'}),
      ],
      raises: ['la autoridad sube el nivel del aviso', 'caen la luz o los transportes'],
      lowers: ['el aviso baja o caduca'],
      unseen: ['Los daños en sitios sin cobertura.'],
    ),
    SituationDomain.space: LayerPlaybook(
      ttl: Duration(days: 1),
      guesses: [
        (id: 'glitch', label: 'Fallos cortos de GPS y radio', cues: {'spacewx', 'gnss'}),
        (id: 'grid', label: 'Problemas en la red eléctrica', cues: {'outage'}),
      ],
      raises: ['la escala sube a G4 o G5', 'un operador eléctrico toma medidas'],
      lowers: ['la agencia estadounidense del clima espacial baja la escala'],
      unseen: ['La fuerza exacta: solo se mide cuando ya casi ha llegado.'],
    ),
  };

  static LayerPlaybook of(SituationDomain d) => _d[d]!;
}

/// Qué puede cambiar en tu casa, y qué hacer hoy. Vacío: nada.
typedef HomeEffect = ({List<String> impact, List<String> actions});

abstract final class HomeEffects {
  /// Qué servicios de tu día a día puede tocar.
  static Set<LifeService> services(Set<SituationDomain> domains, Set<String> ideas, Set<String> chokepoints) => {
    if (ideas.contains('outage')) ...{LifeService.power, LifeService.internet, LifeService.payments},
    if (ideas.contains('cyber') && domains.contains(SituationDomain.cyber)) ...{LifeService.payments, LifeService.internet},
    if (ideas.contains('infra') && ideas.contains('paralyse') || ideas.contains('laborstrike')) LifeService.transport,
    if (ideas.contains('energysup') || chokepoints.contains('hormuz')) ...{LifeService.gas, LifeService.fuel},
    if (domains.contains(SituationDomain.health)) LifeService.pharmacy,
    if (domains.contains(SituationDomain.natural)) ...{LifeService.power, LifeService.transport},
    if (ideas.contains('finance')) LifeService.bank,
  };

  static HomeEffect of({
    required SituationDomain domain,
    required Set<SituationDomain> domains,
    required Set<String> ideas,
    required Set<String> chokepoints,
    required int reach,
    required String home,
    required bool strong,
    PersonalProfile profile = const PersonalProfile(),
    FamilyPlan plan = const FamilyPlan(),
  }) {
    final here = reach == 2;
    final country = Countries.byCode(home)?.name ?? home;
    final hit = services(domains, ideas, chokepoints);
    final impact = <String>[
      // Casa y comunicaciones.
      if (ideas.contains('outage') && here) 'En casa: puede irse la luz, y con ella internet y los pagos con tarjeta.',
      if (ideas.contains('seabed') && reach >= 1) 'Comunicaciones: internet puede ir más lento un rato; hay rutas de reserva.',
      if (ideas.contains('cyber') && here) 'Trámites, banca, paquetes o citas médicas por internet pueden fallar unos días.',
      if (ideas.contains('vuln')) 'Tu móvil o tu ordenador pueden llevar uno de los programas con el fallo.',
      // Viajes.
      if ((ideas.contains('gnss') || ideas.contains('airspace')) && reach >= 1)
        'Viajes: puede haber vuelos desviados o con retraso por esa zona.',
      if (here && (ideas.contains('laborstrike') || (ideas.contains('infra') && ideas.contains('paralyse'))))
        'Viajes y trabajo: trenes, vuelos o puertos parados o con retrasos.',
      // Dinero.
      if (ideas.contains('energysup') || chokepoints.contains('hormuz'))
        'Dinero: si se alarga, sube la gasolina en días y la factura del gas y la luz en uno a tres meses.',
      if (chokepoints.contains('redsea')) 'Dinero: lo que viene de Asia puede tardar semanas más y costar algo más.',
      if (ideas.contains('trade') && reach >= 1) 'Dinero y trabajo: pueden subir algunos productos y resentirse las empresas que exportan.',
      if (ideas.contains('finance') && reach >= 1) 'Dinero: puede haber límites temporales en bancos o en el crédito.',
      // Salud y entorno.
      if (domains.contains(SituationDomain.cbrn) && here) 'Salud: puede haber humo, gases o radiación cerca. Manda lo que diga la autoridad.',
      if (domains.contains(SituationDomain.health) && here) 'Salud: más contagios cerca y consultas más llenas.',
      if (domain == SituationDomain.natural && here) 'En casa y en la carretera: cortes de luz, caídas de árboles o agua, y transportes parados.',
      if (domain == SituationDomain.space && reach >= 1) 'Comunicaciones: el GPS y la radio pueden fallar unas horas.',
      if (here && (ideas.contains('sabotage') || ideas.contains('terror') || ideas.contains('airspace')))
        'Seguridad: más controles y presencia policial o militar en $country.',
    ];
    // Lo que depende de ti, con sus caídas en cadena.
    final mine = [
      for (final w in profile.weakPoints())
        if (hit.contains(w.service) && impact.isNotEmpty) w,
    ];
    if (mine.isNotEmpty && impact.isNotEmpty) {
      final w = mine.first;
      impact.add('Te toca más de cerca: ${[for (final d in w.dependents.take(2)) d.label.toLowerCase()].join(' y ')}.');
    }
    if (impact.isEmpty) return (impact: const [], actions: const []);

    final actions = <String>[
      if (domains.contains(SituationDomain.cbrn) && here && strong) ...[
        'Si lo pide la autoridad: entra, cierra puertas y ventanas y apaga la ventilación.',
        'Pon la radio o la televisión pública. No tomes yodo si no lo mandan.',
      ],
      if (here && strong)
        for (final s in LifeService.values)
          if (hit.contains(s) && domain != SituationDomain.cbrn) '${s.label}: ten a mano ${_lower(s.backup)}',
      if (ideas.contains('cyber') && here && strong)
        'Desconfía de mensajes y llamadas que usen esta noticia: entra siempre desde la app oficial.',
      if (ideas.contains('vuln') && strong) 'Actualiza hoy el móvil, el navegador y el ordenador.',
      if (here && strong && domain == SituationDomain.natural) 'Mira el aviso oficial de tu zona antes de salir.',
    ];
    if (actions.isNotEmpty && here && plan.isEmpty && !ideas.contains('vuln')) {
      actions.add('Acordad en casa dónde os juntáis si no hay teléfono: el plan familiar está vacío.');
    }
    return (impact: impact.take(4).toList(), actions: actions.take(4).toList());
  }

  static String _lower(String s) => s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);
}
