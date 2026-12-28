import 'dart:math';

import '../../core/events.dart';
import '../../core/news.dart';
import '../../core/origins.dart';
import '../../core/rule_quality.dart';
import '../../core/situation.dart';
import '../../core/watch.dart' show AlertFeedback;
import 'fact.dart';

/// Las decisiones del mostrador, sin bus ni disco: qué llega, qué suena, qué
/// espera turno y cómo acabó cada cosa que sonó.
///
/// 1. Lo inmediato ([Alert.bypass]) suena siempre y ya, sin cupo.
/// 2. El mismo hecho por varios caminos es una sola entrega; lo que llega
///    después actualiza en silencio, salvo que suba de nivel.
/// 3. Suena solo lo oficial o lo que sostienen dos orígenes independientes.
///    Las palabras solas no suenan nunca, y GDELT es un origen, no muchos.
///    Una deducción nuestra (lo que *podría* pasar) no suena mientras no haya
///    demostrado que acierta: ver [RuleQuality].
/// 4. Lo urgente no tiene cupo. Lo importante, [perDay] al día; lo demás llega
///    sin sonido y espera en una cola que se guarda.
/// 5. Lo que se avisó y se acaba o se desmiente, también se dice.
class DeskLogic {
  DeskLogic({required this._now, DateTime Function(DateTime t)? local, this.perDay = 3}) : _local = local ?? _toLocal;

  final DateTime Function() _now;
  final DateTime Function(DateTime) _local;
  static DateTime _toLocal(DateTime t) => t.toLocal();

  /// Avisos importantes (no urgentes) que suenan al día. Lo elige la persona.
  int perDay;

  /// Capas que sigue la persona (vacío: todas). Lo de las demás llega sin
  /// sonido, salvo que sea urgente u oficial: eso no se puede silenciar aquí.
  Set<String> layers = {};

  static const source = 'desk';

  /// Dos avisos parecidos a menos de esto son el mismo hecho.
  static const sameFact = Duration(hours: 24);

  /// Lo que espera turno caduca: a los dos días ya no es noticia.
  static const queueLife = Duration(hours: 48);

  /// La cola sale por la mañana, no a las doce de la noche.
  static const releaseHour = 8;

  /// Si algo baja y vuelve a subir al mismo nivel antes de esto, no suena otra vez.
  static const calmAfter = Duration(hours: 6);

  /// Plazo para dar por bueno un aviso, y para rendirse si no se puede saber.
  static const confirmAfter = Duration(hours: 48);
  static const giveUpAfter = Duration(days: 7);

  static const _keepFacts = Duration(days: 30);
  static const _keepLedger = Duration(days: 365);

  final facts = <DeskFact>[];
  final ledger = <LedgerEntry>[];

  /// Decidido y guardado, pero aún sin confirmar que se enseñó.
  final _outbox = <({AlertDelivery d, int tries})>[];
  String _day = '';
  int _soundedToday = 0;

  /// Capas a ciegas de las que ya se avisó.
  final _blindTold = <String>{};
  DateTime? _onlineSince;

  // ───────────────────────────────────────────────────────────── Avisos ──

  List<AlertDelivery> onAlert(Alert a) {
    final now = _now();
    if (a.bypass) return [_immediate(a, now)];
    if (a.retracts) return _correct(a, now);
    final t = FactTrace.ofAlert(a);
    final known = _match(t, now);
    if (known != null) return _absorb(known, a, t, now);
    final f = DeskFact(id: _freeId(a.ruleId, now), title: a.title, body: a.body, firstAt: now, lastAt: now);
    _take(f, a, t);
    facts.add(f);
    f.tier = _tierOf(f);
    return [_decide(f, DeliveryKind.fresh, now)];
  }

  AlertDelivery _immediate(Alert a, DateTime now) => _send(
    AlertDelivery(
      source: source,
      at: now,
      id: 'ya:${a.ruleId}',
      // Suena siempre, pero el tono de alarma es solo para lo crítico: «piensa en
      // volver» o un SOS cancelado se oyen con el sonido normal.
      tier: switch (a.level) {
        AlertLevel.critical => ActionTier.act,
        AlertLevel.warning => ActionTier.prepare,
        AlertLevel.info => ActionTier.watch,
      },
      title: a.title,
      body: a.body,
      sound: true,
      immediate: true,
      why: a.why,
    ),
  );

