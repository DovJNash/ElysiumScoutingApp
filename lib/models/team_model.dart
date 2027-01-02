import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/auth_service.dart';
import '../services/ftc_data_service.dart';
import '../services/tba_service.dart';

class TeamInfo {
  final int number;
  final String name;
  final String logoUrl;

  const TeamInfo({
    required this.number,
    required this.name,
    required this.logoUrl,
  });

  /// '' when the team has no name of its own ("Team 12016").
  String get ownName =>
      name == '$number' || name == 'Team $number' ? '' : name.trim();

  factory TeamInfo.fromJson(Map<String, dynamic> json) {
    final number = (json['number'] as num).toInt();
    final custom = json['logoUrl'] as String?;
    return TeamInfo(
      number: number,
      name: json['name'] as String? ?? 'Team $number',
      logoUrl: (custom != null && custom.isNotEmpty)
          ? custom
          : SupabaseConfig.avatarUrl(number),
    );
  }

  /// Team that is not in competitions.json (typed in manually).
  factory TeamInfo.unlisted(int number) => TeamInfo(
        number: number,
        name: 'Team $number',
        logoUrl: SupabaseConfig.avatarUrl(number),
      );

  factory TeamInfo.fromTba({
    required int number,
    required String name,
    required String logoUrl,
  }) =>
      TeamInfo(number: number, name: name, logoUrl: logoUrl);
}

class CompetitionInfo {
  final String id;
  final String name;
  final List<TeamInfo> teams;

  /// Account that created it in the app ('' for TBA events).
  final String createdBy;

  /// The first day of a real event, "2027-01-18" ('' when unknown, and for
  /// practice competitions).
  final String startDate;

  /// The event is still ahead: nothing can be scouted there yet (V3).
  bool notStarted([DateTime? now]) {
    final start = DateTime.tryParse(startDate);
    return start != null && (now ?? DateTime.now()).isBefore(start);
  }

  /// Whether [other] shows the same as this one.
  bool sameAs(CompetitionInfo other) =>
      id == other.id &&
      name == other.name &&
      createdBy == other.createdBy &&
      startDate == other.startDate &&
      teams.length == other.teams.length &&
      [
        for (final (i, t) in teams.indexed)
          t.number == other.teams[i].number &&
              t.name == other.teams[i].name &&
              t.logoUrl == other.teams[i].logoUrl,
      ].every((same) => same);

  const CompetitionInfo({
    required this.id,
    required this.name,
    required this.teams,
    this.createdBy = '',
    this.startDate = '',
  });

  factory CompetitionInfo.fromJson(Map<String, dynamic> json) {
    final rawTeams = json['teams'] as List<dynamic>? ?? [];
    return CompetitionInfo(
      id: json['id'] as String,
      name: json['name'] as String,
      teams: rawTeams
          .map((t) => TeamInfo.fromJson(t as Map<String, dynamic>))
          .toList(),
    );
  }
}

class CompetitionRepository {
  /// Seasons the app can show (season pickers, schedule, data). The TBA proxy
  /// (supabase/functions/tba-proxy) must allow the same years.
  /// An FTC season is called by the year it ends in: 2027 is 2026/27.
  static const List<int> seasons = [2027];

  static final Map<int, List<CompetitionInfo>> _baseCache = {};

  /// Forget the downloaded competitions so the next load asks TBA again
  /// ("Refresh TBA data" button).
  static void invalidate() {
    _fetchedAt.clear();
    _baseCache.clear();
    _customFetchedAt = null;
  }

  /// When [_cached] was last downloaded from TBA. Every screen asks for the
  /// competitions when it opens; within this time they share one download
  /// instead of each sending a request per event to The Blue Alliance.
  static final Map<int, DateTime> _fetchedAt = {};
  static const Duration _freshFor = Duration(minutes: 3);

  /// Competitions a Leader created (a custom set of teams). They are stored
  /// in Supabase (`competitions` table) so every device sees them, and cached
  /// on the device so they also work offline.
  static final List<CompetitionInfo> _custom = [];
  static DateTime? _customFetchedAt;
  static const String _customPrefsKey = 'elysium_custom_competitions';

