import 'dart:typed_data';

import 'package:church_service_timer/domain/domain.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The page size a plan is printed on, in PDF points.
PdfPageFormat planPaper(String paper) =>
    paper == 'letter' ? PdfPageFormat.letter : PdfPageFormat.a4;

/// Today's plan as a PDF: the banner (the church's banner picture, or its
/// name in capitals), "Order of service" and the date, then one row each
/// (number, kind, title over its line, notes, and who leads and the time on
/// the right), or with the full words every slide's name and words. Black
/// on white, so it prints on any printer. [width] and [height] are the
/// printer's page when it chose one; otherwise the paper asked for.
/// Returns the bytes and how many pages it took.
Future<({Uint8List bytes, int pages})> createPlanPdf(
  PlanSheet sheet,
  PlanPrintOptions options, {
  required ByteData regularFont,
  required ByteData boldFont,
  Uint8List? bannerPng,
  double? width,
  double? height,
}) async {
  final regular = pw.Font.ttf(regularFont), bold = pw.Font.ttf(boldFont);
  final ink = PdfColor.fromHex('#15171c'), muted = PdfColor.fromHex('#5b6270');
  final rule = PdfColor.fromHex('#c9ced8');
  final paper = planPaper(options.paper);
  final format = PdfPageFormat(
    width ?? paper.width,
    height ?? paper.height,
    marginAll: 40,
  );
  // Large print: everything a half larger.
  final k = options.large ? 1.5 : 1.0;
  final base = 10.5 * k;
  pw.TextStyle style({
    double size = 1,
    bool strong = false,
    PdfColor? color,
    bool italic = false,
    double spacing = 0,
  }) => pw.TextStyle(
    font: strong ? bold : regular,
    fontBold: bold,
    fontSize: base * size,
    color: color ?? ink,
    fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
    letterSpacing: spacing,
    lineSpacing: 1.5 * k,
  );

  final doc = pw.Document(
    title: '${sheet.heading} · ${sheet.date}',
    author: sheet.church,
    creator: 'Church Service Timer',
  );
  final header = pw.Container(
    padding: pw.EdgeInsets.only(bottom: 14 * k),
    margin: pw.EdgeInsets.only(bottom: 8 * k),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: ink, width: 1.2)),
    ),
    child: pw.Column(
      children: [
        if (sheet.banner && bannerPng != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Image(pw.MemoryImage(bannerPng), height: 54 * k),
          )
        else if (sheet.banner && sheet.church.isNotEmpty)
          pw.Text(
            sheet.church.toUpperCase(),
            style: style(size: .8, strong: true, color: muted, spacing: 2.4),
          ),
        pw.SizedBox(height: 4 * k),
        pw.Text(sheet.heading, style: style(size: 2.1, strong: true)),
        pw.SizedBox(height: 2 * k),
        pw.Text(sheet.date, style: style(color: muted)),
      ],
    ),
  );

  pw.Widget notes(PlanSheetRow r) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      for (final n in r.notes)
        pw.Container(
          margin: pw.EdgeInsets.only(top: 3 * k),
          padding: pw.EdgeInsets.only(left: 6 * k),
          decoration: pw.BoxDecoration(
            border: pw.Border(left: pw.BorderSide(color: ink, width: 2.5)),
          ),
          child: pw.Text('Note: $n', style: style(size: .92)),
        ),
    ],
  );

  pw.Widget orderRow(PlanSheetRow r) => pw.Container(
    padding: pw.EdgeInsets.symmetric(vertical: 6 * k),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: rule, width: .6)),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: 20 * k,
          child: pw.Text(
            '${r.number}',
            textAlign: pw.TextAlign.right,
            style: style(strong: true, color: muted),
          ),
        ),
        pw.SizedBox(width: 10 * k),
        pw.SizedBox(
          width: 88 * k,
          child: pw.Padding(
            padding: pw.EdgeInsets.only(top: 1.5 * k),
            child: pw.Text(
              r.kind.toUpperCase(),
              style: style(size: .72, color: muted, spacing: .8),
            ),
          ),
        ),
        pw.SizedBox(width: 8 * k),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                r.title,
                style: r.empty
                    ? style(italic: true, color: muted)
                    : style(strong: true),
              ),
              if (r.line.isNotEmpty)
                pw.Text(r.line, style: style(italic: true, color: muted)),
              notes(r),
            ],
          ),
        ),
        if (r.time.isNotEmpty || r.lead.isNotEmpty) ...[
          pw.SizedBox(width: 8 * k),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              if (r.time.isNotEmpty)
                pw.Text(r.time, style: style(size: .92, strong: true)),
              if (r.lead.isNotEmpty)
                pw.Text(r.lead, style: style(size: .92, color: muted)),
            ],
          ),
        ],
      ],
    ),
  );

  // With the full words each slide is its own block, so a long song may
  // carry on over a page.
  List<pw.Widget> wordsRow(PlanSheetRow r) => [
    pw.Padding(
      padding: pw.EdgeInsets.only(top: 10 * k, bottom: 2 * k),
      child: pw.RichText(
        text: pw.TextSpan(
          children: [
            pw.TextSpan(
              text: '${r.number}. ${r.title}',
              style: style(size: 1.12, strong: true, italic: r.empty),
            ),
            pw.TextSpan(
              text:
                  '   ${[r.kind.toUpperCase(), if (r.time.isNotEmpty) r.time, if (r.lead.isNotEmpty) r.lead].join(' · ')}',
              style: style(size: .75, color: muted, spacing: .6),
            ),
          ],
        ),
      ),
    ),
    for (final (label, words) in r.slides)
      pw.Padding(
        padding: pw.EdgeInsets.only(top: 3 * k, left: 4 * k),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label.toUpperCase(),
              style: style(size: .72, color: muted, spacing: .8),
            ),
            if (words.isNotEmpty) pw.Text(words, style: style()),
          ],
        ),
      ),
    if (r.notes.isNotEmpty) notes(r),
    pw.Padding(
      padding: pw.EdgeInsets.only(top: 6 * k),
      child: pw.Divider(color: rule, thickness: .6, height: 1),
    ),
  ];

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      maxPages: 200,
      header: (context) => context.pageNumber == 1
          ? header
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Text(
                '${sheet.heading} · ${sheet.date} · page ${context.pageNumber}',
                style: style(size: .8, color: muted),
              ),
            ),
      build: (context) => [
        if (sheet.rows.isEmpty)
          pw.Text('The plan is empty.', style: style(italic: true)),
        for (final r in sheet.rows)
          if (options.words) ...wordsRow(r) else orderRow(r),
      ],
    ),
  );
  final bytes = await doc.save();
  return (bytes: bytes, pages: doc.document.pdfPageList.pages.length);
}

/// The file a plan's PDF is saved under: "order-of-service-2026-12-06.pdf".
String planPdfName(String day) => 'order-of-service-$day.pdf';
