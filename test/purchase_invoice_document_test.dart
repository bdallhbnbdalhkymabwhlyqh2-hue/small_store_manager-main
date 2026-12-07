import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/documents/purchase_invoice_document.dart';
import 'package:small_store_manager/features/purchases/domain/purchase.dart';
import 'package:small_store_manager/features/purchases/domain/purchase_item.dart';
import 'package:small_store_manager/features/settings/domain/store_profile.dart';

Purchase _purchase({Money paid = const Money(400)}) {
  return Purchase(
    id: 'p1',
    invoiceNumber: 'PUR-TEST-1',
    supplierId: 'sup1',
    supplierName: 'مورد تجربة',
    items: const [
      PurchaseItem(
        productId: 'a',
        productName: 'أرز بسمتي',
        quantity: 2,
        unitCost: Money(200),
      ),
      PurchaseItem(
        productId: 'b',
        productName: 'زيت طبخ',
        quantity: 1,
        unitCost: Money(300),
        discount: Money(50),
      ),
    ],
    discount: Money(100),
    paid: paid,
    createdAt: DateTime(2026, 10, 10, 9, 15),
    notes: 'ملاحظة الشراء',
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  test('purchase invoice builds a valid PDF', () async {
    final doc = await PurchaseInvoiceDocument.build(
      purchase: _purchase(),
      generatedAt: DateTime(2026, 10, 10, 10),
      store: const StoreProfile(name: 'المخزن المركزي'),
    );
    final bytes = await doc.save();
    expect(bytes, isA<Uint8List>());
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(1000));
  });

  test('purchase totals equal derived values and use supplier terms', () {
    final purchase = _purchase();
    // subtotal before line disc = 400 + 300 = 700; total = (400 + 250) - 100 = 550.
    expect(purchase.subtotal.units, 700);
    expect(purchase.total.units, 550);
    expect(purchase.paid.units, 400);
    // Remaining owed to the supplier, not a customer receivable.
    expect(purchase.remaining.units, 150);
    expect(purchase.isSettled, isFalse);
  });

  test('fully paid purchase reports settled and zero remaining', () {
    final purchase = _purchase(paid: const Money(550));
    expect(purchase.isSettled, isTrue);
    expect(purchase.remaining.isZero, isTrue);
  });

  test('purchase invoice filename is safe and reuses the invoice number', () {
    expect(
      PurchaseInvoiceDocument.fileName(_purchase()),
      'purchase_invoice_PUR-TEST-1.pdf',
    );
  });

  test('empty purchase with no items and no supplier still renders', () async {
    final purchase = Purchase(
      id: 'e',
      invoiceNumber: 'PUR-EMPTY',
      supplierName: null,
      items: const [],
      createdAt: DateTime(2026, 10, 10),
      notes: null,
    );
    final doc = await PurchaseInvoiceDocument.build(
      purchase: purchase,
      generatedAt: DateTime(2026, 10, 10),
      store: StoreProfile.empty,
    );
    expect((await doc.save()).length, greaterThan(1000));
  });
}
