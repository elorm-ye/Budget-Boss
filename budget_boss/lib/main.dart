import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'dart:async';
import 'services/export_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/theme/app_theme.dart';
import 'core/constants/app_constants.dart';
import 'providers/app_provider.dart';
import 'screens/onboarding/onboarding_screen.dart';
import 'screens/settings/sms_source_dialog.dart';
import 'screens/main_shell.dart';
import 'screens/security/lock_screen.dart';
import 'services/notification_service.dart';
import 'services/security_service.dart';
import 'services/sms_tracking_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) {
    // Framework diagnostics and asynchronous exception strings can contain
    // database arguments, SMS text or user-entered values.
    FlutterError.onError = (_) => debugPrint('Application error');
    PlatformDispatcher.instance.onError = (_, _) {
      debugPrint('Unexpected application error');
      return true;
    };
  }
  unawaited(ExportService.cleanCache());
  // All Outfit font weights used by the theme ship in the APK.
  GoogleFonts.config.allowRuntimeFetching = false;
  try {
    await NotificationService.instance.initialize();
  } catch (error) {
    debugPrint('Notifications unavailable: ${error.runtimeType}');
  }

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(BudgetBossApp(seed: await AppTheme.systemAccent()));
}

class BudgetBossApp extends StatelessWidget {
  const BudgetBossApp({super.key, this.seed = AppColors.primary});
  final Color seed;

  @override
  Widget build(BuildContext context) {
    final light = AppTheme.build(Brightness.light, seed);
    final dark = AppTheme.build(Brightness.dark, seed);
    return ChangeNotifierProvider(
      create: (_) => AppProvider()..initialize(),
      child: Consumer<AppProvider>(
        builder: (context, provider, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: light,
            darkTheme: dark,
            builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: AppTheme.overlays(Theme.of(context).brightness),
              child: child!,
            ),
            themeMode: provider.isDarkMode ? ThemeMode.dark : ThemeMode.light,
            home: const AppEntry(),
          );
        },
      ),
    );
  }
}

class AppEntry extends StatefulWidget {
  const AppEntry({super.key});

  @override
  State<AppEntry> createState() => _AppEntryState();
}

class _AppEntryState extends State<AppEntry> with WidgetsBindingObserver {
  bool _showOnboarding = true;
  bool _isCheckingPrefs = true;
  bool _isUnlocked = false;
  bool _pinEnabled = false;
  bool _biometricEnabled = false;
  bool _prefsFailed = false;
  bool _completingOnboarding = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkOnboarding();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && mounted && !_showOnboarding && _isUnlocked && !SecurityService.instance.isAuthenticating) {
      final provider = context.read<AppProvider>();
      if (provider.pinEnabled || provider.biometricEnabled) {
        setState(() {
          _pinEnabled = provider.pinEnabled;
          _biometricEnabled = provider.biometricEnabled;
          _isUnlocked = false;
        });
        // Close any transaction or settings route above the lock screen.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
    if (state == AppLifecycleState.resumed && mounted && !_showOnboarding) {
      final provider = context.read<AppProvider>();
      provider.refreshDashboard().catchError((Object _) {});
      SmsTrackingService.instance.startListening(provider).catchError((Object _) {});
    }
  }

  Future<void> _checkOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final completed = prefs.getBool(AppConstants.keyOnboardingComplete) ?? false;
      final pinEnabled = prefs.getBool(AppConstants.keyPinEnabled) ?? false;
      final bioEnabled = prefs.getBool(AppConstants.keyBiometricEnabled) ?? false;
      final needsLock = pinEnabled || bioEnabled;

      if (completed && mounted) {
        final provider = Provider.of<AppProvider>(context, listen: false);
        SmsTrackingService.instance.startListening(provider).catchError((Object _) {});
      }
      if (mounted) {
        setState(() {
          _showOnboarding = !completed;
          _pinEnabled = pinEnabled;
          _biometricEnabled = bioEnabled;
          _prefsFailed = false;
          _isUnlocked = !needsLock;
          _isCheckingPrefs = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isCheckingPrefs = false;
          _prefsFailed = true;
        });
      }
    }
  }

  Future<void> _completeOnboarding({bool importSms = true}) async {
    if (_completingOnboarding) return;
    setState(() => _completingOnboarding = true);
    try {
      if (importSms) {
        final selected = await chooseSmsSource(context);
        if (!mounted) return;
        if (!selected) {
          setState(() => _completingOnboarding = false);
          return;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.keyOnboardingComplete, true);

      final granted = importSms && await SmsTrackingService.instance.requestPermissions();
      if (granted && mounted) {
        final provider = Provider.of<AppProvider>(context, listen: false);
        await SmsTrackingService.instance.startListening(provider);
        await SmsTrackingService.instance.importHistoricalSms(provider);
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _showOnboarding = false;
        _isUnlocked = true;
        _completingOnboarding = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isCheckingPrefs) {
      return Scaffold(
        body: Container(
          decoration: const BoxDecoration(gradient: AppColors.heroGradient),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Icon(
                    Icons.account_balance_wallet_rounded,
                    color: Colors.white,
                    size: 40,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Budget Boss',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation(
                      Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_prefsFailed) {
      return Scaffold(body: Center(child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          const Text('Could not check your saved lock settings.'),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: () {
            setState(() { _isCheckingPrefs = true; _prefsFailed = false; });
            _checkOnboarding();
          }, child: const Text('Retry')),
        ],
      )));
    }
    if (_completingOnboarding) {
      return const Scaffold(body: Center(child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(), SizedBox(height: 16),
          Text('Preparing your local records…'),
        ],
      )));
    }
    if (_showOnboarding) {
      return OnboardingScreen(onComplete: () => _completeOnboarding(), onSkip: () => _completeOnboarding(importSms: false));
    }

    if (!_isUnlocked) {
      return LockScreen(
        mode: LockScreenMode.verify,
        allowPin: _pinEnabled,
        allowBiometric: _biometricEnabled,
        onUnlocked: () {
          setState(() {
            _isUnlocked = true;
          });
        },
      );
    }

    return const MainShell();
  }
}
