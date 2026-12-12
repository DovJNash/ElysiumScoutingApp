import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'tba_service.dart';

/// An FTC team from The Orange Alliance (V2.0).
class FtcTeam {
  final int number;

  /// TOA's short name ("BTJ").
  final String name;
  final String city;

  const FtcTeam({required this.number, required this.name, this.city = ''});

  factory FtcTeam.fromToa(Map<String, dynamic> json) {
    final number = (json['team_number'] as num?)?.toInt() ??
        int.tryParse('${json['team_key'] ?? ''}') ??
        0;
    final short = '${json['team_name_short'] ?? ''}'.trim();
    final long = '${json['team_name_long'] ?? ''}'.trim();
    return FtcTeam(
      number: number,
      name: short.isNotEmpty
          ? short
          : long.isNotEmpty
              ? long
              : 'Team $number',
      city: '${json['city'] ?? ''}'.trim(),
    );
  }

  factory FtcTeam.fromJson(Map<String, dynamic> json) => FtcTeam(
        number: (json['number'] as num?)?.toInt() ?? 0,
        name: '${json['name'] ?? ''}',
        city: '${json['city'] ?? ''}',
      );

  Map<String, dynamic> toJson() =>
      {'number': number, 'name': name, 'city': city};
}

/// FTC teams: this season's Israeli list (bundled), and The Orange Alliance
/// through the `toa-proxy` server function (which holds the TOA key) for a
/// team that is typed in.
///
/// V2.1: also the Israeli FTC events, and each event's teams, matches and
/// rankings, in the same shapes the app uses for TBA (TbaEvent, TbaTeam,
/// TbaMatch, TbaRankings), so FRC's screens show FTC events as they are.
/// Every list is kept on the device for offline use.
class ToaService {
  ToaService._();
  static final instance = ToaService._();

  static const functionName = 'toa-proxy';

  /// TOA's region of the Israeli FTC teams and events.
  static const israelRegion = 'ISR';

  /// TOA refuses requests that come too fast (V2.1): at most two at a time,
  /// and a refused one is asked again after a pause.
  static const _maxAtOnce = 2;
  int _running = 0;
  final List<Completer<void>> _waiting = [];

