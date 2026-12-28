/// El mensaje para la familia: corto, con plantilla fija y en cuatro idiomas.
/// Lo escribe el código, no la IA, y nunca se envía solo: la persona lo lee,
/// lo cambia si quiere y pulsa.
library;

import 'countries.dart';
import 'events.dart';
import 'family_plan.dart';
import 'situation.dart';

enum MessageLang {
  es('Español', 'es'),
  nl('Nederlands', 'nl'),
  fr('Français', 'fr'),
  en('English', 'en');

  const MessageLang(this.label, this.code);
  final String label;
  final String code;
}

abstract final class FamilyMessage {
  static T _pick<T>(MessageLang l, T es, T nl, T fr, T en) => switch (l) {
    MessageLang.es => es,
    MessageLang.nl => nl,
    MessageLang.fr => fr,
    MessageLang.en => en,
  };

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _hm(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';
  static String _dm(DateTime t) => '${t.day}/${t.month}';

  /// De qué va, para quien no lee español.
  static String topic(SituationDomain d, MessageLang l) => switch (d) {
    SituationDomain.military => _pick(l, 'situación militar', 'militaire situatie', 'situation militaire', 'military situation'),
    SituationDomain.hybrid => _pick(l, 'posible sabotaje', 'mogelijke sabotage', 'sabotage possible', 'possible sabotage'),
    SituationDomain.cyber => _pick(l, 'ciberataque', 'cyberaanval', 'cyberattaque', 'cyberattack'),
    SituationDomain.political => _pick(l, 'crisis política', 'politieke crisis', 'crise politique', 'political crisis'),
    SituationDomain.social => _pick(l, 'huelga o disturbios', 'staking of onrust', 'grève ou troubles', 'strike or unrest'),
    SituationDomain.economic => _pick(
      l,
      'economía o suministro',
      'economie of bevoorrading',
      'économie ou approvisionnement',
      'economy or supplies',
    ),
    SituationDomain.energy => _pick(
      l,
      'luz, gas o redes',
      'stroom, gas of netwerken',
      'électricité, gaz ou réseaux',
      'power, gas or networks',
    ),
    SituationDomain.cbrn => _pick(
      l,
      'riesgo químico, biológico o nuclear',
      'chemisch, biologisch of nucleair risico',
      'risque chimique, biologique ou nucléaire',
      'chemical, biological or nuclear risk',
    ),
    SituationDomain.health => _pick(l, 'riesgo para la salud', 'gezondheidsrisico', 'risque sanitaire', 'health risk'),
    SituationDomain.natural => _pick(l, 'tiempo o catástrofe natural', 'weer of natuurramp', 'météo ou catastrophe naturelle', 'weather or natural disaster'),
    SituationDomain.space => _pick(l, 'tormenta solar', 'zonnestorm', 'tempête solaire', 'solar storm'),
  };

  /// Consejo general de la capa: prudente, y siempre detrás de las autoridades.
  static String advice(SituationDomain d, MessageLang l) => switch (d) {
    SituationDomain.energy => _pick(
      l,
      'Cargad móviles y baterías, y tened a mano linterna, agua y una radio a pilas.',
      'Laad gsm\'s en powerbanks op en hou een zaklamp, water en een radio op batterijen klaar.',
      'Chargez téléphones et batteries, et gardez à portée de main une lampe, de l\'eau et une radio à piles.',
      'Charge phones and power banks, and keep a torch, water and a battery radio at hand.',
    ),
    SituationDomain.cyber => _pick(
      l,
      'No abráis enlaces inesperados y tened algo de efectivo.',
      'Open geen onverwachte links en hou wat cash bij de hand.',
      'N\'ouvrez pas de liens inattendus et gardez un peu d\'argent liquide.',
      'Do not open unexpected links and keep some cash at hand.',
    ),
    SituationDomain.cbrn => _pick(
      l,
      'Seguid solo a las autoridades. Si piden refugiarse: dentro, con puertas y ventanas cerradas.',
      'Volg enkel de overheid. Vraagt ze om te schuilen: ga naar binnen en sluit ramen en deuren.',
      'Suivez uniquement les autorités. Si elles demandent de s\'abriter : à l\'intérieur, portes et fenêtres fermées.',
      'Follow only the authorities. If they ask you to shelter: go inside and close doors and windows.',
    ),
    SituationDomain.natural => _pick(
      l,
      'Mirad los avisos del tiempo y no salgáis si no hace falta.',
      'Volg de weerwaarschuwingen en ga niet onnodig de weg op.',
      'Suivez les alertes météo et évitez les déplacements inutiles.',
      'Check the weather warnings and avoid unnecessary travel.',
    ),
    SituationDomain.health => _pick(
      l,
      'Seguid lo que digan los servicios de salud.',
      'Volg het advies van de gezondheidsdiensten.',
      'Suivez les conseils des services de santé.',
      'Follow the advice of the health services.',
    ),
    SituationDomain.space => _pick(
      l,
      'Puede fallar el GPS o la red unas horas.',
      'Gps of netwerk kan enkele uren haperen.',
      'Le GPS ou le réseau peut être perturbé quelques heures.',
      'GPS or networks may be unreliable for a few hours.',
    ),
    SituationDomain.military ||
    SituationDomain.hybrid ||
    SituationDomain.political ||
    SituationDomain.social ||
    SituationDomain.economic => _pick(
      l,
      'Mantened la calma, evitad la zona y seguid a las autoridades.',
      'Blijf kalm, vermijd de plek en volg de overheid.',
      'Restez calmes, évitez la zone et suivez les autorités.',
      'Stay calm, avoid the area and follow the authorities.',
    ),
  };

  static const _nl = {'BE': 'België', 'NL': 'Nederland', 'FR': 'Frankrijk', 'DE': 'Duitsland', 'LU': 'Luxemburg', 'GB': 'Verenigd Koninkrijk', 'ES': 'Spanje'};
  static const _fr = {'BE': 'Belgique', 'NL': 'Pays-Bas', 'FR': 'France', 'DE': 'Allemagne', 'LU': 'Luxembourg', 'GB': 'Royaume-Uni', 'ES': 'Espagne'};

  static String? _place(Situation s, MessageLang l) {
    if (s.places.isEmpty) return null;
    final code = s.places.contains('BE') ? 'BE' : s.places.first;
    return switch (l) {
      MessageLang.es => Countries.byCode(code)?.name,
      MessageLang.en => Countries.byCode(code)?.english,
      MessageLang.nl => _nl[code],
      MessageLang.fr => _fr[code],
    };
  }

  static String _meet(MeetRule r, MessageLang l) => switch (r) {
    MeetRule.onTheHour => _pick(
      l,
      'id en cuanto podáis; si no hay nadie, volved a cada hora en punto',
      'ga zodra het kan; is er niemand, kom dan elk uur terug',
      'allez-y dès que possible ; s\'il n\'y a personne, revenez à chaque heure pile',
      'go as soon as you can; if nobody is there, come back every hour on the hour',
    ),
    MeetRule.noon => _pick(l, 'cada día a las 12:00 y a las 18:00', 'elke dag om 12:00 en 18:00', 'chaque jour à 12h00 et 18h00', 'every day at 12:00 and 18:00'),
    MeetRule.afterSos => _pick(
      l,
      'solo si alguien pide ayuda o no contesta',
      'enkel als iemand hulp vraagt of niet antwoordt',
      'seulement si quelqu\'un demande de l\'aide ou ne répond pas',
      'only if someone asks for help or does not answer',
    ),
  };

  static List<String> _plan(FamilyPlan p, MessageLang l) {
    final meeting = p.meeting.trim(), backup = p.backup.trim(), outside = p.outsideContact.trim();
    return [
      if (meeting.isNotEmpty)
        '${_pick(l, 'Si no podemos hablar, nos vemos en', 'Als we elkaar niet kunnen bereiken, zien we elkaar hier', 'Si on ne peut pas se parler, on se retrouve ici', 'If we cannot talk, we meet here')}: '
            '$meeting (${_meet(p.when, l)}).',
      if (backup.isNotEmpty)
        '${_pick(l, 'Si ahí no se puede', 'Als dat niet kan', 'Si ce n\'est pas possible', 'If that is not possible')}: $backup.',
      if (outside.isNotEmpty)
        '${_pick(l, 'Avisad a', 'Verwittig', 'Prévenez', 'Tell')}: $outside.',
    ];
  }

  /// La mejor prueba para citar: oficial, medida o la más nueva.
  static SituationEvidence? _best(Situation s) {
    final ev = [for (final e in s.evidence) if (!e.against) e];
    for (final k in [EvidenceKind.official, EvidenceKind.measurement, EvidenceKind.costly]) {
      for (final e in ev) {
        if (e.kind == k) return e;
      }
    }
    return ev.firstOrNull;
  }

  static String _confirmed(Situation s, MessageLang l) {
    final n = s.origins.length;
    final official = [for (final e in s.evidence) if (!e.against && e.kind == EvidenceKind.official) e].firstOrNull;
    if (official != null) {
      return '${_pick(l, 'Confirmado por una fuente oficial', 'Bevestigd door een officiële bron', 'Confirmé par une source officielle', 'Confirmed by an official source')}: ${official.origin}.';
    }
    if (Situation.corroborated(s.evidence)) {
      return _pick(
        l,
        'Lo confirman $n orígenes independientes, ninguno oficial.',
        'Bevestigd door $n onafhankelijke bronnen, geen officiële.',
        'Confirmé par $n sources indépendantes, aucune officielle.',
        'Confirmed by $n independent sources, none of them official.',
      );
    }
    return _pick(l, 'Sin confirmar todavía.', 'Nog niet bevestigd.', 'Pas encore confirmé.', 'Not confirmed yet.');
  }

  static String _dontForward(MessageLang l) => _pick(
    l,
    'No lo reenvíes sin comprobarlo.',
    'Stuur dit niet door zonder het na te kijken.',
    'Ne transférez pas ce message sans vérifier.',
    'Do not forward this without checking it.',
  );

  /// Sobre una situación. [title] es el título ya en español.
  static String situation(
    Situation s, {
    required MessageLang lang,
    required DateTime now,
    FamilyPlan plan = const FamilyPlan(),
    String? title,
  }) {
    final l = lang;
    final t = title ?? s.title;
    final place = _place(s, l);
    final official = s.kinds.contains(EvidenceKind.official);
    final what = l == MessageLang.es
        ? 'Qué pasa: $t.'
        : '${_pick(l, '', 'Wat er gebeurt', 'Ce qui se passe', 'What is happening')}: '
              '${topic(s.domain, l)}${place == null ? '' : ' ($place)'}. '
              '${_pick(l, '', 'Titel in het Spaans', 'Titre en espagnol', 'Title in Spanish')}: «$t».';
    final own = l == MessageLang.es && s.actions.isNotEmpty ? s.actions.take(2).map(_dot).join(' ') : advice(s.domain, l);
    final todo = switch (s.tier) {
      ActionTier.watch => _pick(
        l,
        'Qué hacer: nada. Es solo para que lo sepáis.',
        'Wat te doen: niets. Dit is enkel ter info.',
        'Que faire : rien. C\'est juste pour information.',
        'What to do: nothing. This is just so you know.',
      ),
      ActionTier.prepare =>
        '${_pick(l, 'Qué hacer, sin prisa', 'Wat te doen, zonder haast', 'Que faire, sans urgence', 'What to do, no rush')}: $own',
      ActionTier.act || ActionTier.official =>
        '${_pick(l, 'Qué hacer ahora', 'Wat nu te doen', 'Que faire maintenant', 'What to do now')}: $own '
            '${_pick(l, 'Si hay peligro para la vida, llamad al 112.', 'Bel 112 bij levensgevaar.', 'En cas de danger de mort, appelez le 112.', 'If life is in danger, call 112.')}',
    };
    final best = _best(s);
    final source = best == null
        ? null
        : '${_pick(l, 'Fuente', 'Bron', 'Source', 'Source')}: ${best.outlet.isEmpty ? best.origin : best.outlet}${best.url == null ? '' : ' ${best.url}'}';
    final at = s.updatedAt.toLocal();
    return [
      what,
      todo,
      ..._plan(plan, l),
      _confirmed(s, l),
      ?source,
      '${_pick(l, 'Visto a las', 'Gezien om', 'Vu à', 'Seen at')} ${_hm(at)}, ${_dm(at)}. ${_dontForward(l)}'
          '${official ? '' : ' ${_pick(l, 'No es un aviso oficial.', 'Dit is geen officiële waarschuwing.', 'Ce n\'est pas une alerte officielle.', 'This is not an official warning.')}'}',
    ].join('\n');
  }

  /// Cuando no hay nada que pedir. Con capas a ciegas, lo dice.
  static String calm({
    required MessageLang lang,
    required DateTime now,
    bool partial = false,
    FamilyPlan plan = const FamilyPlan(),
  }) {
    final l = lang;
    final at = now.toLocal();
    return [
      partial
          ? _pick(
              l,
              'Por lo que vemos, hoy no hay que hacer nada. Ojo: no lo vemos todo.',
              'Voor zover we zien, hoeven we vandaag niets te doen. Let op: we zien niet alles.',
              'D\'après ce que nous voyons, rien à faire aujourd\'hui. Attention : nous ne voyons pas tout.',
              'As far as we can see, there is nothing to do today. Note: we do not see everything.',
            )
          : _pick(
              l,
              'Hoy no hay que hacer nada.',
              'Vandaag hoeven we niets te doen.',
              'Rien à faire aujourd\'hui.',
              'There is nothing to do today.',
            ),
      ..._plan(plan, l),
      '${_pick(l, 'Mirado a las', 'Bekeken om', 'Vérifié à', 'Checked at')} ${_hm(at)}, ${_dm(at)}. '
          '${_pick(l, 'No es un aviso oficial.', 'Dit is geen officieel bericht.', 'Ce n\'est pas un message officiel.', 'This is not an official message.')}',
    ].join('\n');
  }

  /// «Estoy bien». La posición, solo si la persona la enciende.
  static String imFine({
    required MessageLang lang,
    required DateTime now,
    LocationFix? where,
    FamilyPlan plan = const FamilyPlan(),
  }) {
    final l = lang;
    final at = now.toLocal();
    final fix = where?.at.toLocal();
    final lat = where?.point.lat.toStringAsFixed(4), lon = where?.point.lon.toStringAsFixed(4);
    return [
      '${_pick(l, 'Estoy bien', 'Alles goed met mij', 'Je vais bien', 'I am fine')}. ${_hm(at)}, ${_dm(at)}.',
      if (where != null)
        '${_pick(l, 'Estaba aquí a las', 'Ik was hier om', 'J\'étais ici à', 'I was here at')} ${_hm(fix!)} (±${where.accuracyM.round()} m): '
            '$lat, $lon https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=16/$lat/$lon',
      ..._plan(plan, l),
    ].join('\n');
  }

  static String _dot(String s) => RegExp(r'[.!?]$').hasMatch(s.trim()) ? s.trim() : '${s.trim()}.';
}
