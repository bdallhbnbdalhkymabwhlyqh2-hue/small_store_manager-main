import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../settings/domain/print_settings.dart';
import '../settings/domain/store_profile.dart';
import 'document_theme.dart';

/// White colour alias, kept local to avoid importing Flutter Material here.
final PdfColor _white = PdfColor.fromInt(0xFFFFFFFF);

/// Reusable A4 building blocks shared by reports and invoices.
///
/// Keeping the layout here means every document type inherits identical
/// typography, margins, table styling, and page furniture, while sales and
/// purchase invoices supply their own titles and columns.
class DocumentBuilder {
  const DocumentBuilder._();

  static final double contentWidth =
      PdfPageFormat.a4.width - (DocumentTheme.margin * 2);

  /// A document title bar: optional store name, then the document title.
  static pw.Widget titleBlock({
    required String title,
    StoreProfile? store,
    PrintSettings settings = PrintSettings.defaults,
  }) {
    final identity = store ?? StoreProfile.empty;
    final hasVisibleIdentity =
        (settings.showStoreName && identity.name.trim().isNotEmpty) ||
        (settings.showStorePhone && identity.phone.trim().isNotEmpty) ||
        (settings.showStoreAddress && identity.address.trim().isNotEmpty);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        if (settings.showStoreName && identity.name.trim().isNotEmpty)
          pw.Text(identity.name.trim(), style: DocumentTheme.boldFor(settings)),
        if (settings.showStorePhone && identity.phone.trim().isNotEmpty)
          pw.Text(
            identity.phone.trim(),
            style: DocumentTheme.smallFor(settings),
          ),
        if (settings.showStoreAddress && identity.address.trim().isNotEmpty)
          pw.Text(
            identity.address.trim(),
            style: DocumentTheme.smallFor(settings),
          ),
        if (hasVisibleIdentity)
          pw.SizedBox(height: DocumentTheme.spacing(settings, 2)),
        pw.Text(title, style: DocumentTheme.titleFor(settings)),
        pw.SizedBox(height: DocumentTheme.spacing(settings, 4)),
        pw.Container(height: 2, color: DocumentTheme.navy),
        pw.SizedBox(height: DocumentTheme.spacing(settings, 10)),
      ],
    );
  }

  /// A two-column metadata block (label then value).
  static pw.Widget metadata(
    List<(String, String)> pairs, {
    PrintSettings settings = PrintSettings.defaults,
  }) {
    final rows = <pw.Widget>[];
    for (final pair in pairs) {
      if (DocumentTheme.isThermal(settings)) {
        rows.add(
          pw.Padding(
            padding: pw.EdgeInsets.only(
              bottom: DocumentTheme.spacing(settings, 3),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Text(pair.$1, style: DocumentTheme.smallFor(settings)),
                pw.Text(pair.$2, style: DocumentTheme.baseFor(settings)),
              ],
            ),
          ),
        );
        continue;
      }
      rows.add(
        pw.Padding(
          padding: pw.EdgeInsets.symmetric(
            vertical: DocumentTheme.spacing(settings, 1.5),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Text(
                  '${pair.$1}: ',
                  style: DocumentTheme.smallFor(settings),
                ),
              ),
              pw.Expanded(
                child: pw.Text(
                  pair.$2,
                  style: pw.TextStyle(
                    font: DocumentTheme.base.font,
                    fontSize: DocumentTheme.smallFontSizeFor(settings),
                    color: DocumentTheme.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  /// An itemised table whose header repeats on every page.
  ///
  /// [widths] are relative column weights. Cells use [DocumentTheme] styles; the
  /// header is a dark band with white bold text for legibility on paper.
  static pw.Widget itemsTable({
    required List<String> headers,
    required List<List<String>> rows,
    required List<int> widths,
    List<pw.Alignment>? aligns,
    PrintSettings settings = PrintSettings.defaults,
  }) {
    return pw.TableHelper.fromTextArray(
      border: pw.TableBorder.all(color: DocumentTheme.border, width: 0.5),
      headerStyle: pw.TextStyle(
        font: DocumentTheme.bold.font,
        fontSize: DocumentTheme.smallFontSizeFor(settings),
        color: _white,
        fontWeight: pw.FontWeight.bold,
      ),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.blueGrey800),
      headerAlignment: pw.Alignment.topRight,
      cellStyle: pw.TextStyle(
        font: DocumentTheme.base.font,
        fontSize: DocumentTheme.smallFontSizeFor(settings),
        color: DocumentTheme.ink,
      ),
      cellAlignments: aligns != null
          ? {for (var i = 0; i < aligns.length; i++) i: aligns[i]}
          : null,
      rowDecoration: const pw.BoxDecoration(),
      oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      headers: headers,
      data: rows,
      columnWidths: {
        for (var i = 0; i < widths.length; i++)
          i: pw.FlexColumnWidth(widths[i].toDouble()),
      },
      cellHeight: DocumentTheme.spacing(settings, 20),
    );
  }

  /// A wrapped, stacked record for narrow thermal layouts.
  static pw.Widget stackedRecord(
    List<(String, String)> fields, {
    required PrintSettings settings,
  }) => pw.Container(
    width: double.infinity,
    margin: pw.EdgeInsets.only(bottom: DocumentTheme.spacing(settings, 5)),
    padding: pw.EdgeInsets.all(DocumentTheme.spacing(settings, 6)),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: DocumentTheme.border, width: 0.5),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < fields.length; index++) ...[
          if (index > 0)
            pw.SizedBox(height: DocumentTheme.spacing(settings, 2)),
          pw.Text(fields[index].$1, style: DocumentTheme.smallFor(settings)),
          pw.Text(
            fields[index].$2,
            style: index == 0
                ? DocumentTheme.boldFor(settings)
                : DocumentTheme.baseFor(settings),
          ),
        ],
      ],
    ),
  );

  /// A section heading sized with the selected document typography.
  static pw.Widget sectionHeading(
    String title, {
    PrintSettings settings = PrintSettings.defaults,
  }) => pw.Padding(
    padding: pw.EdgeInsets.only(bottom: DocumentTheme.spacing(settings, 4)),
    child: pw.Text(
      title,
      style: DocumentTheme.boldFor(settings).copyWith(
        fontSize: DocumentTheme.baseFontSizeFor(settings) * 1.15,
        color: DocumentTheme.navy,
      ),
    ),
  );

  /// A right-aligned totals block, with optional emphasis on one line.
  static pw.Widget totals(
    List<(String, String)> lines, {
    int? emphasizedIndex,
    Set<int> emphasizedIndices = const <int>{},
    PrintSettings settings = PrintSettings.defaults,
  }) {
    final rows = <pw.Widget>[];
    for (var i = 0; i < lines.length; i++) {
      final emphasized = emphasizedIndices.contains(i) || i == emphasizedIndex;
      final verticalPadding = DocumentTheme.spacing(settings, 3);
      final horizontalPadding = DocumentTheme.spacing(settings, 8);
      final labelStyle = emphasized
          ? DocumentTheme.boldFor(settings)
          : DocumentTheme.baseFor(settings);
      final valueStyle = emphasized
          ? DocumentTheme.boldFor(settings)
          : DocumentTheme.baseFor(settings);
      rows.add(
        pw.Container(
          padding: pw.EdgeInsets.symmetric(
            vertical: verticalPadding,
            horizontal: horizontalPadding,
          ),
          decoration: emphasized
              ? pw.BoxDecoration(color: DocumentTheme.bandFill)
              : null,
          child: DocumentTheme.isThermal(settings)
              ? pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    pw.Text(
                      lines[i].$1,
                      style: DocumentTheme.smallFor(settings),
                    ),
                    pw.Text(lines[i].$2, style: valueStyle),
                  ],
                )
              : pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(child: pw.Text(lines[i].$1, style: labelStyle)),
                    pw.Text(lines[i].$2, style: valueStyle),
                  ],
                ),
        ),
      );
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  /// A notes paragraph, omitted entirely when [text] is blank.
  static pw.Widget notes(
    String? text, {
    PrintSettings settings = PrintSettings.defaults,
  }) {
    final value = (text ?? '').trim();
    if (!settings.showNotes || value.isEmpty) return pw.SizedBox();
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.SizedBox(height: DocumentTheme.spacing(settings, 8)),
        pw.Text('ملاحظات:', style: DocumentTheme.boldFor(settings)),
        pw.SizedBox(height: DocumentTheme.spacing(settings, 2)),
        pw.Text(value, style: DocumentTheme.baseFor(settings)),
      ],
    );
  }

  /// A page footer with an optional left label and page numbering on the right.
  static pw.Widget footer(
    String? leftLabel, {
    required int pageNumber,
    required int pageCount,
    PrintSettings settings = PrintSettings.defaults,
  }) {
    return pw.Container(
      margin: pw.EdgeInsets.only(top: DocumentTheme.spacing(settings, 12)),
      padding: pw.EdgeInsets.only(top: DocumentTheme.spacing(settings, 6)),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: PdfColors.grey400, width: 0.5),
        ),
      ),
      child: DocumentTheme.isThermal(settings)
          ? pw.Center(
              child: pw.Text(
                'صفحة $pageNumber / $pageCount',
                style: DocumentTheme.smallFor(settings),
              ),
            )
          : pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                if (leftLabel != null && leftLabel.trim().isNotEmpty)
                  pw.Expanded(
                    child: pw.Text(
                      leftLabel,
                      style: DocumentTheme.smallFor(settings),
                      maxLines: 1,
                    ),
                  )
                else
                  pw.SizedBox(),
                pw.Text(
                  '$pageNumber / $pageCount',
                  style: DocumentTheme.smallFor(settings),
                ),
                pw.Text('صفحة ', style: DocumentTheme.smallFor(settings)),
              ],
            ),
    );
  }
}
