import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OrbyxPassKey {
  static const _deviceKey = 'orbyx_trusted_device_v1';
  static final client = Supabase.instance.client;

  static Future<void> enroll() async {
    final bytes = Random.secure();
    final token = List.generate(32, (_) => bytes.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    final digest = sha256.convert(utf8.encode(token)).toString();
    await client.rpc('trust_orbyx_device', params: {'device_digest': digest});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceKey, token);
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