  void _take(DeskFact f, Alert a, FactTrace t) {
    f
      ..rules.add(a.ruleId)
      ..families.add(t.family)
      ..refs.addAll(t.refs)
      ..countries.addAll(t.countries)
      ..words.addAll(t.words)
      ..topic ??= t.topic
      ..level = max(f.level, a.level.index)
      ..official = f.official || a.official
      ..authority = f.authority || a.authority
      ..wordsOnly = f.wordsOnly && a.wordsOnly
      ..origins = max(f.origins, a.origins)
      ..originKeys.addAll(a.originKeys)
      ..reach = a.reach == null ? f.reach : max(f.reach ?? 0, a.reach!)
      ..why = {...f.why, ...a.why}.take(12).toList();
  }

  List<AlertDelivery> _absorb(DeskFact f, Alert a, FactTrace t, DateTime now) {
    final before = _Standing(f.tier, _canSound(f), _urgent(f));
    final isNew = !f.rules.contains(a.ruleId);
    final stronger = a.level.index > f.level;
    _take(f, a, t);
    f
      ..lastAt = now
      ..tier = _tierOf(f);
    final up = _rises(f, before, now);
    final text = '${f.title}|${f.body}';
    // Manda el texto más concreto: el del aviso más grave, o el nuevo si es el
    // mismo de antes que se actualiza.
    if (stronger || !isNew) {
      if (isNew) _note(f, f.title);
      f
        ..title = a.title
        ..body = a.body;
    } else {
      _note(f, a.title);
    }
    if (up) return [_decide(f, f.soundedAt == null ? DeliveryKind.fresh : DeliveryKind.update, now)];
    if (!isNew && text == '${f.title}|${f.body}') return const [];
    return [_emit(f, DeliveryKind.update, now)];
  }

  static void _note(DeskFact f, String title) {
    if (title != f.title && !f.merged.contains(title) && f.merged.length < 12) f.merged.add(title);
  }

  /// ¿Ha subido de verdad? (y no es que vaya y venga).
  bool _rises(DeskFact f, _Standing before, DateTime now) {
    final s = f.soundedAt;
    if (s != null && now.difference(s) < calmAfter) return f.tier.index > f.soundedTier!.index;
    if (s != null) return f.tier.index > before.tier.index;
    return f.tier.index > before.tier.index || (_canSound(f) && !before.can) || (_urgent(f) && !before.urgent);
  }

  // ─────────────────────────────────────────────────────────── La regla ──

  int _originsOf(DeskFact f) => max(f.origins, Origins.independent(f.originKeys).length);

  /// Oficial, o dos orígenes independientes (tres si esa fuente viene fallando).
  bool _backed(DeskFact f) {
    if (f.authority) return true;
    if (f.wordsOnly) return false;
    final strict = f.families.any(_strict.contains);
    if (f.official) return !strict || _originsOf(f) >= 2;
    return _originsOf(f) >= (strict ? 3 : 2);
  }

  bool _canSound(DeskFact f) {
    if (!f.authority && _isLowered(f)) return false;
    return f.situationTier.index >= ActionTier.act.index || (f.level >= AlertLevel.warning.index && _backed(f) && _proven(f));
  }

  /// ¿Hay algo más que deducciones nuestras sin demostrar? Lo oficial vale, y
  /// también que lo cuente otra regla que habla de hechos.
  bool _proven(DeskFact f) => f.authority || f.official || f.rules.isEmpty || f.rules.any((r) => RuleQuality.of(r).maySound);

  /// Todas las partes que lo traen han bajado por tus votos.
  static bool _isLowered(DeskFact f) => f.families.isNotEmpty && f.families.every(RuleQuality.loweredFamilies.contains);

  /// Tus votos por familia y aviso (el último de cada aviso).
  final _votes = <({String family, String key, bool noise, DateTime at})>[];

  void _vote(String family, String key, bool noise, DateTime now) {
    _votes
      ..removeWhere((v) => v.family == family && v.key == key)
      ..add((family: family, key: key, noise: noise, at: now));
    _countVotes(now);
  }

  void _countVotes(DateTime now) {
    _votes.removeWhere((v) => now.difference(v.at) > RuleVotes.keep);
    RuleQuality.loweredFamilies = {
      for (final family in {for (final v in _votes) v.family})
        if (RuleVotes(
          noise: _votes.where((v) => v.family == family && v.noise).length,
          total: _votes.where((v) => v.family == family).length,
        ).lowers)
          family,
    };
  }

  /// Sin cupo ni espera.
  bool _urgent(DeskFact f) => f.tier.index >= ActionTier.act.index || f.level >= AlertLevel.critical.index;

