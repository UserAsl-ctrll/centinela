import '../../core/brain.dart';
import '../../core/news.dart';
import '../../core/situation.dart';
import 'sides.dart';

/// Lo que se sabe de una fuente antes de leerla.
class SourceNote {
  const SourceNote({
    required this.id,
    required this.title,
    required this.kind,
    required this.origin,
    required this.at,
    this.body = '',
    this.outlet = '',
    this.url,
    this.lang = 'es',
    this.side,
    this.interested = false,
    this.against = false,
  });

  /// Id de la prueba ([SituationEvidence.id]).
  final String id;
  final String title;
  final String body;
  final EvidenceKind kind;
  final String origin;
  final String outlet;
  final DateTime at;
  final String? url;
  final String lang;

  /// La parte por la que habla el medio, si habla por alguna.
  final String? side;
  final bool interested;
  final bool against;

  String get text => body.isEmpty || body.startsWith(title) ? (body.isEmpty ? title : body) : '$title. $body';
}

/// Algo que afirma alguien, con la frase de donde sale.
class SourceClaim {
  const SourceClaim({required this.side, required this.text, required this.note, this.quote = '', this.denies = false});
  final String side;

  /// En español, en una frase.
  final String text;
  final SourceNote note;
  final String quote;
  final bool denies;
}

/// Afirmaciones que dicen lo mismo, vengan de quien vengan.
class ClaimGroup {
  ClaimGroup(this.claims);
  final List<SourceClaim> claims;

  /// Grupos con los que choca.
  final clashes = <ClaimGroup>{};

  SourceClaim get head => claims.reduce((a, b) => Seal.weight(b) > Seal.weight(a) ? b : a);
  Set<String> get sides => {for (final c in claims) c.side};
  Set<String> get notes => {for (final c in claims) c.note.id};
}

/// El sello de prueba. Lo calcula el código con el tipo de prueba y los
/// orígenes independientes; el modelo no opina. Vale igual para todos: no
/// mira el nombre de ninguna parte.
abstract final class Seal {
  static final _verdict = RegExp(
    r'sentenci|condeno|condena a|dictamin|resolvio que|fallo que|concluyo que|convicted|found guilty|ruled that|'
    r'(?:court|tribunal|corte)[^.]{0,60}(?:found|ruled|held|considero|declaro|resolvio|condeno|concluyo)|verdict|verurteil|condamn',
  );
  static final _charge = RegExp(
    r'fiscal|prosecut|acusacion formal|imputa|indict|charged|escrito de acusacion|juicio|on trial|anklage|parquet|mis en examen',
  );
  static final _measured = RegExp(
    r'satelit|satellite|sismog|seismi|sismic|medicion|measure|inspector|muestras|samples|registro[s]? del? |radar|laborator|'
    r'caja[s]? negra|flight recorder|restos del misil|fragmentos|remnants|grabacion autenticad|forens',
  );
  static final _admits = RegExp(r'reconoc|admit|admis|acknowledg|asumi|confes');

  static bool verdict(SourceNote n) => _verdict.hasMatch(NewsDesk.fold(n.text));
  static bool charge(SourceNote n) => _charge.hasMatch(NewsDesk.fold(n.text));

  /// Alguien a quien cita la fuente, no la fuente misma. Lo que está probado
  /// es que lo dijo, no que sea verdad.
  static bool quoted(SourceClaim c) {
    final n = c.note;
    if (c.side == 'Lo publicado' || c.side == n.side || Sides.institution(c.side)) return false;
    return n.outlet.isNotEmpty && Sides.of(n.outlet) != c.side && !Sides.mentioned(c.side, n.outlet);
  }

