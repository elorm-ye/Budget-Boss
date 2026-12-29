import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';
import '../../services/security_service.dart';

import 'package:provider/provider.dart';
import '../../providers/app_provider.dart';

Future<bool> confirmSensitiveAction(BuildContext context) async {
  final app = context.read<AppProvider>();
  if (!app.pinEnabled && !app.biometricEnabled) {
    final ok = await SecurityService.instance.authenticateDevice();
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Authentication required. Use your device lock or set a Budget Boss PIN.')));
    }
    return ok;
  }
  return await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (route) => LockScreen(
      mode: LockScreenMode.verify,
      allowPin: app.pinEnabled,
      allowBiometric: app.biometricEnabled,
      onUnlocked: () {
        if (ModalRoute.of(route)?.isCurrent == true) Navigator.pop(route, true);
      },
    ),
  )) == true;
}

enum LockScreenMode {
  verify,
  setup,
  confirmSetup,
}

class LockScreen extends StatefulWidget {
  final LockScreenMode mode;
  final String? setupPin;
  final ValueChanged<String>? onSetupComplete;
  final VoidCallback? onUnlocked;
  final bool allowBiometric;
  final bool allowPin;

  const LockScreen({
    super.key,
    required this.mode,
    this.setupPin,
    this.onSetupComplete,
    this.onUnlocked,
    this.allowBiometric = false,
    this.allowPin = true,
  });

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> with SingleTickerProviderStateMixin {
  String _input = '';
  int _digits = 6;
  bool _ready = false;

  Future<void> _loadPin() async {
    try {
      final service = SecurityService.instance;
      final length = await service.pinLength();
      final deadline = await service.retryAt();
      if (mounted) setState(() {
        _digits = length;
        _retryAt = deadline;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _isError = true);
    }
  }
  DateTime? _retryAt;
  bool _authenticating = false;
  bool _isError = false;
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;

  @override
  void initState() {
    super.initState();
    if (widget.mode == LockScreenMode.verify && widget.allowPin) {
      _loadPin();
    } else {
      _ready = true;
    }
    _shakeController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _shakeAnimation = Tween<double>(begin: 0, end: 24)
        .chain(CurveTween(curve: Curves.elasticIn))
        .animate(_shakeController)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _shakeController.reverse();
        }
      });