  /// Whether [id] is a Leader-made competition (not a TBA event). Only
  /// knows the competitions loaded so far; see [customCompetitions].
  static bool isCustom(String id) => !_ftc && _custom.any((c) => c.id == id);

  /// The Leader-made competitions (refreshed from Supabase at most every few
  /// minutes, or read from the device cache when offline).
  static Future<List<CompetitionInfo>> customCompetitions() async {
    if (_ftc) return const [];
    try {
      await _refreshCustom();
    } catch (_) {}
    return List.unmodifiable(_custom);
  }

  static void addCompetition(CompetitionInfo competition) {
    _custom
      ..removeWhere((item) => item.id == competition.id)
      ..add(competition);
  }

  /// Saves a new competition in Supabase (only a Leader is allowed to). Throws
  /// when the server refuses or cannot be reached.
  static Future<void> createCompetition({
    required String requesterId,
    required String requesterPassword,
    required CompetitionInfo competition,
  }) async {
    await _rpcWithNames(
        'create_competition',
        {
          'p_requester_id': requesterId,
          'p_password': requesterPassword,
          'p_id': competition.id,
          'p_name': competition.name,
          'p_team_numbers': competition.teams.map((t) => t.number).toList(),
        },
        competition.teams);
    addCompetition(
      CompetitionInfo(
        id: competition.id,
        name: competition.name,
        teams: competition.teams,
        createdBy: requesterId,
      ),
    );
    await _saveCustom();
  }

  static Future<void> _saveCustom() => _saveCustomCache([
        for (final item in _custom)
          {
            'id': item.id,
            'name': item.name,
            'team_numbers': item.teams.map((t) => t.number).toList(),
            'created_by': item.createdBy,
            'team_names': teamNamesOf(item.teams),
          },
      ]);

  /// The real names of [teams] by number ("Team 254" placeholders left
  /// out), saved with a competition (V1.5.1) so teams from outside Israel
  /// keep their names on every phone.
  static Map<String, String> teamNamesOf(List<TeamInfo> teams) => {
        for (final t in teams)
          if (t.name.trim().isNotEmpty && t.name != 'Team ${t.number}')
            '${t.number}': t.name.trim(),
      };

  /// [name] with the teams' names. A server from before V1.5.1 does not
  /// know p_team_names: then without them.
  static Future<void> _rpcWithNames(
    String name,
    Map<String, dynamic> params,
    List<TeamInfo> teams,
  ) async {
    final client = Supabase.instance.client;
    try {
      await client.rpc(name, params: {
        ...params,
        'p_team_names': teamNamesOf(teams),
      }).timeout(const Duration(seconds: 20));
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      await client
          .rpc(name, params: params)
          .timeout(const Duration(seconds: 20));
    }
  }

  /// Renames a competition your team created and/or changes its teams.
  static Future<void> updateCompetition({
    required String requesterId,
    required String requesterPassword,
    required CompetitionInfo competition,
  }) async {
    await _rpcWithNames(
        'leader_update_competition',
        {
          'p_requester_id': requesterId,
          'p_password': requesterPassword,
          'p_id': competition.id,
          'p_name': competition.name,
          'p_team_numbers': competition.teams.map((t) => t.number).toList(),
        },
        competition.teams);
    final createdBy =
        _custom.where((c) => c.id == competition.id).firstOrNull?.createdBy ??
            requesterId;
    addCompetition(
      CompetitionInfo(
        id: competition.id,
        name: competition.name,
        teams: competition.teams,
        createdBy: createdBy,
      ),
    );
    await _saveCustom();
  }

  /// Deletes a competition your team created, with its quals and
  /// assignments. Submitted forms stay on the server.
  static Future<void> deleteCompetition({
    required String requesterId,
    required String requesterPassword,
    required String id,
  }) async {
    await Supabase.instance.client.rpc(
      'leader_delete_competition',
      params: {
        'p_requester_id': requesterId,
        'p_password': requesterPassword,
        'p_id': id,
      },
    ).timeout(const Duration(seconds: 20));
    _custom.removeWhere((c) => c.id == id);
    await _saveCustom();
  }

