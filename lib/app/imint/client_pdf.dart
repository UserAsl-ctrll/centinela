/// El PDF del informe IMINT para el cliente: portada con la marca, BLUF,
/// secciones por zona, tabla de hechos, cada imagen con sus recuadros (los
/// pinta el paquete image), su ficha y su crédito, confianza, alternativas,
/// limitaciones y créditos. Pie en cada página: no es inteligencia táctica y
/// el retraso mínimo.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/imint.dart';
import '../../core/vhr.dart';
import '../screens/vhr_shared.dart';
import 'client_report.dart';

/// Pinta los recuadros (blancos, finos y con un halo oscuro de un píxel)
/// sobre la imagen y la devuelve en JPEG, con el lado mayor de [maxSide]
/// píxeles como mucho. Los descartados no se pintan.
Uint8List vhrPaintBoxes(Uint8List bytes, List<VhrBox> boxes, {int maxSide = 1600, int quality = 88}) {
  var im = img.decodeImage(bytes);
  if (im == null) throw const FormatException('No se puede leer la imagen.');
  if (im.hasPalette || im.numChannels != 3 || im.format != img.Format.uint8) {
    im = im.convert(format: img.Format.uint8, numChannels: 3);
  }
  final big = math.max(im.width, im.height);
  if (big > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide, interpolation: img.Interpolation.average)
        : img.copyResize(im, height: maxSide, interpolation: img.Interpolation.average);
  }
  final t = math.max(1, (math.max(im.width, im.height) / 900).round());
  final white = img.ColorRgb8(255, 255, 255);
  final shade = img.ColorRgba8(0, 0, 0, 120);
  for (final b in boxes) {
    if (b.status == VhrBoxStatus.rejected) continue;
    final x1 = (b.x * im.width).round(), y1 = (b.y * im.height).round();
    final x2 = ((b.x + b.w) * im.width).round(), y2 = ((b.y + b.h) * im.height).round();
    img.drawRect(im, x1: x1 - t, y1: y1 - t, x2: x2 + t, y2: y2 + t, color: shade);
    img.drawRect(im, x1: x1, y1: y1, x2: x2, y2: y2, color: white, thickness: t);
  }
  return img.encodeJpg(im, quality: quality);
}

/// Pinta los recuadros en otro hilo (función de nivel superior: el cierre
/// solo lleva los bytes y los recuadros).
Future<Uint8List> _paintApart(Uint8List raw, List<VhrBox> boxes) => Isolate.run(() => vhrPaintBoxes(raw, boxes));

/// Las fuentes del PDF (Inter, SIL OFL 1.1).
class ImintPdfFonts {
  const ImintPdfFonts({required this.regular, required this.medium, required this.bold});
  final pw.Font regular;
  final pw.Font medium;
  final pw.Font bold;

  static Future<ImintPdfFonts> load([Future<ByteData> Function(String path)? read]) async {
    final r = read ?? rootBundle.load;
    return ImintPdfFonts(
      regular: pw.Font.ttf(await r('assets/fonts/Inter-Regular.ttf')),
      medium: pw.Font.ttf(await r('assets/fonts/Inter-Medium.ttf')),
      bold: pw.Font.ttf(await r('assets/fonts/Inter-SemiBold.ttf')),
    );
  }
}

abstract final class ImintClientPdf {
  static const brand = 'Centinela · análisis de fuentes abiertas';

  static String footer(ImintClientRules rules) =>
      'No es inteligencia táctica. Retraso mínimo de ${rules.delayHours}\u00A0h.';

  /// «centinela-imint-20261222.pdf».
  static String fileName(ImintReport r) {
    final u = r.to.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return 'centinela-imint-${u.year}${two(u.month)}${two(u.day)}.pdf';
  }

