import 'package:budget_boss/core/theme/app_theme.dart';
import 'package:budget_boss/models/budget.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/screens/analytics/analytics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

class _InsightFixture extends AppProvider {
  final now = DateTime.now();
  @override
  bool get isLoading => false;

  @override
  List<Transaction> get transactions => [
    Transaction(
      id: 'income',
      date: now,
      amount: 100,
      type: TransactionType.credit,
      categoryId: 'income',
      merchant: 'Income',
      provider: MomoProvider.mtn,
      smsSubscriptionId: 1,
    ),
    Transaction(
      id: 'expense',
      date: now,
      amount: 8,
      type: TransactionType.debit,
      categoryId: 'food',
      merchant: 'Lunch',
      provider: MomoProvider.vodafone,
      smsSubscriptionId: 2,
    ),
    Transaction(
      id: 'refund',
      date: now,
      amount: 20,
      type: TransactionType.credit,
      kind: TransactionKind.refund,
      categoryId: 'refund',
      impactCategoryId: 'other',
      impactMerchant: 'Refunded shop',
      merchant: 'Refund',
      provider: MomoProvider.vodafone,
      smsSubscriptionId: 2,
    ),
  ];

  @override
  List<Budget> get budgets => [
    Budget(
      id: 'food-budget',
      categoryId: 'food',
      amount: 10,
      period: BudgetPeriod.monthly,
      startDate: now.subtract(const Duration(days: 1)),
      endDate: now.add(const Duration(days: 10)),
    ),
  ];
}

void main() {
  testWidgets('insights, signed refund chart and budget warnings fit compact phones',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    GoogleFonts.config.allowRuntimeFetching = false;
    final provider = _InsightFixture();
    await tester.pumpWidget(ChangeNotifierProvider<AppProvider>.value(
      value: provider,
      child: MaterialApp(theme: AppTheme.lightTheme,
          home: const Scaffold(body: AnalyticsScreen())),
    ));
    await tester.runAsync(() async => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    final scrollable = find.byType(Scrollable).first;

    await tester.scrollUntilVisible(find.text('Smart Insights'), 250,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('Savings rate'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Net refunds and reversals'), 250,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('At risk of exceeding budget'), 250,
        scrollable: scrollable);
    await tester.pumpAndSettle();
    expect(find.text('At risk of exceeding budget'), findsOneWidget);
    expect(tester.takeException(), isNull);

    provider.selectWallet(const WalletKey.carrier(MomoProvider.vodafone));
    await tester.pumpAndSettle();
    // A global budget must not appear to have a per-wallet warning.
    expect(find.text('At risk of exceeding budget'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    provider.dispose();
  });
}
