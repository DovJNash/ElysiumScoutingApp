import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import '../main.dart' as app;
import '../services/auth_service.dart';
import 'pretend_data.dart';
import 'pretend_server.dart';

/// The test app: the whole app with a pretend event inside, for one phone.
/// It never reaches the server of the real app. How to build it: README.md.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!SupabaseConfig.url.endsWith('.invalid')) {
    throw StateError(
        'Build the test app with an address that ends in .invalid');
  }
  final prefs = await SharedPreferences.getInstance();
  final now = DateTime.now();

  DateTime? saved(String key) => DateTime.tryParse(prefs.getString(key) ?? '');
  final opened = saved(_openedKey);
  final firstStart = opened ?? now;
  // The event goes on where it was; after three hours it begins again.
  final started = saved(_startKey);
  final goesOn = started != null &&
      now.difference(started) < const Duration(hours: 3) &&
      !started.isAfter(now);
  final start = goesOn ? started : now;

  await prefs.setString(_openedKey, firstStart.toIso8601String());
  await prefs.setString(_startKey, start.toIso8601String());
  final data = jsonDecode(pretendDataJson) as Map<String, dynamic>;
  if (opened == null) {
    await prefs.setString('elysium_current_event_id', data['event'] as String);
    await prefs.setInt('elysium_current_event_year', 2026);
  }

  final server = PretendServer(
    data,
    firstStart: firstStart,
    start: start,
    log: [
      for (final entry in jsonDecode(prefs.getString(_logKey) ?? '[]') as List)
        Map<String, dynamic>.from(entry as Map),
    ],
    onLog: (log) => prefs.setString(_logKey, jsonEncode(log)),
  );
  await app.startApp(
    client: server,
    signIn: () async {
      if (opened != null) return; // whoever signed in last, or nobody
      await AuthService.instance.login(
        name: 'Demo Leader',
        password: PretendServer.password,
      );
    },
  );
}

const _openedKey = 'demo_opened';
const _startKey = 'demo_event_start';
const _logKey = 'demo_sent';
