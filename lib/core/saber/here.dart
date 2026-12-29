/// Lo que se le puede preguntar al móvil sobre ti y sobre ahora: qué pasa hoy,
/// dónde hay agua o una farmacia, qué te falta por preparar, cuánta luz o
/// batería queda. Eso no está en ningún manual: sale de lo que Centinela ya
/// sabe. Se reconoce la pregunta con reglas y se contesta con datos, sin IA.
library;

import '../blackboard.dart';
import '../brain.dart';
import '../daylight.dart';
import '../events.dart';
import '../family_plan.dart';
import '../geo.dart';
import '../personal.dart';
import '../plants.dart' show fold;
import '../prep.dart';
import '../search.dart';
import '../situation.dart';
import '../today.dart';

enum HereTopic { near, place, day, prepare, light, battery }

/// Una pregunta sobre aquí y ahora.
class HereAsk {
  const HereAsk(this.topic, {this.kind});
  final HereTopic topic;

  /// Qué se busca cerca. Null: lo que sea.
  final WaypointKind? kind;

  static final _near = RegExp(
    r'\b(cerca|cercan[oa]s?|proxim[oa]s?|mas a mano|alrededor|por aqui|donde (hay|esta|estan|queda|encuentro|puedo (encontrar|comprar|ir|coger|conseguir))|a que distancia|llevame)\b',
  );
  static final _kinds = {
    WaypointKind.water: RegExp(r'\b(agua|fuentes?|grifo|beber)\b'),
    WaypointKind.health: RegExp(r'\b(farmacias?|hospital(es)?|medicos?|urgencias|ambulatorio|clinica|dentista|desfibrilador)\b'),
    WaypointKind.emergency: RegExp(r'\b(policia|comisaria|bomberos?)\b'),
    WaypointKind.shelter: RegExp(r'\b(refugios?|albergues?|sotanos?|bunker|cobijo|donde (dormir|meterme|refugiarme))\b'),
    WaypointKind.food: RegExp(r'\b(comida|supermercados?|tiendas?|comprar comida|panaderia|restaurantes?)\b'),
    WaypointKind.supplies: RegExp(r'\b(gasolineras?|gasolina|ferreterias?|cajeros?|bancos?|pilas|material)\b'),
  };
  static final _place = RegExp(r'\b(donde estoy|mis coordenadas|mi (posicion|ubicacion)|en que (pueblo|calle|sitio) estoy)\b');
  static final _day = RegExp(
    r'\b((que|algo) (esta )?pasa(ndo|do)?( hoy)?$|que (ha pasado|esta pasando|pasa) (hoy|en (belgica|europa|el mundo)|ahora)|noticias|novedades|resumen (de hoy|del dia)|'
    r'(hay|corro|corremos|estoy en|estamos en) (algun |mucho )?(peligro|riesgo|amenazas?)( hoy| ahora| aqui| en belgica)?$|que amenazas|amenazas (hay|abiertas|de hoy)|'
    r'(va a haber|habra|puede haber) (una )?guerra|como esta (el dia|la situacion|todo)|estoy (a salvo|segur[oa])|que me recomiendas hoy)\b',
  );
  static final _prepare = RegExp(
    r'\b((estoy|estamos) (bien )?preparad[oa]s?|que me falta|que nos falta|que (deberia |tengo que |debo |hay que )?preparar(me)?|como me preparo|que hago esta semana|lista de preparacion)\b',
  );
  static final _light = RegExp(
    r'\b(cuando (anochece|amanece|se hace de noche|se va la luz del dia)|a que hora (anochece|amanece|se (pone|hace|oculta)|sale el sol)|cuanta luz (queda|me queda)|puesta de sol|salida del sol)\b',
  );
  static final _battery = RegExp(r'\b((cuanta|cuanto).{0,24}bateria|bateria (me )?(queda|dura|aguanta)|cuanto (me )?(dura|aguanta) el movil)\b');

