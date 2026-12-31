import 'package:centinela/core/now.dart';
import 'package:centinela/core/situation.dart';

/// Noticias de ejemplo para la portada.
abstract final class NowDemo {
  static NowItem item(
    DateTime now,
    String id,
    NowKind kind,
    String title, {
    int hours = 2,
    int origins = 1,
    NowTrust? trust,
    String? situation,
    Set<String> places = const {},
    String summary = '',
  }) => NowItem(
    id: id,
    kind: kind,
    title: title,
    summary: summary,
    at: now.subtract(Duration(hours: hours)),
    origins: origins,
    outlets: origins,
    trust: trust ?? (origins > 1 ? NowTrust.several : NowTrust.single),
    situationId: situation,
    places: places,
    sources: [
      for (var i = 0; i < origins; i++)
        SituationEvidence(
          id: '$id-$i',
          kind: EvidenceKind.press,
          origin: ['Reuters', 'Yle', 'ERR', 'BBC', 'AFP'][i],
          outlet: ['Reuters', 'Yle', 'ERR', 'BBC', 'AFP'][i],
          title: title,
          at: now.subtract(Duration(hours: hours)),
          url: 'https://example.org/$id/$i',
        ),
    ],
  );

  static NowBoard board(DateTime now, {String? situation}) => NowBoard(
    source: 'situation',
    at: now,
    read: 4917,
    items: [
      item(
        now, 'cable', NowKind.sabotage, 'Finlandia retiene un petrolero tras cortarse un segundo cable en el Báltico', //
        origins: 4, situation: situation, places: const {'FI', 'EE'}, hours: 1,
        summary: 'La policía finlandesa subió a bordo de madrugada. El barco arrastró el ancla durante 90 kilómetros, según los datos de tráfico marítimo.',
      ),
      item(now, 'tren', NowKind.sabotage, 'Incendio provocado en una caja de señales deja sin trenes el norte de Alemania', origins: 2, places: const {'DE'}),
      item(now, 'puerto', NowKind.cyber, 'Un ciberataque para las grúas del puerto de Amberes', trust: NowTrust.official, origins: 2, places: const {'BE'}),
      item(now, 'kiev', NowKind.attack, 'Rusia lanza 120 drones contra la red eléctrica de Ucrania', origins: 5, places: const {'UA', 'RU'}, hours: 4),
      item(now, 'dron', NowKind.military, 'Polonia cierra su espacio aéreo una hora por un dron', hours: 5, places: const {'PL'}),
      item(now, 'gas', NowKind.supply, 'Una avería corta el gasoducto entre Noruega y Dinamarca', origins: 2, hours: 6),
      item(now, 'aranceles', NowKind.economy, 'China limita la venta de tierras raras a Europa', origins: 3, hours: 7),
      item(now, 'tregua', NowKind.politics, 'Rusia y Ucrania retoman las conversaciones en Estambul', origins: 3, hours: 8),
      item(now, 'espia', NowKind.sabotage, 'Detenido en Bruselas un hombre acusado de espiar una base', hours: 9, places: const {'BE'}),
    ],
  );
}
