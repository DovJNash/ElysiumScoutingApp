import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/tba_config.dart';
import '../models/match_title.dart';
import '../models/playoffs.dart';
import 'auth_service.dart';
import 'offline_bundle.dart';
import 'ftc_data_service.dart';

class TbaTeam {
  final int number;
  final String name;
  final String country;
  final String logoUrl;

  const TbaTeam({
    required this.number,
    required this.name,
    this.country = '',
    this.logoUrl = '',
  });

  factory TbaTeam.fromJson(Map<String, dynamic> json, {int year = 2027}) {
    final key = json['key']?.toString() ?? '';
    final number = int.tryParse(key.replaceFirst('frc', '')) ?? 0;
    final nickname = json['nickname']?.toString().trim() ?? '';
    final officialName = json['name']?.toString().trim() ?? '';
    return TbaTeam(
      number: number,
      name: nickname.isNotEmpty
          ? nickname
          : officialName.isNotEmpty
              ? officialName
              : 'Team $number',
      country: json['country']?.toString() ?? '',
      logoUrl: json['logoUrl']?.toString() ??
          'https://www.thebluealliance.com/avatar/$year/frc$number.png',
    );
  }

  Map<String, dynamic> toJson() => {
        'key': 'frc$number',
        'nickname': name,
        'country': country,
        'logoUrl': logoUrl,
      };
}

class TbaEvent {
  final String key;
  final String name;
  final String city;
  final String country;

  /// "2026-12-06" ('' when unknown).
  final String startDate;
  final String endDate;

  const TbaEvent({
    required this.key,
    required this.name,
    this.city = '',
    this.country = '',
    this.startDate = '',
    this.endDate = '',
  });

  factory TbaEvent.fromJson(Map<String, dynamic> json) => TbaEvent(
        key: json['key']?.toString() ?? '',
        name: json['name']?.toString() ?? json['key']?.toString() ?? '',
        city: json['city']?.toString() ?? '',
        country: json['country']?.toString() ?? '',
        startDate: json['start_date']?.toString() ?? '',
        endDate: json['end_date']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'name': name,
        'city': city,
        'country': country,
        if (startDate.isNotEmpty) 'start_date': startDate,
        if (endDate.isNotEmpty) 'end_date': endDate,
      };

  /// The event is on [day] (its first to its last day).
  bool isOn(DateTime day) {
    if (startDate.isEmpty || endDate.isEmpty) return false;
    String two(int v) => v.toString().padLeft(2, '0');
    final d = '${day.year}-${two(day.month)}-${two(day.day)}';
    return startDate.compareTo(d) <= 0 && d.compareTo(endDate) <= 0;
  }

  String get label => city.isEmpty ? name : '$name — $city';
}

/// One row of the official TBA ranking table.
class TbaRankingRow {
  final int rank;
  final int teamNumber;
  final int wins;
  final int losses;
  final int ties;
  final int dq;
  final int played;

  /// Values of the ranking columns (same order as [TbaRankings.sortColumns]).
  final List<String> sortValues;

  /// Values of the extra columns (same order as [TbaRankings.extraColumns]).
  final List<String> extraValues;

  const TbaRankingRow({
    required this.rank,
    required this.teamNumber,
    required this.wins,
    required this.losses,
    required this.ties,
    required this.dq,
    required this.played,
    required this.sortValues,
    required this.extraValues,
  });

  String get record => '$wins-$losses-$ties';
}

/// The official ranking table of an event, as TBA reports it. The column
/// names (e.g. "Ranking Score", "Avg Auto Fuel") come from TBA, so the table
/// always matches what TBA shows for that season's game.
class TbaRankings {
  final List<String> sortColumns;
  final List<String> extraColumns;
  final List<TbaRankingRow> rows;

  const TbaRankings({
    required this.sortColumns,
    required this.extraColumns,
    required this.rows,
  });

  static String _format(Object? value, int precision) {
    if (value is num) {
      return precision <= 0 && value == value.roundToDouble()
          ? value.round().toString()
          : value.toStringAsFixed(precision < 0 ? 0 : precision);
    }
    return value?.toString() ?? '';
  }

