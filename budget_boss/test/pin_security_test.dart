import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:budget_boss/core/constants/app_constants.dart';
import 'package:budget_boss/services/security_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('PIN hashing uses random salts, rejects invalid PIN, and migrates legacy hash', () async {
    FlutterSecureStorage.setMockInitialValues({
      AppConstants.keyPin: sha256.convert(utf8.encode('4826')).toString(),
    });
    final service = SecurityService.instance;
    const storage = FlutterSecureStorage();
    expect(await service.verifyPin('0000'), isFalse);
    expect(await service.verifyPin('4826'), isTrue);
    final first = await storage.read(key: AppConstants.keyPin);
    expect(first, startsWith('v2:'));
    expect(await service.verifyPin('4826'), isTrue);
    expect(await service.verifyPin('4825'), isFalse);
    await service.savePin('4826');
    final second = await storage.read(key: AppConstants.keyPin);
    expect(second, isNot(first));
    await expectLater(service.savePin('abc1'), throwsArgumentError);
    await service.clearPin();
    expect(await service.verifyPin('4826'), isFalse);
  });
}
