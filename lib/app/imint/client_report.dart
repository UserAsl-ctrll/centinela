/// El informe IMINT para un cliente: las reglas del modo cliente (ajustes
/// guardados), qué imágenes entran en el PDF y los hechos en palabras.
///
/// Reglas:
///  - retraso mínimo (72 h por defecto): las imágenes más recientes no entran
///    y se avisa;
///  - solo análisis revisados por un analista: si falta alguno, no se exporta;
///  - nunca imágenes de Esri Wayback ni capas con licencia no comercial (EOX
///    Sentinel-2 cloudless es CC BY-NC-SA): si el informe las cita, no se
///    exporta, y sus créditos se quitan.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/imint.dart';
import '../../core/imint_report.dart';
import '../../core/vhr.dart';
import '../../modules/watch/imint/report.dart' show ImintReportDraft;
import '../screens/vhr_shared.dart';
import '../vhr/wayback/wayback.dart';

/// Los ajustes del modo cliente.
class ImintClientRules {
  const ImintClientRules({this.delayHours = defaultDelay});

  /// Horas que tiene que tener una imagen para ir al PDF.
  final int delayHours;

  static const defaultDelay = 72;
  static const choices = [24, 48, 72, 96, 168];
  static const prefKey = 'imint.cliente.retraso_h';

  /// Lo que no se puede cambiar.
  static const fixed = [
    'Solo entran análisis revisados por un analista.',
    'Nunca imágenes de Esri Wayback (son de uso personal).',
    'Nunca la capa EOX Sentinel-2 cloudless (CC BY-NC-SA, no comercial).',
    'Cada página dice que no es inteligencia táctica.',
  ];

  Duration get delay => Duration(hours: delayHours);

  static Future<ImintClientRules> load() async {
    try {
      final h = (await SharedPreferences.getInstance()).getInt(prefKey);
      return ImintClientRules(delayHours: h == null || h < 0 ? defaultDelay : h);
    } catch (_) {
      return const ImintClientRules();
    }
  }

  Future<void> save() async => (await SharedPreferences.getInstance()).setInt(prefKey, delayHours);
}

/// Una imagen que va al PDF, con su análisis revisado.
class ImintClientImage {
  const ImintClientImage(this.image, this.analysis);
  final VhrImage image;
  final VhrAnalysis analysis;
}

/// Qué entra en el PDF de un informe y si se puede exportar.
class ImintClientPlan {
  const ImintClientPlan({
    required this.rules,
    this.images = const [],
    this.recent = const [],
    this.unreviewed = const [],
    this.personal = const [],
    this.missing = const [],
    this.credits = const [],
    this.notes = const [],
  });
  final ImintClientRules rules;

  /// Entran, con su análisis revisado.
  final List<ImintClientImage> images;

  /// Más nuevas que el retraso mínimo: no entran.
  final List<VhrImage> recent;

  /// Sin revisar: bloquean la exportación.
  final List<VhrImage> unreviewed;

  /// Wayback o licencia no comercial: bloquean la exportación.
  final List<VhrImage> personal;

  /// Ids del informe que ya no están en el móvil.
  final List<String> missing;

  /// Créditos sin los de uso personal o no comerciales.
  final List<String> credits;

  /// Avisos para la pantalla y el PDF.
  final List<String> notes;

  static String _images(int n) => n == 1 ? '1 imagen' : '$n imágenes';

  /// Por qué no se puede exportar; null si se puede.
  String? get blocked {
    if (personal.isNotEmpty) {
      return 'El informe usa ${_images(personal.length)} de uso personal (Esri Wayback) o con licencia no comercial: '
          'no se puede dar a un cliente.';
    }
    if (unreviewed.isNotEmpty) {
      return 'Falta revisar ${_images(unreviewed.length)}: el PDF solo lleva análisis revisados.';
    }
    return null;
  }

  bool get ok => blocked == null;

  /// El texto del botón: dice por qué no exporta.
  String get button {
    if (personal.isNotEmpty) return 'No exportable: uso personal';
    if (unreviewed.isNotEmpty) return 'Falta revisar ${_images(unreviewed.length)}';
    return 'Exportar PDF para el cliente';
  }

