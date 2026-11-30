import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OrbyxPassKey {
  static const _deviceKey = 'orbyx_trusted_device_v1';
  static final client = Supabase.instance.client;

  static String _newDeviceToken() {
    final random = Random.secure();
    return List.generate(32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static String _digest(String token) =>
    sha256.convert(utf8.encode(token)).toString();

  static Future<void> enroll() async {
    if (client.auth.currentUser == null) {
      throw StateError('Sign in before linking this device.');
    }
    final token = _newDeviceToken();
    await client.rpc('trust_orbyx_device',
      params: {'device_digest': _digest(token)});
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_deviceKey, token)) {
      throw StateError('Could not save the trusted device.');
    }
  }

  /// Verify the current account password on the server, rotate the six-digit
  /// key, revoke old trusted devices and trust this device with a NEW token.
  /// The user is signed out only after the server confirms the rotation.
  static Future<void> resetPassKey({
    required String currentPassword,
    required String newKey,
  }) async {
    if (client.auth.currentUser == null) {
      throw StateError('Sign in to reset your PASS KEY.');
    }
    if (!RegExp(r'^\\d{6}
  static Future<bool> hasTrustedDevice() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_deviceKey)?.isNotEmpty ?? false);
  }

  static Future<bool> login(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_deviceKey);
    if (token == null || token.isEmpty) return false;
    return _exchange({'pin':pin,'device':token});
  }

  static Future<bool> recover(String handle, String password) =>
      _exchange({'mode':'password','handle':handle,'password':password});

  static Future<bool> _exchange(Map<String,String> body) async {
    final response = await client.functions.invoke('orbyx-login', body: body);
    final data = response.data;
    if (data is! Map || data['refresh'] is! String) return false;
    final session = await client.auth.setSession(data['refresh'] as String);
    return session.session != null && session.user != null;
  }
}
).hasMatch(newKey)) {
      throw ArgumentError('PASS KEY must contain exactly six digits.');
    }
    if (currentPassword.isEmpty) {
      throw ArgumentError('Current account password is required.');
    }
    final token = _newDeviceToken();
    final response = await client.functions.invoke('orbyx-passkey-reset',
      body: {
        'password': currentPassword,
        'new_key': newKey,
        'device_digest': _digest(token),
      },
    );
    final data = response.data;
    if (response.status != 200 || data is! Map || data['ok'] != true) {
      throw StateError(data is Map && data['message'] is String
        ? data['message'] as String
        : 'Unable to reset PASS KEY. Verify your current password.');
    }

    // Save the fresh token for the next PASS KEY login.
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_deviceKey, token)) {
      // The key is already rotated; password recovery remains available.
      throw StateError('PASS KEY updated, but device linking failed. '
        'Please sign in with User ID and password.');
    }

    // Revoke refresh tokens on other devices, and return this one to login.
    try {
      await client.auth.signOut(scope: SignOutScope.global);
    } catch (_) {
      await client.auth.signOut(scope: SignOutScope.local);
    }
  }

  static Future<bool> hasTrustedDevice() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_deviceKey)?.isNotEmpty ?? false);
  }

  static Future<bool> login(String pin) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_deviceKey);
    if (token == null) return false;
    return _exchange({'pin':pin,'device':token});
  }

  static Future<bool> recover(String handle, String password) =>
      _exchange({'mode':'password','handle':handle,'password':password});

  static Future<bool> _exchange(Map<String,String> body) async {
    final response = await client.functions.invoke('orbyx-login', body: body);
    final refresh = response.data['refresh'];
    if (refresh is! String) return false;
    await client.auth.setSession(refresh);
    return true;
  }
}
