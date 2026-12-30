import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter/foundation.dart';
import '../../providers/app_provider.dart';
import '../../core/theme/app_theme.dart';
import '../../core/constants/app_constants.dart';
import '../../widgets/common/widgets.dart';
import '../../services/sms_tracking_service.dart';
import '../../services/sms_source_service.dart';
import 'sms_source_dialog.dart';
import 'app_updates_screen.dart';
import '../../services/security_service.dart';
import '../../services/export_service.dart';
import '../security/lock_screen.dart';
import '../accounts/accounts_screen.dart';
import '../transactions/reconciliation_screen.dart';
import '../recurring/recurring_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> with WidgetsBindingObserver {
  static const _privacy = MethodChannel('budget_boss/privacy');
  bool _secure = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPrivacy();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppProvider>().refreshNotificationStatus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<AppProvider>().refreshNotificationStatus();
    }
  }

  void _notificationResult(NotificationChange result, {required bool daily}) {
    if (!mounted || result == NotificationChange.success || result == NotificationChange.busy) return;
    final message = result == NotificationChange.permissionDenied
        ? 'Allow Budget Boss notifications in Android Settings → Apps → Budget Boss → Notifications.'
        : daily
            ? 'Could not schedule the daily reminder. Please try again.'
            : 'Could not change transaction notifications. Please try again.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _loadPrivacy([bool? value]) async {
    try {
      final enabled = await _privacy.invokeMethod<bool>(value == null ? 'get' : 'set', value);
      if (mounted) setState(() => _secure = enabled ?? true);
    } on MissingPluginException {
      // Android only.
    } on PlatformException {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to change screen protection.')));
    }
  }

  late Future<SmsSourceSelection> _smsSource = SmsSourceService.instance.readSelection();

  Future<bool> _chooseSource() async {
    if (!await confirmSensitiveAction(context) || !mounted) return false;
    final selected = await chooseSmsSource(context);
    if (mounted && selected) {
      setState(() => _smsSource = SmsSourceService.instance.readSelection());
      await context.read<AppProvider>().refreshWalletSims();
    }
    return selected;
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppProvider>(
      builder: (context, provider, _) {
        final isDark = provider.isDarkMode;
        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverAppBar(
              floating: true,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              title: const Text('Settings'),
            ),

            
            SliverToBoxAdapter(
              child: GlassCard(
                margin: const EdgeInsets.all(16),
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Container(
                      width: 56, height: 56,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.person_rounded, color: Colors.white, size: 28),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Budget Boss User',
                            style: Theme.of(context).textTheme.titleLarge),
                          Text('v${AppConstants.appVersion} • Offline Mode',
                            style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            
            SliverToBoxAdapter(
              child: SectionHeader(title: 'Appearance'),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.dark_mode_rounded,
                title: 'Dark Mode',
                subtitle: isDark ? 'On' : 'Off',
                trailing: Switch.adaptive(
                  value: isDark,
                  onChanged: (_) => provider.toggleDarkMode(),
                ),
              ),
            ),

            
            SliverToBoxAdapter(
              child: SectionHeader(title: 'Security'),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.fingerprint_rounded,
                title: 'Biometric Lock',
                subtitle: 'Use fingerprint to unlock app',
                trailing: Switch.adaptive(
                  value: provider.biometricEnabled,
                  onChanged: (val) async {
                    if (val) {
                      if (!provider.pinEnabled) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Set a PIN first so you can unlock if biometrics are unavailable.')));
                        return;
                      }
                      if (!await confirmSensitiveAction(context) || !context.mounted) return;
                      final available = await SecurityService.instance.canAuthenticateWithBiometrics();
                      if (!context.mounted) return;
                      if (!available) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Biometrics not available on this device')),
                        );
                        return;
                      }
                      final success = await SecurityService.instance.authenticateWithBiometrics();
                      if (!context.mounted) return;
                      if (success) {
                        await provider.setBiometricEnabled(true);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Biometric authentication enabled')),
                        );
                      }
                    } else {
                      if (!await confirmSensitiveAction(context) || !context.mounted) return;
                      await provider.setBiometricEnabled(false);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Biometric authentication disabled')),
                      );
                    }
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.lock_rounded,
                title: 'PIN Lock',
                subtitle: provider.pinEnabled ? 'Enabled' : 'Set a 6-digit PIN',
                onTap: () {
                  if (provider.pinEnabled) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (ctx) => LockScreen(
                          mode: LockScreenMode.verify,
                          allowBiometric: provider.biometricEnabled,
                          onUnlocked: () async {
                            await provider.setBiometricEnabled(false);
                            await provider.setPinEnabled(false);
                            await SecurityService.instance.clearPin();
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('PIN Lock disabled')),
                            );
                          },
                        ),
                      ),
                    );
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (ctx) => LockScreen(
                          mode: LockScreenMode.setup,
                          onSetupComplete: (pin) {
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                builder: (ctx2) => LockScreen(
                                  mode: LockScreenMode.confirmSetup,
                                  setupPin: pin,
                                  onUnlocked: () async {
                                    await provider.setPinEnabled(true);
                                    if (ctx2.mounted) Navigator.pop(ctx2);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('PIN Lock enabled')),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    );
                  }
                },
              ),
            ),

            
            if (defaultTargetPlatform == TargetPlatform.android)
              SliverToBoxAdapter(child: _SettingsTile(
                icon: Icons.screen_lock_portrait_rounded,
                title: 'Screen protection',
                subtitle: 'Block screenshots and screen recording',
                trailing: Switch.adaptive(value: _secure, onChanged: (value) async {
                  if (!value && !await confirmSensitiveAction(context)) return;
                  if (mounted) await _loadPrivacy(value);
                }),
              )),
            SliverToBoxAdapter(
              child: SectionHeader(title: 'Notifications'),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.notifications_rounded,
                title: 'Push Notifications',
                subtitle: 'Transaction alerts',
                trailing: Switch.adaptive(
                  value: provider.notificationsEnabled,
                  onChanged: provider.notificationChangeInProgress ? null : (_) async {
                    final result = await provider.toggleNotifications();
                    _notificationResult(result, daily: false);
                  },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.summarize_rounded,
                title: 'Daily Summary',
                subtitle: 'Reminder to review spending each evening',
                trailing: Switch.adaptive(
                  value: provider.dailySummaryEnabled,
                  onChanged: provider.notificationChangeInProgress ? null : (_) async {
                    final result = await provider.toggleDailySummary();
                    _notificationResult(result, daily: true);
                  },
                ),
              ),
            ),

            
            SliverToBoxAdapter(
              child: SectionHeader(title: 'Data'),
            ),
            SliverToBoxAdapter(
              child: FutureBuilder<SmsSourceSelection>(
                future: _smsSource,
                builder: (context, snapshot) => _SettingsTile(
                  icon: Icons.sim_card_rounded,
                  title: 'SMS source',
                  subtitle: snapshot.data?.label ?? 'Loading SIM selection…',
                  onTap: () async { await _chooseSource(); },
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.sms_rounded,
                title: 'Re-import SMS',
                subtitle: 'Scan historical MoMo messages',
                onTap: () async {
                  if (defaultTargetPlatform == TargetPlatform.android) {
                    final selected = await _chooseSource();
                    if (!selected || !context.mounted) return;
                    showDialog(
                      context: context,
                      barrierDismissible: false,
                      builder: (ctx) => const Center(
                        child: CircularProgressIndicator(),
                      ),
                    );
                    
                    try {
                      final service = SmsTrackingService.instance;
                      final granted = await service.isSmsPermissionGranted || await service.requestPermissions();
                      if (!granted) {
                        if (context.mounted) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('SMS permission was not granted. Manual entry remains available.')));
                        }
                        return;
                      }
                      final report = await service.importHistoricalSmsReport(provider);
                      if (!context.mounted) return;
                      Navigator.pop(context); // Dismiss loading dialog
                      
                      await showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text('Imported ${report.imported} new transactions'),
                          content: SingleChildScrollView(
                            child: Text(
                              'SMS reported for selected source: ${report.selectedRows}\n'
                              'Recognised MoMo senders: ${report.recognised}\n'
                              'Completed, readable receipts: ${report.parseable}\n'
                              'New records: ${report.imported}\n'
                              'Updated balance snapshots: ${report.balanceUpdates}\n\n'
                              '${report.selectedRows == 0 ? "Android returned no inbox SMS for this source. Check the SIM selection." : report.recognised == 0 ? "No recognised MoMo senders were found on this source." : report.parseable == 0 ? "Messages may be pending, failed, or in an unsupported receipt format." : "Previously recorded transactions are not duplicated. Pending requests are not counted."}'
                            ),
                          ),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
                          ],
                        ),
                      );
                    } catch (e) {
                      if (!context.mounted) return;
                      Navigator.pop(context); // Dismiss loading dialog
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('SMS import failed. Check permissions and try again.')),
                      );
                    }
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('SMS import is only supported on Android devices')),
                    );
                  }
                },
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.file_download_rounded,
                title: 'Export Data',
                subtitle: 'Export all wallets to CSV or PDF',
                onTap: () => _showExportSheet(context),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.category_rounded,
                title: 'Manage Categories',
                subtitle: '${provider.categories.length} categories',
                onTap: () => _showCategoriesSheet(context, provider),
              ),
            ),

            
            SliverToBoxAdapter(
              child: SectionHeader(title: 'Money management'),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.account_balance_wallet_rounded,
                title: 'Custom accounts',
                subtitle: 'Cash, bank, debt and business balances',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AccountsScreen()),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.compare_arrows_rounded,
                title: 'Transaction reconciliation',
                subtitle: 'Review transfers, fees and adjustments',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ReconciliationScreen()),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.event_repeat_rounded,
                title: 'Recurring payments',
                subtitle: 'Bills, subscriptions and regular income',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const RecurringScreen()),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SectionHeader(title: 'About'),
            ),
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              SliverToBoxAdapter(
                child: _SettingsTile(
                  icon: Icons.system_update_rounded,
                  title: 'App updates',
                  subtitle: 'Check for new versions',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AppUpdatesScreen()),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.info_rounded,
                title: 'About Budget Boss',
                subtitle: 'Version ${AppConstants.appVersion}',
                onTap: () => _showAboutDialog(context),
              ),
            ),
            SliverToBoxAdapter(
              child: _SettingsTile(
                icon: Icons.privacy_tip_rounded,
                title: 'Privacy Policy',
                subtitle: 'Financial data stays on your device',
                onTap: () => showDialog<void>(context: context, builder: (ctx) => AlertDialog(
                  title: const Text('Privacy'),
                  content: const Text('Budget Boss stores financial records and SMS fingerprints locally. Older records may retain original messages. SMS permission is optional; you can record transactions manually. Your chosen exports can contain sensitive information. Update checks contact the official GitHub Releases endpoint without sending financial data. Android backup is disabled; uninstalling may erase your records.'),
                  actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
                )),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        );
      },
    );
  }

  void _showExportSheet(BuildContext context) {
    showBossSheet(
      context: context,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Export Data', style: Theme.of(ctx).textTheme.headlineSmall),
            const SizedBox(height: 16),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.table_chart, color: AppColors.success),
              ),
              title: const Text('Export as CSV'),
              subtitle: const Text('Spreadsheet format'),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  if (!await confirmSensitiveAction(context) || !context.mounted) return;
                  await ExportService.instance.exportToCsv();
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('CSV export failed. Please retry.')),
                  );
                }
              },
            ),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.picture_as_pdf, color: AppColors.danger),
              ),
              title: const Text('Export as PDF'),
              subtitle: const Text('Printable report'),
              onTap: () async {
                Navigator.pop(ctx);
                try {
                  if (!await confirmSensitiveAction(context) || !context.mounted) return;
                  final messenger = ScaffoldMessenger.of(context);
                  final progress = messenger.showSnackBar(const SnackBar(
                    content: Text('Preparing PDF statement…'),
                    duration: Duration(seconds: 30),
                  ));
                  try {
                    await ExportService.instance.exportToPdf();
                  } finally {
                    progress.close();
                  }
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('PDF export failed. Please retry.')),
                  );
                }
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  void _showCategoriesSheet(BuildContext context, AppProvider provider) {
    showBossSheet(
      context: context,
      scrollable: false,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.7,
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Categories', style: Theme.of(ctx).textTheme.headlineSmall),
            const SizedBox(height: 16),
            Expanded(
              child: ListView.separated(
                itemCount: provider.categories.length,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (_, index) {
                  final cat = provider.categories[index];
                  return ListTile(
                    leading: Container(
                      width: 40, height: 40,
                      decoration: BoxDecoration(
                        color: cat.colorValue.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(cat.iconData, color: cat.colorValue, size: 20),
                    ),
                    title: Text(cat.name),
                    subtitle: Text('${cat.keywords.length} keywords',
                      style: Theme.of(ctx).textTheme.bodySmall),
                    trailing: cat.isCustom
                        ? IconButton(
                            icon: const Icon(Icons.delete_rounded, size: 20),
                            onPressed: () {},
                          )
                        : const Icon(Icons.lock_rounded, size: 16, color: AppColors.textTertiary),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAboutDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset(
                'assets/images/budget_boss_pig.png',
                width: 40,
                height: 40,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(width: 12),
            const Text('Budget Boss'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Version ${AppConstants.appVersion}'),
            SizedBox(height: 8),
            Text(
              'Your personal finance tracker designed for Ghanaian Mobile Money users. '
              'Automatically tracks spending from MoMo SMS notifications.',
              style: TextStyle(fontSize: 14),
            ),
            SizedBox(height: 12),
            Text('🇬🇭 Made for Ghana',
              style: TextStyle(fontWeight: FontWeight.w600)),
            SizedBox(height: 4),
            Text('All data stays on your device.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon, required this.title,
    required this.subtitle, this.trailing, this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      tileColor: Theme.of(context).colorScheme.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
      leading: Container(
        width: 40, height: 40,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.secondaryContainer,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Theme.of(context).colorScheme.onSecondaryContainer, size: 22),
      ),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded, size: 20),
      onTap: onTap,
    );
  }
}