  // Colores de imprenta: tinta, gris, línea, fondo suave y acento de la marca.
  static final _ink = PdfColor.fromHex('#111111');
  static final _soft = PdfColor.fromHex('#5F5E5A');
  static final _faint = PdfColor.fromHex('#9A9893');
  static final _line = PdfColor.fromHex('#E2E0DB');
  static final _wash = PdfColor.fromHex('#F4F2EE');
  static final _accent = PdfColor.fromHex('#F2551F');

  static PdfColor _rgb(int argb) => PdfColor.fromInt(argb);

  /// El PDF; lanza StateError si el plan no permite exportar.
  static Future<Uint8List> build({
    required ImintReport report,
    required ImintClientPlan plan,
    required ImintPdfFonts fonts,
    required DateTime now,
    List<ImintSite> sites = const [],
    bool isolate = true,
  }) async {
    final why = plan.blocked;
    if (why != null) throw StateError(why);
    final rules = plan.rules;

    // Las imágenes con sus recuadros, en JPEG.
    final pictures = <(ImintClientImage, pw.MemoryImage)>[];
    for (final ci in plan.images) {
      final raw = await File(ci.image.path).readAsBytes();
      final boxes = ci.analysis.boxes;
      final jpg = isolate ? await _paintApart(raw, boxes) : vhrPaintBoxes(raw, boxes);
      pictures.add((ci, pw.MemoryImage(jpg)));
    }

    final theme = pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold);
    pw.TextStyle st(double size, {PdfColor? color, pw.Font? font, double? spacing, double line = 1.35}) =>
        pw.TextStyle(fontSize: size, color: color ?? _ink, font: font ?? fonts.regular, letterSpacing: spacing, lineSpacing: size * (line - 1));
    final names = {for (final s in sites) s.id: s.name};
    final facts = ImintFacts.rows(report, sites);
    final doc = pw.Document(
      title: 'Informe IMINT · ${vhrDay(report.to)}',
      author: brand,
      creator: 'Centinela',
      subject: report.zonesLine,
    );
    const format = PdfPageFormat.a4;
    const margin = pw.EdgeInsets.fromLTRB(44, 40, 44, 40);
    final contentWidth = format.width - margin.horizontal;

    pw.Widget caption(String t) => pw.Text(t.toUpperCase(), style: st(7.5, color: _soft, font: fonts.medium, spacing: 1.1));

