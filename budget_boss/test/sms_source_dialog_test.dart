import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:budget_boss/screens/settings/sms_source_dialog.dart';
import 'package:budget_boss/services/sms_source_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'specific SIM can be selected in a compact dialog, even with same carrier',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const permissionChannel = MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      const simChannel = MethodChannel('budget_boss/sim');
      messenger.setMockMethodCallHandler(permissionChannel, (call) async {
        if (call.method == 'checkPermissionStatus') return 1;
        if (call.method == 'requestPermissions') return {8: 1};
        return null;
      });
      messenger.setMockMethodCallHandler(
        simChannel,
        (call) async => [
          {'id': 17, 'slotIndex': 0, 'carrier': 'MTN'},
          {'id': 42, 'slotIndex': 1, 'carrier': 'MTN'},
        ],
      );
      addTearDown(() {
        messenger.setMockMethodCallHandler(permissionChannel, null);
        messenger.setMockMethodCallHandler(simChannel, null);
      });
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await chooseSmsSource(context);
                  },
                  child: const Text('Choose SMS source'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Choose SMS source'));
      await tester.pumpAndSettle();
      expect(find.text('All SIMs'), findsOneWidget);
      await tester.ensureVisible(find.text('Choose individual SIM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose individual SIM'));
      await tester.pumpAndSettle();
      expect(find.text('SIM 1 • MTN'), findsOneWidget);
      expect(find.text('SIM 2 • MTN'), findsOneWidget);
      await tester.ensureVisible(find.text('SIM 2 • MTN'));
      await tester.tap(find.text('SIM 2 • MTN'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save source'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      final selection = await SmsSourceService.instance.readSelection();
      expect(selection.subscriptionId, 42);
      expect(selection.accepts(17), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
