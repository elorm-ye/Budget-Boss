import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:math';
import 'dart:isolate';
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

  static bool _validPin(String pin) =>
      RegExp(r'^(?:\d{4}|\d{6})$').hasMatch(pin);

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

  Future<bool> authenticateWithBiometrics() => _authenticate(true);
  Future<bool> authenticateDevice() => _authenticate(false);

  Future<bool> _authenticate(bool biometricOnly) async {
    if (_authenticating) return false;
    _authenticating = true;
    try {
      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: 'Authenticate to unlock Budget Boss',
        options: AuthenticationOptions(
          biometricOnly: biometricOnly,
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
    if (!_validPin(pin)) {
      throw ArgumentError('A four- or six-digit PIN is required.');
    }
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await Isolate.run(() => _derivePin(pin, salt));
    await _secureStorage.write(
      key: AppConstants.keyPin,
      value: '${pin.length == 6 ? 'v3' : 'v2'}:${base64Encode(salt)}:$hash',
    );
  }

  static const _attemptKey = 'pinAttempts.v1';
  bool _checking = false;

  Future<int> pinLength() async =>
      (await _secureStorage.read(
            key: AppConstants.keyPin,
          ))?.startsWith('v3:') ==
          true
      ? 6
      : 4;

  // The Android storage plugin uses apply(). Use a synchronous disk commit
  // on a background task queue for the non-secret throttle state instead.
  static const _vault = MethodChannel('budget_boss/vault');

  Future<void> _writeAttempts(String? value) async {
    if (Platform.isAndroid) {
      await _vault.invokeMethod<void>('setAttempts', value);
    } else {
      await _secureStorage.write(key: _attemptKey, value: value);
    }
  }

  Future<(int, DateTime)> _attempts() async {
    final value =
        (Platform.isAndroid
            ? await _vault.invokeMethod<String>('attempts')
            : await _secureStorage.read(key: _attemptKey)) ??
        '0:0';
    final parts = value.split(':');
    return (
      int.parse(parts.first),
      DateTime.fromMillisecondsSinceEpoch(int.parse(parts.last)),
    );
  }

  Future<DateTime> retryAt() async => (await _attempts()).$2;

  Future<bool> verifyPin(String pin) async {
    if (_checking || !_validPin(pin)) return false;
    _checking = true;
    try {
      final (count, deadline) = await _attempts();
      final now = DateTime.now();
      if (now.isBefore(deadline)) return false;
      // Reserve the attempt before expensive verification, including on process death.
      final next = count + 1;
      final delay = next < 5 ? 0 : min(900, 30 << min(5, next - 5));
      final until = now.add(Duration(seconds: delay)).millisecondsSinceEpoch;
      await _writeAttempts('$next:$until');
      if (!await _matches(pin)) return false;
      await _writeAttempts(null);
      return true;
    } catch (_) {
      return false;
    } finally {
      _checking = false;
    }
  }

  Future<bool> _matches(String pin) async {
    if (!_validPin(pin)) return false;
    try {
      final saved = await _secureStorage.read(key: AppConstants.keyPin);
      if (saved == null) return false;
      final parts = saved.split(':');
      if (parts.length == 3 && (parts[0] == 'v2' || parts[0] == 'v3')) {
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
    await _writeAttempts(null);
  }

  Future<bool> hasPin() async {
    final savedPin = await _secureStorage.read(key: AppConstants.keyPin);
    return savedPin != null && savedPin.isNotEmpty;
  }
}
