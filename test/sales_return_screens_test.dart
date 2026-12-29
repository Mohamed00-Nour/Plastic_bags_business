import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store_manager/screens/client_details_page.dart';
import 'package:store_manager/screens/sales_invoice_page.dart';
import 'package:store_manager/services/client_invoice_balance_sync_service.dart';
import 'package:store_manager/services/sales_invoice_image_service.dart';
import 'package:store_manager/services/whatsapp_invoice_share_service.dart';
import 'package:store_manager/widgets/invoice_action_dialog.dart';

import 'support/memory_firestore.dart';

void main() {
  late MemoryFirestore store;

  setUp(() {
    store = MemoryFirestore();
    store.documents['clients/c1'] = {
      'name': 'Client',
      'phone': '011',
      'balance': 100.0,
    };
    store.documents['products/p1'] = {
      'name': 'Bag',
      'price1': 10.0,
      'stockQuantity': 10.0,
    };
  });

  // Wide, because the test font is much wider than the real one.
  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(2400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );

  Map<String, dynamic> onlyReturn() =>
      store.documents.entries
          .singleWhere((e) => e.key.startsWith('return_invoices/'))
          .value;

  /// Opens the return form, picks the client and adds one bag.
  Future<void> startReturn(WidgetTester tester) async {
    await tester.tap(field('Search Client for Return *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Client').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_circle));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save & Export Sales Return (PDF)'));
    await tester.pumpAndSettle();
  }

  group('return form', () {
    testWidgets('quantity and custom price can be typed, and the form is '
        'cleared after saving', (tester) async {
      await open(tester, SalesInvoicePage(firestore: store));
      await tester.tap(find.widgetWithText(Tab, 'Sales Return'));
      await tester.pumpAndSettle();
      final opened = DateTime.now();
      await startReturn(tester);

      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Custom Price ✏️').last);
      await tester.pumpAndSettle();
      final price = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.prefixText == '\$',
      );
      await tester.enterText(price, '8');
      // The first field showing 1 is the return number.
      await tester.enterText(find.widgetWithText(TextField, '1').last, '2.5');
      await tester.enterText(field('Refunded Cash Amount (\$)'), '5');
      await tester.enterText(field('Return Reason / Notes'), 'torn');
      await tester.pumpAndSettle();
      await save(tester);

      final saved = onlyReturn();
      expect((saved['items'] as List).single['quantity'], 2.5);
      expect((saved['items'] as List).single['price'], 8.0);
      expect(saved['totalAmount'], 20.0);
      expect(saved['notes'], 'torn');
      // No date was picked, so it is the moment of saving, not of opening.
      expect(
        (saved['date'] as Timestamp).toDate().isAfter(opened),
        isTrue,
      );
      expect(store.documents['clients/c1']!['balance'], 85.0);
      expect(store.documents['products/p1']!['stockQuantity'], 12.5);

      // The preview shows the return's own number and credit.
      final preview = find.byType(InvoiceActionDialog);
      expect(preview, findsOneWidget);
      for (final text in [
        'Sales Return Saved',
        '#1',
        'Credit to Client Debt: \$15.00',
      ]) {
        expect(
          find.descendant(of: preview, matching: find.text(text)),
          findsOneWidget,
        );
      }
      Navigator.of(tester.element(preview)).pop();
      await tester.pumpAndSettle();

      // The next return does not get the old note.
      await startReturn(tester);
      await save(tester);
      final notes = [
        for (final e in store.documents.entries)
          if (e.key.startsWith('return_invoices/')) e.value['notes'],
      ];
      expect(notes, unorderedEquals(['torn', '']));
    });

    testWidgets('a wrong refund or discount is explained and not saved', (
      tester,
    ) async {
      await open(tester, SalesInvoicePage(firestore: store));
      await tester.tap(find.widgetWithText(Tab, 'Sales Return'));
      await tester.pumpAndSettle();
      await startReturn(tester);

      for (final (label, text, message) in [
        ('Refunded Cash Amount (\$)', '11', 'The refund must be'),
        ('Refunded Cash Amount (\$)', '-1', 'The refund must be'),
        ('Refunded Cash Amount (\$)', 'abc', 'The refund must be'),
        ('Return Discount (\$)', '11', 'The discount must be'),
      ]) {
        await tester.enterText(field(label), text);
        await tester.pump();
        await tester.tap(find.text('Save & Export Sales Return (PDF)'));
        await tester.pump();
        expect(find.textContaining(message), findsOneWidget, reason: text);
        ScaffoldMessenger.of(
          tester.element(find.byType(TabBarView)),
        ).clearSnackBars();
        await tester.pumpAndSettle();
        await tester.enterText(field(label), '0');
      }
      expect(
        store.documents.keys.where((k) => k.startsWith('return_invoices/')),
        isEmpty,
      );
      expect(store.documents['clients/c1']!['balance'], 100.0);
    });
  });

  testWidgets('editing a backdated invoice keeps its date', (tester) async {
    await open(
      tester,
      SalesInvoicePage(
        firestore: store,
        initialInvoiceData: {
          'id': 'i1',
          'invoiceNumber': '1',
          'clientId': 'c1',
          'clientName': 'Client',
          'items': <Map<String, dynamic>>[],
          'date': Timestamp.fromDate(DateTime(2026, 10, 3)),
          'createdAt': Timestamp.fromDate(DateTime(2026, 11, 5)),
        },
      ),
    );
    expect(find.text('2026/10/03'), findsOneWidget);
  });

  testWidgets('invoice history lists an invoice in its own month', (
    tester,
  ) async {
    final now = DateTime.now();
    Map<String, dynamic> invoice(String number, DateTime date) => {
      'invoiceNumber': number,
      'clientName': 'Client $number',
      'totalAmount': 1.0,
      'date': Timestamp.fromDate(date),
      'createdAt': Timestamp.now(),
    };
    store.documents['sales_invoices/a'] = invoice(
      '1',
      DateTime(now.year, now.month, 1),
    );
    store.documents['sales_invoices/b'] = invoice(
      '2',
      DateTime(now.year, now.month - 2, 1),
    );
    await open(tester, SalesInvoicePage(firestore: store));
    await tester.tap(find.text('Invoices History'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Client 1'), findsWidgets);
    expect(find.textContaining('Client 2'), findsNothing);
  });

  group('client page', () {
    Future<String> saveReturn({double refund = 0}) async {
      final result = await ClientInvoiceBalanceSyncService(
        firestore: store,
      ).processSalesReturn(
        clientId: 'c1',
        clientName: 'Client',
        returnNumber: '7',
        returnedItems: [
          {'productId': 'p1', 'productName': 'Bag', 'quantity': 1, 'price': 10},
        ],
        subtotal: 10,
        discount: 0,
        returnTotalAmount: 10,
        refundAmount: refund,
        returnDate: DateTime(2026, 11, 5),
      );
      return result.invoiceId;
    }

    testWidgets('shows a return after the client is renamed, not as a debt', (
      tester,
    ) async {
      await saveReturn();
      store.documents['clients/c1']!['name'] = 'New name';
      await open(tester, ClientDetailsPage(clientId: 'c1', firestore: store));
      await tester.tap(find.byType(Tab).at(1));
      await tester.pumpAndSettle();

      expect(find.text('#7'), findsOneWidget);
      expect(find.text('خُصم من رصيد العميل'), findsOneWidget);
      expect(find.text('آجل / متبقي'), findsNothing);
    });

    testWidgets('a balance row of a return can only be changed there', (
      tester,
    ) async {
      final id = await saveReturn();
      await open(tester, ClientDetailsPage(clientId: 'c1', firestore: store));
      await tester.tap(find.byType(Tab).at(2));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.textContaining('belongs to sales return #7'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(store.documents['clients/c1']!['balance'], 90.0);
      expect(
        store.documents.values.where((d) => d['invoiceId'] == id && d['type'] == 'sales_return'),
        hasLength(1),
      );
    });
  });

  group('shared text and image', () {
    final salesReturn = <String, dynamic>{
      'returnNumber': '7',
      'isReturn': true,
      'clientName': 'Client',
      'items': <Map<String, dynamic>>[],
      'subtotal': 50.0,
      'totalAmount': 50.0,
      'paidAmount': 20.0,
      'remainingAmount': 30.0,
      'previousBalance': 100.0,
      'balanceAfter': 70.0,
      'date': DateTime(2026, 11, 5),
    };

    test('WhatsApp message describes a return', () {
      final text = WhatsappInvoiceShareService.buildInvoiceMessage(salesReturn);
      expect(text, contains('مرتجع مبيعات رقم #7'));
      expect(text, contains('*إجمالي المرتجع:* \$50.00'));
      expect(text, contains('*المسترد نقداً للعميل:* \$20.00'));
      expect(text, contains('*المخصوم من رصيد العميل:* \$30.00'));
      expect(text, contains('*رصيد العميل بعد المرتجع:* \$70.00'));
      expect(text, isNot(contains('فاتورة')));
    });

    test('old returns without a known balance leave the balance out', () {
      final text = WhatsappInvoiceShareService.buildInvoiceMessage(
        {...salesReturn}
          ..remove('previousBalance')
          ..remove('balanceAfter'),
      );
      expect(text, isNot(contains('رصيد العميل السابق')));
      expect(text, isNot(contains('رصيد العميل بعد')));
    });

    test('invoices read as before', () {
      final text = WhatsappInvoiceShareService.buildInvoiceMessage({
        ...salesReturn,
        'invoiceNumber': '3',
        'isReturn': false,
        'balanceAfter': 130.0,
      });
      expect(text, contains('🧾 *فاتورة رقم #3*'));
      expect(text, contains('*المدفوع:* \$20.00'));
      expect(text, contains('*رصيد العميل بعد الفاتورة:* \$130.00'));
    });

    testWidgets('image shows the return and its own date', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InvoiceReceiptCard(
                invoiceData: salesReturn,
                pageItems: const [],
                currentPage: 1,
                totalPages: 1,
                isSalesInvoice: true,
              ),
            ),
          ),
        ),
      );
      expect(find.text('مرتجع مبيعات'), findsOneWidget);
      expect(find.text('#7'), findsOneWidget);
      expect(find.text('رصيد العميل بعد المرتجع:'), findsOneWidget);
      expect(find.textContaining('2026/11/05'), findsOneWidget);
    });
  });
}
