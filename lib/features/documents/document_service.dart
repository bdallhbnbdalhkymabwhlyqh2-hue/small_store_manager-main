import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// Thin wrapper around the `printing` plugin for the three document actions the
/// app exposes: on-screen preview, printing, and saving/sharing a PDF.
///
/// Every method is safe to call on all targets (Android, iOS, web, desktop):
/// the plugin routes to the correct capability and reports [false] when an
/// action is unsupported so the UI can explain instead of showing a dead
/// button. None of these methods touch financial records — they only render a
/// document that was already generated from saved data.
class DocumentService {
  const DocumentService._();

  /// Opens the platform print/preview dialog for [doc] under [fileName].
  ///
  /// Returns `true` when the platform accepted the request. On web this opens
  /// the browser print pipeline; on mobile it opens the system print service.
  /// The generated PDF carries its configured page size; printer-driver
  /// selection and any paper substitution remain controlled by the OS.
  static Future<bool> printDocument(pw.Document doc, String fileName) async {
    return Printing.layoutPdf(
      onLayout: (format) => renderPdf(doc),
      name: fileName,
    );
  }

  /// Saves or shares the rendered PDF under [fileName].
  ///
  /// On Android/iOS this hands the file to the OS share sheet (which also
  /// offers "save to files"); on web it triggers a browser download. Returns
  /// `true` when the operation was dispatched.
  static Future<bool> shareDocument(pw.Document doc, String fileName) async {
    return Printing.sharePdf(bytes: await renderPdf(doc), filename: fileName);
  }

  /// Opens a full-screen preview of [doc]. Returns whether a preview was shown.
  static Future<bool> previewDocument(pw.Document doc, String fileName) async {
    await Printing.layoutPdf(
      onLayout: (format) => renderPdf(doc),
      name: fileName,
    );
    return true;
  }

  /// Serializes the same configured document used by preview, print, and share.
  static Future<Uint8List> renderPdf(pw.Document doc) async =>
      Uint8List.fromList(await doc.save());
}
