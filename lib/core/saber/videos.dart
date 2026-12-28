/// Vídeos de Supervivencia: se descargan con wifi y se ven sin conexión, con
/// subtítulos en español que van dentro de la app.
library;

import 'dart:convert';

class SkillVideo {
  const SkillVideo({
    required this.id,
    required this.title,
    required this.about,
    required this.topic,
    required this.seconds,
    required this.bytes,
    required this.sha256,
    required this.url,
    required this.licence,
    required this.author,
    required this.page,
    this.warning,
    this.spoken = '',
  });

  final String id, title, about, topic;
  final int seconds;
  final int bytes;

  /// Huella del fichero: si no coincide, se descarta la descarga.
  final String sha256;
  final Uri url;
  final String licence, author;

  /// Página de origen, para ver la licencia.
  final Uri page;

  /// Lo que hoy se hace de otra manera (vídeos antiguos).
  final String? warning;

  /// Idioma en que hablan (`en`, `de`); vacío si no hablan.
  final String spoken;

  String get language => switch (spoken) {
    'de' => 'alemán',
    'fr' => 'francés',
    _ => 'inglés',
  };

  int get minutes => (seconds / 60).ceil();

  static List<SkillVideo> parse(String source) => [
    for (final v in (jsonDecode(source)['videos'] as List).cast<Map<String, dynamic>>())
      SkillVideo(
        id: v['id'] as String,
        title: v['titulo'] as String,
        about: v['de'] as String,
        topic: v['tema'] as String,
        seconds: v['s'] as int,
        bytes: v['bytes'] as int,
        sha256: v['sha256'] as String,
        url: Uri.parse(v['url'] as String),
        licence: v['licencia'] as String,
        author: v['autor'] as String,
        page: Uri.parse(v['pagina'] as String),
        warning: v['aviso'] as String?,
        spoken: v['habla'] as String? ?? '',
      ),
  ];
}

class SubtitleLine {
  const SubtitleLine(this.start, this.end, this.text);

  /// En milisegundos.
  final int start, end;
  final String text;
}

/// Subtítulos: `[[inicio, fin, texto], …]` con segundos.
class Subtitles {
  const Subtitles(this.lines);
  final List<SubtitleLine> lines;

  factory Subtitles.parse(String source) => Subtitles([
    for (final l in (jsonDecode(source) as List).cast<List<dynamic>>())
      SubtitleLine(((l[0] as num) * 1000).round(), ((l[1] as num) * 1000).round(), l[2] as String),
  ]);

  /// Lo que se dice en [ms], o null.
  String? at(int ms) {
    var lo = 0, hi = lines.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final l = lines[mid];
      if (ms < l.start) {
        hi = mid - 1;
      } else if (ms >= l.end) {
        lo = mid + 1;
      } else {
        return l.text;
      }
    }
    return null;
  }
}
