import 'dart:io';
import 'package:budget_boss/services/app_update_service.dart';
import 'package:budget_boss/services/export_service.dart';
import 'package:budget_boss/services/security_service.dart';
import 'package:budget_boss/services/sms_parser_service.dart';
import 'package:budget_boss/core/constants/app_constants.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'six digits, persisted attempts, progressive delays and reset on success',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final service = SecurityService.instance;
      await service.savePin('012345');
      expect(await service.pinLength(), 6);
      final saved = (await storage.read(key: AppConstants.keyPin))!;
      FlutterSecureStorage.setMockInitialValues({
        AppConstants.keyPin: saved,
        'pinAttempts.v1': '4:0',
      });
      expect(await service.verifyPin('000000'), false);
      expect((await service.retryAt()).isAfter(DateTime.now()), true);
      final persisted = await storage.readAll();
      FlutterSecureStorage.setMockInitialValues(persisted);
      expect(await service.verifyPin('012345'), false);
      FlutterSecureStorage.setMockInitialValues({
        AppConstants.keyPin: saved,
        'pinAttempts.v1': '5:0',
      });
      final start = DateTime.now().millisecondsSinceEpoch;
      expect(await service.verifyPin('123456'), false);
      expect(
        (await service.retryAt()).millisecondsSinceEpoch - start,
        greaterThanOrEqualTo(60000),
      );
      FlutterSecureStorage.setMockInitialValues({
        AppConstants.keyPin: saved,
        'pinAttempts.v1': '6:0',
      });
      expect(await service.verifyPin('012345'), true);
      expect(await storage.read(key: 'pinAttempts.v1'), isNull);
    },
  );
  test('reject suspicious receipts and misleading senders', () {
    final parser = SmsParserService.instance;
    for (final text in [
      'OTP1234',
      'one-time password',
      'pending',
      'not successful',
      'processing',
      'rejected',
      'https://example.org',
      '\u202e',
      'GHS12',
    ]) {
      expect(
        parser.parseSms('You received GHS22 from A. $text', 'MTN'),
        isNull,
        reason: text,
      );
    }
    expect(parser.parseSms('You sent GHS20 to A.', 'M-T-N'), isNull);
    expect(
      parser.parseBalanceOnlyNotice(
        'Your wallet balance is GHS25. One time code 1234',
        'MTN',
      ),
      isNull,
    );
  });
  test('spreadsheet operators are text, including after whitespace', () {
    for (final cell in [
      '=2+2',
      '\t+1',
      ' -1',
      '@name',
      '\uFEFF=1',
      '\r1',
      '＋2',
    ]) {
      expect(ExportService.safeCell(cell), "'$cell");
    }
    expect(ExportService.safeCell('GHS 100'), 'GHS 100');
  });
  test('cache sweep only removes old exports in owned locations', () async {
    final root = Directory.systemTemp.createTempSync();
    addTearDown(() => root.deleteSync(recursive: true));
    final share = Directory('${root.path}/share_plus')..createSync();
    final old = File('${share.path}/budget_boss_statement.pdf')..createSync();
    final fresh = File('${root.path}/budget_boss_transactions.csv')
      ..createSync();
    final other = File('${root.path}/other.pdf')..createSync();
    for (final file in [old, other]) {
      file.setLastModifiedSync(
        DateTime.now().subtract(const Duration(hours: 1)),
      );
    }
    await ExportService.clean(root);
    expect(old.existsSync(), false);
    expect(other.existsSync() && fresh.existsSync(), true);
  });
  test(
    'reject lower versions even with higher builds, and same-size tampering',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final apk = File('${dir.path}/test.apk')..writeAsBytesSync([1, 2]);
      final update = AppUpdate(
        version: '1.3.2',
        build: 40,
        size: 2,
        sha256: sha256.convert([1, 2]).toString(),
        certificate: 'a' * 64,
        download: Uri(),
        notes: '',
      );
      expect(update.isNewerThan(InstalledApp('1.4.0', 27, 'a' * 64)), false);
      expect(await update.matchesFile(apk), true);
      apk.writeAsBytesSync([2, 1]);
      expect(await update.matchesFile(apk), false);
    },
  );
}
