import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';

/// Holds the logged-in user and the JWT, and persists them on the phone.
class SessionProvider extends ChangeNotifier {
  SessionProvider(this.api, this.auth);

  final ApiClient api;
  final AuthService auth;

  static const _kToken = 'token';
  static const _kUser = 'user';
  static const _kBase = 'api_base';

  SharedPreferences? _prefs;
  bool ready = false;
  AppUser? user;

  /// Set by main.dart: clears other providers and returns to the root route.
  VoidCallback? onLoggedOut;

  bool get isLoggedIn => api.token != null && user != null;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final savedBase = _prefs!.getString(_kBase);
    if (savedBase != null && savedBase.isNotEmpty) api.baseUrl = savedBase;
    api.token = _prefs!.getString(_kToken);
    final cached = _prefs!.getString(_kUser);
    if (cached != null) {
      try {
        user = AppUser.fromJson(jsonDecode(cached) as Map<String, dynamic>);
      } catch (_) {
        user = null;
      }
    }
    if (user == null) api.token = null;
    api.onUnauthorized = () => unawaited(logout());
    ready = true;
    notifyListeners();
    if (isLoggedIn) unawaited(_verify());
  }

  /// Re-checks the stored token in the background. If the server is off we keep
  /// the session; screens show their own error state.
  Future<void> _verify() async {
    try {
      user = await auth.me();
      await _saveUser();
      notifyListeners();
    } on ApiException {
      // 401 is handled by ApiClient.onUnauthorized; network errors are ignored here.
    }
  }

  Future<void> login(String email, String password) async {
    final result = await auth.login(email, password);
    api.token = result.token;
    user = result.user;
    await _prefs?.setString(_kToken, result.token);
    await _saveUser();
    notifyListeners();
  }

  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
  }) async {
    await auth.register(name: name, email: email, phone: phone, password: password);
    await login(email, password);
  }

  /// Logging out clears the token from the phone.
  Future<void> logout() async {
    if (api.token == null && user == null) return;
    api.token = null;
    user = null;
    await _prefs?.remove(_kToken);
    await _prefs?.remove(_kUser);
    onLoggedOut?.call();
    notifyListeners();
  }

  Future<void> setBaseUrl(String url) async {
    var v = url.trim();
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    api.baseUrl = v;
    await _prefs?.setString(_kBase, v);
    notifyListeners();
  }

  Future<void> _saveUser() async {
    if (user != null) await _prefs?.setString(_kUser, jsonEncode(user!.toJson()));
  }
}
