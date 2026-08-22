import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:local_auth/local_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/constants/app_constants.dart';

class SecurityService {
  SecurityService._();
  static final SecurityService instance = SecurityService._();

  final LocalAuthentication _auth = LocalAuthentication();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  String _hashPin(String pin) {
    final bytes = utf8.encode(pin);
    return sha256.convert(bytes).toString();
  }

  Future<bool> canAuthenticateWithBiometrics() async {
    try {
      final bool canAuthenticateWithBiometrics = await _auth.canCheckBiometrics;
      final bool canAuthenticate = canAuthenticateWithBiometrics || await _auth.isDeviceSupported();
      return canAuthenticate;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateWithBiometrics() async {
    try {
      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: 'Authenticate to unlock Budget Boss',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      return didAuthenticate;
    } catch (_) {
      return false;
    }
  }

  Future<void> savePin(String pin) async {
    await _secureStorage.write(key: AppConstants.keyPin, value: _hashPin(pin));
  }

  Future<bool> verifyPin(String pin) async {
    final savedPin = await _secureStorage.read(key: AppConstants.keyPin);
    return savedPin == _hashPin(pin);
  }

  Future<void> clearPin() async {
    await _secureStorage.delete(key: AppConstants.keyPin);
  }

  Future<bool> hasPin() async {
    final savedPin = await _secureStorage.read(key: AppConstants.keyPin);
    return savedPin != null && savedPin.isNotEmpty;
  }
}
