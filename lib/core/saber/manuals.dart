/// La estantería: manuales libres enteros (militares, de agricultura, de
/// agua…) dentro de la app, en español y por páginas.
///
/// La traducción es automática y se hizo antes, con control de cifras: si un
/// número no cuadraba, el pasaje se quedó en inglés y se dice. El original va
/// siempre al lado para comprobarlo. Lo que hoy se sabe que hace daño lleva
/// su corrección y no se usa para contestar.
library;

import 'dart:convert';

class ManualNote {
  const ManualNote({required this.text, required this.source});
  final String text, source;
}

class ManualPassage {
  const ManualPassage({required this.page, required this.heading, required this.es, required this.en, this.pdf = 0, this.note});

  /// Página del PDF, desde 1.
  final int page;
  final String heading;

  /// Vacío si no se pudo traducir con garantías.
  final String es;
  final String en;
  final int pdf;

  /// Corrección que lleva («hoy no se hace así»).
  final String? note;

  bool get translated => es.isNotEmpty;
  String get text => translated ? es : en;

  /// Un pasaje corregido no sirve para contestar.
  bool get usable => note == null;
}

class Manual {
  Manual({
    required this.id,
    required this.title,
    required this.ref,
    required this.topic,
    required this.archiveId,
    required this.pdfs,
    required this.passages,
  });

  final String id, title, ref, topic, archiveId;
  final List<String> pdfs;
  final List<ManualPassage> passages;

  factory Manual.fromJson(Map<String, dynamic> j) {
    final heads = (j['titulos'] as List).cast<String>();
    return Manual(
      id: j['id'] as String,
      title: j['titulo'] as String,
      ref: j['ref'] as String,
      topic: j['tema'] as String,
      archiveId: j['ia'] as String,
      pdfs: (j['pdf'] as List).cast<String>(),
      passages: [
        for (final p in (j['pasajes'] as List).cast<List<dynamic>>())
          ManualPassage(
            page: p[0] as int,
            heading: heads[p[1] as int],
            es: p[2] as String,
            en: p[3] as String,
            pdf: p.length > 4 ? p[4] as int : 0,
            note: p.length > 5 ? p[5] as String? : null,
          ),
      ],
    );
  }

  /// La página en Archive.org, para ver los dibujos con conexión.
  Uri pageUrl(ManualPassage p) => Uri.parse('https://archive.org/details/$archiveId');

  /// Descarga del PDF entero.
  Uri pdfUrl([int i = 0]) => Uri(scheme: 'https', host: 'archive.org', pathSegments: ['download', archiveId, pdfs[i]]);

  /// Primer pasaje de la página [page] o de la siguiente que tenga texto.
  int indexOfPage(int page, {int pdf = 0}) {
    final i = passages.indexWhere((p) => p.pdf == pdf && p.page >= page);
    return i < 0 ? 0 : i;
  }
}

/// Ficha de la estantería: lo que se sabe sin abrir el manual.
class ManualCard {
  const ManualCard({required this.id, required this.title, required this.ref, required this.topic, required this.about, required this.pages});
  final String id, title, ref, topic, about;
  final int pages;
}

class ManualCatalog {
  const ManualCatalog({required this.cards, required this.notes});
  final List<ManualCard> cards;
  final Map<String, ManualNote> notes;

  ManualCard? operator [](String id) => cards.where((c) => c.id == id).firstOrNull;
  String refOf(String id) => this[id]?.ref ?? id;

  factory ManualCatalog.parse(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    return ManualCatalog(
      cards: [
        for (final m in (j['manuales'] as List).cast<Map<String, dynamic>>())
          ManualCard(
            id: m['id'] as String,
            title: m['titulo'] as String,
            ref: m['ref'] as String,
            topic: m['tema'] as String,
            about: m['de'] as String,
            pages: m['paginas'] as int,
          ),
      ],
      notes: {
        for (final MapEntry(:key, :value) in (j['correcciones'] as Map<String, dynamic>).entries)
          key: ManualNote(text: value['texto'] as String, source: value['fuente'] as String),
      },
    );
  }
}
