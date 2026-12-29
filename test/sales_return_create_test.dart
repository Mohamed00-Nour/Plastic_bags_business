import 'package:flutter_test/flutter_test.dart';
import 'package:store_manager/services/client_invoice_balance_sync_service.dart';

import 'support/memory_firestore.dart';

void main() {
  late MemoryFirestore store;
  late ClientInvoiceBalanceSyncService service;

  setUp(() {
    store = MemoryFirestore();
    store.documents['clients/c1'] = {'name': 'Client', 'balance': 100.0};
    store.documents['products/p1'] = {'name': 'Bag', 'stockQuantity': 10.0};
    service = ClientInvoiceBalanceSyncService(firestore: store);
  });

  Future<SalesInvoiceCreationResult> save({
    double discount = 0,
    double refund = 0,
    String productId = 'p1',
  }) => service.processSalesReturn(
    clientId: 'c1',
    clientName: 'Client',
    clientPhone: '011',
    returnNumber: '1',
    returnedItems: [
      {'productId': productId, 'productName': 'Bag', 'quantity': 2.5},
    ],
    subtotal: 50,
    discount: discount,
    returnTotalAmount: 50 - discount,
    refundAmount: refund,
    returnDate: DateTime(2026, 11, 5),
  );

  double balance() => store.documents['clients/c1']!['balance'] as double;
  double stock() => store.documents['products/p1']!['stockQuantity'] as double;

  test('one save updates the return, stock, balance and number', () async {
    final result = await save(refund: 20);

    expect(result.previousBalance, 100.0);
    expect(result.balanceAfter, 70.0);
    expect(balance(), 70.0);
    expect(stock(), 12.5);

    final id = result.invoiceId;
    for (final path in ['return_invoices/$id', 'sales_returns/$id']) {
      final saved = store.documents[path]!;
      expect(saved['previousBalance'], 100.0);
      expect(saved['balanceAfter'], 70.0);
      expect(saved['remainingAmount'], 30.0);
      expect(saved['clientPhone'], '011');
    }
    expect(store.documents['invoice_numbers/return_1']!['documentId'], id);
    final log = store.documents.values.singleWhere(
      (d) => d['note'] == 'Sales return #1',
    );
    expect(log['stockBefore'], 10.0);
    expect(log['stockAfter'], 12.5);
  });

  test('impossible discounts and refunds are rejected, nothing saved', () async {
    for (final attempt in [
      () => save(refund: 51),
      () => save(refund: -1),
      () => save(discount: 51),
      () => save(discount: -1),
      () => save(discount: 10, refund: 41),
      () => save(refund: double.nan),
    ]) {
      await expectLater(attempt(), throwsA(isA<ArgumentError>()));
    }
    expect(store.documents, hasLength(2));
    expect(balance(), 100.0);
    expect(stock(), 10.0);
  });

  test('refunding the whole return in cash leaves the balance alone', () async {
    await save(refund: 50);
    expect(balance(), 100.0);
  });

  test('a deleted product does not block the return', () async {
    await save(productId: 'gone');
    expect(balance(), 50.0);
    expect(stock(), 10.0);
  });

  test('editing keeps the previous balance and updates the new one', () async {
    final id = (await save()).invoiceId;
    Future<void> edit(double refund) => service.updateSalesReturn(
      returnId: id,
      returnedItems: [
        {'productId': 'p1', 'productName': 'Bag', 'quantity': 2.5},
      ],
      subtotal: 50,
      discount: 0,
      returnTotalAmount: 50,
      refundAmount: refund,
      returnDate: DateTime(2026, 11, 5),
    );

    await edit(10);
    expect(store.documents['return_invoices/$id']!['previousBalance'], 100.0);
    expect(store.documents['return_invoices/$id']!['balanceAfter'], 60.0);
    expect(balance(), 60.0);

    await expectLater(edit(60), throwsA(isA<ArgumentError>()));
    expect(balance(), 60.0);
  });

  group('balance history rows', () {
    ClientBalanceRecord row(String invoiceId, {String type = 'payment'}) =>
        ClientBalanceRecord(
          id: 'row',
          type: type,
          invoiceId: invoiceId,
          amount: 50,
          timestamp: DateTime(2026, 11, 5),
        );

    Future<void> expectLocked(ClientBalanceRecord record) async {
      final before = balance();
      await expectLater(
        service.deleteBalanceRecord(clientId: 'c1', record: record),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        service.updateBalanceRecord(
          clientId: 'c1',
          oldRecord: record,
          newAmount: 5,
          newType: record.type,
        ),
        throwsA(isA<StateError>()),
      );
      expect(balance(), before);
    }

    test('of a saved return are locked', () async {
      final id = (await save()).invoiceId;
      final record = row(id, type: 'sales_return');
      expect(
        await service.balanceRecordSource(record),
        BalanceRecordSource.salesReturn,
      );
      await expectLocked(record);
    });

    test('of a saved invoice are locked', () async {
      store.documents['sales_invoices/i1'] = {'invoiceNumber': '1'};
      expect(
        await service.balanceRecordSource(row('i1')),
        BalanceRecordSource.salesInvoice,
      );
      await expectLocked(row('i1'));
    });

    test('added by hand, or left by a deleted document, stay editable', () async {
      for (final id in ['', 'deleted']) {
        store.documents['clients/c1/balanceHistory/row'] = {'amount': 50.0};
        await service.deleteBalanceRecord(clientId: 'c1', record: row(id));
        expect(
          store.documents.containsKey('clients/c1/balanceHistory/row'),
          isFalse,
        );
      }
    });
  });
}
