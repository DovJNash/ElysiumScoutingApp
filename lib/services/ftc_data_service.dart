import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/ftc_team_numbers.dart';
import '../models/playoffs.dart';
import 'tba_service.dart';

/// An FTC team (V2.0).
class FtcTeam {
  final int number;
  final String name;
  final String city;

  /// Where FTCScout keeps the team's logo; empty when it has none.
  final String logoUrl;

  const FtcTeam({
    required this.number,
    required this.name,
    this.city = '',
    this.logoUrl = '',
  });

  /// A team as FTCScout sends it (through `ftcscout-proxy`).
  factory FtcTeam.fromScout(Map<String, dynamic> json) {
    final number = (json['number'] as num?)?.toInt() ??
        int.tryParse('${json['number'] ?? ''}') ??
        0;
    final name = '${json['name'] ?? ''}'.trim();
    final city = '${json['city'] ?? ''}'.trim();
    final logo = '${json['avatar'] ?? ''}'.trim();
    return FtcTeam(
      number: number,
      name: name.isEmpty || name == 'null' ? 'Team $number' : name,
      city: city == 'null' ? '' : city,
      logoUrl: logo.startsWith('https://') ? logo : '',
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

/// FTC data (V2.2: from FTCScout, https://ftcscout.org, through the
/// `ftcscout-proxy` server function; before, The Orange Alliance):
/// the Israeli FTC teams and events, and each event's teams, matches and
/// rankings, in the shapes the app uses for TBA (TbaEvent, TbaTeam,
/// TbaMatch, TbaRankings), so FRC's screens show FTC events as they are.
/// Every list is kept on the device, and the app has a copy of all of it
/// (`assets/offline/ftc_snapshot.json`) for a phone that was never online.
///
/// FTC event keys are the season and FIRST's event code: "2627-ILSOM1" is
/// South League Meet #1 of 2026/27 (FTCScout season 2026, code ILSOM1).
class FtcDataService {
  FtcDataService._();
  static final instance = FtcDataService._();

  static const functionName = 'ftcscout-proxy';

  // At most two requests at a time, and a refused one is asked again after
  // a pause, so opening an event does not flood the server.
  static const _maxAtOnce = 2;
  int _running = 0;
  final List<Completer<void>> _waiting = [];

  /// For tests: answers instead of the server.
  @visibleForTesting
  static Future<Object?> Function(Map<String, dynamic> body)? debugAnswer;

  /// Requests on their way. A screen asks for an event's teams, rankings and
  /// numbers together, which is one and the same answer.
  final Map<String, Future<Object?>> _onTheWay = {};

  Future<Object?> _get(Map<String, dynamic> body) {
    final key = json.encode(body);
    return _onTheWay[key] ??= _ask(body).whenComplete(() {
      // Not returned: it would wait for itself.
      _onTheWay.remove(key);
    });
  }

  Future<Object?> _ask(Map<String, dynamic> body) async {
    if (_running >= _maxAtOnce) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _running++;
    try {
      if (debugAnswer case final answer?) return await answer(body);
      for (var attempt = 0;; attempt++) {
        try {
          final response = await Supabase.instance.client.functions
              .invoke(functionName, body: body)
              .timeout(const Duration(seconds: 20));
          if (response.status < 200 || response.status >= 300) {
            throw Exception('FTCScout request failed (${response.status})');
          }
          final data = response.data;
          return data is String ? json.decode(data) : data;
        } on FunctionException catch (error) {
          if (error.status != 429 || attempt >= 2) {
            throw Exception('FTCScout request failed (${error.status})');
          }
          await Future<void>.delayed(Duration(seconds: 2 + attempt * 2));
        }
      }
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }

  Future<List<Map<String, dynamic>>> _list(Map<String, dynamic> body) async {
    final data = await _get(body);
    if (data is! List) throw Exception('FTCScout sent an unexpected answer');
    return [
      for (final row in data)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  // ------------------------------------------------------------------ teams

  /// The Israeli FTC teams of this season, as FIRST lists them
  /// (ftc-events.firstinspires.org, region IL), for sign-up. Bundled with
  /// the app, so the list also works offline. By number.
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

  /// One FTC team by number (for a team typed in by hand), or null when
  /// FTCScout does not know it.
  Future<FtcTeam?> teamByNumber(int number) async {
    try {
      for (final team in await israeliTeams()) {
        if (team.number == number) return team;
      }
    } catch (_) {}
    try {
      final data = await _get({'kind': 'team', 'team': number});
      if (data is Map) {
        final team = FtcTeam.fromScout(Map<String, dynamic>.from(data));
        if (team.number > 0) return team;
      }
    } catch (_) {}
    return null;
  }

  /// Names of the Israeli teams (an event's team list has numbers only):
  /// saved on the device, else the bundled copy; asked from FTCScout once a
  /// run when online.
  Map<int, FtcTeam>? _names;
  bool _namesAsked = false;

  Future<Map<int, FtcTeam>> _teamNames() async {
    if (!_namesAsked) {
      _namesAsked = true;
      try {
        final rows = await _list({'kind': 'teams'});
        if (rows.isNotEmpty) {
          await _save('teams', rows);
          _names = _byNumber(rows);
        }
      } catch (_) {}
    }
    if (_names != null) return _names!;
    final saved = await _read('teams');
    _names = _byNumber(
      saved.isNotEmpty ? saved : await FtcOfflineBundle.list('teams'),
    );
    return _names!;
  }

  /// The logos FTCScout has now ({team number: address}).
  Future<Map<int, String>> scoutLogoUrls() async =>
      _logoUrls((await _teamNames()).values);

  static Map<int, String> _logoUrls(Iterable<FtcTeam> teams) => {
        for (final team in teams)
          if (team.logoUrl.isNotEmpty) team.number: team.logoUrl,
      };

  /// The logo addresses of the bundled team list: the ones the app has
  /// built in.
  static Future<Map<int, String>> bundledLogoUrls() async =>
      _logoUrls(_byNumber(await FtcOfflineBundle.list('teams')).values);

  static Map<int, FtcTeam> _byNumber(List<Map<String, dynamic>> rows) => {
        for (final row in rows)
          if (FtcTeam.fromScout(row) case final team when team.number > 0)
            team.number: team,
      };

  // ----------------------------------------------------------------- events

  static final _eventKey = RegExp(r'^(\d{2})(\d{2})-([A-Z0-9]{2,20})$');

  /// FTC event keys look like "2627-ILSOM1" (TBA's like "2026isios").
  static bool isFtcEventKey(String key) => _eventKey.hasMatch(key);

  /// The season key of the season that ends in [year]: 2027 -> "2627".
  static String seasonKey(int year) {
    String two(int v) => (v % 100).toString().padLeft(2, '0');
    return '${two(year - 1)}${two(year)}';
  }

  /// The app's key of FTCScout's event [code] of [season] (the year the
  /// season starts): (2026, "ILSOM1") -> "2627-ILSOM1".
  static String eventKey(int season, String code) =>
      '${seasonKey(season + 1)}-${code.toUpperCase()}';

  /// FTCScout's season and event code of an app key, or null.
  static ({int season, String code})? parseEventKey(String key) {
    final m = _eventKey.firstMatch(key);
    if (m == null) return null;
    return (season: 2000 + int.parse(m.group(1)!), code: m.group(3)!);
  }

  /// The Nexus (ftc.nexus) key of an FTC event: the year the season starts
  /// and FIRST's event code, lower case ("2627-ILSOM1" -> "2026ilsom1").
  static String? nexusKey(String eventKey) {
    final id = parseEventKey(eventKey);
    return id == null ? null : '${id.season}${id.code.toLowerCase()}';
  }

  /// Event types that are not competitions (no teams, no matches).
  static const _notCompetitions = {
    'Kickoff',
    'Workshop',
    'DemoExhibition',
    'VolunteerSignup',
    'InnovationChallenge',
  };

  /// An FTCScout event as a TbaEvent, or null for one that is not a
  /// competition (the kickoff, workshops).
  static TbaEvent? eventFromScout(Map<String, dynamic> json) {
    final code = '${json['code'] ?? ''}'.trim();
    final season = (json['season'] as num?)?.toInt();
    if (code.isEmpty || season == null) return null;
    if (_notCompetitions.contains(json['type'])) return null;
    String text(Object? v) {
      final s = '${v ?? ''}'.trim();
      return s == 'null' ? '' : s;
    }

    final city = text(json['city']);
    return TbaEvent(
      key: eventKey(season, code),
      name: text(json['name']).isEmpty ? code : text(json['name']),
      city: city.toUpperCase() == 'TBD' ? '' : city,
      country: text(json['country']),
      startDate: text(json['start']),
      endDate: text(json['end']),
    );
  }

  static List<TbaEvent> eventsFromScout(Iterable<Map<String, dynamic>> rows) =>
      [for (final row in rows) eventFromScout(row)]
          .whereType<TbaEvent>()
          .toList()
        ..sort((a, b) {
          final d = a.startDate.compareTo(b.startDate);
          return d != 0 ? d : a.name.compareTo(b.name);
        });

  /// An event's teams. A championship division lists the teams of every
  /// division; once there are rankings, only the teams that played in it.
  static List<TbaTeam> teamsFromScout(
    Iterable<Map<String, dynamic>> rows,
    Map<int, FtcTeam> names,
  ) {
    final all = rows.toList();
    final ranked = all.any((r) => r['stats'] is Map);
    return [
      for (final row in all)
        if (!ranked || row['stats'] is Map)
          if ((row['teamNumber'] as num?)?.toInt() case final number?
              when number > 0)
            TbaTeam(
              number: number,
              name: names[number]?.name ?? 'Team $number',
              // FtcTeamBadge finds an FTC team's logo by its number.
              logoUrl: '',
            ),
    ]..sort((a, b) => a.number.compareTo(b.number));
  }

  static const _stations = {'One': 1, 'Two': 2, 'Three': 3};

  /// An FTCScout match as a TbaMatch, keyed like Nexus matches
  /// ("2627-ILSOM1_qm12", "…_sf3m1", "…_f1m2"). Quals are 'qm'; a bracket
  /// match (double elimination) is 'sf' with its bracket number as the set;
  /// the championship finals are 'f'.
  static TbaMatch? matchFromScout(Map<String, dynamic> json, String eventKey) {
    final id = (json['id'] as num?)?.toInt() ?? 0;
    final series = (json['series'] as num?)?.toInt() ?? 0;
    if (id <= 0) return null;
    final (String level, int set, int number) = switch (json['level']) {
      'Quals' => ('qm', 1, id),
      'Finals' => ('f', 1, id % 1000),
      'DoubleElim' || 'Semis' => ('sf', series, id % 1000),
      _ => ('', 0, 0),
    };
    if (level.isEmpty || set <= 0 || number <= 0) return null;
    final teams = [
      for (final t in (json['teams'] as List?) ?? const [])
        if (t is Map && (t['team'] as num?) != null)
          Map<String, dynamic>.from(t),
    ]..sort((a, b) =>
        (_stations[a['station']] ?? 9).compareTo(_stations[b['station']] ?? 9));
    List<int> side(String alliance) => [
          for (final t in teams)
            if (t['alliance'] == alliance) (t['team'] as num).toInt(),
        ];
    DateTime? time(Object? v) =>
        v == null ? null : DateTime.tryParse('$v')?.toLocal();
    final played = json['played'] == true;
    return TbaMatch(
      key: level == 'qm'
          ? '${eventKey}_qm$number'
          : '${eventKey}_$level${set}m$number',
      competitionKey: eventKey,
      matchLevel: level,
      matchNumber: number,
      setNumber: set,
      redTeams: side('Red'),
      blueTeams: side('Blue'),
      scheduledAt: time(json['scheduled']),
      playedAt: played ? time(json['started']) : null,
      redScore: played ? (json['red'] as num?)?.toInt() : null,
      blueScore: played ? (json['blue'] as num?)?.toInt() : null,
      surrogateTeams: [
        for (final t in teams)
          if (t['surrogate'] == true) (t['team'] as num).toInt(),
      ],
    );
  }

  static List<TbaMatch> matchesFromScout(
    Iterable<Map<String, dynamic>> rows,
    String eventKey,
  ) =>
      [for (final row in rows) matchFromScout(row, eventKey)]
          .whereType<TbaMatch>()
          .toList()
        ..sort(TbaMatch.compareSchedule);

  /// The ranking table of an event (from its teams' stats): Ranking Score
  /// and FTC's two tiebreakers, with OPR as an extra column.
  static TbaRankings rankingsFromScout(Iterable<Map<String, dynamic>> rows) {
    String num2(Object? v) => v is num
        ? (v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2))
        : '';
    int whole(Object? v) => (v as num?)?.toInt() ?? 0;
    final table = <TbaRankingRow>[];
    for (final row in rows) {
      final stats = row['stats'];
      final number = (row['teamNumber'] as num?)?.toInt() ?? 0;
      if (stats is! Map || number <= 0) continue;
      table.add(TbaRankingRow(
        rank: whole(stats['rank']),
        teamNumber: number,
        wins: whole(stats['wins']),
        losses: whole(stats['losses']),
        ties: whole(stats['ties']),
        dq: whole(stats['dqs']),
        played: whole(stats['played']),
        sortValues: [
          num2(stats['rp']),
          num2(stats['tb1']),
          num2(stats['tb2']),
        ],
        extraValues: [num2(stats['opr'])],
      ));
    }
    table.sort((a, b) => a.rank.compareTo(b.rank));
    return TbaRankings(
      sortColumns: const ['Ranking Score', 'TB1', 'TB2'],
      extraColumns: const ['OPR'],
      rows: table,
    );
  }

  /// The Israeli FTC events of the season that ends in [year], by date.
  Future<List<TbaEvent>> israeliEvents({int year = 2027}) async {
    try {
      final rows = await _list({'kind': 'events', 'season': year - 1});
      final events = eventsFromScout(rows);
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
  // or else the copy bundled in the app, so FTC also works on a phone that
  // was never online.

  Future<List<TbaEvent>> cachedIsraeliEvents({int year = 2027}) async {
    final saved = await _read('events_$year');
    if (saved.isNotEmpty) return [for (final e in saved) TbaEvent.fromJson(e)];
    return eventsFromScout(await FtcOfflineBundle.rows('events', '$year'));
  }

  /// [eventKey]'s team rows (numbers and rankings), saved for offline use.
  Future<List<Map<String, dynamic>>> _eventTeams(String eventKey) async {
    final id = parseEventKey(eventKey);
    if (id == null) return const [];
    final rows = await _list(
        {'kind': 'event_teams', 'season': id.season, 'code': id.code});
    if (rows.isNotEmpty) await _save('event_teams_$eventKey', rows);
    return rows;
  }

  Future<List<Map<String, dynamic>>> _cachedEventTeams(String key) async {
    final saved = await _read('event_teams_$key');
    return saved.isNotEmpty
        ? saved
        : await FtcOfflineBundle.rows('event_teams', key);
  }

  Future<List<TbaTeam>> teamsAtEvent(String eventKey) async {
    try {
      final rows = await _eventTeams(eventKey);
      if (rows.isNotEmpty) return teamsFromScout(rows, await _teamNames());
    } catch (_) {
      final cached = await cachedTeams(eventKey);
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
    return cachedTeams(eventKey);
  }

  Future<List<TbaTeam>> cachedTeams(String eventKey) async => teamsFromScout(
        await _cachedEventTeams(eventKey),
        await _cachedNames(),
      );

  Future<Map<int, FtcTeam>> _cachedNames() async {
    if (_names != null) return _names!;
    final saved = await _read('teams');
    return _names = _byNumber(
      saved.isNotEmpty ? saved : await FtcOfflineBundle.list('teams'),
    );
  }

  Future<List<TbaMatch>> matchesAtEvent(String eventKey) async {
    try {
      final id = parseEventKey(eventKey);
      if (id == null) return const [];
      final rows = await _list(
          {'kind': 'event_matches', 'season': id.season, 'code': id.code});
      if (rows.isNotEmpty) {
        await _save('matches_$eventKey', rows);
        return matchesFromScout(rows, eventKey);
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
    return matchesFromScout(
      saved.isNotEmpty
          ? saved
          : await FtcOfflineBundle.rows('event_matches', eventKey),
      eventKey,
    );
  }

  /// The playoff alliances, captain first, from the playoff matches: only
  /// when every robot's role is known (V2.2.5).
  static List<PlayoffAlliance> alliancesFromScout(
    Iterable<Map<String, dynamic>> rows,
    String eventKey,
    int teamCount,
  ) {
    const order = {'Captain': 0, 'FirstPick': 1, 'SecondPick': 2};
    final roles = <int, int>{
      for (final row in rows)
        if (row['level'] != 'Quals')
          for (final t in (row['teams'] as List?) ?? const [])
            if (t is Map && t['team'] is num && order[t['role']] != null)
              (t['team'] as num).toInt(): order[t['role']]!,
    };
    if (roles.isEmpty) return const [];
    final found = Playoffs.of(matchesFromScout(rows, eventKey),
            ftc: true, teamCount: teamCount)
        .alliances;
    if (found.any((a) => a.number == 0 || !a.teams.any((t) => roles[t] == 0))) {
      return const [];
    }
    return [
      for (final a in found)
        PlayoffAlliance(
          number: a.number,
          places: {
            for (final t in a.teams)
              if (roles[t] != null) t: roles[t]!,
          },
          teams: [...a.teams]
            ..sort((x, y) => (roles[x] ?? 9).compareTo(roles[y] ?? 9)),
        ),
    ];
  }

  /// From the matches just loaded, so this asks the server nothing.
  Future<List<PlayoffAlliance>> alliancesAtEvent(String eventKey) =>
      cachedAlliances(eventKey);

  Future<List<PlayoffAlliance>> cachedAlliances(String eventKey) async {
    final saved = await _read('matches_$eventKey');
    return alliancesFromScout(
      saved.isNotEmpty
          ? saved
          : await FtcOfflineBundle.rows('event_matches', eventKey),
      eventKey,
      (await cachedTeams(eventKey)).length,
    );
  }

  /// The official numbers of [eventKey]'s teams (V2.2.4). Teams without a
  /// result yet are left out.
  Future<List<FtcTeamNumbers>> numbersAtEvent(String eventKey) async =>
      FtcTeamNumbers.fromRows(
        await _eventTeams(eventKey),
        {for (final t in (await _teamNames()).values) t.number: t.name},
      );

  /// The same from this device or the app itself, without the internet.
  Future<List<FtcTeamNumbers>> cachedNumbers(String eventKey) async {
    final saved = await _read('teams');
    final names = _byNumber(
      saved.isNotEmpty ? saved : await FtcOfflineBundle.list('teams'),
    );
    return FtcTeamNumbers.fromRows(
      await _cachedEventTeams(eventKey),
      {for (final t in names.values) t.number: t.name},
    );
  }

  Future<TbaRankings?> rankingsAtEvent(String eventKey) async {
    try {
      final rankings = rankingsFromScout(await _eventTeams(eventKey));
      if (rankings.rows.isNotEmpty) return rankings;
    } catch (_) {
      final cached = await cachedRankings(eventKey);
      if (cached != null) return cached;
      rethrow;
    }
    return cachedRankings(eventKey);
  }

  Future<TbaRankings?> cachedRankings(String eventKey) async {
    final rankings = rankingsFromScout(await _cachedEventTeams(eventKey));
    return rankings.rows.isEmpty ? null : rankings;
  }

  static const _prefix = 'ftcscout_';

  Future<void> _save(String key, List<Map<String, dynamic>> value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_prefix$key', json.encode(value));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> _read(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefix$key');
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

/// The FTC data bundled inside the app (V2.2):
/// `assets/offline/ftc_snapshot.json`, built by
/// `tool/ftc_offline_snapshot.py` from FTCScout. The Israeli teams, the
/// Israeli FTC events of every season the app shows, each event's teams
/// (with rankings) and matches, and the team logos Leaders uploaded. Used
/// only when this device has no saved copy of its own.
class FtcOfflineBundle {
  FtcOfflineBundle._();

  static const String assetPath = 'assets/offline/ftc_snapshot.json';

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
  static Future<Map<String, dynamic>> logos() => _images('logos');

  /// The teams' own FIRST logos, from FTCScout ({team number: base64 PNG}).
  static Future<Map<String, dynamic>> scoutLogos() => _images('scout_logos');

  static Future<Map<String, dynamic>> _images(String section) async {
    final part = (await _load())[section];
    return part is Map ? Map<String, dynamic>.from(part) : {};
  }

  /// A top-level list ("teams").
  static Future<List<Map<String, dynamic>>> list(String section) async {
    final part = (await _load())[section];
    return _rows(part);
  }

  /// The rows of [section] ("events" by season year, or "event_teams" /
  /// "event_matches" by event key).
  static Future<List<Map<String, dynamic>>> rows(
    String section,
    String key,
  ) async {
    final part = (await _load())[section];
    return _rows(part is Map ? part[key] : null);
  }

  static List<Map<String, dynamic>> _rows(Object? list) => list is List
      ? [
          for (final row in list)
            if (row is Map) Map<String, dynamic>.from(row),
        ]
      : const [];
}
