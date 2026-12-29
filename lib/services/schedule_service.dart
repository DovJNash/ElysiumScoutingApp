import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/team_model.dart';
import '../models/user_model.dart';
import 'auth_service.dart';
import 'nexus_service.dart';
import 'quals_generator.dart';
import 'tba_service.dart';

/// The match list of a competition, wherever it comes from:
/// * Leader-made competitions: the generated quals saved in Supabase
///   (`match_schedules`), cached on the device for offline use;
/// * TBA events: The Blue Alliance schedule, plus the matches only Nexus
///   has: practice matches, and matches Nexus publishes before TBA.
class ScheduleService {
  ScheduleService._();
  static final instance = ScheduleService._();

  SupabaseClient get _client => Supabase.instance.client;

  /// Increased when the schedule of a competition changes (V1.4.4): matches
  /// published, or robots added to matches. Screens that show matches
  /// listen to it and load again.
  final changed = ValueNotifier<int>(0);
  final Map<String, String> _signatures = {};
  Timer? _watch;

  /// Matches and robots of a schedule (not times or scores, which change
  /// all the time).
  static String signatureOf(List<TbaMatch> matches) => [
        for (final m in matches)
          '${m.matchLevel}${m.setNumber}_${m.matchNumber}:'
              '${m.redTeams.join(',')}|${m.blueTeams.join(',')}',
      ].join(';');

  void _note(String competitionId, List<TbaMatch> matches) {
    final signature = signatureOf(matches);
    final before = _signatures[competitionId];
    _signatures[competitionId] = signature;
    if (before != null && before != signature) changed.value++;
  }

  /// Checks the schedule of [competitionId] every 2 minutes while the app
  /// is open, so a newly published schedule (and its robots) shows up on
  /// every screen without refreshing.
  void watch(String? Function() competitionId) {
    if (_watch != null) return;
    Future<void> check() async {
      final id = competitionId();
      if (id == null || id.isEmpty) return;
      try {
        await matchesFor(id);
      } catch (_) {}
    }

    _watch = Timer.periodic(const Duration(minutes: 2), (_) => check());
    check();
  }

  void stopWatching() {
    _watch?.cancel();
    _watch = null;
  }

  String _cacheKey(String competitionId) =>
      'elysium_generated_schedule_$competitionId';

  Future<bool> _isCustom(String competitionId) async {
    if (CompetitionRepository.isCustom(competitionId)) return true;
    final custom = await CompetitionRepository.customCompetitions();
    return custom.any((c) => c.id == competitionId);
  }

  /// Every match of [competitionId], schedule order. Throws only when a TBA
  /// event cannot be loaded and nothing is cached (like
  /// [TbaService.matchesAtEvent]).
  Future<List<TbaMatch>> matchesFor(String competitionId) async {
    final matches = await _matchesFor(competitionId);
    _note(competitionId, matches);
    return matches;
  }

  Future<List<TbaMatch>> _matchesFor(String competitionId) async {
    if (await _isCustom(competitionId)) {
      return generatedMatches(competitionId);
    }
    List<TbaMatch> tba = const [];
    Object? tbaError;
    try {
      tba = await TbaService.instance.matchesAtEvent(competitionId);
    } catch (e) {
      tbaError = e;
    }
    final live = await NexusService.instance.matchesFor(competitionId);
    List<TbaMatch> extra;
    if (live == null) {
      extra = await _readNexusExtra(competitionId);
    } else {
      extra = [
        for (final m in live)
          if (m.redTeams.isNotEmpty || m.blueTeams.isNotEmpty)
            m.toTbaMatch(competitionId),
      ];
      await _saveNexusExtra(competitionId, extra);
    }
    if (tba.isEmpty && extra.isEmpty && tbaError != null) throw tbaError;
    return mergeSchedule(tba, extra);
  }

  /// What is saved on this device for [competitionId] (never asks a server).
  Future<List<TbaMatch>> cachedMatchesFor(String competitionId) async {
    final generated = await _readCache(competitionId);
    if (generated.isNotEmpty) return generated;
    return mergeSchedule(
      await TbaService.instance.cachedMatches(competitionId),
      await _readNexusExtra(competitionId),
    );
  }

  /// [tba] plus the matches of [extra] that TBA does not have (same level,
  /// set and number), in schedule order (practice first). A [tba] match
  /// without robots takes them from [extra] (when a source lists only
  /// the scores, Nexus lists the alliances).
  static List<TbaMatch> mergeSchedule(
    List<TbaMatch> tba,
    List<TbaMatch> extra,
  ) {
    String id(TbaMatch m) => '${m.matchLevel}_${m.setNumber}_${m.matchNumber}';
    final byId = {for (final m in extra) id(m): m};
    final known = <String>{};
    final merged = [
      for (final m in tba)
        if (known.add(id(m)))
          switch (byId[id(m)]) {
            final live?
                when m.redTeams.isEmpty &&
                    m.blueTeams.isEmpty &&
                    (live.redTeams.isNotEmpty || live.blueTeams.isNotEmpty) =>
              TbaMatch(
                key: m.key,
                competitionKey: m.competitionKey,
                matchLevel: m.matchLevel,
                matchNumber: m.matchNumber,
                setNumber: m.setNumber,
                redTeams: live.redTeams,
                blueTeams: live.blueTeams,
                scheduledAt: m.scheduledAt,
                playedAt: m.playedAt,
                redScore: m.redScore,
                blueScore: m.blueScore,
                surrogateTeams: m.surrogateTeams,
              ),
            _ => m,
          }
        else
          m,
      for (final m in extra)
        if (known.add(id(m))) m,
    ]..sort(TbaMatch.compareSchedule);
    return merged;
  }

