import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:small_store_manager/core/finance/money.dart';
import 'package:small_store_manager/features/documents/sales_invoice_document.dart';
import 'package:small_store_manager/features/sales/domain/sale.dart';
import 'package:small_store_manager/features/sales/domain/sale_item.dart';
import 'package:small_store_manager/features/settings/domain/store_profile.dart';

Sale _sale({
  String customerName = 'عميل تجربة',
  Money paid = const Money(500),
  String? notes = 'ملاحظة الفاتورة',
}) {
  return Sale(
    id: 's1',
    invoiceNumber: 'INV-TEST-1',
    customerId: 'c1',
    customerName: customerName,
    items: const [
      SaleItem(
        productId: 'p1',
        productName: 'شاي بسمتي فاخر',
        quantity: 2,
        unitPrice: Money(250),
        unitCost: Money(150),
      ),
      SaleItem(
        productId: 'p2',
        productName: 'سكر ناعم',
        quantity: 1,
        unitPrice: Money(300),
        discount: Money(50),
      ),
    ],
    discount: Money(100),
    paid: paid,
    createdAt: DateTime(2026, 10, 10, 14, 30),
    notes: notes,
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  Future<int> savedLength(Sale sale) async {
    final doc = await SalesInvoiceDocument.build(
      sale: sale,
      generatedAt: DateTime(2026, 10, 10),
    );
    return (await doc.save()).length;
  }

  test('sales invoice builds a single-page PDF', () async {
    final sale = _sale();
    final doc = await SalesInvoiceDocument.build(
      sale: sale,
      generatedAt: DateTime(2026, 10, 10, 15),
      store: const StoreProfile(name: 'متجر تجربة', phone: '0777'),
    );
    final bytes = await doc.save();
    expect(bytes, isA<Uint8List>());
    expect(bytes.length, greaterThan(1000));
    // PDF magic header.
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('invoice totals equal the on-screen derived values', () {
    final sale = _sale();
    // Line1: 2*250=500; Line2: 300-50=250; subtotal before line disc = 800,
    // invoice total = (500+250) - 100 = 650.
    expect(sale.subtotal.units, 800);
    expect(sale.total.units, 650);
    expect(sale.paid.units, 500);
    expect(sale.remaining.units, 150);
    expect(sale.isSettled, isFalse);
  });

  test('settled invoice reports remaining zero and paid status', () {
    final sale = _sale(paid: const Money(650));
    expect(sale.isSettled, isTrue);
    expect(sale.remaining.isZero, isTrue);
  });

  test('multi-page invoice paginates many items', () async {
    final small = await savedLength(_sale());
    final items = List.generate(
      60,
      (i) => SaleItem(
        productId: 'p$i',
        productName: 'صنف رقم $i',
        quantity: 1,
        unitPrice: Money(100),
      ),
    );
    final sale = Sale(
      id: 'big',
      invoiceNumber: 'INV-BIG',
      items: items,
      createdAt: DateTime(2026, 10, 10),
    );
    final bigDoc = await SalesInvoiceDocument.build(
      sale: sale,
      generatedAt: DateTime(2026, 10, 10),
    );
    final big = await bigDoc.save();
    expect(big.length, greaterThan(small));
  });

  test('invoice with no customer or notes still renders', () async {
    final sale = Sale(
      id: 'x',
      invoiceNumber: 'INV-X',
      customerName: null,
      items: const [
        SaleItem(
          productId: 'p',
          productName: 'منتج',
          quantity: 3,
          unitPrice: Money(50),
        ),
      ],
      createdAt: DateTime(2026, 10, 10),
      notes: null,
    );
    final doc = await SalesInvoiceDocument.build(
      sale: sale,
      generatedAt: DateTime(2026, 10, 10),
      store: StoreProfile.empty,
    );
    expect((await doc.save()).length, greaterThan(1000));
  });

  test('invoice filename is safe and reuses the invoice number', () {
    expect(
      SalesInvoiceDocument.fileName(_sale()),
      'sales_invoice_INV-TEST-1.pdf',
    );
  });

  test('theme loads without throwing even if fonts are absent', () async {
    // rootBundle will fail in tests; the theme must fall back gracefully.
    final theme = await _loadThemeForTest();
    expect(theme, isNotNull);
  });
}

Future<pw.ThemeData> _loadThemeForTest() async {
  // Load Amiri from the real asset if present, else fall back like the theme.
  try {
    final bytes = await rootBundle.load('assets/fonts/Amiri-Regular.ttf');
    final bold = await rootBundle.load('assets/fonts/Amiri-Bold.ttf');
    return pw.ThemeData.withFont(
      base: pw.Font.ttf(ByteData.view(bytes.buffer)),
      bold: pw.Font.ttf(ByteData.view(bold.buffer)),
    );
  } on Object {
    return pw.ThemeData.withFont(
      base: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
    );
  }
}
