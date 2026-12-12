import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/match_title.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'form_blocks.dart';
import 'localized_text.dart';
import 'match_schedule_page.dart';
import 'shift_grid.dart';

/// One assignment in the overview: who scouts which robot.
class OverviewRow {
  final String personId;
  final String personName;

  /// The scout's own team (team 1937's Leaders see every team's scouts).
  final int scoutTeam;
  final String matchKey;
  final int team;
  final bool isSuper;

  const OverviewRow({
    required this.personId,
    required this.personName,
    this.scoutTeam = 0,
    required this.matchKey,
    required this.team,
    required this.isSuper,
  });

  factory OverviewRow.fromMap(Map<String, dynamic> m, {int ownTeam = 0}) =>
      OverviewRow(
        personId: '${m['assigned_to']}',
        personName: '${m['user_name'] ?? ''}',
        scoutTeam: (m['scout_team'] as num?)?.toInt() ?? ownTeam,
        matchKey: MatchAssignment.matchKeyOf(
          '${m['match_level'] ?? 'qm'}',
          (m['set_number'] as num?)?.toInt() ?? 1,
          (m['match_number'] as num?)?.toInt() ?? 0,
        ),
        team: (m['team_number'] as num?)?.toInt() ?? 0,
        isSuper: m['kind'] == MatchAssignment.superScouting,
      );
}

/// The Schedule section: the match schedule, and (V1.5) the assignments
/// overview of the team.
class ScheduleSection extends StatefulWidget {
  final CompetitionInfo competition;
  const ScheduleSection({super.key, required this.competition});

  @override
  State<ScheduleSection> createState() => _ScheduleSectionState();
}

class _ScheduleSectionState extends State<ScheduleSection> {
  int _view = 0;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          TextTabs<int>(
            tabs: const [(0, 'Matches'), (1, 'Assignments')],
            selected: _view,
            onSelected: (v) => setState(() => _view = v),
          ),
          Expanded(
            child: _view == 0
                ? MatchSchedulePage(competition: widget.competition)
                : AssignmentsOverview(
                    key: ValueKey(widget.competition.id),
                    competition: widget.competition,
                  ),
          ),
        ],
      );
}

/// Who of the team does what in every match of the event (V1.5): by match
/// (each robot and who scouts it) or by person (shifts and breaks).
class AssignmentsOverview extends StatefulWidget {
  final CompetitionInfo competition;
  const AssignmentsOverview({super.key, required this.competition});

  @override
  State<AssignmentsOverview> createState() => _AssignmentsOverviewState();
}

class _AssignmentsOverviewState extends State<AssignmentsOverview> {
  bool _byPerson = false;
  bool _loading = true;
  String? _error;
  List<TbaMatch> _matches = const [];
  List<OverviewRow> _rows = const [];

  /// Which scouts' team to show (0: every team). Only offered when the
  /// overview has scouts of more than one team.
  int _teamFilter = 0;

  /// Shown from the copy saved on this device (no internet).
  bool _saved = false;

  String get _prefsKey => 'assignment_overview_v2_${widget.competition.id}';

  int get _ownTeam => AuthService.instance.currentUser?.teamNumber ?? 0;

  /// The scouts' teams in the overview, the user's own team first.
  List<int> get _scoutTeams {
    final teams = {for (final r in _rows) r.scoutTeam}.toList()
      ..sort((a, b) => a == _ownTeam
          ? -1
          : b == _ownTeam
              ? 1
              : a.compareTo(b));
    return teams;
  }

  bool get _manyTeams => _scoutTeams.length > 1;

