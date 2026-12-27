
class AppConstants {
  AppConstants._();

  
  static const String appName = 'Budget Boss';
  static const String appVersion = '1.2.0';
  static const String appTagline = 'Your money, your rules.';


  static const String currencySymbol = 'GH₵';
  static const String currencyCode = 'GHS';


  static const List<String> mtnSenders = ['MoMo', 'MTN', 'MTN MoMo', 'MTN Mobile Money', 'MobileMoney'];
  static const List<String> vodafoneSenders = ['Vodafone', 'VodaCash', 'Vodafone Cash', 'Telecel', 'Telecel Cash', 'TelecelCash', 'T-CASH'];
  static const List<String> airtelTigoSenders = ['AirtelTigo', 'AT Money', 'AirtelTigo Money'];

  static List<String> get allMomoSenders => [
        ...mtnSenders,
        ...vodafoneSenders,
        ...airtelTigoSenders,
      ];

 
  static const double budgetWarning80 = 0.80;
  static const double budgetWarning90 = 0.90;
  static const double budgetWarning100 = 1.00;


  static const Duration shortAnimation = Duration(milliseconds: 200);
  static const Duration mediumAnimation = Duration(milliseconds: 400);
  static const Duration longAnimation = Duration(milliseconds: 600);


  static const String dateFormatFull = 'dd MMM yyyy';
  static const String dateFormatShort = 'dd/MM/yy';
  static const String timeFormat = 'hh:mm a';
  static const String dateTimeFormat = 'dd MMM yyyy, hh:mm a';


  static const int recentTransactionsLimit = 10;
  static const int maxCategories = 50;
  static const int maxBudgets = 20;
  static const int maxGoals = 15;


  static const String keyOnboardingComplete = 'onboarding_complete';
  static const String keyBiometricEnabled = 'biometric_enabled';
  static const String keyPinEnabled = 'pin_enabled';
  static const String keyPin = 'pin_hash';
  static const String keyDarkMode = 'dark_mode';
  static const String keyFirstLaunch = 'first_launch';
  static const String keyNotificationsEnabled = 'notifications_enabled';
  static const String keyDailySummaryEnabled = 'daily_summary_enabled';
  static const String keyQuietHoursStart = 'quiet_hours_start';
  static const String keyQuietHoursEnd = 'quiet_hours_end';
}
