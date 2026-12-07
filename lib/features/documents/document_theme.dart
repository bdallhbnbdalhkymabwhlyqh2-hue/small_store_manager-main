import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../settings/domain/print_settings.dart';

/// Shared styling for every printable document (reports and invoices).
///
/// Printed output is always optimised for paper: white background, high-contrast
/// black/near-black text, and the brand navy reserved for headings and rules.
/// There is deliberately no dark background anywhere in a document.
///
/// Arabic is rendered with an embedded Amiri subset and the package's built-in
/// Bidi + Arabic shaping, so text joins and orders correctly for RTL.
class DocumentTheme {
  const DocumentTheme._();

  /// Brand navy, reused from the app theme for headings and rules.
  static final PdfColor navy = PdfColor.fromInt(0xFF17324D);

  /// Body text colour — near-black for crisp printing.
  static final PdfColor ink = PdfColor.fromInt(0xFF182433);

  /// Muted text for metadata and secondary labels.
  static final PdfColor muted = PdfColor.fromInt(0xFF596779);

  /// Table header / banding fill.
  static final PdfColor bandFill = PdfColor.fromInt(0xFFEFF3F7);

  /// Hairline rule and border colour.
  static final PdfColor border = PdfColor.fromInt(0xFFC7D0DA);

  /// Danger colour for outstanding balances.
  static final PdfColor danger = PdfColor.fromInt(0xFFB42318);

  static const double margin = 28;
  static const double baseFontSize = 11;
  static const double smallFontSize = 9;
  static const double _thermalPageHeight = 300 * PdfPageFormat.mm;

  static pw.Font? _regular;
  static pw.Font? _bold;

  /// Loads and caches the embedded Arabic fonts.
  ///
  /// Falls back to the package's built-in Helvetica if the asset is missing, so
  /// a document still builds (Latin text remains correct) rather than throwing.
  static Future<pw.ThemeData> loadTheme() async {
    if (_regular != null && _bold != null) {
      return pw.ThemeData.withFont(base: _regular!, bold: _bold!);
    }
    try {
      final regularBytes = await rootBundle.load(
        'assets/fonts/Amiri-Regular.ttf',
      );
      final boldBytes = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
      _regular = pw.Font.ttf(ByteData.view(regularBytes.buffer));
      _bold = pw.Font.ttf(ByteData.view(boldBytes.buffer));
    } on Object {
      // Keep Helvetica so a document can still be produced.
      _regular ??= pw.Font.helvetica();
      _bold ??= pw.Font.helveticaBold();
    }
    return pw.ThemeData.withFont(base: _regular!, bold: _bold!);
  }

  /// The base Arabic-capable text style.
  static pw.TextStyle get base =>
      pw.TextStyle(font: _regular, fontSize: baseFontSize, color: ink);

  /// Bold Arabic-capable style for headings and totals.
  static pw.TextStyle get bold =>
      pw.TextStyle(font: _bold, fontSize: baseFontSize, color: ink);

  /// Small muted style for metadata.
  static pw.TextStyle get small =>
      pw.TextStyle(font: _regular, fontSize: smallFontSize, color: muted);

  /// Whether the selected format uses a receipt-style narrow layout.
  static bool isThermal(PrintSettings settings) =>
      settings.paperSize == PrintPaperSize.thermal80 ||
      settings.paperSize == PrintPaperSize.thermal58;

  /// Whether this is the compact A5 invoice format.
  static bool isA5(PrintSettings settings) =>
      settings.paperSize == PrintPaperSize.a5;