  factory TbaRankings.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> info(String key) =>
        ((json[key] as List<dynamic>?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    final sortInfo = info('sort_order_info');
    final extraInfo = info('extra_stats_info');

    List<String> values(Object? raw, List<Map<String, dynamic>> columns) {
      final list = raw as List<dynamic>? ?? const [];
      return [
        for (var i = 0; i < columns.length; i++)
          i < list.length
              ? _format(
                  list[i], (columns[i]['precision'] as num?)?.toInt() ?? 0)
              : '',
      ];
    }

    final rows = <TbaRankingRow>[];
    for (final raw in (json['rankings'] as List<dynamic>? ?? const [])) {
      final row = Map<String, dynamic>.from(raw as Map);
      final record = Map<String, dynamic>.from(
        (row['record'] as Map?) ?? const {},
      );
      rows.add(
        TbaRankingRow(
          rank: (row['rank'] as num?)?.toInt() ?? 0,
          teamNumber: int.tryParse(
                (row['team_key'] ?? '').toString().replaceFirst('frc', ''),
              ) ??
              0,
          wins: (record['wins'] as num?)?.toInt() ?? 0,
          losses: (record['losses'] as num?)?.toInt() ?? 0,
          ties: (record['ties'] as num?)?.toInt() ?? 0,
          dq: (row['dq'] as num?)?.toInt() ?? 0,
          played: (row['matches_played'] as num?)?.toInt() ?? 0,
          sortValues: values(row['sort_orders'], sortInfo),
          extraValues: values(row['extra_stats'], extraInfo),
        ),
      );
    }
    rows.sort((a, b) => a.rank.compareTo(b.rank));
    return TbaRankings(
      sortColumns: [for (final c in sortInfo) (c['name'] ?? '').toString()],
      extraColumns: [for (final c in extraInfo) (c['name'] ?? '').toString()],
      rows: rows,
    );
  }

  Map<String, dynamic> toJson() => {
        'sortColumns': sortColumns,
        'extraColumns': extraColumns,
        'rows': [
          for (final r in rows)
            {
              'rank': r.rank,
              'team': r.teamNumber,
              'w': r.wins,
              'l': r.losses,
              't': r.ties,
              'dq': r.dq,
              'played': r.played,
              'sort': r.sortValues,
              'extra': r.extraValues,
            },
        ],
      };

  factory TbaRankings.fromCacheJson(Map<String, dynamic> json) => TbaRankings(
        sortColumns: List<String>.from(json['sortColumns'] as List),
        extraColumns: List<String>.from(json['extraColumns'] as List),
        rows: [
          for (final raw in json['rows'] as List)
            TbaRankingRow(
              rank: (raw['rank'] as num).toInt(),
              teamNumber: (raw['team'] as num).toInt(),
              wins: (raw['w'] as num).toInt(),
              losses: (raw['l'] as num).toInt(),
              ties: (raw['t'] as num).toInt(),
              dq: (raw['dq'] as num).toInt(),
              played: (raw['played'] as num).toInt(),
              sortValues: List<String>.from(raw['sort'] as List),
              extraValues: List<String>.from(raw['extra'] as List),
            ),
        ],
      );
}

class TbaMatch {
  final String key;
  final String competitionKey;
  final String matchLevel;
  final int matchNumber;
  final int setNumber;
  final List<int> redTeams;
  final List<int> blueTeams;
  final DateTime? scheduledAt;

  /// When the match was actually played (TBA's actual_time), null before.
  final DateTime? playedAt;
  final int? redScore;
  final int? blueScore;

  /// Robots that only fill a slot in this match (generated quals). Their
  /// result does not count for them.
  final List<int> surrogateTeams;

  const TbaMatch({
    required this.key,
    required this.competitionKey,
    required this.matchLevel,
    required this.matchNumber,
    required this.setNumber,
    required this.redTeams,
    required this.blueTeams,
    required this.scheduledAt,
    required this.redScore,
    required this.blueScore,
    this.surrogateTeams = const [],
    this.playedAt,
  });

  /// The time to show for the match: when it was played, else when it is
  /// expected to start.
  DateTime? get shownTime => playedAt ?? scheduledAt;

  /// It has a result, or the time it was played.
  bool get wasPlayed => playedAt != null || redScore != null;

  List<int> get allTeams => [...redTeams, ...blueTeams];

  /// "Qualification 12" / "Practice 3" / "SF 2-1".
  String get title => fullMatchTitle(matchLevel, setNumber, matchNumber);

