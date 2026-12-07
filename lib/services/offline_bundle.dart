import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// The Blue Alliance data bundled inside the app (V1.4.7):
/// `assets/offline/tba_snapshot.json`. It holds the Israeli teams, the
/// Israeli events of every season the app shows, and the team lists and
/// match schedules known when the version was built.
///
/// It is only used when this device has no saved copy of its own and the
/// server cannot be reached, so a phone that was never online still has the
/// events, teams and schedules to scout with. A copy saved on the device
/// (from the server) always wins over it.
///
/// The data is kept as plain TBA-shaped JSON maps, so TbaService reads it
/// with the same code as the server's answers.
class OfflineBundle {
  OfflineBundle._();

  static const String assetPath = 'assets/offline/tba_snapshot.json';

  static Map<String, dynamic>? _data;
  static Future<Map<String, dynamic>>? _loading;

  static Future<Map<String, dynamic>> _load() {
    final data = _data;
    if (data != null) return Future.value(data);
    return _loading ??= () async {
      try {
        final raw = await rootBundle.loadString(assetPath);
        return _data = Map<String, dynamic>.from(json.decode(raw) as Map);
      } catch (_) {
        return _data = <String, dynamic>{};
      } finally {
        _loading = null;
      }
    }();
  }

  /// Tests only: use [data] instead of the asset.
  static void debugSet(Map<String, dynamic>? data) => _data = data;

  static String _teamName(Map<String, dynamic> data, int number) {
    for (final t in (data['teams'] as List? ?? const [])) {
      if (t is Map && t['number'] == number) {
        return (t['name'] ?? '').toString();
      }
    }
    return '';
  }

  /// TBA "team simple" JSON for [numbers], with the logo of [year].
  static List<Map<String, dynamic>> _teamJson(
    Map<String, dynamic> data,
    Iterable<int> numbers,
    int year,
  ) =>
      [
        for (final n in numbers)
          {
            'key': 'frc$n',
            'nickname': _teamName(data, n).isEmpty
                ? 'Team $n'
                : _teamName(data, n),
            'country': 'Israel',
            'logoUrl': 'https://www.thebluealliance.com/avatar/$year/frc$n.png',
          },
      ];

  /// Every Israeli team (TBA "team simple" JSON).
  static Future<List<Map<String, dynamic>>> israeliTeams({
    int year = 2027,
  }) async {
    final data = await _load();
    final numbers = [
      for (final t in (data['teams'] as List? ?? const []))
        if (t is Map && t['number'] is num) (t['number'] as num).toInt(),
    ]..sort();
    return _teamJson(data, numbers, year);
  }

  /// The Israeli events of [year] (TBA "event simple" JSON). District
  /// events only with [districtOnly] (no off-season events).
  static Future<List<Map<String, dynamic>>> events(
    int year, {
    bool districtOnly = false,
  }) async {
    final data = await _load();
    final events = (data['events'] as Map?)?['$year'] as List? ?? const [];
    return [
      for (final e in events)
        if (e is Map &&
            (!districtOnly ||
                RegExp(r'^\d{4}is(de\d+|cmp)$').hasMatch('${e['key']}')))
          {
            ...Map<String, dynamic>.from(e),
            'country': 'Israel',
          },
    ];
  }

  /// The teams of [eventKey]: its bundled team list, or every Israeli team
  /// for a bundled event whose team list is not known yet. Empty for an
  /// event that is not in the bundle.
  static Future<List<Map<String, dynamic>>> teamsAt(String eventKey) async {
    final data = await _load();
    final year = int.tryParse(eventKey.length >= 4
            ? eventKey.substring(0, 4)
            : '') ??
        2027;
    final roster = (data['rosters'] as Map?)?[eventKey];
    if (roster is List && roster.isNotEmpty) {
      return _teamJson(
        data,
        [for (final n in roster) (n as num).toInt()]..sort(),
        year,
      );
    }
    final known = (await events(year)).any((e) => e['key'] == eventKey);
    return known ? israeliTeams(year: year) : const [];
  }

  /// The bundled schedule of [eventKey] (TBA "match simple" JSON, no times
  /// or scores). Empty when it is not known.
  static Future<List<Map<String, dynamic>>> matchesAt(String eventKey) async {
    final data = await _load();
    final rows = (data['matches'] as Map?)?[eventKey] as List? ?? const [];
    List<String> keys(Object? teams) =>
        [for (final n in (teams as List? ?? const [])) 'frc$n'];
    return [
      for (final r in rows)
        if (r is List && r.length >= 5)
          {
            'key': '${eventKey}_${r[0] == 'qm' ? 'qm${r[2]}' : '${r[0]}${r[1]}m${r[2]}'}',
            'event_key': eventKey,
            'comp_level': r[0],
            'set_number': r[1],
            'match_number': r[2],
            'alliances': {
              'red': {'team_keys': keys(r[3]), 'score': -1},
              'blue': {'team_keys': keys(r[4]), 'score': -1},
            },
          },
    ];
  }
}
