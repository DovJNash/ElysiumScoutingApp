import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notification_device.dart';

class AppSettingsService extends ChangeNotifier {
  AppSettingsService._();
  static final AppSettingsService instance = AppSettingsService._();

  static const _darkModeKey = 'elysium_dark_mode';
  static const _notifyKey = 'elysium_notify_';
  ThemeMode _themeMode = ThemeMode.light;

  /// The notifications that were turned off (V3.1.2), by their channel.
  final Set<String> _notifyOff = {};

  ThemeMode get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == ThemeMode.dark;

  bool notifies(NoticeKind kind) => !_notifyOff.contains(kind.channel);

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    for (final kind in NoticeKind.values) {
      if (prefs.getBool('$_notifyKey${kind.channel}') == false) {
        _notifyOff.add(kind.channel);
      }
    }
    _themeMode =
        prefs.getBool(_darkModeKey) == true ? ThemeMode.dark : ThemeMode.light;
  }

  Future<void> setDarkMode(bool enabled) async {
    final next = enabled ? ThemeMode.dark : ThemeMode.light;
    if (_themeMode == next) return;
    _themeMode = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkModeKey, enabled);
  }

  Future<void> setNotifies(NoticeKind kind, bool enabled) async {
    if (notifies(kind) == enabled) return;
    enabled ? _notifyOff.remove(kind.channel) : _notifyOff.add(kind.channel);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_notifyKey${kind.channel}', enabled);
  }
}