  factory TbaMatch.fromJson(Map<String, dynamic> json) {
    int matchNum(Map<String, dynamic> m) =>
        (m['match_number'] as num?)?.toInt() ?? 0;
    int setNum(Map<String, dynamic> m) =>
        (m['set_number'] as num?)?.toInt() ?? 1;
    List<int> alliance(
      Map<String, dynamic> alliances,
      String color, [
      String field = 'team_keys',
    ]) {
      final teamKeys = (alliances[color]?[field] as List<dynamic>? ?? const []);
      return teamKeys
          .map(
            (key) => int.tryParse(key.toString().replaceFirst('frc', '')) ?? 0,
          )
          .where((number) => number > 0)
          .toList();
    }

    final alliances = json['alliances'] as Map<String, dynamic>? ?? {};
    final time = (json['time'] as num?)?.toInt();
    final predicted = (json['predicted_time'] as num?)?.toInt();
    final timestamp = time ?? predicted;
    final actual = (json['actual_time'] as num?)?.toInt();
    // TBA reports -1 as the score of a match that has not been played yet.
    int? score(String color) {
      final raw = alliances[color];
      final value = raw is Map ? (raw['score'] as num?)?.toInt() : null;
      return (value == null || value < 0) ? null : value;
    }

    final redScore = score('red');
    final blueScore = score('blue');

    return TbaMatch(
      key: json['key']?.toString() ?? '',
      competitionKey: json['event_key']?.toString() ?? '',
      matchLevel: json['comp_level']?.toString() ?? '',
      matchNumber: matchNum(json),
      setNumber: setNum(json),
      redTeams: alliance(alliances, 'red'),
      blueTeams: alliance(alliances, 'blue'),
      scheduledAt: timestamp == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(timestamp * 1000),
      playedAt: actual == null || actual <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(actual * 1000),
      redScore: redScore,
      blueScore: blueScore,
      surrogateTeams: [
        ...alliance(alliances, 'red', 'surrogate_team_keys'),
        ...alliance(alliances, 'blue', 'surrogate_team_keys'),
      ],
    );
  }

  static const _levelOrder = {
    'pm': -1,
    'qm': 0,
    'ef': 1,
    'qf': 2,
    'sf': 3,
    'f': 4
  };

  /// Qualifications first, then eighth-finals ... finals; inside a level by
  /// set and match number (sorting by match number alone mixed the levels).
  static int compareSchedule(TbaMatch a, TbaMatch b) {
    final level = (_levelOrder[a.matchLevel] ?? 9).compareTo(
      _levelOrder[b.matchLevel] ?? 9,
    );
    if (level != 0) return level;
    final set = a.setNumber.compareTo(b.setNumber);
    if (set != 0) return set;
    return a.matchNumber.compareTo(b.matchNumber);
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'event_key': competitionKey,
        'comp_level': matchLevel,
        'match_number': matchNumber,
        'set_number': setNumber,
        // V1.4.1: the times are kept in the saved copy too.
        if (scheduledAt != null)
          'time': scheduledAt!.millisecondsSinceEpoch ~/ 1000,
        if (playedAt != null)
          'actual_time': playedAt!.millisecondsSinceEpoch ~/ 1000,
        'alliances': {
          'red': {
            'team_keys': redTeams.map((n) => 'frc$n').toList(),
            'surrogate_team_keys': [
              for (final n in surrogateTeams)
                if (redTeams.contains(n)) 'frc$n',
            ],
            'score': redScore,
          },
          'blue': {
            'team_keys': blueTeams.map((n) => 'frc$n').toList(),
            'surrogate_team_keys': [
              for (final n in surrogateTeams)
                if (blueTeams.contains(n)) 'frc$n',
            ],
            'score': blueScore,
          },
        },
      };
}

class TbaService {
  TbaService._();
  static final instance = TbaService._();

  /// Increased by the "Refresh TBA data" button. Screens that show TBA data
  /// (schedule, assigned matches, rankings, competition lists) listen to it
  /// and load again.
  final ValueNotifier<int> refreshTick = ValueNotifier<int>(0);