  /// El nivel honesto: sin confirmar no pasa de «Preparar», y lo confirmado que
  /// pasa lejos tampoco, porque no hay nada que hacer ya.
  ActionTier _tierOf(DeskFact f) {
    final critical = f.level >= AlertLevel.critical.index;
    final fromAlerts = f.level < AlertLevel.warning.index || (f.wordsOnly && !f.authority)
        ? ActionTier.watch
        : !_backed(f) || !_proven(f) || (!f.authority && _isLowered(f))
        ? (critical ? ActionTier.prepare : ActionTier.watch)
        : !critical
        ? ActionTier.prepare
        : f.authority
        ? ActionTier.official
        : f.reach == 0
        ? ActionTier.prepare
        : ActionTier.act;
    return fromAlerts.index > f.situationTier.index ? fromAlerts : f.situationTier;
  }

  String? _whySilent(DeskFact f) {
    if (f.level < AlertLevel.warning.index) return null;
    if (f.wordsOnly) return 'Sin sonido: solo hay declaraciones o redes, ningún hecho.';
    if (!f.authority && _isLowered(f)) {
      return 'Sin sonido: has marcado avisos como este como ruido ${RuleVotes.minVotes} veces o más.';
    }
    if (!_proven(f)) return 'Sin sonido: es una deducción de Centinela. ${RuleQuality.of(f.rules.first).summary}';
    if (f.families.any(_strict.contains)) {
      return 'Sin sonido: de aquí han salido avisos equivocados y ahora se pide un origen más.';
    }
    return 'Sin sonido: lo sostiene un solo origen; falta que otro independiente lo confirme.';
  }

  /// Un hecho nuevo o que ha subido: suena, espera turno o llega en silencio.
  AlertDelivery _decide(DeskFact f, DeliveryKind kind, DateTime now) {
    if (!_canSound(f)) return _emit(f, kind, now, extra: _whySilent(f));
    if (_urgent(f)) return _emit(f, kind, now, sound: true);
    if (!_follows(f)) return _emit(f, kind, now, extra: 'Sin sonido: has pedido no seguir esta capa.');
    if (_free(now) > 0) {
      _soundedToday++;
      return _emit(f, kind, now, sound: true);
    }
    f.queuedAt ??= now;
    return _emit(
      f,
      kind,
      now,
      extra: 'Sin sonido: hoy ya han sonado $perDay avisos importantes. Queda en cola y saldrá mañana si sigue vigente.',
    );
  }

  bool _follows(DeskFact f) => layers.isEmpty || f.topic == null || layers.contains(f.topic);

  int _free(DateTime now) {
    final l = _local(now);
    final day = '${l.year}-${l.month}-${l.day}';
    if (day != _day) {
      _day = day;
      _soundedToday = 0;
    }
    return max(0, perDay - _soundedToday);
  }

  AlertDelivery _emit(
    DeskFact f,
    DeliveryKind kind,
    DateTime now, {
    bool sound = false,
    bool queued = false,
    String? extra,
    String? title,
    String? body,
    ActionTier? tier,
  }) {
    f.deliveredAt = now;
    if (sound && (kind == DeliveryKind.fresh || kind == DeliveryKind.update)) _rang(f, now);
    return _send(
      AlertDelivery(
        source: source,
        at: now,
        id: f.id,
        tier: tier ?? f.tier,
        title: title ?? f.title,
        body: body ?? f.body,
        sound: sound,
        why: [...f.why, ?extra],
        situationId: f.situationId,
        kind: kind,
        merged: [...f.merged],
        queued: queued,
      ),
    );
  }

  void _rang(DeskFact f, DateTime now) {
    f
      ..soundedAt = now
      ..soundedTier = f.tier
      ..queuedAt = null;
    // Una subida del mismo hecho no es otro aviso a efectos de la nota.
    if (ledger.any((e) => e.factId == f.id && e.outcome == SoundedOutcome.open)) return;
    ledger.add(
      LedgerEntry(
        factId: f.id,
        title: f.title,
        at: now,
        tier: f.tier,
        families: {...f.families},
        official: f.official || f.authority,
      ),
    );
  }

  AlertDelivery _send(AlertDelivery d) {
    _outbox
      // Una actualización callada no borra una que sonaba y aún no se enseñó.
      ..removeWhere((o) => o.d.id == d.id && (d.sound || !o.d.sound))
      ..add((d: d, tries: 0));
    return d;
  }

  // ──────────────────────────────────────────────────── Unir lo repetido ──

