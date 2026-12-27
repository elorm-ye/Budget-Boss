import 'dart:convert';
import 'dart:math';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:local_auth/local_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/constants/app_constants.dart';

class SecurityService {
  SecurityService._();
  static final SecurityService instance = SecurityService._();

  final LocalAuthentication _auth = LocalAuthentication();
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  bool _authenticating = false;
  bool get isAuthenticating => _authenticating;

  static bool _validPin(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);

  /// PBKDF2-HMAC-SHA256 with independently generated salts. The PIN hash is
  /// also stored in Android's encrypted secure storage.
  static String _derivePin(String pin, List<int> salt) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final derived = Uint8List.fromList(u);
    for (var i = 1; i < 120000; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < derived.length; j++) {
        derived[j] ^= u[j];
      }
    }
    return base64Encode(derived);
  }

  static bool _same(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<bool> canAuthenticateWithBiometrics() async {
    try {
      return await _auth.canCheckBiometrics &&
          (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticateWithBiometrics() async {
    if (_authenticating) return false;
    _authenticating = true;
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
    } finally {
      _authenticating = false;
    }
  }

  Future<void> savePin(String pin) async {
    if (!_validPin(pin)) throw ArgumentError('A four-digit PIN is required.');
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await Isolate.run(() => _derivePin(pin, salt));
    await _secureStorage.write(
      key: AppConstants.keyPin,
      value: 'v2:${base64Encode(salt)}:$hash',
    );
  }

  Future<bool> verifyPin(String pin) async {
    if (!_validPin(pin)) return false;
    try {
      final saved = await _secureStorage.read(key: AppConstants.keyPin);
      if (saved == null) return false;
      final parts = saved.split(':');
      if (parts.length == 3 && parts[0] == 'v2') {
        final salt = base64Decode(parts[1]);
        final hash = await Isolate.run(() => _derivePin(pin, salt));
        return _same(hash, parts[2]);
      }
      // Preserve existing installs; migrate an old SHA-256 hash only after a
      // successful PIN entry.
      final legacy = sha256.convert(utf8.encode(pin)).toString();
      if (!_same(legacy, saved)) return false;
      await savePin(pin);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearPin() async {
    await _secureStorage.delete(key: AppConstants.keyPin);
  }

  Future<bool> hasPin() async {
    final savedPin = await _secureStorage.read(key: AppConstants.keyPin);
    return savedPin != null && savedPin.isNotEmpty;
  }
}
