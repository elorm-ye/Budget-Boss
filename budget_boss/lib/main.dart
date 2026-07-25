import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/theme/app_theme.dart';
import 'core/constants/app_constants.dart';
import 'providers/app_provider.dart';
import 'screens/onboarding/onboarding_screen.dart';
import 'screens/main_shell.dart';
import 'screens/security/lock_screen.dart';
import 'services/notification_service.dart';
import 'services/sms_tracking_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.initialize();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));

  runApp(const BudgetBossApp());
}

class BudgetBossApp extends StatelessWidget {
  const BudgetBossApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AppProvider()..initialize(),
      child: Consumer<AppProvider>(
        builder: (context, provider, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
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

class _AppEntryState extends State<AppEntry> {
  bool _showOnboarding = true;
  bool _isCheckingPrefs = true;
  bool _isUnlocked = false;

  @override
  void initState() {
    super.initState();
    _checkOnboarding();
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
        SmsTrackingService.instance.startListening(provider);
      }
      if (mounted) {
        setState(() {
          _showOnboarding = !completed;
          _isUnlocked = !needsLock;
          _isCheckingPrefs = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isCheckingPrefs = false);
      }
    }
  }

  Future<void> _completeOnboarding() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.keyOnboardingComplete, true);
      
      final granted = await SmsTrackingService.instance.requestPermissions();
      if (granted && mounted) {
        final provider = Provider.of<AppProvider>(context, listen: false);
        await SmsTrackingService.instance.startListening(provider);
        await SmsTrackingService.instance.importHistoricalSms(provider);
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _showOnboarding = false);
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

    if (_showOnboarding) {
      return OnboardingScreen(onComplete: _completeOnboarding);
    }

    if (!_isUnlocked) {
      return LockScreen(
        mode: LockScreenMode.verify,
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