  DeskFact? _match(FactTrace t, DateTime now) {
    final open = [for (final f in facts.reversed) if (!f.closed) f];
    if (t.situationId != null) {
      final same = facts.where((f) => f.situationId == t.situationId).lastOrNull;
      if (same != null) return same;
    }
    for (final f in open) {
      if (now.difference(f.lastAt) > sameFact) continue;
      if (t.situationId != null && f.situationId != null) continue; // dos situaciones son dos
      if ((t.rule != null && f.rules.contains(t.rule)) || f.refs.intersection(t.refs).isNotEmpty) return f;
    }
    for (final f in open) {
      if (now.difference(f.firstAt) > sameFact) continue;
      if (t.situationId != null && f.situationId != null) continue;
      if (FactTrace.alike(t, f)) return f;
    }
    return null;
  }

  String _freeId(String base, DateTime now) =>
      facts.any((f) => f.id == base) || ledger.any((e) => e.factId == base) ? '$base#${now.millisecondsSinceEpoch}' : base;

  // ───────────────────────────────────────────────────────── Situaciones ──

  List<AlertDelivery> onSituations(SituationBoard b) {
    final now = _now();
    return [
      for (final s in b.situations) ..._onSituation(s, now),
      // Bajó a señal débil: para quien fue avisado, eso es que se acabó.
      for (final s in b.weak) ..._onSituation(s, now, tier: ActionTier.watch),
      for (final s in b.closed) ..._onSituation(s, now, tier: ActionTier.watch, over: true),
    ];
  }

  /// El nivel de una situación con la regla aplicada: sin dos orígenes de tipo
  /// distinto (o uno oficial) no hay «Actuar», diga lo que diga quien la hizo.
  ActionTier _tierOfSituation(Situation s) {
    if (s.kinds.isEmpty || s.kinds.every((k) => k.cheap)) return ActionTier.watch;
    final act = s.tier.index >= ActionTier.act.index;
    if (!act) return s.tier;
    if (!Situation.corroborated(s.evidence)) return ActionTier.prepare;
    final official = s.kinds.contains(EvidenceKind.official);
    final hard = {for (final e in s.evidence) if (!e.against && !e.kind.cheap) e.origin};
    if (_strict.contains('situation:${s.domain.name}') && hard.length < (official ? 2 : 3)) return ActionTier.prepare;
    return s.tier == ActionTier.official && !official ? ActionTier.act : s.tier;
  }

  /// Desmentida: lo niega una fuente oficial, o tantos orígenes como la sostienen.
  static bool denied(Situation s) {
    final no = [for (final e in s.evidence) if (e.against && !e.kind.cheap) e];
    return no.any((e) => e.kind == EvidenceKind.official) ||
        (no.isNotEmpty && {for (final e in no) e.origin}.length >= s.origins.length);
  }

  List<AlertDelivery> _onSituation(Situation s, DateTime now, {ActionTier? tier, bool over = false}) {
    final want = tier ?? (s.closed ? ActionTier.watch : _tierOfSituation(s));
    final t = FactTrace.ofSituation(s);
    var f = facts.where((x) => x.situationId == s.id).lastOrNull;
    _support(s, f, now);
    final joined = f == null;
    if (f == null) {
      // Lo que se queda en «Vigilar» se ve en Hoy: no se notifica.
      if (want.index < ActionTier.prepare.index) return const [];
      f = _match(t, now);
      if (f == null) {
        f = DeskFact(id: _freeId('situacion:${s.id}', now), title: s.title, body: _bodyOf(s), firstAt: now, lastAt: now);
        facts.add(f);
        _takeSituation(f, s, t, want);
        f.tier = _tierOf(f);
        return [_decide(f, DeliveryKind.fresh, now)];
      }
    }
    if (f.closed && want.index < ActionTier.prepare.index) return const [];

    final before = _Standing(f.tier, _canSound(f), _urgent(f));
    final oldVersion = f.version;
    final oldTier = f.situationTier;
    _takeSituation(f, s, t, want);
    f.lastAt = now;
    if (joined) {
      _note(f, s.title);
    } else if (want.index >= ActionTier.prepare.index) {
      f
        ..title = s.title
        ..body = _bodyOf(s);
    }
    // Se compara con lo que decía la propia situación, no con lo que dijeran
    // los avisos sueltos del mismo hecho.
    if (!joined && want.index < oldTier.index) return [_drop(f, s, want, over || s.closed, now)];
    f
      ..closed = false
      ..tier = _tierOf(f);
    if (_rises(f, before, now)) return [_decide(f, f.soundedAt == null ? DeliveryKind.fresh : DeliveryKind.update, now)];
    final quiet = f.deliveredAt == null || now.difference(f.deliveredAt!) >= const Duration(hours: 1);
    if (joined || (s.version > oldVersion && quiet)) return [_emit(f, DeliveryKind.update, now)];
    return const [];
  }

