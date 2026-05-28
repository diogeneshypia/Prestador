import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  static const _onboardingSeen = 'onboarding_seen';
  static const _lastPromoDate = 'last_premium_promo_date';
  static const _cachedPlan = 'cached_plan';

  Future<bool> hasSeenOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingSeen) ?? false;
  }

  Future<void> setOnboardingSeen(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingSeen, value);
  }

  Future<bool> shouldShowPromoToday() async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now();
    final key = '${today.year}-${today.month}-${today.day}';
    return prefs.getString(_lastPromoDate) != key;
  }

  Future<void> markPromoShownToday() async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now();
    await prefs.setString(
      _lastPromoDate,
      '${today.year}-${today.month}-${today.day}',
    );
  }

  Future<String> cachedPlan() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_cachedPlan) ?? 'free';
  }

  Future<void> setCachedPlan(String plan) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cachedPlan, plan);
  }
}
