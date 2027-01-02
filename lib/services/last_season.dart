import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'blob_store.dart';

/// The events of FRC 2026, which the app does not show since V3.2.
const lastSeasonEvents = [
  '2026isde1',
  '2026isde2',
  '2026isde3',
  '2026isde4',
  '2026iscmp',
  '2026isios',
  '2026isrtp',
];

/// Removes the pick lists and robot pictures of last season that this device
/// kept, once for each [team]. Forms leave a device when the server no longer
/// has them. What was not sent yet stays.
Future<void> forgetLastSeason(int team) async {
  final prefs = await SharedPreferences.getInstance();
  final done = 'last_season_forgotten_$team';
  if (team <= 0 || prefs.getBool(done) == true) return;
  final store = BlobStore.instance;
  Future<Object?> read(String key) async {
    final raw = await store.read(key);
    return raw == null || raw.isEmpty ? null : json.decode(raw);
  }

  try {
    final unsent = switch (await read('robot_photos_waiting')) {
      final List list => {for (final e in list) '$e'},
      _ => const <String>{},
    };
    for (final event in lastSeasonEvents) {
      final list = 'pick_list_${team}_$event';
      if (await read(list) case final Map saved) {
        if ((saved['waiting'] as Map? ?? const {}).isEmpty) {
          await store.delete(list);
        }
      }
      if (await read('robot_photos_$event') case final Map index) {
        final robots = [...index['teams'] as List? ?? const []];
        if (robots.any((r) => unsent.contains('$event|$r'))) continue;
        for (final robot in robots) {
          await store.delete('robot_photo_${event}_$robot');
        }
        await store.delete('robot_photos_$event');
      }
    }
    await prefs.setBool(done, true);
  } catch (_) {
    // Tried again at the next start.
  }
}
