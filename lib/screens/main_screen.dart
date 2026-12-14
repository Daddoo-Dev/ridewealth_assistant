import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'home_screen.dart';
import 'mileage_screen.dart';
import 'income_screen.dart';
import 'expenses_screen.dart';
import 'tax_estimates.dart';
import 'user_screen.dart';
import '../revenuecat_manager.dart';
import '../services/grace_period_service.dart';
import '../services/pending_entry_queue.dart';
import '../services/trial_prompt_service.dart';
import '../subscription_required.dart';
import '../theme/app_themes.dart';
import '../services/app_actions_service.dart';

class MainScreen extends StatefulWidget {
  @override
  MainScreenState createState() => MainScreenState();
}

class MainScreenState extends State<MainScreen> {
  int _selectedIndex = 1;
  Map<String, dynamic>? _trialStatus;
  int _graceDaysLeft = 0;
  bool _hasPaidAccess = false;

  final List<Widget> _widgetOptions = <Widget>[
    HomeScreen(),
    MileageScreen(),
    IncomeScreen(),
    ExpensesScreen(),
    EstimatedTaxScreen(),
    UserScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _loadTrialStatus();
    TrialPromptService.conversionTick.addListener(_loadTrialStatus);
    AppActionsService.instance.pendingMileageTabRequests
        .addListener(_onMileageTabRequested);
    AppActionsService.instance.pendingExpensesTabRequests
        .addListener(_onExpensesTabRequested);
    AppActionsService.instance.pendingFeedback.addListener(_onFeedback);
  }

  @override
  void dispose() {
    TrialPromptService.conversionTick.removeListener(_loadTrialStatus);
    AppActionsService.instance.pendingMileageTabRequests
        .removeListener(_onMileageTabRequested);
    AppActionsService.instance.pendingExpensesTabRequests
        .removeListener(_onExpensesTabRequested);
    AppActionsService.instance.pendingFeedback.removeListener(_onFeedback);
    super.dispose();
  }

  void _onMileageTabRequested() {
    if (!mounted) return;
    setState(() {
      _selectedIndex = 1; // Mileage tab
    });
  }

  void _onExpensesTabRequested() {
    if (!mounted) return;
    setState(() {
      _selectedIndex = 3; // Expenses tab
    });
  }

  void _onFeedback() {
    final feedback = AppActionsService.instance.pendingFeedback.value;
    if (feedback == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(feedback.message),
        backgroundColor: feedback.isError ? AppThemes.errorColor : null,
      ),
    );
  }

  Future<void> _loadTrialStatus() async {
    final trialStatus = await RevenueCatManager.getTrialStatus();
    final isSubscribed = await RevenueCatManager.isSubscriptionActive();
    final createdAt = Supabase.instance.client.auth.currentUser?.createdAt ?? '';
    if (!mounted) return;
    setState(() {
      _trialStatus = trialStatus;
      _hasPaidAccess = isSubscribed || trialStatus['isInTrial'] == true;
      _graceDaysLeft = GracePeriodService.daysRemaining(createdAt);
    });
  }

  void _openTrialPaywall() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubscriptionRequiredScreen(
          canDismiss: true,
          onSubscriptionMaybeChanged: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            TrialPromptService.conversionTick.value++;
          },
        ),
      ),
    );
  }

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppThemes.buildAppBar(context, 'RideWealth Assistant'),
      body: Column(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: PendingEntryQueue.count,
            builder: (context, pendingCount, _) {
              if (pendingCount == 0) return const SizedBox.shrink();
              final label = pendingCount == 1
                  ? '1 entry is saved on this phone and waiting to sync.'
                  : '$pendingCount entries are saved on this phone and waiting to sync.';
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              );
            },
          ),
          if (_trialStatus != null && _trialStatus!['isInTrial'] == true)
            _statusBanner(
              context,
              'Free Trial: ${_trialStatus!['daysRemaining']} days remaining',
            )
          else if (!_hasPaidAccess && _graceDaysLeft > 0)
            _statusBanner(
              context,
              _graceDaysLeft == 1
                  ? '1 day left of free access. Start your 30-day trial to keep your records.'
                  : '$_graceDaysLeft days left of free access. Start your 30-day trial to keep your records.',
              onTap: _openTrialPaywall,
            ),
          Expanded(
            child: _widgetOptions.elementAt(_selectedIndex),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        onDestinationSelected: _onItemTapped,
        selectedIndex: _selectedIndex,
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.directions_car),
            label: 'Mileage',
          ),
          NavigationDestination(
            icon: Icon(Icons.attach_money),
            label: 'Income',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_cart),
            label: 'Expenses',
          ),
          NavigationDestination(
            icon: Icon(Icons.calculate),
            label: 'Taxes',
          ),
          NavigationDestination(
            icon: Icon(Icons.person),
            label: 'User',
          ),
        ],
      ),
    );
  }

  Widget _statusBanner(
    BuildContext context,
    String text, {
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background =
        isDark ? Colors.orange.shade900.withOpacity(0.3) : Colors.orange.shade100;
    final foreground =
        isDark ? Colors.orange.shade300 : Colors.orange.shade800;
    return Material(
      color: background,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(Icons.access_time, color: foreground),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
