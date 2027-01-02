import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/current_event.dart';
import '../services/event_now.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/saved_picture.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'localized_text.dart';
import 'match_list.dart';
import 'save_picture_button.dart';
import 'shift_grid.dart';
import 'shift_pictures.dart';
import 'shrink_text.dart';
import 'sort_table.dart' show tableWidth;
import 'while_shown.dart';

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

/// Who of the team does what in every match of the event (V1.5): by match
/// (each robot and who scouts it) or, as it opens (V3.2), by team member
/// (shifts and breaks). In FRC red and blue stand side by side, from the next match on (V2.3).
class AssignmentsOverview extends StatefulWidget {
  final CompetitionInfo competition;

  /// These assignments in place of the team's own (V3.3: the plan that teams
  /// make together), what stands above them, and how to get the newest ones.
  final List<Map<String, dynamic>>? rows;
  final List<Widget> above;
  final Future<void> Function()? refresh;
  const AssignmentsOverview({
    super.key,
    required this.competition,
    this.rows,
    this.above = const [],
    this.refresh,
  });

  @override
  State<AssignmentsOverview> createState() => _AssignmentsOverviewState();
}

class _AssignmentsOverviewState extends State<AssignmentsOverview>
    with WhileShown {
  /// FTC keeps the list of V2.2.5.
  final _folds = MatchFolds();
  bool _byPerson = true;
  bool _loading = true;
  String? _error;
  List<TbaMatch> _matches = const [];
  List<OverviewRow> _rows = const [];

  /// Which scouts' team to show (0: every team). Only offered when the
  /// overview has scouts of more than one team.

  /// Shown from the copy saved on this device (no internet).
  bool _saved = false;

  String get _prefsKey => 'assignment_overview_v2_${widget.competition.id}';

  int get _ownTeam => AuthService.instance.currentUser?.teamNumber ?? 0;

  String _nameAndKind(OverviewRow r) => r.isSuper
      ? '${r.personName} (${LocaleService.instance.text('Super')})'
      : r.personName;

  bool get _isLeader =>
      AuthService.instance.currentUser?.role == UserRole.leader;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(AssignmentsOverview old) {
    super.didUpdateWidget(old);
    final rows = widget.rows;
    if (rows != null && !identical(rows, old.rows)) _rows = _given(rows);
  }

  static List<OverviewRow> _given(List<Map<String, dynamic>> rows) =>
      [for (final row in rows) OverviewRow.fromMap(row)];

  /// The live times, only while the list is on screen.
  @override
  void onShown() {
    EventMatches.instance.watch();
  }

  @override
  void onHidden() {
    EventMatches.instance.unwatch();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final id = widget.competition.id;
    // It knows which matches were played.
    unawaited(EventMatches.instance.open(id));
    final matches = (await TbaService.instance
            .matchesAtEvent(id)
            .catchError((_) => TbaService.instance.cachedMatches(id)))
        .toList()
      ..sort(_compare);
    if (widget.rows case final rows?) {
      if (!mounted) return;
      setState(() {
        _matches = matches;
        _rows = _given(rows);
        _loading = false;
      });
      return;
    }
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
        // An admin also gets the rows of other teams.
      ].where((r) => r.scoutTeam == _ownTeam).toList();
      if (!mounted) return;
      setState(() {
        _matches = matches;
        _rows = rows;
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
    final rows = _rows;
    final keys = {for (final r in rows) r.matchKey};
    // Only matches somebody works.
    final matches = _matches.where((m) => keys.contains(_key(m))).toList();
    final top = [
      ...widget.above,
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: true, label: Text('By team member')),
          ButtonSegment(value: false, label: Text('By match')),
        ],
        selected: {_byPerson},
        onSelectionChanged: (v) => setState(() => _byPerson = v.first),
      ),
      if (!_byPerson && matches.isNotEmpty && _isLeader)
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SavePictureButton(
            picture: () => _picture(matches, rows),
          ),
        )
      else
        const SizedBox(height: 12),
      if (_saved)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'No internet: showing the copy saved on this device.',
            style: TextStyle(color: Elysium.mutedOf(context)),
          ),
        ),
    ];
    Widget list(List<Widget> children) => RefreshIndicator(
          onRefresh: widget.refresh ?? _load,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [...top, ...children],
          ),
        );
    if (matches.isEmpty) {
      return list(const [
        Padding(
          padding: EdgeInsets.only(top: 24),
          child: Text(
            'Nobody is assigned at this event yet.',
            textAlign: TextAlign.center,
          ),
        ),
      ]);
    }
    if (_byPerson) return list([_personView(matches, rows)]);
    return ListenableBuilder(
      listenable: EventMatches.instance,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        final groups = MatchGroups.of(matches);
        if (box.maxWidth >= tableWidth) {
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: top,
              ),
            ),
            Expanded(child: _table(matches, groups.next)),
          ]);
        }
        return list(foldedMatches(
          groups,
          folds: _folds,
          onFold: () => setState(() {}),
          row: (match) =>
              _sidesCard(match, next: identical(match, groups.next)),
          inset: 0,
        ));
      }),
    );
  }

  /// Everybody in [rows], by name.
  List<TeamMember> _people(List<OverviewRow> rows) {
    final people = {for (final r in rows) r.personId: r};
    final sorted = people.values.toList()
      ..sort((a, b) =>
          a.personName.toLowerCase().compareTo(b.personName.toLowerCase()));
    return [
      for (final r in sorted)
        TeamMember(id: r.personId, name: r.personName, role: ''),
    ];
  }

  /// Asks what the picture shows. Null: the question was closed.
  Future<({String name, SavedPicture picture})?> _picture(
      List<TbaMatch> matches, List<OverviewRow> rows) async {
    List<TbaMatch> of(bool isSuper) => [
          for (final match in matches)
            if (_rowsOf(match).any((r) => r.isSuper == isSuper)) match,
        ];
    final choice = await askPicture(
      context,
      regular: of(false).isNotEmpty,
      special: of(true).isNotEmpty,
    );
    if (choice == null) return null;
    final work = of(choice.isSuper);
    return (
      name: 'Elysium ${choice.isSuper ? 'super ' : ''}shifts '
          '${widget.competition.id}',
      picture: assignmentsPicture(
        competition: widget.competition,
        // Also the matches in between that nobody scouts.
        matches: _matches.sublist(
          _matches.indexOf(work.first),
          _matches.indexOf(work.last) + 1,
        ),
        members: _people(rows),
        shifts: (match) => [
          for (final r in _rowsOf(match))
            (personId: r.personId, team: r.team, isSuper: r.isSuper),
        ],
        teamName: CurrentEvent.instance.teamName,
        isSuper: choice.isSuper,
        hebrew: choice.hebrew,
      ),
    );
  }

  Widget _personView(List<TbaMatch> matches, List<OverviewRow> rows) {
    final cells = <String, Map<String, String>>{};
    for (final r in rows) {
      (cells[r.personId] ??= {})[r.matchKey] =
          r.isSuper ? MatchAssignment.superScouting : MatchAssignment.scouting;
    }
    final members = _people(rows);
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: ShiftGrid(
        matches: matches,
        members: members,
        cells: cells,
        breaksAction: _isLeader
            ? SavePictureButton(
                picture: () => (
                  name: 'Elysium breaks ${widget.competition.id}',
                  picture: breaksPicture(
                    competition: widget.competition,
                    matches: matches,
                    members: members,
                    cells: cells,
                  ),
                ),
              )
            : null,
      ),
    );
  }

  List<OverviewRow> _rowsOf(TbaMatch match) {
    final key = _key(match);
    return [
      for (final r in _rows)
        if (r.matchKey == key) r,
    ];
  }

  /// Assignments for a robot that is not (or no longer) in this match, or
  /// Super Scouting without a set robot (0).
  static Set<int> _others(TbaMatch match, List<OverviewRow> rows) => {
        for (final r in rows)
          if (!match.redTeams.contains(r.team) &&
              !match.blueTeams.contains(r.team))
            r.team,
      };

  static DateTime? _startOf(TbaMatch match) => EventMatches.instance
      .startOf(match.matchLevel, match.setNumber, match.matchNumber);

  /// Who scouts [robot], by name.
  Widget _scouts(List<OverviewRow> rows, int robot, {bool oneLine = false}) {
    final scouts = rows.where((r) => r.team == robot);
    final size = oneLine ? 13.0 : 15.0;
    if (scouts.isEmpty) {
      return Text(
        'Nobody',
        style: TextStyle(fontSize: size, color: Elysium.mutedOf(context)),
      );
    }
    final me = AuthService.instance.currentUser?.id;
    final names = material.Text(
      [
        for (final s in scouts) _nameAndKind(s),
      ].join(', '),
      maxLines: oneLine ? 1 : 3,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        fontWeight: scouts.any((s) => s.personId == me)
            ? FontWeight.w700
            : FontWeight.w400,
      ),
    );
    return oneLine ? names : ShrinkText(by: 1.2, child: names);
  }

  /// A match on a phone: red on one side, blue on the other.
  Widget _sidesCard(TbaMatch match, {required bool next}) {
    final rows = _rowsOf(match);
    final start = _startOf(match);
    Widget robot(int team) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 60,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    material.Text(
                      team > 0 ? '\u2066$team\u2069' : '\u2013',
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    if (CurrentEvent.instance.teamName(team) case final name
                        when name.isNotEmpty)
                      TeamNameText(name, maxLines: 2),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Expanded(child: _scouts(rows, team)),
            ],
          ),
        );
    Widget side(List<int> teams, bool red) => Expanded(
          child: Container(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: allianceColor(context, red), width: 4),
              ),
            ),
            padding: const EdgeInsetsDirectional.only(start: 8),
            child: Column(children: [for (final team in teams) robot(team)]),
          ),
        );
    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                match.title,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
            if (start != null) MatchTime(start, next: next),
          ]),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              side(match.redTeams, true),
              const SizedBox(width: 10),
              side(match.blueTeams, false),
            ],
          ),
          for (final team in _others(match, rows)) robot(team),
        ],
      ),
    );
  }

  /// The whole day in one table on a laptop.
  Widget _table(List<TbaMatch> matches, TbaMatch? next) => MatchTable(
        matches: matches,
        next: next,
        above: 0,
        rowHeight: 68,
        start: _startOf,
        robot: (match, team, red) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RobotNumber(team, red: red, weight: FontWeight.w600),
            _scouts(_rowsOf(match), team, oneLine: true),
          ],
        ),
        more: [
          if (matches.any((match) => _others(match, _rowsOf(match)).isNotEmpty))
            (
              label: 'More',
              width: 150,
              cell: (match) {
                final rows = _rowsOf(match);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final team in _others(match, rows).take(2))
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        if (team > 0) material.Text('\u2066$team\u2069 '),
                        Flexible(child: _scouts(rows, team, oneLine: true)),
                      ]),
                  ],
                );
              },
            ),
        ],
      );
}