  void _takeSituation(DeskFact f, Situation s, FactTrace t, ActionTier tier) {
    f
      ..situationId = s.id
      ..version = s.version
      ..situationTier = tier
      ..families.add(t.family)
      ..refs.addAll(t.refs)
      ..countries.addAll(t.countries)
      ..words.addAll(t.words)
      ..topic ??= t.topic
      ..reach = max(f.reach ?? 0, s.reach)
      ..why = {
        for (final e in s.evidence.where((e) => !e.against).take(5))
          '${e.kind.label} · ${e.outlet.isEmpty ? e.origin : e.outlet}: ${e.title}',
        ...f.why,
      }.take(12).toList();
  }

  static String _bodyOf(Situation s) => [
    if (s.summary.isNotEmpty) s.summary,
    s.actions.isEmpty ? 'Nada que hacer por ahora.' : 'Qué hacer: ${s.actions.first}',
  ].join(' ');

  AlertDelivery _drop(DeskFact f, Situation s, ActionTier to, bool over, DateTime now) {
    final was = f.tier;
    final e = _entryOf(f);
    f
      ..tier = to
      ..level = -1 // manda la situación: lo que dijeron los avisos sueltos ya pasó
      ..queuedAt = null
      ..closed = to == ActionTier.watch;
    if (denied(s)) {
      return _correction(f, now, title: 'Rectificación: ${f.title}', body: 'Se ha desmentido. ${s.summary}'.trim());
    }
    if (f.closed) e?.ended = true;
    return _emit(
      f,
      DeliveryKind.allClear,
      now,
      title: f.closed ? 'Se acabó: ${f.title}' : 'Baja a «${to.label}»: ${f.title}',
      body: over
          ? 'La situación se da por cerrada. Ya no tienes que hacer nada.'
          : f.closed
          ? 'Ya no hay señales que mantengan el aviso. Seguimos mirando.'
          : 'Estaba en «${was.label}». ${to.meaning}',
    );
  }

  // ─────────────────────────────────────────────────── Rectificaciones ──

  List<AlertDelivery> _correct(Alert a, DateTime now) {
    final t = FactTrace.ofAlert(a);
    final f =
        facts.where((x) => x.refs.intersection(t.refs).isNotEmpty).lastOrNull ??
        facts.where((x) {
          final shared = x.words.intersection(t.words).length;
          return now.difference(x.lastAt) <= giveUpAfter && shared >= 3 && shared * 2 >= min(x.words.length, t.words.length);
        }).lastOrNull;
    if (f == null) {
      // No se avisó de ello: queda dicho, sin molestar.
      return [
        _send(
          AlertDelivery(
            source: source,
            at: now,
            id: a.ruleId,
            tier: ActionTier.watch,
            title: a.title,
            body: a.body,
            sound: false,
            why: a.why,
            kind: DeliveryKind.correction,
          ),
        ),
      ];
    }
    f.why = {...a.why, ...f.why}.take(12).toList();
    return [_correction(f, now, title: a.title, body: a.body)];
  }

  AlertDelivery _correction(DeskFact f, DateTime now, {required String title, required String body}) {
    final rang = f.soundedAt != null;
    f
      ..closed = true
      ..level = -1
      ..situationTier = ActionTier.watch
      ..tier = ActionTier.watch
      ..queuedAt = null;
    for (final e in ledger.where((e) => e.factId == f.id)) {
      _settle(e, SoundedOutcome.wrong, 'Se desmintió.');
    }
    // Quien oyó el aviso tiene que oír el desmentido.
    return _emit(f, DeliveryKind.correction, now, sound: rang, title: title, body: body);
  }

  // ──────────────────────────────────────────────────────────── Cobertura ──

  /// Una capa clave que lleva demasiado sin verse, habiendo internet: se dice
  /// una vez, sin sonido, y se dice también cuando vuelve.
  static const blindPatience = Duration(hours: 6);