    pw.Widget heading(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 16, bottom: 6),
      child: pw.Text(t, style: st(13, font: fonts.bold)),
    );

    pw.Widget bullet(String t) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3, left: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: 3.2,
            height: 3.2,
            margin: const pw.EdgeInsets.only(top: 4.2, right: 7),
            decoration: pw.BoxDecoration(color: _accent, shape: pw.BoxShape.circle),
          ),
          pw.Expanded(child: pw.Text(t, style: st(9.5))),
        ],
      ),
    );

    pw.Widget footerOf(pw.Context ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _line, width: 0.6))),
      child: pw.Row(
        children: [
          pw.Expanded(child: pw.Text(footer(rules), style: st(7.5, color: _soft, font: fonts.medium))),
          pw.Text('$brand · ${ctx.pageNumber} / ${ctx.pagesCount}', style: st(7.5, color: _faint)),
        ],
      ),
    );

    // Una imagen con sus etiquetas encima (texto vectorial, con tildes).
    pw.Widget figure((ImintClientImage, pw.MemoryImage) p, {double maxHeight = 330}) {
      final (ci, mem) = p;
      final im = ci.image;
      final aspect = im.width > 0 && im.height > 0 ? im.width / im.height : 1.0;
      var w = contentWidth, h = w / aspect;
      if (h > maxHeight) {
        h = maxHeight;
        w = h * aspect;
      }
      final labels = <pw.Widget>[
        for (final b in ci.analysis.boxes)
          if (b.status != VhrBoxStatus.rejected)
            pw.Positioned(
              left: math.max(0.0, math.min(b.x * w, w - 46)),
              top: b.y * h >= 9 ? b.y * h - 8.5 : (b.y + b.h) * h + 1,
              child: pw.Container(
                padding: const pw.EdgeInsets.fromLTRB(2.5, 0.8, 3, 0.8),
                decoration: pw.BoxDecoration(
                  color: PdfColor(0, 0, 0, 0.62),
                  border: pw.Border(left: pw.BorderSide(color: _rgb(vhrClassColor(b.cls).toARGB32()), width: 1.4)),
                ),
                child: pw.Text(b.cls.label, style: st(5.2, color: PdfColors.white, font: fonts.medium, line: 1)),
              ),
            ),
      ];
      return pw.Center(
        child: pw.SizedBox(
          width: w,
          height: h,
          child: pw.Stack(
            children: [
              pw.Positioned(left: 0, top: 0, right: 0, bottom: 0, child: pw.Image(mem, fit: pw.BoxFit.fill)),
              ...labels,
              pw.Positioned(
                left: 6,
                bottom: 4,
                child: pw.Text(vhrCredit(im), style: st(6, color: PdfColors.white, font: fonts.medium)),
              ),
            ],
          ),
        ),
      );
    }

    pw.Widget fichaTable(ImintClientImage ci) {
      final counts = ci.analysis.counts;
      final rows = [
        ...vhrFicha(ci.image, usage: false),
        (
          'Objetos (revisados)',
          counts.isEmpty
              ? 'ninguno'
              : [for (final c in VhrClass.values) if ((counts[c] ?? 0) > 0) vhrCount(c, counts[c]!)].join(', '),
        ),
        ('Sitio', names[ci.image.siteId] ?? ci.image.siteId),
      ];
      return pw.Table(
        columnWidths: const {0: pw.FixedColumnWidth(110), 1: pw.FlexColumnWidth()},
        border: pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5)),
        children: [
          for (final (k, v) in rows)
            pw.TableRow(
              children: [
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 3), child: pw.Text(k, style: st(8.5, color: _soft))),
                pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 3), child: pw.Text(v, style: st(8.5))),
              ],
            ),
        ],
      );
    }

    // ── Portada ──
    final hero = pictures.firstOrNull;
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: margin,
        theme: theme,
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Container(width: 8, height: 8, decoration: pw.BoxDecoration(color: _accent, shape: pw.BoxShape.circle)),
                pw.SizedBox(width: 7),
                pw.Text(brand.toUpperCase(), style: st(8, color: _soft, font: fonts.medium, spacing: 1.4)),
              ],
            ),
            pw.SizedBox(height: 36),
            pw.Text('Informe IMINT', style: st(34, font: fonts.bold, line: 1.1)),
            pw.SizedBox(height: 6),
            pw.Text(report.zonesLine, style: st(14, color: _soft, font: fonts.medium)),
            pw.SizedBox(height: 4),
            pw.Text(report.periodText, style: st(11, color: _soft)),
            pw.SizedBox(height: 24),
            if (hero != null) ...[
              figure(hero, maxHeight: 360),
              pw.SizedBox(height: 4),
              pw.Text(
                '${names[hero.$1.image.siteId] ?? ''} · ${hero.$1.image.provider} · ${vhrGsd(hero.$1.image.gsdM)} · '
                '${vhrStamp(hero.$1.image.capturedAt)}',
                style: st(8, color: _soft),
              ),
            ] else
              pw.Container(
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(color: _wash),
                child: pw.Text(report.bluf, style: st(12, line: 1.45)),
              ),
            pw.Spacer(),
            pw.Table(
              columnWidths: const {0: pw.FixedColumnWidth(120), 1: pw.FlexColumnWidth()},
              border: pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5)),
              children: [
                for (final (k, v) in [
                  ('Fecha del informe', vhrStamp(report.at)),
                  ('Periodo', report.periodText),
                  ('Confianza', report.confidence.label),
                  ('Redactado por', report.byRules ? 'reglas (sin IA)' : report.by),
                  ('Exportado', vhrStamp(now)),
                ])
                  pw.TableRow(
                    children: [
                      pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 4), child: pw.Text(k, style: st(9, color: _soft))),
                      pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 4), child: pw.Text(v, style: st(9))),
                    ],
                  ),
              ],
            ),
            pw.SizedBox(height: 16),
            footerOf(ctx),
          ],
        ),
      ),
    );

    // ── Cuerpo ──
    final sections = report.mainSections;
    doc.addPage(
      pw.MultiPage(
        pageFormat: format,
        margin: margin,
        theme: theme,
        footer: footerOf,
        header: (ctx) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 14),
          child: pw.Row(
            children: [
              pw.Expanded(child: pw.Text('Informe IMINT · ${vhrDay(report.to)}', style: st(8, color: _soft, font: fonts.medium))),
              pw.Text(report.periodText, style: st(8, color: _faint)),
            ],
          ),
        ),
        build: (ctx) => [
          caption('Lo esencial (BLUF)'),
          pw.SizedBox(height: 6),
          pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: pw.BoxDecoration(
              color: _wash,
              border: pw.Border(left: pw.BorderSide(color: _accent, width: 3)),
            ),
            child: pw.Text(report.bluf, style: st(12, line: 1.45)),
          ),
          for (final s in sections) ...[
            heading(s.title),
            if (s.text.trim().isNotEmpty) pw.Text(s.text.trim(), style: st(9.5, line: 1.45)),
            if (s.bullets.isNotEmpty) pw.SizedBox(height: 4),
            for (final b in s.bullets) bullet(b),
          ],
          if (facts.isNotEmpty) ...[
            heading('Hechos clave'),
            pw.Text('Los únicos números que el texto puede citar: salen de las medidas y de lo revisado.', style: st(8.5, color: _soft)),
            pw.SizedBox(height: 6),
            pw.Table(
              columnWidths: const {0: pw.FlexColumnWidth(), 1: pw.FixedColumnWidth(90)},
              border: pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.5)),
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: _wash),
                  children: [
                    pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text('HECHO', style: st(7.5, color: _soft, font: fonts.medium))),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(4),
                      child: pw.Text('VALOR', textAlign: pw.TextAlign.right, style: st(7.5, color: _soft, font: fonts.medium)),
                    ),
                  ],
                ),
                for (final (k, v) in facts)
                  pw.TableRow(
                    children: [
                      pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(k, style: st(9))),
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(4),
                        child: pw.Text(v, textAlign: pw.TextAlign.right, style: st(9, font: fonts.bold)),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (pictures.isNotEmpty) ...[
            heading('Imágenes'),
            pw.Text(
              'Recuadros revisados por un analista. Un recuento es un instante y puede incluir señuelos.',
              style: st(8.5, color: _soft),
            ),
            for (final p in pictures) ...[
              pw.SizedBox(height: 10),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  figure(p),
                  pw.SizedBox(height: 6),
                  fichaTable(p.$1),
                  pw.SizedBox(height: 3),
                  pw.Text(vhrCredit(p.$1.image), style: st(7.5, color: _soft)),
                ],
              ),
            ],
          ],
          heading('Confianza: ${report.confidence.label}'),
          pw.Text(imintConfidenceText(report.confidence), style: st(9.5)),
          if (report.alternatives.isNotEmpty) ...[
            heading('Otras explicaciones posibles'),
            for (final a in report.alternatives) bullet(a),
          ],
          if (report.limitations.isNotEmpty) ...[
            heading('Limitaciones'),
            for (final l in report.limitations) bullet(l),
          ],
          heading('Créditos'),
          for (final c in plan.credits) pw.Text(c, style: st(8.5, color: _soft)),
          pw.SizedBox(height: 8),
          pw.Text(report.author, style: st(8.5, color: _soft)),
          if (plan.notes.isNotEmpty) ...[
            pw.SizedBox(height: 8),
            for (final n in plan.notes) pw.Text('Nota: $n', style: st(8, color: _faint)),
          ],
        ],
      ),
    );
    return doc.save();
  }
}