  static ImintClientPlan of(ImintReport r, VhrBoard? hub, ImintClientRules rules, DateTime now) {
    final byId = {for (final i in hub?.images ?? const <VhrImage>[]) i.id: i};
    final cutoff = now.subtract(rules.delay);
    final images = <ImintClientImage>[];
    final recent = <VhrImage>[], unreviewed = <VhrImage>[], personal = <VhrImage>[];
    final missing = <String>[];
    for (final id in r.imageIds) {
      final im = byId[id];
      if (im == null) {
        missing.add(id);
        continue;
      }
      if (vhrPersonalOnly(im)) {
        personal.add(im);
        continue;
      }
      if (im.capturedAt.isAfter(cutoff)) {
        recent.add(im);
        continue;
      }
      final a = hub?.analyses[id];
      if (a == null || !a.reviewed) {
        unreviewed.add(im);
        continue;
      }
      images.add(ImintClientImage(im, a));
    }
    final dropped = <String>{for (final p in personal) vhrCredit(p).trim()};
    var removed = false;
    final credits = <String>[];
    for (final c in [...r.credits, for (final i in images) vhrCredit(i.image)]) {
      final t = c.trim();
      if (t.isEmpty || credits.contains(t)) continue;
      if (vhrNonCommercial(t) || t == Wayback.credit || dropped.contains(t)) {
        removed = true;
        continue;
      }
      credits.add(t);
    }
    final notes = [
      if (recent.isNotEmpty)
        '${_images(recent.length)} con menos de ${rules.delayHours}\u00A0h no ${recent.length == 1 ? 'entra' : 'entran'} '
            'en el PDF (retraso mínimo).',
      if (missing.isNotEmpty)
        '${_images(missing.length)} del informe ya no ${missing.length == 1 ? 'está' : 'están'} en el móvil.',
      if (removed) 'Se quitan los créditos de capas de uso personal o no comerciales.',
    ];
    return ImintClientPlan(
      rules: rules,
      images: images,
      recent: recent,
      unreviewed: unreviewed,
      personal: personal,
      missing: missing,
      credits: credits,
      notes: notes,
    );
  }
}

// ─────────────────────────────────────────────────────────────── Hechos ──

/// Los hechos del informe en palabras, en orden: generales, por zona y por
/// sitio.
abstract final class ImintFacts {
  /// Los generales, en el orden en que salen: primero los cambios.
  static const general = {
    'cambios.importantes': 'Cambios importantes',
    'cambios.vigilar': 'Cambios para vigilar',
    'cambios.nuevos': 'Cambios nuevos',
    'cambios.vigentes': 'Cambios vigentes',
    'cambios.para_saber': 'Cambios para saber',
    'cambios.confianza_max': 'Confianza del cambio más firme',
    'zonas.activas': 'Zonas activas',
    'sitios.vigilados': 'Sitios vigilados',
    'sitios.propios': 'Sitios propios',
    'sitios.sin_datos': 'Sitios sin datos recientes',
    'periodo.horas': 'Horas del periodo',
    'alta.imagenes_nuevas': 'Imágenes submétricas nuevas',
    'alta.revisadas': 'Imágenes submétricas revisadas',
    'alta.sin_revisar': 'Imágenes sin revisar',
    'alta.gasto_mes_usd': 'Gasto del mes en imágenes',
    'alta.tope_mes_usd': 'Tope del mes',
    'datos.hoy_mb': 'Datos gastados hoy',
    'datos.tope_mb': 'Tope de datos de hoy',
  };

  static const _zoneWhat = {
    'importantes': 'cambios importantes',
    'vigilar': 'cambios para vigilar',
    'nuevos': 'cambios nuevos',
    'activas': 'zonas activas',
  };

  static const _changeWhat = {
    'ha': 'superficie',
    'confianza': 'confianza',
    'dias': 'días desde el inicio',
    'pasadas': 'pasadas que lo confirman',
  };

  /// «cazas», «aviones grandes»…
  static String plural(VhrClass c) => vhrCount(c, 2).substring(2);

  static String value(String key, num v) {
    if (key.endsWith('confianza') || key.endsWith('confianza_max')) return '${vhrNum(v)}\u00A0%';
    if (key.endsWith('_usd')) return vhrMoney(v.toDouble());
    if (key.endsWith('_mb')) return '${vhrNum(v)}\u00A0MB';
    if (key.endsWith('.ha')) return '${vhrNum(v)}\u00A0ha';
    if (key.endsWith('.dias')) return v == 1 ? '1 día' : '${vhrNum(v)} días';
    if (key.endsWith('_delta')) return v > 0 ? '+${vhrNum(v)}' : (v < 0 ? '\u2212${vhrNum(-v)}' : '0');
    return vhrNum(v);
  }

