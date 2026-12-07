import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;

import 'document_service.dart';

/// A compact row of document actions (معاينة / طباعة / مشاركة).
///
/// Drop this into any invoice or report screen. Each button renders the already
/// built [document] on demand; none of them modify financial data. A brief
/// SnackBar explains when the platform does not support an action, so a button
/// never silently does nothing.
class DocumentActions extends StatelessWidget {
  const DocumentActions({
    required this.document,
    required this.fileName,
    super.key,
  });

  /// The already-generated PDF document to render.
  final pw.Document document;

  /// Safe, descriptive filename, e.g. `purchase_invoice_PUR-1.pdf`.
  final String fileName;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: () => _preview(context),
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('معاينة'),
        ),
        FilledButton.icon(
          onPressed: () => _print(context),
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('طباعة'),
        ),
        OutlinedButton.icon(
          onPressed: () => _share(context),
          icon: const Icon(Icons.ios_share, size: 18),
          label: const Text('مشاركة'),
        ),
      ],
    );
  }

  Future<void> _preview(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final handled = await DocumentService.previewDocument(document, fileName);
    if (!handled) _unsupported(messenger, 'المعاينة');
  }

  Future<void> _print(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final handled = await DocumentService.printDocument(document, fileName);
    if (!handled) _unsupported(messenger, 'الطباعة');
  }

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final handled = await DocumentService.shareDocument(document, fileName);
    if (!handled) _unsupported(messenger, 'المشاركة');
  }

  void _unsupported(ScaffoldMessengerState messenger, String action) {
    messenger.showSnackBar(
      SnackBar(content: Text('خدمة $action غير متاحة على هذا الجهاز حالياً.')),
    );
  }
}
