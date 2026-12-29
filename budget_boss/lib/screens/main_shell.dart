import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_provider.dart';
import '../services/app_update_service.dart';
import 'settings/app_updates_screen.dart';
import 'dashboard/dashboard_screen.dart';
import 'transactions/transactions_screen.dart';
import 'budgets/budgets_screen.dart';
import 'goals/goals_screen.dart';
import 'analytics/analytics_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _currentIndex = 0;
  late final List<Widget> _screens;
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
    value: 1,
  );

  void _select(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      _entrance.forward(from: 0);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _screens = [
      DashboardScreen(onSwitchTab: _select),
      const TransactionsScreen(),
      const BudgetsScreen(),
      const GoalsScreen(),
      const AnalyticsScreen(),
    ];
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _checkForUpdates());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _entrance.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && Platform.isAndroid) {
      context.read<AppProvider>().refreshNotificationStatus();
      _checkForUpdates();
    }
  }

  Future<void> _checkForUpdates() async {
    try {
      final check = await AppUpdateService.instance.automaticCheck();
      final update = check?.available;
      if (!mounted ||
          update == null ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Budget Boss v${update.version} is available'),
          action: SnackBarAction(
            label: 'View',
            onPressed: () {
              if (mounted)
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AppUpdatesScreen()),
                );
            },
          ),
        ),
      );
    } catch (_) {
      // An offline or failed check must never block app startup.
    }
  }

  @override
  Widget build(BuildContext context) {
    final motion = _entrance.drive(CurveTween(curve: Curves.easeOutCubic));
    return Scaffold(
      body: FadeTransition(
        opacity: motion,
        child: SlideTransition(
          position: motion.drive(
            Tween(begin: const Offset(0, .025), end: Offset.zero),
          ),
          child: IndexedStack(
            index: _currentIndex,
            children: [
              for (var i = 0; i < _screens.length; i++)
                TickerMode(enabled: _currentIndex == i, child: _screens[i]),
            ],
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _select,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 350),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Activity',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Budgets',
          ),
          NavigationDestination(
            icon: Icon(Icons.savings_outlined),
            selectedIcon: Icon(Icons.savings_rounded),
            label: 'Goals',
          ),
          NavigationDestination(
            icon: Icon(Icons.pie_chart_outline_rounded),
            selectedIcon: Icon(Icons.pie_chart_rounded),
            label: 'Analytics',
          ),
        ],
      ),
    );
  }
}