  static HereAsk? of(String question) {
    final q = fold(question).replaceAll(RegExp(r'[¿?¡!.,;:]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (_battery.hasMatch(q)) return const HereAsk(HereTopic.battery);
    if (_light.hasMatch(q)) return const HereAsk(HereTopic.light);
    if (_place.hasMatch(q)) return const HereAsk(HereTopic.place);
    if (_near.hasMatch(q) && !RegExp(r'^(como|por que|cuant[oa]s?|que es)\b').hasMatch(q)) {
      for (final MapEntry(:key, :value) in _kinds.entries) {
        if (value.hasMatch(q)) return HereAsk(HereTopic.near, kind: key);
      }
    }
    if (_prepare.hasMatch(q)) return const HereAsk(HereTopic.prepare);
    if (_day.hasMatch(q)) return const HereAsk(HereTopic.day);
    return null;
  }
}

/// Una línea de la respuesta; se puede tocar si lleva a algún sitio.
class HereLine {
  const HereLine(this.text, {this.detail, this.point, this.situationId, this.alert = false});
  final String text;
  final String? detail;
  final GeoPoint? point;
  final String? situationId;
  final bool alert;
}

class HereAnswer {
  const HereAnswer({required this.topic, required this.title, this.lines = const [], this.note, this.docs = const []});
  final HereTopic topic;
  final String title;
  final List<HereLine> lines;
  final String? note;

  /// Lo que puede leer la IA para contestar justo a lo preguntado.
  final List<SearchDoc> docs;
}

abstract final class Here {
  static const noFix = 'No sé dónde estás. Activa la ubicación y sal a cielo abierto un momento.';

  static String _hm(DateTime t) {
    final l = t.toLocal();
    return '${l.hour}:${l.minute.toString().padLeft(2, '0')}';
  }

  static String _span(Duration d) => d.inMinutes < 60 ? '${d.inMinutes} min' : '${d.inHours} h ${d.inMinutes % 60} min';

  static HereAnswer battery(Blackboard b) {
    final s = b.latest<BatteryStatus>();
    if (s == null) return const HereAnswer(topic: HereTopic.battery, title: 'Aún no sé cómo va la batería.');
    final left = b.latest<BatteryForecast>()?.minutesToEmpty;
    return HereAnswer(
      topic: HereTopic.battery,
      title: s.charging ? '${s.level} % y cargando' : '${s.level} %${left == null ? '' : ': unas ${_span(Duration(minutes: left))} a este ritmo'}',
      note: s.charging ? null : 'Baja el brillo, activa el modo avión si no hay cobertura y guarda el móvil cerca del cuerpo si hace frío.',
    );
  }

  static HereAnswer light(Blackboard b, DateTime now) {
    final p = DaylightPlan.read(b, now);
    if (p == null) return const HereAnswer(topic: HereTopic.light, title: noFix);
    final dark = p.darkAt;
    final dawn = p.today.dawn;
    final next = dawn != null && dawn.isAfter(now) ? dawn : p.tomorrow.dawn;
    return HereAnswer(
      topic: HereTopic.light,
      title: dark != null
          ? 'Se ve sin linterna hasta las ${_hm(dark)}: quedan ${_span(dark.difference(now))}'
          : next == null
          ? 'Hoy el sol no sale o no se pone aquí.'
          : 'Es de noche. Empieza a clarear a las ${_hm(next)}',
      lines: [
        if (p.today.sunset case final s? when s.isAfter(now)) HereLine('El sol se pone a las ${_hm(s)}.'),
        if (p.leaveBy case final l?) HereLine('Para volver con luz a «${p.target!.name}», sal antes de las ${_hm(l)}.', point: p.target!.point),
      ],
    );
  }

  static HereAnswer place(Blackboard b, DateTime now) {
    final f = b.latest<LocationFix>();
    if (f == null) return const HereAnswer(topic: HereTopic.place, title: noFix);
    final old = now.difference(f.at);
    final e = b.latest<EmergencyInfo>()?.contact;
    return HereAnswer(
      topic: HereTopic.place,
      title: '${f.point.lat.toStringAsFixed(5)}, ${f.point.lon.toStringAsFixed(5)}',
      lines: [
        HereLine('Con un error de unos ${f.accuracyM.round()} m${old.inMinutes > 5 ? ', de hace ${_span(old)}' : ''}.', point: f.point),
        if (e != null) HereLine('Estás en ${e.country}.'),
      ],
      note: 'Díctalo así al 112: primero la latitud y luego la longitud.',
    );
  }

  static HereAnswer prepare(Blackboard b, DateTime now, Map<String, DateTime> done) {
    final board = b.latest<SituationBoard>();
    final week = Prep.week(
      now: now,
      done: done,
      profile: b.latest<PersonalState>()?.profile ?? const PersonalProfile(),
      open: [for (final s in board?.situations ?? const <Situation>[]) if (!s.closed) s],
      plan: b.latest<FamilyPlanChanged>()?.plan ?? const FamilyPlan(),
    );
    final left = [for (final p in week) if (!p.done) p];
    final ready = Prep.ready(now: now, done: done).length;
    return HereAnswer(
      topic: HereTopic.prepare,
      title: left.isEmpty ? 'Esta semana lo tienes todo hecho.' : 'Lo que más te sirve ahora',
      lines: [for (final p in left) HereLine(p.task.title, detail: p.task.how)],
      note: ready == 0 ? null : 'Ya tienes $ready ${ready == 1 ? 'cosa lista' : 'cosas listas'}.',
    );
  }

  static HereAnswer day(Blackboard b, DateTime now) {
    final m = todayModel(b, now);
    final g = Glance.of(m, digest: b.latest<DayDigest>(), threats: b.latest<ThreatBoard>());
    final board = b.latest<SituationBoard>();
    final analyses = {for (final a in b.recent<SituationAnalysis>()) a.situationId: a};
    SearchDoc doc(String id, String title, String text) =>
        SearchDoc(id: id, section: SearchSection.mundo, kind: SearchKind.alert, title: title, text: text);
    return HereAnswer(
      topic: HereTopic.day,
      title: g.line,
      lines: [
        for (final h in g.happened.take(3)) HereLine(h.text, detail: h.effect.isEmpty ? null : h.effect, situationId: h.situationId),
        for (final t in g.threats.take(3)) HereLine('Amenaza: ${t.title}', detail: t.why.firstOrNull, situationId: t.situationId, alert: true),
        if (g.advice.firstOrNull case final a?) HereLine('Te recomiendo: ${a.text}', detail: a.why),
      ],
      note: [if (g.happened.isEmpty) g.noNews, if (g.threats.isEmpty) 'Amenazas: ${g.noThreats.toLowerCase()}'].join(' '),
      docs: [
        doc('hoy', 'Cómo está el día', [g.line, for (final a in g.advice.take(3)) 'Recomendación: ${a.text}. ${a.why}'].join('. ')),
        doc(
          'amenazas',
          'Amenazas abiertas',
          g.threats.isEmpty ? g.noThreats : [for (final t in g.threats.take(4)) '${t.title}: ${t.why.take(2).join('. ')}'].join('. '),
        ),
        for (final s in (board?.situations ?? const <Situation>[]).take(2))
          doc('sit:${s.id}', s.title, [s.title, analyses[s.id]?.what, analyses[s.id]?.matters].nonNulls.where((x) => x.isNotEmpty).join('. ')),
      ],
    );
  }
}
