import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:store_manager/core/widgets/stats_card.dart';
import 'package:store_manager/features/auth/bloc/auth_bloc.dart';
import 'package:store_manager/features/auth/bloc/auth_state.dart';
import 'package:store_manager/features/dashboard/bloc/dashboard_bloc.dart';
import 'package:store_manager/features/dashboard/presentation/screens/dashboard_screen.dart';

import 'support/memory_firestore.dart';

class _SignedOut extends Fake implements AuthBloc {
  @override
  AuthState get state => AuthInitial();

  @override
  Stream<AuthState> get stream => const Stream.empty();
}

void main() {
  testWidgets('the card shows the kilograms of the selected period', (
    tester,
  ) async {
    // One column, as on a phone; wide because the test font is.
    tester.view.physicalSize = const Size(640, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = MemoryFirestore();
    Map<String, dynamic> invoice(double kg, DateTime date) => {
      'items': [
        {'productId': 'p1', 'quantity': kg, 'price': 1.0},
      ],
      'totalAmount': kg,
      'date': Timestamp.fromDate(date),
    };
    store.documents['sales_invoices/today'] = invoice(2.5, DateTime.now());
    store.documents['sales_invoices/old'] = invoice(1250, DateTime(2024, 5));
    store.documents['return_invoices/old'] = invoice(50, DateTime(2024, 6));

    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthBloc>.value(value: _SignedOut()),
          BlocProvider(create: (_) => DashboardBloc(firestore: store)),
        ],
        child: const MaterialApp(
          locale: Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: DashboardScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder inCard(String text) => find.descendant(
      of: find.widgetWithText(StatsCard, 'صافي الكمية المباعة'),
      matching: find.text(text),
    );
    expect(inCard('2.5 كجم'), findsOneWidget);

    await tester.ensureVisible(find.text('الكل'));
    await tester.tap(find.text('الكل'));
    await tester.pumpAndSettle();
    expect(inCard('1,202.5 كجم'), findsOneWidget);
  });
}