  Future<Object?> _get(Map<String, dynamic> body) async {
    if (_running >= _maxAtOnce) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _running++;
    try {
      for (var attempt = 0;; attempt++) {
        try {
          final response = await Supabase.instance.client.functions
              .invoke(functionName, body: body)
              .timeout(const Duration(seconds: 20));
          if (response.status < 200 || response.status >= 300) {
            throw Exception(
                'The Orange Alliance request failed (${response.status})');
          }
          return response.data;
        } on FunctionException catch (error) {
          if (error.status != 429 || attempt >= 2) {
            throw Exception(
                'The Orange Alliance request failed (${error.status})');
          }
          await Future<void>.delayed(Duration(seconds: 2 + attempt * 2));
        }
      }
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }

  /// The Israeli FTC teams of this season, as FIRST lists them
  /// (ftc-events.firstinspires.org, region IL). Bundled with the app, so
  /// the list also works offline. By number.
  static const teamsAsset = 'assets/ftc_israel_teams.json';
  List<FtcTeam>? _israeli;

  Future<List<FtcTeam>> israeliTeams() async {
    return _israeli ??= parseTeamList(await rootBundle.loadString(teamsAsset));
  }

  static List<FtcTeam> parseTeamList(String source) {
    final data = json.decode(source) as Map<String, dynamic>;
    return [
      for (final row in data['teams'] as List)
        FtcTeam.fromJson(Map<String, dynamic>.from(row as Map)),
    ].where((t) => t.number > 0).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
  }

  /// One FTC team by number (for a team typed in by hand), or null when TOA
  /// does not know it.
  Future<FtcTeam?> teamByNumber(int number) async {
    try {
      for (final team in await israeliTeams()) {
        if (team.number == number) return team;
      }
    } catch (_) {}
    try {
      final data = await _get({'kind': 'team', 'team': '$number'});
      final row = data is List && data.isNotEmpty ? data.first : data;
      if (row is Map) {
        final team = FtcTeam.fromToa(Map<String, dynamic>.from(row));
        if (team.number > 0) return team;
      }
    } catch (_) {}
    return null;
  }

  // ------------------------------------------------------------ V2.1 events

  /// TOA event keys look like "2627-ISR-CMP" (TBA's like "2026isios").
  static final _eventKey = RegExp(r'^\d{4}-[A-Z]{2,6}-[A-Z0-9]+$');
  static bool isFtcEventKey(String key) => _eventKey.hasMatch(key);

  /// TOA's season key of the season that ends in [year]: 2027 -> "2627".
  static String seasonKey(int year) {
    String two(int v) => (v % 100).toString().padLeft(2, '0');
    return '${two(year - 1)}${two(year)}';
  }

  /// FIRST's code of each TOA event read so far ("2627-ISR-SOM1" → "ILSOM1"),
  /// for Nexus, which names FTC events by it.
  static final Map<String, String> _firstCodes = {};

  /// The Nexus (ftc.nexus) key of a TOA event: the year the season starts and
  /// FIRST's event code, lower case ("2627-ISR-SOM1" → "2026ilsom1"). Null
  /// for a key that is not an FTC event.
  static Future<String?> nexusKey(String eventKey) async {
    if (!isFtcEventKey(eventKey)) return null;
    final parts = eventKey.split('-');
    final start = int.tryParse(parts[0].substring(0, 2));
    if (start == null) return null;
    var code = _firstCodes[eventKey];
    if (code == null) {
      // Not read this run: the bundled events have every Israeli code.
      final year = 2000 + start + 1;
      for (final row in await FtcOfflineBundle.rows('events', '$year')) {
        eventFromToa(row);
      }
      code = _firstCodes[eventKey];
    }
    // FIRST's code is usually the country and TOA's code ("IL" + "SOM1").
    code ??= '${parts[1] == 'ISR' ? 'IL' : parts[1]}${parts[2]}';
    return '${2000 + start}${code.toLowerCase()}';
  }

  static TbaEvent eventFromToa(Map<String, dynamic> json) {
    final first = '${json['first_event_code'] ?? ''}'.trim();
    if (first.isNotEmpty && json['event_key'] != null) {
      _firstCodes['${json['event_key']}'] = first;
    }
    String day(Object? v) {
      final s = '${v ?? ''}';
      return s.length >= 10 ? s.substring(0, 10) : '';
    }

    // A championship with divisions is one TOA event per division, all with
    // the same name: the division tells them apart.
    final name = '${json['event_name'] ?? json['event_key'] ?? ''}'.trim();
    final division = '${json['division_name'] ?? ''}'.trim();
    final city = '${json['city'] ?? ''}'.trim();
    return TbaEvent(
      key: '${json['event_key'] ?? ''}',
      name: division.isEmpty || division == 'null' ? name : '$name · $division',
      // TOA writes "TBD" before the place is known.
      city: city.toUpperCase() == 'TBD' ? '' : city,
      country: '${json['country'] ?? ''}'.trim(),
      startDate: day(json['start_date']),
      endDate: day(json['end_date']),
    );
  }

  /// One TOA event team row (with its nested team) as a TbaTeam, no logo URL
  /// (FTC teams show their uploaded logo or their number).
  static TbaTeam teamFromToa(Map<String, dynamic> row) {
    final inner = row['team'] is Map
        ? Map<String, dynamic>.from(row['team'] as Map)
        : <String, dynamic>{};
    final team = FtcTeam.fromToa({
      ...inner,
      if (inner['team_number'] == null) 'team_number': row['team_number'],
      if (inner['team_key'] == null) 'team_key': row['team_key'],
    });
    return TbaTeam(
      number: team.number,
      name: team.name,
      country: '${inner['country'] ?? ''}',
      logoUrl: '',
    );
  }

  /// A TOA match as a TbaMatch. Quals ("…-Q012-1") are level 'qm';
  /// playoff bracket matches ("…-E301-1") are 'sf' with the bracket match as
  /// the set; the final bracket is 'f'. Stations 1x are red, 2x blue.
  static TbaMatch? matchFromToa(Map<String, dynamic> json) {
    final key = '${json['match_key'] ?? ''}';
    final parts = RegExp(r'-([A-Z])(\d+)-(\d+)$').firstMatch(key);
    if (parts == null) return null;
    final kind = parts.group(1)!;
    final number = int.tryParse(parts.group(2)!) ?? 0;
    final name = '${json['match_name'] ?? ''}'.toLowerCase();
    String level;
    int set;
    int match;
    if (kind == 'Q') {
      level = 'qm';
      set = 1;
      match = number;
    } else if (kind == 'P') {
      level = 'pm';
      set = 1;
      match = number;
    } else if (name.startsWith('final')) {
      // "Finals 2" (E102) or "Final Bracket … Match 11" (E1101): numbered in
      // order by [matchesFromToa]; the TOA number keeps them apart until then.
      level = 'f';
      set = 1;
      match = number;
    } else {
      // E101 / S101 ...: the bracket match number is the hundreds.
      level = 'sf';
      set = number >= 100 ? number ~/ 100 : number;
      match = int.tryParse(parts.group(3)!) ?? 1;
    }
    if (match <= 0 || set <= 0) return null;
    final red = <int>[];
    final blue = <int>[];
    final stations = <(int, int)>[];
    final surrogates = <int>[];
    for (final p in (json['participants'] as List?) ?? const []) {
      if (p is! Map) continue;
      final station = (p['station'] as num?)?.toInt() ?? 0;
      // TOA's station_status: 1 plays, 0 is a surrogate (2: no show).
      final surrogate = (p['station_status'] as num?)?.toInt() == 0;
      final team = int.tryParse('${p['team_key'] ?? ''}') ??
          ((p['team'] is Map)
              ? ((p['team'] as Map)['team_number'] as num?)?.toInt()
              : null) ??
          0;
      if (team > 0) {
        stations.add((station, team));
        if (surrogate) surrogates.add(team);
      }
    }
    stations.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (station, team) in stations) {
      if (station ~/ 10 == 1) red.add(team);
      if (station ~/ 10 == 2) blue.add(team);
    }
    DateTime? time(Object? v) =>
        v == null ? null : DateTime.tryParse('$v')?.toLocal();
    int? score(Object? v) {
      final n = (v as num?)?.toInt();
      return n == null || n < 0 ? null : n;
    }

    final played = time(json['match_start_time']);
    final red0 = score(json['red_score']);
    final blue0 = score(json['blue_score']);
    // TOA reports 0-0 for a match that has not been played yet.
    final unplayed = played == null && (red0 ?? 0) == 0 && (blue0 ?? 0) == 0;
    return TbaMatch(
      key: key,
      competitionKey: '${json['event_key'] ?? ''}',
      matchLevel: level,
      matchNumber: match,
      setNumber: set,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: time(json['scheduled_time']),
      playedAt: played,
      redScore: unplayed ? null : red0,
      blueScore: unplayed ? null : blue0,
      surrogateTeams: surrogates,
    );
  }

