import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:budget_boss/core/theme/app_theme.dart';
import 'package:budget_boss/models/transaction.dart';
import 'package:budget_boss/models/wallet.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/screens/main_shell.dart';
import 'package:budget_boss/screens/security/lock_screen.dart';

class UiFixture extends AppProvider {
  @override
  bool get isLoading => false;
  @override
  List<Transaction> get transactions {
    final now = DateTime.now();
    return [
      Transaction(
        id: 'one',
        amount: 20,
        type: TransactionType.debit,
        categoryId: 'cat_1',
        merchant: 'Current example',
        date: DateTime(now.year, now.month, 1),
      ),
      Transaction(
        id: 'two',
        amount: 50,
        type: TransactionType.debit,
        categoryId: 'cat_1',
        merchant: 'Last-month example',
        date: DateTime(now.year, now.month - 1, 1),
      ),
    ];
  }
}

class WalletUiFixture extends AppProvider {
  @override
  bool get isLoading => false;
  @override
  List<Transaction> get transactions {
    final now = DateTime.now();
    return [
      Transaction(
        id: 'mtn',
        amount: 20,
        type: TransactionType.credit,
        categoryId: 'cat_1',
        merchant: 'MTN sample',
        date: now,
        provider: MomoProvider.mtn,
        smsSubscriptionId: 17,
        balance: 100,
      ),
      Transaction(
        id: 'tcash',
        amount: 5,
        type: TransactionType.debit,
        categoryId: 'cat_1',
        merchant: 'Telecel sample',
        date: now,
        provider: MomoProvider.vodafone,
        smsSubscriptionId: 42,
        balance: 50,
      ),
    ];
  }
}

void main() {
  testWidgets(
    'main navigation works on a compact phone; date filters change totals',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      GoogleFonts.config.allowRuntimeFetching = false;
      final provider = UiFixture();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const MainShell(),
          ),
        ),
      );
      await tester.runAsync(() async {
        await GoogleFonts.pendingFonts();
      });
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Opening balance adds a row: scroll as a user would on a short phone.
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -180));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('See All'));
      await tester.pumpAndSettle();
      expect(find.text('See All').hitTestable(), findsOneWidget);
      await tester.tap(find.text('See All'));
      await tester.pumpAndSettle();
      expect(find.text('Transactions'), findsOneWidget);
      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('This Month'), findsOneWidget);
      expect(find.text('GH₵20'), findsWidgets);
      await tester.tap(find.text('Last Month'));
      await tester.pumpAndSettle();
      expect(find.text('GH₵50'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      provider.dispose();
    },
  );
  testWidgets(
    'wallet selector limits Home, Activity and Analytics on compact phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      GoogleFonts.config.allowRuntimeFetching = false;
      final provider = WalletUiFixture();
      await tester.pumpWidget(
        ChangeNotifierProvider<AppProvider>.value(
          value: provider,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const MainShell(),
          ),
        ),
      );
      await tester.runAsync(() async => GoogleFonts.pendingFonts());
      await tester.pumpAndSettle();
      expect(find.text('GH₵ 150.00'), findsOneWidget);
      expect(find.text('GH₵ 135.00'), findsOneWidget);
      expect(find.textContaining('MoMo opening balance'), findsOneWidget);
      await tester.tap(find.byKey(const Key('wallet-view-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telecel Cash').last);
      await tester.pumpAndSettle();
      expect(
        provider.selectedWallet,
        const WalletKey.carrier(MomoProvider.vodafone),
      );
      expect(find.text('GH₵ 50.00'), findsOneWidget);
      expect(find.text('GH₵ 55.00'), findsOneWidget);
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Telecel sample'), findsOneWidget);
      expect(find.text('MTN sample'), findsNothing);
      await tester.tap(find.text('Analytics'));
      await tester.pumpAndSettle();
      expect(find.text('GH₵5'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('wallet-view-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All Wallets').last);
      await tester.pumpAndSettle();
      expect(provider.selectedWallet, isNull);
      await tester.pumpWidget(const SizedBox());
      provider.dispose();
    },
  );

  testWidgets(
    'PIN-only lock does not offer biometrics and fits short screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: LockScreen(mode: LockScreenMode.verify)),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.fingerprint_rounded), findsNothing);
      expect(find.text('Enter PIN to Unlock'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