  List<AlertDelivery> onCoverage(CoverageBoard b) {
    final now = _now();
    _onlineSince = b.online ? (_onlineSince ?? now) : null;
    final steady = _onlineSince != null && now.difference(_onlineSince!) >= const Duration(hours: 1);
    final out = <AlertDelivery>[];
    for (final d in CoverageBoard.keyLayers) {
      final l = b.of(d);
      if (l == null) continue;
      final name = d.label.toLowerCase();
      final since = l.blindSince;
      if (since == null) {
        if (!_blindTold.remove(d.name)) continue;
        out.add(_coverage(d, now, DeliveryKind.allClear, 'Volvemos a ver: $name', 'Las fuentes de esta capa responden de nuevo.'));
      } else if (steady &&
          b.causes[d] == BlindCause.broken &&
          now.difference(since) > blindPatience &&
          _blindTold.add(d.name)) {
        out.add(
          _coverage(
            d,
            now,
            DeliveryKind.fresh,
            'Vigilando a ciegas: $name',
            'Hay internet, pero solo responden ${l.alive} de ${l.expected} fuentes desde ${CoverageBoard.clock(since, now)}. '
                'Que no llegue nada de esta capa no significa calma: mira los avisos oficiales por tu cuenta.',
          ),
        );
      }
    }
    return out;
  }

  AlertDelivery _coverage(SituationDomain d, DateTime now, DeliveryKind kind, String title, String body) => _send(
    AlertDelivery(
      source: source,
      at: now,
      id: 'cobertura:${d.name}',
      tier: ActionTier.watch,
      title: title,
      body: body,
      sound: false,
      kind: kind,
    ),
  );

  // ─────────────────────────────────────────────────────── La cola y la nota ──

  /// Lo que espera turno, del más antiguo al más nuevo.
  List<DeskFact> get queue =>
      [for (final f in facts) if (f.queuedAt != null) f]..sort((a, b) => a.queuedAt!.compareTo(b.queuedAt!));

  /// Cada pocos minutos: saca la cola si hay hueco y pone nota a lo que sonó.
  List<AlertDelivery> tick() {
    final now = _now();
    _resolve(now);
    _prune(now);
    for (final f in queue) {
      if (now.difference(f.queuedAt!) > queueLife || f.closed || !_canSound(f) || !_follows(f)) f.queuedAt = null;
    }
    final q = queue;
    if (q.isEmpty || _free(now) <= 0) return const [];
    // Con hueco desde la medianoche, pero no se despierta a nadie por esto. Lo
    // de hoy mismo no espera a mañana si queda sitio.
    if (_local(now).hour < releaseHour) return const [];
    _soundedToday++;
    if (q.length == 1) return [_emit(q.single, DeliveryKind.fresh, now, sound: true, queued: true)];
    final l = _local(now);
    for (final f in q) {
      f.deliveredAt = now;
      _rang(f, now);
    }
    return [
      _send(
        AlertDelivery(
          source: source,
          at: now,
          id: 'cola:${l.year}-${l.month}-${l.day}',
          tier: ActionTier.prepare,
          title: '${q.length} avisos que esperaban turno',
          body: q.map((f) => f.title).join(' · '),
          sound: true,
          queued: true,
          why: [for (final f in q) '${f.title}: ${f.why.firstOrNull ?? f.body}'],
          merged: [for (final f in q) f.id],
        ),
      ),
    ];
  }

  LedgerEntry? _entryOf(DeskFact f) => ledger.where((e) => e.factId == f.id && e.outcome == SoundedOutcome.open).lastOrNull;

  void _support(Situation s, DeskFact? f, DateTime now) {
    if (f == null || denied(s) || !Situation.corroborated(s.evidence)) return;
    _entryOf(f)?.supportAt = now;
  }

  /// Las noticias de ahora: ¿siguen contando dos orígenes distintos lo que sonó?
  void onNews(NewsBoard b) {
    final now = _now();
    for (final e in ledger) {
      if (e.outcome != SoundedOutcome.open) continue;
      final f = facts.where((x) => x.id == e.factId).firstOrNull;
      if (f == null) continue;
      for (final s in b.stories) {
        if (!s.refs.any((r) => f.refs.contains(r.id) || (r.url != null && f.refs.contains(r.url)))) continue;
        // El hilo sigue con titulares nuevos: se podrán reconocer mañana.
        if (f.refs.length < 80) f.refs.addAll(s.refs.take(20).map((r) => r.id));
        final later = s.refs.where((r) => r.at.isAfter(e.at));
        if (Origins.ofNews(later).length >= 2) e.supportAt = now;
      }
    }
  }