  /// Returns an actual page size for the selected paper.
  ///
  /// The PDF package exposes roll57/roll80 with infinite height, while its
  /// MultiPage layout requires finite dimensions. Thermal PDFs therefore use
  /// the exact configured width and finite 300 mm receipt segments.
  static PdfPageFormat pageFormat(PrintSettings settings) {
    final format = switch (settings.paperSize) {
      PrintPaperSize.a4 => PdfPageFormat(
        210 * PdfPageFormat.mm,
        297 * PdfPageFormat.mm,
      ),
      PrintPaperSize.a5 => PdfPageFormat(
        148 * PdfPageFormat.mm,
        210 * PdfPageFormat.mm,
      ),
      PrintPaperSize.thermal80 => PdfPageFormat(
        80 * PdfPageFormat.mm,
        _thermalPageHeight,
      ),
      PrintPaperSize.thermal58 => PdfPageFormat(
        58 * PdfPageFormat.mm,
        _thermalPageHeight,
      ),
    };
    if (isThermal(settings)) return format;
    return settings.orientation == PrintPageOrientation.landscape
        ? format.landscape
        : format.portrait;
  }

  /// Converts the selected margin preset to PDF points.
  static double marginFor(PrintSettings settings) {
    if (isThermal(settings)) {
      return switch (settings.margins) {
        PrintMarginSize.narrow => 7,
        PrintMarginSize.normal => 12,
        PrintMarginSize.wide => 18,
      };
    }
    return switch (settings.margins) {
      PrintMarginSize.narrow => 14,
      PrintMarginSize.normal => margin,
      PrintMarginSize.wide => 42,
    };
  }

  /// Relative base font size after applying the user choice and paper width.
  static double baseFontSizeFor(PrintSettings settings) {
    final selectedScale = switch (settings.fontSize) {
      PrintFontSize.small => 0.82,
      PrintFontSize.medium => 1.0,
      PrintFontSize.large => 1.18,
    };
    final paperScale = isThermal(settings)
        ? 0.9
        : isA5(settings)
        ? 0.94
        : 1.0;
    return baseFontSize * selectedScale * paperScale;
  }

  /// Relative small font size used by metadata, labels, and footers.
  static double smallFontSizeFor(PrintSettings settings) =>
      (baseFontSizeFor(settings) * 0.82).clamp(7.0, 13.0).toDouble();

  /// Returns a vertical measurement scaled for density and narrow paper.
  static double spacing(PrintSettings settings, double comfortableValue) {
    final densityScale = settings.contentDensity == PrintContentDensity.compact
        ? 0.62
        : 1.0;
    final paperScale = isThermal(settings)
        ? 0.72
        : isA5(settings)
        ? 0.88
        : 1.0;
    return comfortableValue * densityScale * paperScale;
  }

  static pw.TextStyle baseFor(PrintSettings settings) => pw.TextStyle(
    font: _regular,
    fontSize: baseFontSizeFor(settings),
    color: ink,
  );

  static pw.TextStyle boldFor(PrintSettings settings) => pw.TextStyle(
    font: _bold,
    fontSize: baseFontSizeFor(settings),
    color: ink,
    fontWeight: pw.FontWeight.bold,
  );

  static pw.TextStyle smallFor(PrintSettings settings) => pw.TextStyle(
    font: _regular,
    fontSize: smallFontSizeFor(settings),
    color: muted,
  );

  static pw.TextStyle titleFor(PrintSettings settings) => pw.TextStyle(
    font: _bold,
    fontSize: baseFontSizeFor(settings) * 1.55,
    color: navy,
    fontWeight: pw.FontWeight.bold,
  );

  /// Formats an integer Rial amount with thousands separators and the Arabic
  /// symbol, e.g. `125,000 ر.ي`. Uses only integer maths.
  static String yer(num amount) {
    final negative = amount < 0;
    final whole = amount.abs().truncate();
    final digits = whole.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return '${negative ? '-' : ''}${buffer.toString()} ر.ي';
  }

  /// Formats a date as `YYYY/MM/DD`.
  static String date(DateTime value) =>
      '${value.year}/${value.month.toString().padLeft(2, '0')}/'
      '${value.day.toString().padLeft(2, '0')}';

  /// Formats a date and 24h time as `YYYY/MM/DD HH:MM`.
  static String dateTime(DateTime value) =>
      '${date(value)} ${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';
}