  /// Etiqueta de un hecho; null si no se sabe leer (sale con su clave).
  static String? label(String key, Map<String, String> siteNames) {
    if (general[key] case final g?) return g;
    final parts = key.split('.');
    if (parts.length == 3 && parts[0] == 'zona') {
      final zone = ImintZone.values.where((z) => ImintReports.zoneKey(z) == parts[1]).firstOrNull;
      final what = _zoneWhat[parts[2]];
      if (zone != null && what != null) return '${zone.label}: $what';
      return null;
    }
    if (parts.length >= 3 && parts[0] == 'sitio') {
      final name = siteNames[parts[1]] ?? parts[1];
      final rest = parts.sublist(2).join('.');
      if (parts.length == 4) {
        final kind = ChangeKind.values.where((k) => RegExp('^${ImintReports.kindKey(k)}(_\\d+)?\$').hasMatch(parts[2]));
        final what = _changeWhat[parts[3]];
        if (kind.isNotEmpty && what != null) return '$name: ${kind.first.label.toLowerCase()} · $what';
        return null;
      }
      for (final c in VhrClass.values) {
        final k = ImintReports.classKey(c);
        if (rest == k) return '$name: ${plural(c)}';
        if (rest == '${k}_delta') return '$name: ${plural(c)} (diferencia)';
      }
    }
    return null;
  }

  /// Cambios, luego cada sitio, cada zona y el resto de generales.
  static int _rank(String key) {
    final i = general.keys.toList().indexOf(key);
    if (key.startsWith('cambios.') && i >= 0) return i;
    if (key.startsWith('sitio.')) return 100;
    if (key.startsWith('zona.')) return 200;
    if (i >= 0) return 300 + i;
    return 1000;
  }

  /// Las filas (etiqueta, valor) de los hechos.
  static List<(String, String)> rows(ImintReport r, List<ImintSite> sites) {
    final names = <String, String>{
      for (final s in sites) ImintReports.siteKey(s.id, full: true): s.name,
      for (final s in sites) ImintReports.siteKey(s.id): s.name,
    };
    final keys = r.facts.keys.toList()
      ..sort((a, b) {
        final c = _rank(a).compareTo(_rank(b));
        return c != 0 ? c : a.compareTo(b);
      });
    return [for (final k in keys) (label(k, names) ?? k, value(k, r.facts[k]!))];
  }
}

// ──────────────────────────────────────────────────────────── Informe ──

/// Lectura de un informe para enseñarlo: secciones por zona, la de
/// explicaciones alternativas y quién lo escribió.
extension ImintReportView on ImintReport {
  /// La sección de «Otras explicaciones posibles», si la hay.
  ImintReportSection? get alternativesSection =>
      sections.where((s) => s.title.trim() == ImintReportDraft.alternativesTitle).firstOrNull;

  /// Las secciones sin la de alternativas (que va aparte).
  List<ImintReportSection> get mainSections =>
      [for (final s in sections) if (s.title.trim() != ImintReportDraft.alternativesTitle) s];

  /// Las explicaciones alternativas en una lista.
  List<String> get alternatives {
    final s = alternativesSection;
    if (s == null) return const [];
    return [if (s.text.trim().isNotEmpty) s.text.trim(), ...s.bullets];
  }

  bool get byRules => by.trim().isEmpty || by.trim() == ImintReports.rulesBy;

  /// «Redactado por reglas (sin IA)» o «Redactado por Gemma 4 E2B…».
  String get author => byRules
      ? 'Redactado por reglas (texto fijo, sin IA) a partir de lo medido.'
      : 'Redactado por $by, atado a los hechos medidos (la IA no pone números).';

  /// «Del 20 dic 2026, 09:00 al 22 dic 2026, 09:00 UTC».
  String get periodText {
    String t(DateTime d) {
      final u = d.toUtc();
      return '${vhrDay(u)}, ${u.hour.toString().padLeft(2, '0')}:${u.minute.toString().padLeft(2, '0')}';
    }

    return 'Del ${t(from)} al ${t(to)}\u00A0UTC';
  }

  /// Las zonas que cubre, en una línea.
  String get zonesLine {
    final titles = [
      for (final s in mainSections)
        if (s.siteIds.isNotEmpty) s.title.trim(),
    ];
    if (titles.isEmpty) return 'Frontera con Rusia, las dos orillas';
    if (titles.length <= 3) return titles.join(' · ');
    return '${titles.take(3).join(' · ')} y ${titles.length - 3} más';
  }
}

/// Lo que quiere decir cada nivel de confianza.
String imintConfidenceText(ImintConfidence c) => switch (c) {
  ImintConfidence.low => 'Baja: lo medido es débil o se apoya en pocas pasadas. Tómalo como indicio.',
  ImintConfidence.medium => 'Media: varias pasadas lo confirman, pero caben otras explicaciones.',
  ImintConfidence.high => 'Alta: lo confirman varias pasadas y, si las hay, imágenes submétricas revisadas.',
};