  /// Tu valoración manda: útil o tarde es que pasó; ruido es un fallo.
  void onFeedback(String rated, AlertFeedback v) {
    // La ficha de una situación la llama `situation:<id>`.
    final key = rated.startsWith('situation:') ? rated.substring(10) : rated;
    final now = _now();
    final about = [
      for (final f in facts)
        if (f.id == key || f.situationId == key || f.rules.contains(key) || f.rules.contains('watch:$key')) f,
    ];
    for (final f in about) {
      for (final family in f.families) {
        _vote(family, f.id, v == AlertFeedback.noise, now);
      }
    }
    for (final f in facts) {
      if (f.id != key && f.situationId != key && !f.rules.contains(key) && !f.rules.contains('watch:$key')) continue;
      f.queuedAt = null; // ya lo ha visto
      for (final e in ledger.where((e) => e.factId == f.id && e.outcome != SoundedOutcome.wrong)) {
        v == AlertFeedback.noise
            ? _settle(e, SoundedOutcome.wrong, 'Lo marcaste como ruido.')
            : _settle(e, SoundedOutcome.confirmed, v == AlertFeedback.late ? 'Era cierto, pero llegó tarde.' : 'Lo marcaste como útil.');
      }
    }
  }

  void _settle(LedgerEntry e, SoundedOutcome o, String why) {
    e
      ..outcome = o
      ..reason = why;
    _strictCache = null;
  }

  void _resolve(DateTime now) {
    for (final e in ledger) {
      if (e.outcome != SoundedOutcome.open) continue;
      final age = now.difference(e.at);
      if (age < confirmAfter) continue;
      final held = e.supportAt != null && e.supportAt!.difference(e.at) >= confirmAfter;
      if (held) {
        _settle(e, SoundedOutcome.confirmed, 'Dos orígenes distintos (o uno oficial) lo seguían sosteniendo a las 48 horas.');
      } else if (e.official) {
        _settle(e, SoundedOutcome.confirmed, 'Lo dijo una fuente oficial y en 48 horas no lo ha retirado.');
      } else if (e.ended) {
        _settle(e, SoundedOutcome.confirmed, 'Estaba confirmado y terminó sin que nadie lo desmintiera.');
      } else if (age >= giveUpAfter) {
        // Lo que no se pudo comprobar no es ni acierto ni fallo.
        _settle(e, SoundedOutcome.unverified, 'En 7 días no se ha podido comprobar.');
      }
    }
  }

  void _prune(DateTime now) {
    _countVotes(now);
    facts.removeWhere((f) => now.difference(f.lastAt) > _keepFacts && f.queuedAt == null);
    ledger.removeWhere((e) => now.difference(e.at) > _keepLedger);
    if (facts.length > 300) facts.removeRange(0, facts.length - 300);
    if (ledger.length > 500) ledger.removeRange(0, ledger.length - 500);
    _outbox.removeWhere((o) => now.difference(o.d.at) > sameFact);
    if (_outbox.length > 60) _outbox.removeRange(0, _outbox.length - 60);
    _strictCache = null;
  }

  int _count(SoundedOutcome o) => ledger.where((e) => e.outcome == o).length;

  /// De dónde se exige un origen más: con [ActionScore.minN] avisos resueltos y
  /// menos del 95 % de aciertos, las partes que han fallado alguna vez.
  Set<String> get _strict => _strictCache ??= () {
    final good = _count(SoundedOutcome.confirmed), bad = _count(SoundedOutcome.wrong);
    if (good + bad < ActionScore.minN || good / (good + bad) >= ActionScore.target) return const <String>{};
    return {
      for (final e in ledger)
        if (e.outcome == SoundedOutcome.wrong) ...e.families,
    };
  }();
  Set<String>? _strictCache;

  ActionScore score() {
    final good = _count(SoundedOutcome.confirmed), bad = _count(SoundedOutcome.wrong);
    final open = _count(SoundedOutcome.open), blank = _count(SoundedOutcome.unverified);
    final n = good + bad;
    final names = {for (final f in _strict) FactTrace.familyName(f)}.toList()..sort();
    final pct = n == 0 ? 0 : (100 * good / n).round();
    final note = switch (n) {
      0 => 'Todavía no hay avisos sonados con resultado. Hasta tener ${ActionScore.minN}, no damos porcentaje.',
      < ActionScore.minN =>
        'De $n avisos sonados ya comprobados, $good acertaron. Hacen falta ${ActionScore.minN} para dar un porcentaje serio.',
      _ when names.isEmpty => 'De $n avisos sonados ya comprobados, acertó el $pct %. El objetivo es el 95 %.',
      _ =>
        'De $n avisos sonados ya comprobados, acertó el $pct %: por debajo del 95 %. '
            'Hasta que mejore, se exige un origen independiente más para que suene: ${names.join(', ')}.',
    };
    return ActionScore(
      source: source,
      at: _now(),
      sounded: ledger.length,
      confirmed: good,
      wrong: bad,
      open: open,
      unverified: blank,
      stricter: names,
      note: blank == 0
          ? note
          : '$note ${blank == 1 ? 'Uno no se pudo comprobar y no cuenta' : '$blank no se pudieron comprobar y no cuentan'}.',
      log: [
        for (final e in ledger.reversed.take(60))
          SoundedAlert(
            id: e.factId,
            title: e.title,
            at: e.at,
            tier: e.tier,
            family: e.families.map(FactTrace.familyName).firstOrNull ?? 'Otros avisos',
            outcome: e.outcome,
            reason: e.reason,
          ),
      ],
    );
  }