  String _nexusKey(String competitionId) =>
      'elysium_nexus_schedule_$competitionId';

  Future<void> _saveNexusExtra(String id, List<TbaMatch> matches) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _nexusKey(id),
        json.encode(matches.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<List<TbaMatch>> _readNexusExtra(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_nexusKey(id));
      if (raw == null || raw.isEmpty) return [];
      return (json.decode(raw) as List)
          .map((e) => TbaMatch.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// The generated quals of a Leader-made competition ([] when none yet).
  Future<List<TbaMatch>> generatedMatches(String competitionId) async {
    try {
      final rows = await _client
          .from('match_schedules')
          .select()
          .eq('competition_id', competitionId)
          .retry(enabled: false) // see CompetitionRepository
          .timeout(const Duration(seconds: 15));
      final matches = List<Map<String, dynamic>>.from(rows)
          .map((row) => _fromRow(competitionId, row))
          .toList()
        ..sort(TbaMatch.compareSchedule);
      await _saveCache(competitionId, matches);
      return matches;
    } catch (_) {
      return _readCache(competitionId);
    }
  }

  /// Builds a new random quals schedule for [competition] (every team plays
  /// [QualsGenerator.matchesPerTeam] matches) and saves it in Supabase. Any
  /// earlier quals of the competition, and the quals assignments of the
  /// Leader's team, are replaced.
  Future<List<TbaMatch>> generateQuals(CompetitionInfo competition) async {
    if (AuthService.instance.currentUser?.role != UserRole.leader) {
      throw StateError('Only a Leader can generate quals.');
    }
    final numbers = competition.teams.map((t) => t.number).toSet();
    if (numbers.length < QualsGenerator.minTeams) {
      throw StateError(
        'A competition needs at least ${QualsGenerator.minTeams} teams '
        '(this one has ${numbers.length}).',
      );
    }
    return _saveQuals(competition, QualsGenerator().generate(numbers));
  }

  /// Saves the matches of a practice competition (V3): those of the real
  /// event it copies, or new ones when [quals] is empty.
  Future<List<TbaMatch>> savePracticeQuals(
    CompetitionInfo competition,
    List<GeneratedQual> quals,
  ) =>
      quals.isEmpty
          ? generateQuals(competition)
          : _saveQuals(competition, quals);

  Future<List<TbaMatch>> _saveQuals(
    CompetitionInfo competition,
    List<GeneratedQual> quals,
  ) async {
    final user = AuthService.instance.currentUser;
    final password = await AuthService.instance.currentPassword();
    if (user == null || password == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    await _client.rpc(
      'leader_save_quals',
      params: {
        'p_requester_id': user.id,
        'p_password': password,
        'p_competition_id': competition.id,
        'p_matches': quals.map((q) => q.toJson()).toList(),
      },
    ).timeout(const Duration(seconds: 30));
    final matches = [
      for (final q in quals)
        TbaMatch(
          key: '${competition.id}_qm${q.matchNumber}',
          competitionKey: competition.id,
          matchLevel: 'qm',
          matchNumber: q.matchNumber,
          setNumber: 1,
          redTeams: q.red,
          blueTeams: q.blue,
          scheduledAt: null,
          redScore: null,
          blueScore: null,
          surrogateTeams: q.surrogates,
        ),
    ];
    await _saveCache(competition.id, matches);
    return matches;
  }

  static TbaMatch _fromRow(String competitionId, Map<String, dynamic> row) {
    List<int> ints(Object? raw) =>
        ((raw as List?) ?? const []).map((n) => (n as num).toInt()).toList();
    return TbaMatch(
      key: row['id'].toString(),
      competitionKey: competitionId,
      matchLevel: (row['match_level'] ?? 'qm').toString(),
      matchNumber: (row['match_number'] as num).toInt(),
      setNumber: (row['set_number'] as num?)?.toInt() ?? 1,
      redTeams: ints(row['red_team_numbers']),
      blueTeams: ints(row['blue_team_numbers']),
      scheduledAt: DateTime.tryParse((row['scheduled_at'] ?? '').toString()),
      redScore: (row['red_score'] as num?)?.toInt(),
      blueScore: (row['blue_score'] as num?)?.toInt(),
      surrogateTeams: ints(row['surrogate_team_numbers']),
    );
  }

  Future<void> _saveCache(String competitionId, List<TbaMatch> matches) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKey(competitionId),
        json.encode(matches.map((m) => m.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<List<TbaMatch>> _readCache(String competitionId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey(competitionId));
      if (raw == null || raw.isEmpty) return [];
      return (json.decode(raw) as List)
          .map((e) => TbaMatch.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
