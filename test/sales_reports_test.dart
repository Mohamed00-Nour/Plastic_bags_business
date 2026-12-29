import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store_manager/data/repositories/tithe_repository.dart';
import 'package:store_manager/features/dashboard/bloc/dashboard_bloc.dart';
import 'package:store_manager/features/dashboard/bloc/dashboard_event.dart';
import 'package:store_manager/features/dashboard/bloc/dashboard_state.dart';

import 'support/memory_firestore.dart';

void main() {
  late MemoryFirestore store;

  final october = Timestamp.fromDate(DateTime(2026, 10, 20));
  final november = Timestamp.fromDate(DateTime(2026, 11, 5));

  /// 10 bags sold for 100 (cost 60) in October, typed in in November.
  setUp(() {
    store = MemoryFirestore();
    store.documents['products/p1'] = {
      'name': 'Bag',
      'price': 10.0,
      'costPrice': 6.0,
      'stockQuantity': 10.0,
      'isActive': true,
    };
    store.documents['sales_invoices/i1'] = {
      'items': [
        {'productId': 'p1', 'quantity': 10, 'price': 10.0},
      ],
      'totalAmount': 100.0,
      'paidAmount': 100.0,
      'date': october,
      'createdAt': november,
    };
  });

  void addReturn(num quantity, {double refund = 0, Timestamp? date}) {
    store.documents['return_invoices/r1'] = {
      'items': [
        {'productId': 'p1', 'quantity': quantity, 'price': 10.0},
      ],
      'totalAmount': quantity * 10.0,
      'paidAmount': refund,
      'date': date ?? october,
      'createdAt': november,
    };
  }

  Future<DashboardLoaded> dashboard(DashboardEvent event) async {
    final bloc = DashboardBloc(firestore: store);
    addTearDown(bloc.close);
    bloc.add(event);
    final state = await bloc.stream.firstWhere((s) => s is! DashboardLoading);
    return state as DashboardLoaded;
  }

  final all = DashboardFilterChanged(DashboardDateRange.all);

  test('returning everything brings the profit back to 0', () async {
    addReturn(10, refund: 100);

    final state = await dashboard(all);
    expect(state.totalProfit, 0.0);
    expect(state.totalReturnsAmount, 100.0);
    expect(state.totalCashCollected, 0.0);

    final tithe = await TitheRepository(
      firestore: store,
    ).calculateTitheFinancials();
    expect(tithe.totalAllTimeProfit, 0.0);
  });

  test('a part return only cancels its own profit', () async {
    addReturn(2.5, refund: 5);

    final state = await dashboard(all);
    expect(state.totalProfit, 30.0);
    expect(state.totalCashCollected, 95.0);

    final tithe = await TitheRepository(
      firestore: store,
    ).calculateTitheFinancials();
    expect(tithe.monthlyProfit, {'2026-10': 30.0});
    expect(tithe.totalAllTimeTithe, 3.0);
  });

  test('kilograms sold, less returns, follow the selected period', () async {
    // 2.5 + 1.25 kg on one invoice in September; 4 kg returned in October.
    store.documents['sales_invoices/i2'] = {
      'items': [
        {'productId': 'p1', 'quantity': 2.5, 'price': 10.0},
        {'productId': 'p2', 'quantity': '1.25', 'price': 10.0},
      ],
      'totalAmount': 37.5,
      'date': Timestamp.fromDate(DateTime(2026, 9, 3)),
      'createdAt': november,
    };
    addReturn(4);

    expect((await dashboard(all)).totalKgSold, 9.75);
    Future<double> month(int m) async =>
        (await dashboard(
          DashboardCustomRangeChanged(
            start: DateTime(2026, m),
            end: DateTime(2026, m, 28),
          ),
        )).totalKgSold;
    expect(await month(9), 3.75);
    expect(await month(10), 6.0);
    expect(await month(11), 0.0);
  });

  test('invoices and returns count in the month of their own date', () async {
    addReturn(5, date: Timestamp.fromDate(DateTime(2026, 9, 3)));

    final tithe = await TitheRepository(
      firestore: store,
    ).calculateTitheFinancials();
    expect(tithe.monthlyProfit, {'2026-10': 40.0, '2026-09': -20.0});

    final november = await dashboard(
      DashboardCustomRangeChanged(start: DateTime(2026, 11), end: DateTime(2026, 11, 30)),
    );
    expect(november.totalSalesRevenue, 0.0);
    expect(november.totalReturnsAmount, 0.0);
    final october = await dashboard(
      DashboardCustomRangeChanged(start: DateTime(2026, 10), end: DateTime(2026, 10, 31)),
    );
    expect(october.totalSalesRevenue, 100.0);
    expect(october.monthlySalesRevenue.keys, ['2026-10']);
  });
}