    if (widget.mode == LockScreenMode.verify && widget.allowBiometric) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _triggerBiometricAuth(); });
    }
  }

  @override
  void dispose() {
    _shakeController.dispose();
    super.dispose();
  }

  Future<void> _triggerBiometricAuth() async {
    if (widget.mode != LockScreenMode.verify || !widget.allowBiometric || _authenticating) return;
    _authenticating = true;
    try {
      final canAuth = await SecurityService.instance.canAuthenticateWithBiometrics();
      if (canAuth) {
        final success = await SecurityService.instance.authenticateWithBiometrics();
        if (success && mounted && ModalRoute.of(context)?.isCurrent == true) widget.onUnlocked?.call();
      }
    } finally {
      _authenticating = false;
    }
  }

  void _onKeyPress(String val) {
    if (!_ready || _input.length >= _digits || _authenticating ||
        (widget.mode == LockScreenMode.verify && !widget.allowPin)) return;
    if (_retryAt != null && DateTime.now().isBefore(_retryAt!)) {
      setState(() => _isError = true);
      return;
    }
    setState(() {
      _input += val;
      _isError = false;
    });

    if (_input.length == _digits) {
      _processInput();
    }
  }

  void _onBackspace() {
    if (_input.isEmpty || _input.length == _digits || _authenticating) return;
    setState(() {
      _input = _input.substring(0, _input.length - 1);
      _isError = false;
    });
  }

  Future<void> _processInput() async {
    if (widget.mode == LockScreenMode.verify) {
      _authenticating = true;
      final matched = await SecurityService.instance.verifyPin(_input);
      if (!mounted) return;
      _authenticating = false;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (matched) {
        widget.onUnlocked?.call();
      } else {
        _ready = false;
        await _loadPin();
        if (!mounted) return;
        _triggerError();
      }
    } else if (widget.mode == LockScreenMode.setup) {
      if (widget.onSetupComplete != null) {
        widget.onSetupComplete!(_input);
      }
    } else if (widget.mode == LockScreenMode.confirmSetup) {
      if (_input == widget.setupPin) {
        try {
          await SecurityService.instance.savePin(_input);
          if (!mounted) return;
          widget.onUnlocked?.call();
        } catch (_) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not save the PIN. Please retry.')));
          _input = '';
          setState(() {});
        }
      } else {
        _triggerError();
      }
    }
  }

  void _triggerError() {
    _shakeController.forward(from: 0.0);
    setState(() {
      _input = '';
      _isError = true;
    });
  }

  String get _title {
    switch (widget.mode) {
      case LockScreenMode.verify:
        return widget.allowPin ? 'Enter PIN to Unlock' : 'Unlock with Biometrics';
      case LockScreenMode.setup:
        return 'Create a 6-Digit PIN';
      case LockScreenMode.confirmSetup:
        return 'Confirm your PIN';
    }
  }

  String get _subtitle {
    if (!_ready && _isError) return 'Secure storage unavailable. Reopen the app.';
    if (_retryAt != null && DateTime.now().isBefore(_retryAt!)) {
      return 'Too many attempts. Wait ${_retryAt!.difference(DateTime.now()).inSeconds + 1} seconds.';
    }
    if (_isError) {
      return widget.mode == LockScreenMode.confirmSetup
          ? 'PINs did not match. Try again.'
          : 'Incorrect PIN. Try again.';
    }
    switch (widget.mode) {
      case LockScreenMode.verify:
        return 'Access your secure wallet';
      case LockScreenMode.setup:
        return 'Secure your transaction details';
      case LockScreenMode.confirmSetup:
        return 'Re-enter your 6-digit PIN to confirm';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.overlays(Brightness.dark),
      child: Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: isDark ? AppColors.darkCardGradient : AppColors.heroGradient,
        ),
        child: SafeArea(
          child: LayoutBuilder(builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Spacer(),
              // App Logo / Lock Icon
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  color: Colors.white,
                  size: 32,
                ),
              ),
              const SizedBox(height: 24),
              // Title
              Text(
                _title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              // Subtitle
              Text(
                _subtitle,
                style: TextStyle(
                  color: _isError
                      ? const Color(0xFFFFDAD6)
                      : Colors.white.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 40),
              // Dots indicator
              AnimatedBuilder(
                animation: _shakeAnimation,
                builder: (context, child) {
                  return Transform.translate(
                    offset: Offset(_shakeAnimation.value * (1 - _shakeController.value), 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(_digits, (index) {
                        final filled = index < _input.length;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          margin: const EdgeInsets.symmetric(horizontal: 12),
                          width: filled ? 26 : 16,
                          height: 16,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: filled
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.3),
                            border: Border.all(
                              color: Colors.white,
                              width: 1.5,
                            ),
                          ),
                        );
                      }),
                    ),
                  );
                },
              ),
              const Spacer(),
              // Keypad
              Padding(
                padding: EdgeInsets.symmetric(horizontal: MediaQuery.sizeOf(context).width < 360 ? 24 : 48),
                child: Column(
                  children: [
                    _buildRow(['1', '2', '3']),
                    const SizedBox(height: 20),
                    _buildRow(['4', '5', '6']),
                    const SizedBox(height: 20),
                    _buildRow(['7', '8', '9']),
                    const SizedBox(height: 20),
                    _buildLastRow(),
                  ],
                ),
              ),
              const SizedBox(height: 48),
            ],
          )),
            ),
          )),
        ),
      ),
    ));
  }

  Widget _buildRow(List<String> keys) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: keys.map((key) => _buildKey(key)).toList(),
    );
  }

  Widget _buildLastRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Biometric trigger
        widget.mode == LockScreenMode.verify && widget.allowBiometric
            ? _buildIconButton(Icons.fingerprint_rounded, _triggerBiometricAuth)
            : const SizedBox(width: 64, height: 64),
        _buildKey('0'),
        _buildIconButton(Icons.backspace_rounded, _onBackspace),
      ],
    );
  }

  Widget _buildKey(String label) {
    return FilledButton(
      onPressed: () => _onKeyPress(label),
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: .16),
        foregroundColor: Colors.white,
        fixedSize: const Size.square(68), padding: EdgeInsets.zero,
      ).copyWith(shape: WidgetStateProperty.resolveWith((states) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(states.contains(WidgetState.pressed) ? 16 : 34)))),
      child: Text(label, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildIconButton(IconData icon, VoidCallback onTap) {
    return IconButton(
      tooltip: icon == Icons.fingerprint_rounded ? 'Unlock with biometrics' : 'Backspace',
      onPressed: onTap, icon: Icon(icon, size: 26),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(68), foregroundColor: Colors.white,
        backgroundColor: Colors.white.withValues(alpha: .08),
      ),
    );
  }
}
