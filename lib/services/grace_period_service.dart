import 'package:shared_preferences/shared_preferences.dart';

/// Lets a brand-new user use the real app (log real trips, expenses, income)
/// before the subscription paywall. After [graceDays] from signup they must
/// start a store trial or subscribe. Usage count is not an escape hatch —
/// light users were staying free forever and never hitting checkout.
abstract final class GracePeriodService {
  static const int graceDays = 7;
  static const String _usageCountKey = 'rwa_usage_count';

  /// Call after any real record is created (mileage trip, expense, income).
  static Future<void> recordUsage() async {
    final prefs = await SharedPreferences.getInstance();
    final count = prefs.getInt(_usageCountKey) ?? 0;
    await prefs.setInt(_usageCountKey, count + 1);
  }

  /// Whether an unsubscribed user should still get full access.
  static Future<bool> hasAccess(String createdAt) async {
    final signupDate = DateTime.tryParse(createdAt);
    if (signupDate == null) return true;

    final daysSinceSignup = DateTime.now().difference(signupDate).inDays;
    return daysSinceSignup < graceDays;
  }

  static int daysRemaining(String createdAt) {
    final signupDate = DateTime.tryParse(createdAt);
    if (signupDate == null) return 0;
    final remaining = graceDays - DateTime.now().difference(signupDate).inDays;
    return remaining > 0 ? remaining : 0;
  }
}
