import 'package:budget_boss/models/category.dart';
import 'package:budget_boss/models/recurring.dart';
import 'package:budget_boss/providers/app_provider.dart';
import 'package:budget_boss/services/recurring_service.dart';
import 'package:budget_boss/screens/recurring/recurring_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Provider extends AppProvider {
  @override
  List<Category> get categories => [
    Category(id: 'cat_1', name: 'Housing', icon: 'home', color: 0xff000000),
  ];
  @override
  Future<void> refreshDashboard() async => notifyListeners();
}

class _Service extends RecurringService {
  final List<RecurringTemplate> saved = [];
  @override
  Future<void> addTemplate(RecurringTemplate template) async => saved.add(template);
  @override
  Future<RecurringSchedule> schedule({DateTime? now, int horizonDays = 30}) async =>
      RecurringSchedule(
        templates: List.of(saved),
        due: [for (final item in saved) RecurringOccurrence(item, item.firstDueDate)],
        upcoming: const [],
        history: const [],
      );
}

void main() {
  testWidgets('add recurring schedule on a compact phone without posting an expense', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final provider = _Provider();
    final service = _Service();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppProvider>.value(
        value: provider,
        child: MaterialApp(home: RecurringScreen(service: service)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Recurring payments'), findsOneWidget);
    await tester.tap(find.text('Add schedule'));
    await tester.pumpAndSettle();
    expect(find.text('Add recurring schedule'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('recurring-name')), 'Fictional rent');
    await tester.enterText(find.byKey(const Key('recurring-amount')), '50');
    await tester.ensureVisible(find.byKey(const Key('recurring-category')));
    await tester.tap(find.byKey(const Key('recurring-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Housing').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save schedule'));
    await tester.pumpAndSettle();
    expect(service.saved.single.amountMinor, 5000);
    expect(find.text('1 due • 0 upcoming'), findsOneWidget);
    expect(provider.transactions, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