  /// Every match of an event, schedule order. The finals are numbered
  /// 1, 2, 3 in the order they were played (TOA numbers them as bracket
  /// matches, e.g. 10 and 11).
  static List<TbaMatch> matchesFromToa(Iterable<Map<String, dynamic>> rows) {
    final all = [for (final row in rows) matchFromToa(row)]
        .whereType<TbaMatch>()
        .toList();
    final finals = all.where((m) => m.matchLevel == 'f').toList()
      ..sort((a, b) => a.matchNumber.compareTo(b.matchNumber));
    final renumbered = {
      for (var i = 0; i < finals.length; i++)
        finals[i].key: TbaMatch(
          key: finals[i].key,
          competitionKey: finals[i].competitionKey,
          matchLevel: 'f',
          matchNumber: i + 1,
          setNumber: 1,
          redTeams: finals[i].redTeams,
          blueTeams: finals[i].blueTeams,
          scheduledAt: finals[i].scheduledAt,
          playedAt: finals[i].playedAt,
          redScore: finals[i].redScore,
          blueScore: finals[i].blueScore,
          surrogateTeams: finals[i].surrogateTeams,
        ),
    };
    return [for (final m in all) renumbered[m.key] ?? m]
      ..sort(TbaMatch.compareSchedule);
  }