  /// A scout's name, with their team when the overview shows several teams.
  String _name(OverviewRow r) => _manyTeams && r.scoutTeam != _ownTeam
      ? '${r.personName} · ⁦${r.scoutTeam}⁩'
      : r.personName;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final id = widget.competition.id;
    final matches = (await TbaService.instance
            .matchesAtEvent(id)
            .catchError((_) => TbaService.instance.cachedMatches(id)))
        .toList()
      ..sort(_compare);
    try {
      final account = await AuthService.instance.teamCredentials();
      if (account == null) {
        throw StateError('Your sign-in has expired. Log out and log in again.');
      }
      List raw;
      var saved = false;
      try {
        raw = await _fromServer(account, id);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_prefsKey, json.encode(raw));
      } catch (e) {
        // No internet: the last copy saved on this device (V1.5).
        final prefs = await SharedPreferences.getInstance();
        final copy = prefs.getString(_prefsKey);
        if (copy == null) rethrow;
        raw = json.decode(copy) as List;
        saved = true;
      }
      final rows = [
        for (final row in raw)
          if (row is Map)
            OverviewRow.fromMap(
              Map<String, dynamic>.from(row),
              ownTeam: _ownTeam,
            ),
      ];
      if (!mounted) return;
      setState(() {
        _matches = matches;
        _rows = rows;
        if (!rows.any((r) => r.scoutTeam == _teamFilter)) _teamFilter = 0;
        _saved = saved;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is StateError
            ? e.message
            : 'Could not load the assignments. Check the internet connection and try again.';
      });
    }
  }

  /// The team's assignments with names. A server without
  /// `team_assignment_overview` (before V1.5's database update) still
  /// answers Leaders, from the Leader functions.
  Future<List> _fromServer(
    ({String userId, String password}) account,
    String id,
  ) async {
    try {
      return await Supabase.instance.client.rpc(
        (AuthService.instance.currentUser?.isFtc ?? false)
            ? 'ftc_team_assignment_overview'
            : 'team_assignment_overview',
        params: {
          'p_user_id': account.userId,
          'p_password': account.password,
          'p_competition_id': id,
        },
      ).timeout(const Duration(seconds: 20)) as List;
    } on PostgrestException catch (e) {
      final missing = e.code == 'PGRST202' || e.code == '42883';
      if (!missing ||
          AuthService.instance.currentUser?.role != UserRole.leader) {
        rethrow;
      }
      final service = MatchAssignmentService.instance;
      final results = await Future.wait([
        service.loadEventAssignments(id),
        service.loadTeamMembers(),
      ]);
      final rows = results[0] as List<EventAssignment>;
      final names = {
        for (final m in results[1] as List<TeamMember>) m.id: m.name,
      };
      return [
        for (final row in rows)
          if (row.ownTeam && row.assignedTo != null)
            {
              'assigned_to': row.assignedTo,
              'user_name': names[row.assignedTo] ?? '',
              'match_level': row.assignment.matchLevel,
              'set_number': row.assignment.setNumber,
              'match_number': row.assignment.matchNumber,
              'team_number': row.assignment.teamNumber,
              'kind': row.assignment.kind,
            },
      ];
    }
  }

  static int _levelOrder(String level) =>
      const ['pm', 'qm', 'ef', 'qf', 'sf', 'f'].indexOf(level);

  static int _compare(TbaMatch a, TbaMatch b) {
    final level =
        _levelOrder(a.matchLevel).compareTo(_levelOrder(b.matchLevel));
    if (level != 0) return level;
    final set = a.setNumber.compareTo(b.setNumber);
    return set != 0 ? set : a.matchNumber.compareTo(b.matchNumber);
  }

  static String _key(TbaMatch m) =>
      MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber);

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    final rows = _shown;
    final keys = {for (final r in rows) r.matchKey};
    // Only matches somebody works.
    final matches = _matches.where((m) => keys.contains(_key(m))).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: false, label: Text('By match')),
              ButtonSegment(value: true, label: Text('By person')),
            ],
            selected: {_byPerson},
            onSelectionChanged: (v) => setState(() => _byPerson = v.first),
          ),
          if (_manyTeams) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final team in [0, ..._scoutTeams])
                  ChoiceChip(
                    label: team == 0
                        ? const Text('All teams')
                        : material.Text('$team'),
                    selected: _teamFilter == team,
                    onSelected: (_) => setState(() => _teamFilter = team),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (_saved)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'No internet: showing the copy saved on this device.',
                style: TextStyle(color: Elysium.mutedOf(context)),
              ),
            ),
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 24),
              child: Text(
                'Nobody is assigned at this event yet.',
                textAlign: TextAlign.center,
              ),
            )
          else if (_byPerson)
            _personView(matches, rows)
          else
            for (final match in matches) _matchCard(context, match),
        ],
      ),
    );
  }

  /// The rows of the chosen team (all of them: every team).
  List<OverviewRow> get _shown => _teamFilter == 0
      ? _rows
      : [
          for (final r in _rows)
            if (r.scoutTeam == _teamFilter) r
        ];

  Widget _personView(List<TbaMatch> matches, List<OverviewRow> rows) {
    final people = <String, OverviewRow>{};
    final cells = <String, Map<String, String>>{};
    for (final r in rows) {
      people[r.personId] = r;
      (cells[r.personId] ??= {})[r.matchKey] =
          r.isSuper ? MatchAssignment.superScouting : MatchAssignment.scouting;
    }
    final order = _scoutTeams;
    // The user's own team first, then each other team, by name.
    final sorted = people.values.toList()
      ..sort((a, b) {
        final team =
            order.indexOf(a.scoutTeam).compareTo(order.indexOf(b.scoutTeam));
        return team != 0
            ? team
            : a.personName.toLowerCase().compareTo(b.personName.toLowerCase());
      });
    final members = [
      for (final r in sorted)
        TeamMember(id: r.personId, name: _name(r), role: ''),
    ];
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: ShiftGrid(matches: matches, members: members, cells: cells),
    );
  }

  Widget _matchCard(BuildContext context, TbaMatch match) {
    final key = _key(match);
    final rows = _shown.where((r) => r.matchKey == key).toList();
    final me = AuthService.instance.currentUser?.id;
    final muted = Elysium.mutedOf(context);
    Widget robot(int team, Color color) {
      final scouts = rows.where((r) => r.team == team).toList();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(width: 4, height: 20, color: color),
            const SizedBox(width: 8),
            SizedBox(
              width: 52,
              child: material.Text(
                team > 0 ? '$team' : '\u2013',
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Expanded(
              child: scouts.isEmpty
                  ? Text('Nobody', style: TextStyle(color: muted))
                  : material.Text(
                      [
                        for (final s in scouts)
                          s.isSuper
                              ? '${_name(s)} (${LocaleService.instance.text('Super Scouting')})'
                              : _name(s),
                      ].join(', '),
                      style: TextStyle(
                        fontWeight: scouts.any((s) => s.personId == me)
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
            ),
          ],
        ),
      );
    }

    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            fullMatchTitle(
                match.matchLevel, match.setNumber, match.matchNumber),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 6),
          for (final team in match.redTeams)
            robot(team, const Color(0xFFD32F2F)),
          for (final team in match.blueTeams)
            robot(team, const Color(0xFF1565C0)),
          // Assignments for a robot that is not (or no longer) in this match,
          // or Super Scouting without a set robot.
          for (final team in {
            for (final r in rows)
              if (!match.redTeams.contains(r.team) &&
                  !match.blueTeams.contains(r.team))
                r.team,
          })
            robot(team, muted),
        ],
      ),
    );
  }
}
