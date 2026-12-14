import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../money.dart';
import '../revenuecat_manager.dart';
import 'quarter_summary_service.dart';
import 'user_settings.dart';

class TrialPromptCopy {
  const TrialPromptCopy({required this.title, required this.body});

  final String title;
  final String body;
}

/// One-shot prompt to start the store trial after the first real mileage log.
abstract final class TrialPromptService {
  static const String _shownKey = 'rwa_trial_prompt_shown';

  /// Bumped after a successful store trial/purchase so MainScreen can refresh.
  static final ValueNotifier<int> conversionTick = ValueNotifier<int>(0);

  static Future<bool> shouldShow() async {
    if (kIsWeb) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_shownKey) == true) return false;
    if (await RevenueCatManager.isSubscriptionActive()) return false;
    final trial = await RevenueCatManager.getTrialStatus();
    return trial['isInTrial'] != true;
  }

  static Future<void> markShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_shownKey, true);
  }

  static Future<TrialPromptCopy> copyForTrip(int miles) async {
    final settings = await UserSettings.load();
    final unit = settings.distanceUnit;
    final deduction = miles * settings.distanceRate;
    if (settings.distanceRate > 0) {
      return TrialPromptCopy(
        title: 'Start your 30-day free trial',
        body:
            'You just logged $miles $unit — about ${Money.format(deduction, settings.currencySymbol, settings.symbolAfter)} in mileage deduction. '
            'Start the free trial to keep this record. Billing starts after 30 days unless you cancel.',
      );
    }
    return TrialPromptCopy(
      title: 'Start your 30-day free trial',
      body:
          'You just logged $miles $unit. Start the free trial to keep this record. '
          'Billing starts after 30 days unless you cancel.',
    );
  }

  static Future<TrialPromptCopy> copyForPaywall() async {
    final summary = await QuarterSummaryService.loadCurrent();
    if (summary != null && summary.distance > 0) {
      final deduction = Money.format(
        summary.estimate.distanceDeduction,
        summary.currencySymbol,
        summary.symbolAfter,
      );
      if (summary.estimate.distanceDeduction > 0) {
        return TrialPromptCopy(
          title: 'Start your 30-day free trial',
          body:
              'You have logged ${summary.distance} ${summary.distanceUnit} this quarter — about $deduction in mileage deduction. '
              'Start the free trial to keep these records. Billing starts after 30 days unless you cancel.',
        );
      }
      return TrialPromptCopy(
        title: 'Start your 30-day free trial',
        body:
            'You have logged ${summary.distance} ${summary.distanceUnit} this quarter. '
            'Start the free trial to keep these records. Billing starts after 30 days unless you cancel.',
      );
    }
    return const TrialPromptCopy(
      title: 'Start your 30-day free trial',
      body:
          'Try the full app free for 30 days. Keep mileage, income, expenses, and tax estimates. '
          'Billing starts after the trial unless you cancel.',
    );
  }

  static Future<Map<String, dynamic>?> trialPackage() async {
    final offering = await RevenueCatManager.getOfferings();
    final packages = offering?['availablePackages'];
    if (packages is! List || packages.isEmpty) return null;
    final maps = packages.cast<Map<String, dynamic>>();
    for (final package in maps) {
      if (package['hasFreeTrial'] == true) return package;
    }
    return maps.first;
  }

  static Future<bool> startTrial() async {
    final package = await trialPackage();
    if (package == null) {
      throw Exception('No subscription plans are available right now.');
    }
    final active = await RevenueCatManager.purchaseSubscription(package);
    if (active) {
      conversionTick.value++;
    }
    return active;
  }

  static bool isPurchaseCancelled(Object error) {
    if (error is PlatformException) {
      return PurchasesErrorHelper.getErrorCode(error) ==
          PurchasesErrorCode.purchaseCancelledError;
    }
    return false;
  }
}