  /// TOA's ranking rows as the app's ranking table: Ranking Points, TBP and
  /// highest score as the ranking columns, OPR as an extra column.
  static TbaRankings rankingsFromToa(List<dynamic> raw) {
    String num2(Object? v) => v is num
        ? (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2))
        : '${v ?? ''}';
    final rows = <TbaRankingRow>[];
    for (final r in raw) {
      if (r is! Map) continue;
      final number = int.tryParse('${r['team_key'] ?? ''}') ?? 0;
      if (number <= 0) continue;
      rows.add(TbaRankingRow(
        rank: (r['rank'] as num?)?.toInt() ?? 0,
        teamNumber: number,
        wins: (r['wins'] as num?)?.toInt() ?? 0,
        losses: (r['losses'] as num?)?.toInt() ?? 0,
        ties: (r['ties'] as num?)?.toInt() ?? 0,
        dq: (r['disqualified'] as num?)?.toInt() ?? 0,
        played: (r['played'] as num?)?.toInt() ?? 0,
        sortValues: [
          num2(r['ranking_points']),
          num2(r['tie_breaker_points']),
          num2(r['highest_qual_score']),
        ],
        extraValues: [num2(r['opr'])],
      ));
    }
    rows.sort((a, b) => a.rank.compareTo(b.rank));
    return TbaRankings(
      sortColumns: const ['Ranking Points', 'TBP', 'High Score'],
      extraColumns: const ['OPR'],
      rows: rows,
    );
  }

  Future<List<dynamic>> _list(Map<String, dynamic> body) async {
    final data = await _get(body);
    final decoded = data is String ? json.decode(data) : data;
    if (decoded is List) return decoded;
    throw Exception('The Orange Alliance sent an unexpected answer');
  }

  /// The Israeli FTC events of the season that ends in [year], by date.
  Future<List<TbaEvent>> israeliEvents({int year = 2027}) async {
    try {
      final raw = await _list({
        'kind': 'events',
        'region': israelRegion,
        'season': seasonKey(year),
      });
      final events = [
        for (final row in raw)
          if (row is Map) eventFromToa(Map<String, dynamic>.from(row)),
      ].where((e) => e.key.isNotEmpty).toList()
        ..sort((a, b) {
          final d = a.startDate.compareTo(b.startDate);
          return d != 0 ? d : a.name.compareTo(b.name);
        });
      if (events.isNotEmpty) {
        await _save('events_$year', [for (final e in events) e.toJson()]);
        return events;
      }
    } catch (_) {
      final cached = await cachedIsraeliEvents(year: year);
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
    return cachedIsraeliEvents(year: year);
  }

  // The cached* methods never ask a server: the copy saved on this device,
  // or else the TOA data bundled in the app (assets/offline/toa_snapshot.json),
  // so FTC also works on a phone that was never online.

  Future<List<TbaEvent>> cachedIsraeliEvents({int year = 2027}) async {
    final saved = await _read('events_$year');
    if (saved.isNotEmpty) return [for (final e in saved) TbaEvent.fromJson(e)];
    return [
      for (final row in await FtcOfflineBundle.rows('events', '$year'))
        eventFromToa(row),
    ].where((e) => e.key.isNotEmpty).toList()
      ..sort((a, b) {
        final d = a.startDate.compareTo(b.startDate);
        return d != 0 ? d : a.name.compareTo(b.name);
      });
  }

  Future<List<TbaTeam>> teamsAtEvent(String eventKey) async {
    try {
      final raw = await _list({'kind': 'event_teams', 'event': eventKey});
      final teams = [
        for (final row in raw)
          if (row is Map) teamFromToa(Map<String, dynamic>.from(row)),
      ].where((t) => t.number > 0).toList()
        ..sort((a, b) => a.number.compareTo(b.number));
      if (teams.isNotEmpty) {
        await _save('teams_$eventKey', [for (final t in teams) t.toJson()]);
        return teams;
      }
    } catch (_) {
      final cached = await cachedTeams(eventKey);
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
    return cachedTeams(eventKey);
  }

  Future<List<TbaTeam>> cachedTeams(String eventKey) async {
    final saved = await _read('teams_$eventKey');
    if (saved.isNotEmpty) return [for (final t in saved) TbaTeam.fromJson(t)];
    return [
      for (final row in await FtcOfflineBundle.rows('event_teams', eventKey))
        teamFromToa(row),
    ].where((t) => t.number > 0).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
  }

  Future<List<TbaMatch>> matchesAtEvent(String eventKey) async {
    try {
      final raw = await _list({'kind': 'event_matches', 'event': eventKey});
      final matches = matchesFromToa([
        for (final row in raw)
          if (row is Map) Map<String, dynamic>.from(row),
      ]);
      if (matches.isNotEmpty) {
        await _save('matches_$eventKey', [for (final m in matches) m.toJson()]);
        return matches;
      }
    } catch (_) {
      final cached = await cachedMatches(eventKey);
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
    return cachedMatches(eventKey);
  }

  Future<List<TbaMatch>> cachedMatches(String eventKey) async {
    final saved = await _read('matches_$eventKey');
    if (saved.isNotEmpty) {
      return [for (final m in saved) TbaMatch.fromJson(m)];
    }
    return matchesFromToa(
      await FtcOfflineBundle.rows('event_matches', eventKey),
    );
  }

  Future<TbaRankings?> rankingsAtEvent(String eventKey) async {
    try {
      final raw = await _list({'kind': 'event_rankings', 'event': eventKey});
      final rankings = rankingsFromToa(raw);
      if (rankings.rows.isEmpty) return cachedRankings(eventKey);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          'toa_rankings_$eventKey', json.encode(rankings.toJson()));
      return rankings;
    } catch (_) {
      final cached = await cachedRankings(eventKey);
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<TbaRankings?> cachedRankings(String eventKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('toa_rankings_$eventKey');
      if (raw == null || raw.isEmpty) {
        final bundled = await FtcOfflineBundle.rows('event_rankings', eventKey);
        if (bundled.isEmpty) return null;
        return rankingsFromToa(bundled);
      }
      return TbaRankings.fromCacheJson(
          Map<String, dynamic>.from(json.decode(raw) as Map));
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(String key, List<Map<String, dynamic>> value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('toa_$key', json.encode(value));
  }

  Future<List<Map<String, dynamic>>> _read(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('toa_$key');
      if (raw == null || raw.isEmpty) return [];
      return [
        for (final row in json.decode(raw) as List)
          Map<String, dynamic>.from(row as Map),
      ];
    } catch (_) {
      return [];
    }
  }
}

/// The Orange Alliance data bundled inside the app (V2.1):
/// `assets/offline/toa_snapshot.json`, built by
/// `tool/ftc_offline_snapshot.py`. The Israeli FTC events of every season the
/// app shows, with each event's teams, matches and rankings as TOA sends
/// them. Used only when this device has no saved copy of its own.
class FtcOfflineBundle {
  FtcOfflineBundle._();

  static const String assetPath = 'assets/offline/toa_snapshot.json';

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

  /// The FTC team logos bundled in the app ({team number: base64 PNG}).
  static Future<Map<String, dynamic>> logos() async {
    final part = (await _load())['logos'];
    return part is Map ? Map<String, dynamic>.from(part) : {};
  }

  /// The TOA rows of [section] ("events" by season year, or "event_teams" /
  /// "event_matches" / "event_rankings" by event key).
  static Future<List<Map<String, dynamic>>> rows(
    String section,
    String key,
  ) async {
    final data = await _load();
    final part = data[section];
    final list = part is Map ? part[key] : null;
    if (list is! List) return const [];
    return [
      for (final row in list)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }
}