  /// Cuánto pesa una afirmación por lo que la sostiene (0–4):
  /// 4 sentencia · 3 medición u organismo que no es parte · 2 acusación
  /// formal, decisión costosa o alguien que reconoce algo · 1 prensa · 0 solo
  /// su palabra.
  static int weight(SourceClaim c) {
    final n = c.note;
    final f = NewsDesk.fold(n.text);
    if (n.interested || n.kind.cheap) return c.denies ? 0 : (_admits.hasMatch(NewsDesk.fold('${c.quote} ${c.text}')) ? 2 : 0);
    // Lo que alega una parte y recoge un documento oficial sigue siendo su
    // palabra.
    if (c.denies && c.side != 'Lo publicado' && !Sides.institution(c.side)) return 0;
    if (quoted(c)) return 1;
    if (n.kind == EvidenceKind.official && _verdict.hasMatch(f)) return 4;
    if (n.kind == EvidenceKind.measurement) return 3;
    if (n.kind == EvidenceKind.official) return _charge.hasMatch(f) ? 2 : 3;
    if (n.kind == EvidenceKind.costly) return 2;
    return 1;
  }

  static Finding of(ClaimGroup g, {String? text}) {
    final (standing, why) = judge(g);
    return Finding(text: text ?? g.head.text, standing: standing, evidence: g.notes.toList(), why: why);
  }

  static (ClaimStanding, String) judge(ClaimGroup g) {
    final own = g.claims.map(weight).fold(0, (a, b) => a > b ? a : b);
    final firm = [for (final c in g.claims) if (weight(c) > 0) c];
    final origins = {for (final c in firm) c.note.origin};
    final kinds = {for (final c in firm) c.note.kind};
    final rivals = [for (final r in g.clashes) ...r.claims];
    final against = rivals.map(weight).fold(0, (a, b) => a > b ? a : b);
    final measured = g.claims.any((c) => weight(c) >= 3 && (c.note.kind == EvidenceKind.measurement || _measured.hasMatch(NewsDesk.fold(c.note.text))));

    if (against >= 3 && own <= 1) {
      return (ClaimStanding.contradicted, 'Hay una prueba independiente que dice lo contrario.');
    }
    if (own == 4 && against < 4) return (ClaimStanding.proven, 'Lo estableció un tribunal.');
    if (rivals.isNotEmpty) {
      if (own >= 3) {
        return (
          against >= 2 ? ClaimStanding.partly : (origins.length >= 2 || measured ? ClaimStanding.proven : ClaimStanding.partly),
          against >= 2
              ? 'Tiene pruebas a favor y también en contra.'
              : 'Lo sostiene una fuente que no es parte; quien lo niega solo aporta su palabra.',
        );
      }
      if (own == 2) {
        return g.claims.any((c) => weight(c) == 2 && charge(c.note))
            ? (ClaimStanding.partly, 'Hay una acusación formal, pero falta la sentencia y la otra parte lo niega.')
            : (ClaimStanding.partly, 'Hay algo más que palabras, pero la otra parte lo niega.');
      }
      return (ClaimStanding.unproven, 'Unos lo afirman y otros lo niegan, sin prueba pública que lo decida.');
    }
    final sides = {for (final c in g.claims) if (c.note.interested) c.side};
    if (sides.length >= 2) return (ClaimStanding.proven, 'Lo dicen partes enfrentadas.');
    if (own >= 3 && (origins.length >= 2 || measured)) return (ClaimStanding.proven, 'Lo sostienen pruebas de una fuente que no es parte.');
    if (own >= 3) return (ClaimStanding.partly, 'Lo dice un organismo que no es parte; falta una segunda fuente.');
    if (own == 2 && g.claims.any((c) => weight(c) == 2 && charge(c.note))) {
      return (ClaimStanding.partly, 'Hay una acusación formal; falta la sentencia.');
    }
    if (kinds.length >= 2 && origins.length >= 2) return (ClaimStanding.proven, 'Coinciden fuentes independientes de distinto tipo.');
    if (own == 2 || origins.length >= 2) {
      return (ClaimStanding.partly, origins.length >= 2 ? 'Lo cuentan ${origins.length} fuentes independientes.' : 'Hay algo más que palabras.');
    }
    if (own == 1) return (ClaimStanding.unproven, 'Lo cuenta una sola fuente.');
    return (ClaimStanding.unproven, 'Solo lo dice una parte interesada.');
  }
}