  // V2.1: an FTC account's events, and any FTC event (key "2627-ILSOM1"),
  // come from FTCScout (V2.2) in the same shapes, so every screen that
  // shows TBA data shows FTC data the same way.
  static bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;
  static bool _ftcEvent(String eventKey) =>
      FtcDataService.isFtcEventKey(eventKey);
  static FtcDataService get _ftcData => FtcDataService.instance;

  static List<TbaTeam> _ftcTeams(List<FtcTeam> teams) => [
        for (final t in teams)
          TbaTeam(number: t.number, name: t.name, logoUrl: ''),
      ];

  Future<List<TbaTeam>> teamsAtEvent(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.teamsAtEvent(eventKey);
    final cached = await cachedTeams(eventKey);
    try {
      final result = await _get('/event/$eventKey/teams/simple');
      final year = int.tryParse(eventKey.substring(0, 4)) ?? 2027;
      final teams = (result as List).map(
        (e) => TbaTeam.fromJson(e as Map<String, dynamic>, year: year),
      );
      final list = teams.where((team) => team.number > 0).toList()
        ..sort((a, b) => a.number.compareTo(b.number));
      if (list.isEmpty && cached.isNotEmpty) return cached;
      await _cache(
        'teams_$eventKey',
        list.map((team) => team.toJson()).toList(),
      );
      return list;
    } catch (_) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  /// Israeli district teams = the teams of EVERY Israeli district event of the
  /// season, merged into one list. If the season has no events yet (before it
  /// is published) the district's own team list and then the previous season
  /// are used, so registration is never an empty screen.
  Future<List<TbaTeam>> israeliTeams({int year = 2027}) async {
    if (_ftc) return _ftcTeams(await _ftcData.israeliTeams());
    final cached = await cachedIsraeliTeams(year: year);
    Object? failure;
    for (final y in [year, year - 1]) {
      final byNumber = <int, TbaTeam>{};
      try {
        final events = await israeliDistrictEvents(year: y);
        final perEvent = await Future.wait(
          events.map((event) async {
            try {
              return await teamsAtEvent(event.key);
            } catch (_) {
              return <TbaTeam>[];
            }
          }),
        );
        for (final teams in perEvent) {
          for (final team in teams) {
            byNumber.putIfAbsent(team.number, () => team);
          }
        }
      } catch (error) {
        failure = error;
      }
      if (byNumber.isEmpty) {
        try {
          final result = await _get('/district/${y}isr/teams/simple');
          for (final row in result as List) {
            final team = TbaTeam.fromJson(
              row as Map<String, dynamic>,
              year: year,
            );
            if (team.number > 0) byNumber.putIfAbsent(team.number, () => team);
          }
          failure = null;
        } catch (error) {
          failure = error;
        }
      }
      if (byNumber.isNotEmpty) {
        final teams = byNumber.values.toList()
          ..sort((a, b) => a.number.compareTo(b.number));
        await _cache(
          'israeli_teams_$year',
          teams.map((team) => team.toJson()).toList(),
        );
        return teams;
      }
    }
    if (cached.isNotEmpty) return cached;
    if (failure != null) throw failure;
    return [];
  }

  Future<TbaTeam> teamByNumber(int teamNumber) async {
    if (teamNumber <= 0) throw ArgumentError.value(teamNumber, 'teamNumber');
    if (_ftc) {
      final team = await _ftcData.teamByNumber(teamNumber);
      if (team == null) throw StateError('Unknown FTC team $teamNumber');
      return _ftcTeams([team]).single;
    }
    try {
      final result = await _get('/team/frc$teamNumber/simple');
      return TbaTeam.fromJson(result as Map<String, dynamic>);
    } catch (_) {
      for (final year in [2027, 2026]) {
        for (final team in await cachedIsraeliTeams(year: year)) {
          if (team.number == teamNumber) return team;
        }
      }
      rethrow;
    }
  }

  Future<List<TbaEvent>> israeliDistrictEvents({int year = 2027}) async {
    final cached = await cachedIsraeliDistrictEvents(year: year);
    try {
      final result = await _get('/district/${year}isr/events/simple');
      final events = (result as List)
          .map((row) => TbaEvent.fromJson(row as Map<String, dynamic>))
          .where((event) => event.key.isNotEmpty)
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      if (events.isEmpty && cached.isNotEmpty) return cached;
      await _cache(
        'israeli_district_events_$year',
        events.map((event) => event.toJson()).toList(),
      );
      return events;
    } catch (_) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<List<TbaEvent>> israeliEvents({int year = 2027}) async {
    if (_ftc) return _ftcData.israeliEvents(year: year);
    final cached = await cachedIsraeliEvents(year: year);
    try {
      final result = await _get('/events/$year/simple');
      final events = (result as List)
          .map((row) => TbaEvent.fromJson(row as Map<String, dynamic>))
          .where(
            (event) =>
                event.key.startsWith('$year') &&
                event.country.trim().toLowerCase() == 'israel',
          )
          .toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      if (events.isEmpty && cached.isNotEmpty) return cached;
      await _cache(
        'israeli_events_$year',
        events.map((event) => event.toJson()).toList(),
      );
      return events;
    } catch (_) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  /// Every TBA event of [year], anywhere in the world (V1.5.1: a competition
  /// can take its teams from one), by start date. The last copy is kept for
  /// offline use.
  Future<List<TbaEvent>> eventsOfYear(int year) async {
    final saved = await _readCache('events_$year');
    try {
      final result = await _get('/events/$year/simple');
      final events = (result as List)
          .map((row) => TbaEvent.fromJson(row as Map<String, dynamic>))
          .where((event) => event.key.isNotEmpty)
          .toList()
        ..sort((a, b) {
          final date = a.startDate.compareTo(b.startDate);
          return date != 0 ? date : a.name.compareTo(b.name);
        });
      if (events.isNotEmpty) {
        await _cache(
          'events_$year',
          events.map((event) => event.toJson()).toList(),
        );
      }
      return events;
    } catch (_) {
      if (saved.isNotEmpty) return saved.map(TbaEvent.fromJson).toList();
      rethrow;
    }
  }

  // The cached* methods never ask a server: they return the copy saved on
  // this device, or else the data bundled in the app (V1.4.7), so a phone
  // that was never online still has the events, teams and schedules.

  Future<List<TbaEvent>> cachedIsraeliEvents({int year = 2027}) async {
    if (_ftc) return _ftcData.cachedIsraeliEvents(year: year);
    final saved = await _readCache('israeli_events_$year');
    return (saved.isNotEmpty ? saved : await OfflineBundle.events(year))
        .map(TbaEvent.fromJson)
        .toList();
  }

  Future<List<TbaEvent>> cachedIsraeliDistrictEvents({int year = 2027}) async {
    final saved = await _readCache('israeli_district_events_$year');
    return (saved.isNotEmpty
            ? saved
            : await OfflineBundle.events(year, districtOnly: true))
        .map(TbaEvent.fromJson)
        .toList();
  }

  Future<List<TbaTeam>> cachedIsraeliTeams({int year = 2027}) async {
    if (_ftc) return _ftcTeams(await _ftcData.israeliTeams());
    final saved = await _readCache('israeli_teams_$year');
    return (saved.isNotEmpty
            ? saved
            : await OfflineBundle.israeliTeams(year: year))
        .map(TbaTeam.fromJson)
        .toList();
  }

  /// Practice matches from TBA's practice list, read as level 'pm', set 1
  /// (TBA sends set 0; Nexus practice matches and assignments use set 1).
  static List<TbaMatch> practiceMatches(List<dynamic> raw) => [
        for (final e in raw)
          if (e is Map)
            TbaMatch.fromJson({
              ...Map<String, dynamic>.from(e),
              'comp_level': 'pm',
              'set_number': 1,
            }),
      ];

  Future<List<TbaMatch>> matchesAtEvent(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.matchesAtEvent(eventKey);
    final cached = await cachedMatches(eventKey);
    try {
      final result = await _get('/event/$eventKey/matches/simple');
      final matches = (result as List)
          .map((e) => TbaMatch.fromJson(e as Map<String, dynamic>))
          .toList();
      // TBA lists practice matches separately (not in the list above).
      try {
        final practice = await _get('/event/$eventKey/matches/practice/simple');
        if (practice is List) {
          matches.addAll(practiceMatches(practice));
        }
      } catch (_) {
        // Older server or no practice list: keep the practice matches
        // saved before.
        matches.addAll(cached.where((m) => m.matchLevel == 'pm'));
      }
      if (matches.isEmpty && cached.isNotEmpty) return cached;
      matches.sort(TbaMatch.compareSchedule);
      await _cache(
        'matches_$eventKey',
        matches.map((match) => match.toJson()).toList(),
      );
      return matches;
    } catch (_) {
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  /// Official ranking table of an event. Falls back to the last copy saved on
  /// this device when TBA cannot be reached.
  Future<TbaRankings?> rankingsAtEvent(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.rankingsAtEvent(eventKey);
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = 'tba_rankings_$eventKey';
    try {
      final result = await _get('/event/$eventKey/rankings');
      if (result is! Map) return await cachedRankings(eventKey);
      final rankings = TbaRankings.fromJson(Map<String, dynamic>.from(result));
      if (rankings.rows.isEmpty) return await cachedRankings(eventKey);
      await prefs.setString(cacheKey, json.encode(rankings.toJson()));
      return rankings;
    } catch (_) {
      final cached = await cachedRankings(eventKey);
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<TbaRankings?> cachedRankings(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.cachedRankings(eventKey);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('tba_rankings_$eventKey');
    if (raw == null || raw.isEmpty) return null;
    try {
      return TbaRankings.fromCacheJson(
        Map<String, dynamic>.from(json.decode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  /// The playoff alliances as the source lists them (V2.2.5). Empty when it
  /// has none yet, or cannot say: the app then works them out from the
  /// playoff matches.
  Future<List<PlayoffAlliance>> alliancesAtEvent(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.alliancesAtEvent(eventKey);
    try {
      final result = await _get('/event/$eventKey/alliances');
      final list = PlayoffAlliance.fromTba(result is List ? result : const []);
      if (list.isNotEmpty) {
        await _cache('alliances_$eventKey', [for (final a in list) a.toJson()]);
        return list;
      }
    } catch (_) {}
    return cachedAlliances(eventKey);
  }

  Future<List<PlayoffAlliance>> cachedAlliances(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.cachedAlliances(eventKey);
    return [
      for (final row in await _readCache('alliances_$eventKey'))
        PlayoffAlliance.fromJson(row),
    ];
  }

  Future<List<TbaTeam>> cachedTeams(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.cachedTeams(eventKey);
    final saved = await _readCache('teams_$eventKey');
    return (saved.isNotEmpty ? saved : await OfflineBundle.teamsAt(eventKey))
        .map((e) => TbaTeam.fromJson(e))
        .toList();
  }

  Future<List<TbaMatch>> cachedMatches(String eventKey) async {
    if (_ftcEvent(eventKey)) return _ftcData.cachedMatches(eventKey);
    final saved = await _readCache('matches_$eventKey');
    return (saved.isNotEmpty ? saved : await OfflineBundle.matchesAt(eventKey))
        .map((e) => TbaMatch.fromJson(e))
        .toList();
  }

  /// Read-only TBA requests go through the server-side allowlisted proxy.
  Future<dynamic> _get(String path) async {
    final FunctionResponse response;
    try {
      response = await Supabase.instance.client.functions.invoke(
          TbaConfig.functionName,
          body: {'path': path}).timeout(const Duration(seconds: 25));
    } on FunctionException catch (error) {
      // supabase_flutter throws (instead of returning) on a non-2xx answer,
      // e.g. 400 when the deployed tba-proxy does not allow this path yet.
      throw Exception('TBA request failed (${error.status}) for $path');
    } on Exception catch (error) {
      final message = error.toString();
      if (message.contains('Requested function was not found')) {
        throw StateError(
            'The server needs an update for this version of the app. Ask your team Leader.');
      }
      throw Exception(
        kDebugMode
            ? 'Could not reach The Blue Alliance: $error'
            : 'Could not reach The Blue Alliance. Check your internet connection.',
      );
    }
    if (response.status < 200 || response.status >= 300) {
      throw Exception('TBA request failed (${response.status}) for $path');
    }
    final data = response.data;
    if (data is String) return json.decode(data);
    return data;
  }

  Future<void> _cache(String key, List<Map<String, dynamic>> value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tba_$key', json.encode(value));
  }

  Future<List<Map<String, dynamic>>> _readCache(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('tba_$key');
      if (raw == null || raw.isEmpty) return [];
      return [
        for (final row in json.decode(raw) as List)
          Map<String, dynamic>.from(row as Map),
      ];
    } catch (_) {
      return []; // an unreadable copy is the same as none
    }
  }
}