  static Future<void> _saveCustomCache(List<Map<String, dynamic>> rows) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_customPrefsKey, json.encode(rows));
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> _readCustomCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customPrefsKey);
      if (raw == null || raw.isEmpty) return [];
      return (json.decode(raw) as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Refreshes [_custom] from Supabase (or from the device cache when offline).
  static Future<void> _refreshCustom() async {
    final fetchedAt = _customFetchedAt;
    if (fetchedAt != null && DateTime.now().difference(fetchedAt) < _freshFor) {
      return;
    }
    List<Map<String, dynamic>> rows;
    var fromServer = false;
    try {
      List result;
      try {
        result = await Supabase.instance.client
            .from('competitions')
            .select('id, name, team_numbers, created_by, team_names')
            // Else the library tries 3 more times, 7 seconds in all, and
            // without internet the screens wait for that (V3.1.2).
            .retry(enabled: false)
            .timeout(const Duration(seconds: 15));
      } on PostgrestException {
        // A server from before V1.5.1 has no team_names.
        result = await Supabase.instance.client
            .from('competitions')
            .select('id, name, team_numbers, created_by')
            .retry(enabled: false)
            .timeout(const Duration(seconds: 15));
      }
      rows = List<Map<String, dynamic>>.from(result)
          // rows without created_by are not Leader-made competitions
          .where((row) => (row['created_by'] ?? '').toString().isNotEmpty)
          .toList();
      fromServer = true;
      await _saveCustomCache(
        rows
            .map(
              (row) => {
                'id': row['id'],
                'name': row['name'],
                'team_numbers': row['team_numbers'],
                'created_by': row['created_by'],
                'team_names': row['team_names'] ?? const {},
              },
            )
            .toList(),
      );
    } catch (_) {
      rows = await _readCustomCache();
    }
    if (rows.isEmpty && !fromServer) return; // keep what is in memory

    final known = <int, TbaTeam>{};
    try {
      for (final team in await TbaService.instance.cachedIsraeliTeams()) {
        known[team.number] = team;
      }
    } catch (_) {}

    final loaded = <CompetitionInfo>[];
    for (final row in rows) {
      final numbers = ((row['team_numbers'] as List?) ?? const [])
          .map((n) => (n as num).toInt())
          .toList();
      final names = row['team_names'] is Map
          ? Map<String, dynamic>.from(row['team_names'] as Map)
          : const <String, dynamic>{};
      loaded.add(
        CompetitionInfo(
          id: row['id'].toString(),
          name: row['name'].toString(),
          createdBy: (row['created_by'] ?? '').toString(),
          teams: [
            for (final number in numbers)
              known[number] != null
                  ? TeamInfo.fromTba(
                      number: number,
                      name: known[number]!.name,
                      logoUrl: known[number]!.logoUrl,
                    )
                  : '${names['$number'] ?? ''}'.trim().isNotEmpty
                      ? TeamInfo(
                          number: number,
                          name: '${names['$number']}'.trim(),
                          logoUrl: SupabaseConfig.avatarUrl(number),
                        )
                      : TeamInfo.unlisted(number),
          ],
        ),
      );
    }
    // Competitions created on this device a moment ago stay until the server
    // list contains them.
    final serverIds = loaded.map((c) => c.id).toSet();
    final localOnly = _custom.where((c) => !serverIds.contains(c.id)).toList();
    _custom
      ..clear()
      ..addAll(loaded)
      ..addAll(localOnly);
    _customFetchedAt = DateTime.now();
  }

  static Future<List<CompetitionInfo>> _fromTbaEvents(
    List<TbaEvent> events, {
    required int cacheKey,
    bool saved = false,
  }) async {
    final competitions = await Future.wait(
      events.map((event) async {
        List<TbaTeam> teams;
        try {
          // FTC has over 20 events a season: asking for the teams of each
          // one kept the list waiting (V2.2.5). CurrentEvent brings the
          // chosen event's newest teams.
          teams = saved || FtcDataService.isFtcEventKey(event.key)
              ? await TbaService.instance.cachedTeams(event.key)
              : await TbaService.instance.teamsAtEvent(event.key);
        } catch (_) {
          teams = await TbaService.instance.cachedTeams(event.key);
        }
        return CompetitionInfo(
          id: event.key,
          name: event.label,
          startDate: event.startDate,
          teams: teams
              .map(
                (team) => TeamInfo.fromTba(
                  number: team.number,
                  name: team.name,
                  logoUrl: team.logoUrl,
                ),
              )
              .toList(),
        );
      }),
    );
    if (!saved) {
      _baseCache[cacheKey] = competitions;
      _fetchedAt[cacheKey] = DateTime.now();
    }
    return competitions;
  }

  /// The season's events as saved on this device, or else in the app itself,
  /// without asking a server: shown while [loadCompetitions] brings the news.
  static Future<List<CompetitionInfo>> savedCompetitions({
    int year = 2027,
  }) async {
    final ftc = _ftc;
    final cacheKey = _cacheKey(year);
    final base = _baseCache[cacheKey] ??
        await _fromTbaEvents(
          _only(
            await TbaService.instance.cachedIsraeliEvents(year: year),
            ftc: ftc,
          ),
          cacheKey: cacheKey,
          saved: true,
        );
    if (ftc) return base;
    final ids = base.map((c) => c.id).toSet();
    return [...base, ..._custom.where((c) => !ids.contains(c.id))];
  }

  /// The events of every season, or with [saved] what this device knows of
  /// them without asking a server. The competitions Leaders created are in the
  /// list of each season, so every event is kept once.
  static Future<List<CompetitionInfo>> allCompetitions({
    bool saved = false,
  }) async {
    final byId = <String, CompetitionInfo>{};
    for (final year in seasons) {
      final events = saved
          ? await savedCompetitions(year: year)
          : await loadCompetitions(year: year);
      for (final event in events) {
        byId[event.id] = event;
      }
    }
    return byId.values.toList();
  }

  /// Newer teams of an event of the list.
  static void updateEvent(CompetitionInfo competition) {
    for (final entry in _baseCache.entries.toList()) {
      if (entry.value.any((c) => c.id == competition.id)) {
        _baseCache[entry.key] = [
          for (final c in entry.value) c.id == competition.id ? competition : c,
        ];
      }
    }
  }

  /// The events of one program. The account can change while they load.
  static List<TbaEvent> _only(List<TbaEvent> events, {required bool ftc}) => [
        for (final e in events)
          if (FtcDataService.isFtcEventKey(e.key) == ftc) e,
      ];

  /// TBA events (or the bundled list) plus the competitions Leaders created.
  static Future<List<CompetitionInfo>> loadCompetitions({
    int year = 2027,
  }) async {
    final ftc = _ftc;
    final base = await _loadBase(year: year);
    // V2.1: FTC has FTCScout's events only (Leader-made competitions are FRC's).
    if (ftc) return base;
    try {
      await _refreshCustom();
    } catch (_) {}
    final ids = base.map((c) => c.id).toSet();
    return [...base, ..._custom.where((c) => !ids.contains(c.id))];
  }

  static Future<List<CompetitionInfo>> _loadBase({int year = 2027}) async {
    // Kept from the start: signing out of FTC and in to FRC while the list
    // was loading saved the FTC events as FRC's (V2.2.5).
    final ftc = _ftc;
    final cacheKey = _cacheKey(year);
    final fetchedAt = _fetchedAt[cacheKey];
    final cached = _baseCache[cacheKey];
    if (fetchedAt != null &&
        cached != null &&
        cached.isNotEmpty &&
        DateTime.now().difference(fetchedAt) < _freshFor) {
      return cached;
    }
    List<TbaEvent> events = [];
    try {
      events = await TbaService.instance.israeliEvents(year: year);
    } catch (_) {
      events = await TbaService.instance.cachedIsraeliEvents(year: year);
    }

    events = _only(events, ftc: ftc);
    if (events.isNotEmpty) return _fromTbaEvents(events, cacheKey: cacheKey);
    if (cached != null && cached.isNotEmpty) return cached;
    if (year != 2027 || ftc) return [];
    final jsonString = await rootBundle.loadString('assets/competitions.json');
    final decoded = json.decode(jsonString) as Map<String, dynamic>;
    final list = decoded['competitions'] as List<dynamic>;
    final fallback = list
        .map((c) => CompetitionInfo.fromJson(c as Map<String, dynamic>))
        .toList();
    _baseCache[cacheKey] = fallback;
    return fallback;
  }

  static bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;

  /// FRC and FTC lists of a season are kept apart (FTC under -year).
  static int _cacheKey(int year) => _ftc ? -year : year;
}