  // ────────────────────────────────────────────────── Que nada se pierda ──

  /// La notificación ya está puesta.
  void shown(String id, DateTime deliveredAt) =>
      _outbox.removeWhere((o) => o.d.id == id && !o.d.at.isAfter(deliveredAt));

  /// Tras un cierre: lo decidido que no consta como enseñado. Se intenta una
  /// vez más; si tampoco consta, se deja (sigue en el historial).
  List<AlertDelivery> recover() {
    final now = _now();
    final due = [
      for (final o in _outbox)
        if (o.tries == 0 && now.difference(o.d.at) <= sameFact) o.d,
    ];
    final again = [for (final d in due) (d: d, tries: 1)];
    _outbox
      ..clear()
      ..addAll(again);
    return due;
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'facts': [for (final f in facts) f.toJson()],
    'ledger': [for (final e in ledger) e.toJson()],
    'day': _day,
    'n': _soundedToday,
    'pd': perDay,
    'la': layers.toList(),
    'blind': _blindTold.toList(),
    'vo': [
      for (final v in _votes) [v.family, v.key, v.noise, v.at.toIso8601String()],
    ],
    'out': [
      for (final o in _outbox)
        {
          'id': o.d.id,
          'at': o.d.at.toIso8601String(),
          'ti': o.d.tier.name,
          't': o.d.title,
          'b': o.d.body,
          's': o.d.sound,
          'y': o.d.why,
          'si': ?o.d.situationId,
          'k': o.d.kind.name,
          'm': o.d.merged,
          'q': o.d.queued,
          'i': o.d.immediate,
          'n': o.tries,
        },
    ],
  };

  void load(Object? j) {
    if (j is! Map) return;
    List<Object?> list(String k) => j[k] is List ? j[k] as List<Object?> : const [];
    facts.insertAll(0, [for (final f in list('facts')) ?DeskFact.fromJson(f)]);
    ledger.insertAll(0, [for (final e in list('ledger')) ?LedgerEntry.fromJson(e)]);
    _day = '${j['day'] ?? ''}';
    _soundedToday = (j['n'] as num?)?.toInt() ?? 0;
    perDay = (j['pd'] as num?)?.toInt() ?? perDay;
    layers = {for (final x in list('la')) '$x'};
    _blindTold.addAll([for (final x in list('blind')) '$x']);
    for (final v in list('vo')) {
      if (v is! List || v.length != 4) continue;
      if (DateTime.tryParse('${v[3]}') case final at?) {
        _votes.add((family: '${v[0]}', key: '${v[1]}', noise: v[2] == true, at: at));
      }
    }
    _countVotes(_now());
    for (final o in list('out')) {
      if (o is! Map) continue;
      final at = DateTime.tryParse('${o['at']}');
      if (at == null) continue;
      _outbox.add((
        d: AlertDelivery(
          source: source,
          at: at,
          id: '${o['id']}',
          tier: DeskFact.tierNamed(o['ti']) ?? ActionTier.watch,
          title: '${o['t']}',
          body: '${o['b']}',
          sound: o['s'] == true,
          why: [for (final x in (o['y'] as List? ?? const [])) '$x'],
          situationId: o['si'] as String?,
          kind: DeliveryKind.values.where((k) => k.name == o['k']).firstOrNull ?? DeliveryKind.fresh,
          merged: [for (final x in (o['m'] as List? ?? const [])) '$x'],
          queued: o['q'] == true,
          immediate: o['i'] == true,
        ),
        tries: (o['n'] as num?)?.toInt() ?? 0,
      ));
    }
    _strictCache = null;
  }
}

class _Standing {
  const _Standing(this.tier, this.can, this.urgent);
  final ActionTier tier;
  final bool can;
  final bool urgent;
}
