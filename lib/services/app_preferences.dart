import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppPreferences {
  static const _secureStorage = FlutterSecureStorage();
  static const _onboardingSeen = 'onboarding_seen';
  static const _lastPromoDate = 'last_premium_promo_date';
  static const _cachedPlan = 'cached_plan';
  static const _subscriptionStatus = 'subscription_status';
  static const _subscriptionExpiresAt = 'subscription_expires_at';
  static const _subscriptionManageUrl = 'subscription_manage_url';
  static const _subscriptionVerifiedAt = 'subscription_verified_at';
  static const _backendAccessToken = 'backend_access_token';
  static const _backendRefreshToken = 'backend_refresh_token';
  static const _backendConnectedAt = 'backend_connected_at';
  static const _backendUser = 'backend_user';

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

  Future<String> subscriptionStatus() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_subscriptionStatus) ?? 'inactive';
  }

  Future<DateTime?> subscriptionExpiresAt() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_subscriptionExpiresAt);
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<String?> subscriptionManageUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_subscriptionManageUrl);
  }

  Future<DateTime?> subscriptionVerifiedAt() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_subscriptionVerifiedAt);
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<void> setSubscriptionCache({
    required String plan,
    required String status,
    DateTime? expiresAt,
    String? manageUrl,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cachedPlan, plan);
    await prefs.setString(_subscriptionStatus, status);
    await prefs.setString(
      _subscriptionVerifiedAt,
      DateTime.now().toIso8601String(),
    );
    if (expiresAt == null) {
      await prefs.remove(_subscriptionExpiresAt);
    } else {
      await prefs.setString(
        _subscriptionExpiresAt,
        expiresAt.toIso8601String(),
      );
    }
    if (manageUrl == null || manageUrl.trim().isEmpty) {
      await prefs.remove(_subscriptionManageUrl);
    } else {
      await prefs.setString(_subscriptionManageUrl, manageUrl.trim());
    }
  }

  Future<String?> backendAccessToken() async {
    return _readSecureOrMigrate(_backendAccessToken);
  }

  Future<String?> backendRefreshToken() async {
    return _readSecureOrMigrate(_backendRefreshToken);
  }

  Future<Map<String, dynamic>?> backendUser() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_backendUser);
    if (value == null) return null;
    final decoded = jsonDecode(value);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  Future<DateTime?> backendConnectedAt() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_backendConnectedAt);
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<void> setBackendSession({
    required String accessToken,
    String? refreshToken,
    required DateTime connectedAt,
    Map<String, dynamic>? user,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await _secureStorage.write(key: _backendAccessToken, value: accessToken);
    await prefs.setString(_backendConnectedAt, connectedAt.toIso8601String());
    if (refreshToken == null || refreshToken.isEmpty) {
      // Mantém o refresh token atual durante renovações parciais de sessão.
    } else {
      await _secureStorage.write(
        key: _backendRefreshToken,
        value: refreshToken,
      );
    }
    if (user != null) {
      await prefs.setString(_backendUser, jsonEncode(user));
    }
  }

  Future<void> clearBackendSession() async {
    final prefs = await SharedPreferences.getInstance();
    await _secureStorage.delete(key: _backendAccessToken);
    await _secureStorage.delete(key: _backendRefreshToken);
    await prefs.remove(_backendAccessToken);
    await prefs.remove(_backendRefreshToken);
    await prefs.remove(_backendConnectedAt);
    await prefs.remove(_backendUser);
  }

  Future<String?> _readSecureOrMigrate(String key) async {
    final secureValue = await _secureStorage.read(key: key);
    if (secureValue != null) return secureValue;
    final prefs = await SharedPreferences.getInstance();
    final legacyValue = prefs.getString(key);
    if (legacyValue != null) {
      await _secureStorage.write(key: key, value: legacyValue);
      await prefs.remove(key);
    }
    return legacyValue;
  }
}
