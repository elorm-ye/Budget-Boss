import 'package:budget_boss/core/theme/app_theme.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/screens/main_shell.dart';
import 'package:budget_boss/screens/onboarding/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'ui_audit_test.dart' show WalletUiFixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  test(
    'system palette stays blue with a brand fallback on older Android',
    () async {
      const channel = MethodChannel('budget_boss/theme');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      expect(await AppTheme.systemAccent(), AppColors.primary);
      for (final wallpaper in [Colors.orange, Colors.cyan, Colors.purple]) {
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => wallpaper.toARGB32(),
        );
        final color = await AppTheme.systemAccent();
        expect(HSLColor.fromColor(color).hue, inInclusiveRange(207, 233));
      }
    },
  );

  testWidgets('dark mode with reduced motion retains tabs and form controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final provider = WalletUiFixture();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const MainShell(),
        ),
      ),
    );
    await tester.runAsync(() async => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(find.text('Add Transaction'), findsWidgets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add Transaction').last);
    await tester.pumpAndSettle();
    expect(find.text('Add Transaction').last.hitTestable(), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    for (final label in ['Budgets', 'Goals', 'Analytics', 'Home']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: label);
    }
    expect(find.text('GH₵ 150.00'), findsOneWidget);
  });

  testWidgets('onboarding can skip or finish on a short phone', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var skipped = false;
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: OnboardingScreen(
          onSkip: () => skipped = true,
          onComplete: () => completed = true,
        ),
      ),
    );
    await tester.runAsync(() async => GoogleFonts.pendingFonts());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Skip'));
    expect(skipped, isTrue);
    for (int i = 0; i < 3; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Get Started'));
    expect(completed, isTrue);
  });
}
