import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/all_teams_data_service.dart';
import '../services/auth_service.dart';
import '../services/auto_assign.dart';
import '../services/event_now.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/network_service.dart';
import '../services/schedule_service.dart';
import '../services/shared_plan_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'assignments_overview.dart';
import 'auto_assign_page.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'match_list.dart' show RobotNumber;

/// The plan that teams make together for an event (V3.3). Every Leader gives
/// scouts and sees the plan; who makes it also assigns.
class SharedAssignmentsPage extends StatefulWidget {
  final CompetitionInfo competition;
  const SharedAssignmentsPage({super.key, required this.competition});

  /// Another answer than the server's, for tests.
  @visibleForTesting
  static Future<SharedPlan> Function(String event)? debugLoad;

  @override
  State<SharedAssignmentsPage> createState() => _SharedAssignmentsPageState();
}

class _SharedAssignmentsPageState extends State<SharedAssignmentsPage> {
  SharedPlan? _plan;
  String? _error;
  bool _opening = false;

  String get _event => widget.competition.id;
  bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;
  String t(String text) => LocaleService.instance.text(text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final plan = await (SharedAssignmentsPage.debugLoad ??
          SharedPlanService.instance.load)(_event);
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  Future<List<TbaMatch>> _matches() async {
    try {
      return await ScheduleService.instance.matchesFor(_event);
    } catch (_) {
      return ScheduleService.instance.cachedMatchesFor(_event);
    }
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// Opens a page that needs the matches, and then shows the newest plan.
  Future<void> _open(
      FutureOr<Widget> Function(List<TbaMatch> matches) page) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final matches = await _matches();
      if (!mounted) return;
      if (matches.isEmpty) {
        _say('There are no matches here yet.');
        return;
      }
      final opened = await page(matches);
      if (!mounted) return;
      await Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => opened));
      await _load();
    } catch (e) {
      if (mounted) _say(NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _autoAssign() => _open((matches) async {
        final plan = _plan!;
        Future<AllTeamsData> forms(SharedForms kind) =>
            AllTeamsDataService.instance.load(_event, kind: kind);
        // Only to know which robots were scouted least.
        AllTeamsData? match;
        AllTeamsData? superScouting;
        try {
          match = await forms(SharedForms.match);
          if (!_ftc) superScouting = await forms(SharedForms.superScouting);
        } catch (_) {}
        return AutoAssignPage(
          event: TbaEvent(key: _event, name: widget.competition.name),
          matches: matches,
          members: [
            for (final p in plan.people)
              // FTC has no Super Scouting: everybody is a match scout.
              _ftc
                  ? TeamMember(id: p.id, name: p.name, role: UserRole.scouter)
                  : p,
          ],
          shared: SharedAutoAssign(
            existing: plan.existing(_event),
            scouting: match?.entries ?? const [],
            superScouting: superScouting?.superEntries ?? const [],
            save: (clear, rows) => SharedPlanService.instance
                .save(_event, clear: clear, rows: rows),
          ),
        );
      });

  Future<void> _byHand() => _open((matches) => SharedMatchPage(
        competition: widget.competition,
        matches: matches,
        plan: _plan!,
      ));

  Future<void> _choose() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => GiveScoutsPage(event: _event, given: {...?_plan?.mine}),
    ));
    if (saved == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    if (plan == null) {
      if (_error == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load the shared plan.',
        message: _error,
        action: FilledButton.icon(
          onPressed: () {
            setState(() => _error = null);
            _load();
          },
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Try again'),
        ),
      );
    }
    final muted = Elysium.mutedOf(context);
    final free = !_opening && !plan.saved;
    return AssignmentsOverview(
      competition: widget.competition,
      rows: plan.rows,
      refresh: _load,
      above: [
        if (plan.saved || _error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              plan.saved
                  ? 'No internet: showing the copy saved on this device.'
                  : _error!,
              style: TextStyle(color: muted),
            ),
          ),
        material.Text(
          plan.coordinators.isEmpty
              ? t('Nobody makes the plan of this event yet. An admin chooses who does.')
              : '${t('Makes the plan:')} ${[
                  for (final c in plan.coordinators) '\u2068$c\u2069',
                ].join(' · ')}',
          style: TextStyle(color: muted),
        ),
        Row(
          children: [
            Expanded(
              child: material.Text(
                t('Scouts your team gives: {n}')
                    .replaceAll('{n}', '${plan.mine.length}'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: free ? _choose : null,
              child: const Text('Choose'),
            ),
          ],
        ),
        if (plan.coordinator) ...[
          if (plan.people.isEmpty)
            const Text('No team gave scouts yet.')
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: free ? _autoAssign : null,
                  child: const Text('Auto-assign'),
                ),
                OutlinedButton(
                  onPressed: free ? _byHand : null,
                  child: const Text('Change one match'),
                ),
              ],
            ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

/// A Leader chooses which people of the team work in the shared plan.
/// Returns true when it was saved.
class GiveScoutsPage extends StatefulWidget {
  final String event;
  final Set<String> given;

  /// Other answers than the server's, for tests.
  final Future<List<TeamMember>> Function()? load;
  final Future<void> Function(Set<String> accounts)? save;

  const GiveScoutsPage({
    super.key,
    required this.event,
    required this.given,
    this.load,
    this.save,
  });

  @override
  State<GiveScoutsPage> createState() => _GiveScoutsPageState();
}

class _GiveScoutsPageState extends State<GiveScoutsPage> {
  late final Set<String> _given = {...widget.given};
  List<TeamMember>? _members;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final members = await (widget.load ??
          MatchAssignmentService.instance.loadTeamMembers)();
      if (!mounted) return;
      setState(() {
        _members = members;
        // An account that is not there anymore.
        _given.retainAll(members.map((m) => m.id));
      });
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await (widget.save ??
          (accounts) =>
              SharedPlanService.instance.give(widget.event, accounts))(_given);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = NetworkService.messageOf(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = _members;
    return Scaffold(
      appBar: TopBar(title: const Text('Scouts for the shared plan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Other teams see their first name and your team number. What you '
            'assign them yourselves stays.',
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child:
                  Text(_error!, style: const TextStyle(color: Elysium.danger)),
            ),
          if (members == null)
            _error == null
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : OutlinedButton(
                    onPressed: _load, child: const Text('Try again'))
          else ...[
            for (final m in members)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _given.contains(m.id),
                onChanged: _saving
                    ? null
                    : (on) => setState(() =>
                        on == true ? _given.add(m.id) : _given.remove(m.id)),
                title: material.Text(m.name),
                subtitle: Text(m.role),
              ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Save'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Who makes the plan changes one match by hand. Every change is saved at
/// once.
class SharedMatchPage extends StatefulWidget {
  final CompetitionInfo competition;
  final List<TbaMatch> matches;
  final SharedPlan plan;

  /// Another way to save than on the server, for tests: everything that is
  /// planned in the match from now on. Answers with the newest plan.
  final Future<SharedPlan> Function(
      TbaMatch match, List<(TeamMember, MatchAssignment)> rows)? save;

  const SharedMatchPage({
    super.key,
    required this.competition,
    required this.matches,
    required this.plan,
    this.save,
  });

  @override
  State<SharedMatchPage> createState() => _SharedMatchPageState();
}

class _SharedMatchPageState extends State<SharedMatchPage> {
  late SharedPlan _plan = widget.plan;
  late int _index = _first();
  bool _saving = false;
  String? _error;

  bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;
  TbaMatch get _match => widget.matches[_index];

  static String _key(TbaMatch m) =>
      MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber);

  /// The first match that was not played.
  int _first() {
    final next = widget.matches.indexWhere((m) =>
        !m.wasPlayed &&
        !EventMatches.instance
            .isOver(m.matchLevel, m.setNumber, m.matchNumber));
    return next < 0 ? 0 : next;
  }

  /// Everything planned in this match.
  List<(TeamMember, MatchAssignment)> get _rows {
    final people = {for (final p in _plan.people) p.id: p};
    return [
      for (final row in _plan.rows)
        if (MatchAssignment.fromMap(
                {...row, 'competition_id': widget.competition.id})
            case final a when a.matchKey == _key(_match))
          if (people[row['assigned_to'].toString()] case final person?)
            (person, a),
    ];
  }

  Future<void> _save(List<(TeamMember, MatchAssignment)> rows) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final event = widget.competition.id;
    try {
      final SharedPlan plan;
      if (widget.save case final save?) {
        plan = await save(_match, rows);
      } else {
        await SharedPlanService.instance
            .save(event, clear: [_match], rows: rows);
        plan = await SharedPlanService.instance.load(event);
      }
      if (mounted) setState(() => _plan = plan);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _add(int robot) async {
    final match = _match;
    final taken = {
      for (final (person, _) in _rows) person.id,
      for (final row in _plan.busy)
        if (MatchAssignment.fromMap(
                {...row, 'competition_id': widget.competition.id}).matchKey ==
            _key(match))
          row['assigned_to'].toString(),
    };
    final picked = await showModalBottomSheet<(TeamMember, String)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _PersonSheet(
        robot: robot,
        people: [
          for (final p in _plan.people)
            if (!taken.contains(p.id)) p,
        ],
        superScouting: !_ftc,
      ),
    );
    if (picked == null || !mounted) return;
    final (person, kind) = picked;
    await _save([
      ..._rows,
      (
        person,
        MatchAssignment(
          competitionId: widget.competition.id,
          matchLevel: match.matchLevel,
          setNumber: match.setNumber,
          matchNumber: match.matchNumber,
          teamNumber: robot,
          kind: kind,
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final rows = _rows;
    Widget robot(int team, bool red) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 84,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: 1,
                child: RobotNumber(team, red: red, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (person, a) in rows)
                    if (a.teamNumber == team)
                      InputChip(
                        label: material.Text(a.isSuper
                            ? '${person.name} (${t('Super')})'
                            : person.name),
                        deleteButtonTooltipMessage: t('Remove'),
                        onDeleted: _saving
                            ? null
                            : () => _save([
                                  for (final row in rows)
                                    if (row.$1.id != person.id) row,
                                ]),
                      ),
                  IconButton(
                    tooltip: t('Add'),
                    onPressed: _saving ? null : () => _add(team),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: TopBar(title: const Text('Change one match')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButtonFormField<int>(
            key: ValueKey(_index),
            initialValue: _index,
            isExpanded: true,
            decoration: InputDecoration(labelText: t('Match')),
            items: [
              for (final (i, m) in widget.matches.indexed)
                DropdownMenuItem(
                  value: i,
                  child: material.Text(t(m.title),
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _saving
                ? null
                : (v) => setState(() {
                      _index = v ?? _index;
                      _error = null;
                    }),
          ),
          SizedBox(
            height: 20,
            child: Center(
              child: _saving ? const LinearProgressIndicator() : null,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child:
                  Text(_error!, style: const TextStyle(color: Elysium.danger)),
            ),
          for (final team in _match.redTeams) robot(team, true),
          const Divider(height: 24),
          for (final team in _match.blueTeams) robot(team, false),
        ],
      ),
    );
  }
}

/// Who scouts the robot, and with which form.
class _PersonSheet extends StatefulWidget {
  final int robot;
  final List<TeamMember> people;
  final bool superScouting;
  const _PersonSheet({
    required this.robot,
    required this.people,
    required this.superScouting,
  });

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  bool _super = false;

  @override
  Widget build(BuildContext context) {
    final people = [
      for (final p in widget.people)
        if (!_super || AutoAssign.canSuperScout(p)) p,
    ];
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(
              'Team ${widget.robot}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (widget.superScouting)
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Match')),
                  ButtonSegment(value: true, label: Text('Super')),
                ],
                selected: {_super},
                onSelectionChanged: (v) => setState(() => _super = v.first),
              ),
            if (people.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('Nobody is free in this match.',
                    textAlign: TextAlign.center),
              ),
            for (final p in people)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: material.Text(p.name),
                onTap: () => Navigator.of(context).pop((
                  p,
                  _super
                      ? MatchAssignment.superScouting
                      : MatchAssignment.scouting,
                )),
              ),
          ],
        ),
      ),
    );
  }
}
