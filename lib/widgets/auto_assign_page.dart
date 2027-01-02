import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../services/auth_service.dart';
import '../services/auto_assign.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'shift_grid.dart';

/// What the automatic assignment needs for a plan of several teams.
class SharedAutoAssign {
  /// The plan so far, and what the scouts have from their own team.
  final List<EventAssignment> existing;

  /// What the teams scouted so far.
  final Iterable<ScoutingEntry> scouting;
  final Iterable<SuperScoutingEntry> superScouting;

  /// Empties these matches and saves the rows. The answer is how many.
  final Future<int> Function(
      List<TbaMatch> clear, List<(TeamMember, MatchAssignment)> rows) save;

  const SharedAutoAssign({
    required this.existing,
    required this.scouting,
    required this.superScouting,
    required this.save,
  });
}

/// Automatic assignment for one event: the Leader picks the matches and who
/// is here, sees what would be assigned, then saves it. Returns true when
/// assignments were saved.
///
/// With [shared] the people are those of several teams (V3.3), and their plan
/// is saved there and not as the team's own.
class AutoAssignPage extends StatefulWidget {
  final TbaEvent event;
  final List<TbaMatch> matches;
  final List<TeamMember> members;
  final SharedAutoAssign? shared;

  const AutoAssignPage({
    super.key,
    required this.event,
    required this.matches,
    required this.members,
    this.shared,
  });

  @override
  State<AutoAssignPage> createState() => _AutoAssignPageState();
}

class _AutoAssignPageState extends State<AutoAssignPage> {
  /// FTC: 4 robots a match.
  bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;

  /// The teams of FTC share match forms only.
  bool get _super => widget.shared == null || !_ftc;

  late int _from;
  late int _to;
  late final Set<String> _present = {for (final m in widget.members) m.id};
  List<EventAssignment>? _existing;

  /// Shifts (V1.4.4): matches in a row, then a break of [_breakLength].
  bool _shifts = true;

  /// Start over in the chosen matches: the team's current assignments
  /// there are replaced by the plan (V1.4.4).
  bool _replace = true;
  int _shiftLength = 4;
  int _breakLength = 2;
  AutoAssignPlan? _plan;
  bool _saving = false;
  String? _error;

  /// Not played yet, as far as the schedule says.
  static bool _isOpen(TbaMatch m) =>
      m.redScore == null &&
      (m.shownTime == null ||
          m.shownTime!
              .isAfter(DateTime.now().subtract(const Duration(minutes: 15))));

  @override
  void initState() {
    super.initState();
    final m = widget.matches;
    // From the first match not played yet, to the last qualification.
    final firstOpen = m.indexWhere(_isOpen);
    _from = firstOpen < 0 ? 0 : firstOpen;
    final lastQual = m.lastIndexWhere((x) => x.matchLevel == 'qm');
    _to = lastQual < _from ? m.length - 1 : lastQual;
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    if (widget.shared case final shared?) {
      _existing = shared.existing;
      return;
    }
    try {
      final rows = await MatchAssignmentService.instance
          .loadEventAssignments(widget.event.key);
      if (mounted) setState(() => _existing = rows);
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            'Could not load the assignments. Check the connection and try again.');
      }
    }
  }

  void _preview() {
    final existing = _existing;
    if (existing == null) return;
    final chosen = widget.matches.sublist(_from, _to + 1);
    String keyOf(TbaMatch m) =>
        MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber);
    // The matches still to come that are not planned here.
    final ahead = {
      for (final m in widget.matches)
        if (_isOpen(m)) keyOf(m),
    }..removeAll(chosen.map(keyOf));
    final data = DataRepository.instance;
    setState(() {
      _plan = AutoAssign.plan(
        competitionId: widget.event.key,
        matches: chosen,
        scouted: AutoAssign.scoutedSoFar(
          competitionId: widget.event.key,
          scouting: widget.shared?.scouting ?? data.scouting,
          superScouting: widget.shared?.superScouting ?? data.superScouting,
          ahead: existing.where((row) => ahead.contains(row.matchKey)),
        ),
        members: widget.members.where((m) => _present.contains(m.id)).toList(),
        existing: existing,
        shiftLength: _shifts ? _shiftLength : null,
        breakLength: _breakLength,
        replaceOwn: _replace,
      );
    });
  }

  /// What each person does in the chosen matches, the plan and the
  /// assignments the team already has: member id -> match key -> kind.
  Map<String, Map<String, String>> _cells(AutoAssignPlan plan) {
    final cells = <String, Map<String, String>>{};
    for (final row in _existing ?? const <EventAssignment>[]) {
      final who = row.assignedTo;
      if (!row.ownTeam || who == null || (_replace && !row.fixed)) continue;
      (cells[who] ??= {})[row.matchKey] = row.assignment.kind;
    }
    for (final p in plan.added) {
      (cells[p.member.id] ??= {})[p.assignment.matchKey] = p.assignment.kind;
    }
    return cells;
  }

  Future<void> _save() async {
    final plan = _plan;
    if (plan == null || plan.added.isEmpty || _saving) return;
    final chosen = widget.matches.sublist(_from, _to + 1);
    if (_replace && plan.replaced > 0) {
      final t = LocaleService.instance.text;
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: material.Text(
            t('Replace ${plan.replaced} current assignments?'),
          ),
          content: Text(
            widget.shared != null
                ? 'The plan of all teams in these matches is removed and the new one is saved instead.'
                : "Your team's current assignments in these matches are removed and the new plan is saved instead.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final rows = [for (final p in plan.added) (p.member, p.assignment)];
      var saved = rows.length;
      if (widget.shared case final shared?) {
        saved = await shared.save(_replace ? chosen : const [], rows);
      } else {
        if (_replace && plan.replaced > 0) {
          await MatchAssignmentService.instance
              .clearMany(widget.event.key, chosen);
        }
        await MatchAssignmentService.instance.saveMany(widget.event.key, rows);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: material.Text(
            LocaleService.instance.text('$saved assignments saved.')),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save. Check the connection and try again.';
        });
      }
    }
  }

  int get _presentCount => _present.length;
  int get _presentSupers => widget.members
      .where((m) => _present.contains(m.id) && AutoAssign.canSuperScout(m))
      .length;

  void _changed(VoidCallback change) => setState(() {
        change();
        _plan = null;
      });

  @override
  Widget build(BuildContext context) {
    final matches = widget.matches;
    final t = LocaleService.instance.text;
    DropdownMenuItem<int> item(int i) => DropdownMenuItem(
          value: i,
          child: material.Text(t(matches[i].title),
              overflow: TextOverflow.ellipsis),
        );
    final plan = _plan;
    if (!matches.any(_isOpen)) {
      return Scaffold(
        appBar: TopBar(title: const Text('Auto-assign')),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: Text('All the matches here were played.'),
        ),
      );
    }
    return Scaffold(
      appBar: TopBar(title: const Text('Auto-assign')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.shared != null
                ? 'In every match, everyone who is here (and not on a break) is assigned, spread evenly over the robots. Robots scouted least come first. Matches that people have from their own team stay.'
                : 'In every match, everyone who is here (and not on a break) is assigned, spread evenly over the robots: first 1 match scout and 1 Super Scout on every robot, then a 2nd and 3rd match scout, then a 2nd Super Scout, then more match scouts. Robots your team scouted least come first. People already assigned by any team count. Existing assignments are kept.',
          ),
          const SizedBox(height: 6),
          if (_super)
            Text(
              'Super Scouting goes to Strategy members and Leaders. They can also be match scouts.',
              style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  initialValue: _from,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t('From')),
                  items: [for (var i = 0; i < matches.length; i++) item(i)],
                  onChanged: (v) => _changed(() {
                    _from = v ?? _from;
                    if (_to < _from) _to = _from;
                  }),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey(_to),
                  initialValue: _to,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: t('To')),
                  items: [for (var i = _from; i < matches.length; i++) item(i)],
                  onChanged: (v) => _changed(() => _to = v ?? _to),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _replace,
            onChanged: (v) => _changed(() => _replace = v),
            title: const Text('Start over in these matches'),
            subtitle: Text(
              widget.shared != null
                  ? 'On: the plan of all teams in these matches is replaced by the new one. Off: it is kept, and only people who are free are added.'
                  : "On: your team's current assignments in these matches are replaced by the new plan. Off: they are kept, and only people who are free are added.",
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _shifts,
            onChanged: (v) => _changed(() => _shifts = v),
            title: const Text('Shifts with breaks'),
            subtitle: const Text(
              'Everyone works a few matches in a row, then has a break. The breaks are spread, so every match keeps about the same number of people.',
            ),
          ),
          if (_shifts)
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _shiftLength,
                    decoration:
                        InputDecoration(labelText: t('Matches in a row')),
                    items: [
                      for (final n in [3, 4, 5, 6])
                        DropdownMenuItem(value: n, child: material.Text('$n')),
                    ],
                    onChanged: (v) => _changed(() => _shiftLength = v ?? 4),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _breakLength,
                    decoration:
                        InputDecoration(labelText: t('Break (matches)')),
                    items: [
                      for (final n in [1, 2, 3])
                        DropdownMenuItem(value: n, child: material.Text('$n')),
                    ],
                    onChanged: (v) => _changed(() => _breakLength = v ?? 2),
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          const Text(
            'Who is here?',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          for (final m in widget.members)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _present.contains(m.id),
              onChanged: (v) => _changed(() {
                if (v == true) {
                  _present.add(m.id);
                } else {
                  _present.remove(m.id);
                }
              }),
              title: material.Text(m.name),
              subtitle: _super ? Text(m.role) : null,
              secondary: plan == null
                  ? null
                  : material.Text(
                      '${plan.matchesPerMember[m.id] ?? 0}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child:
                  Text(_error!, style: const TextStyle(color: Elysium.danger)),
            ),
          const SizedBox(height: 12),
          if (plan == null)
            FilledButton(
              onPressed:
                  _existing == null || _present.isEmpty ? null : _preview,
              child: Text(_existing == null ? 'Loading...' : 'Preview'),
            )
          else ...[
            ElysiumCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${plan.added.length} new assignments',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'The number next to each person is how many matches they will have at this event.',
                    style: TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _super
                        ? 'On every robot, at least (match scouts + Super Scouts):'
                        : 'On every robot, at least:',
                    style: const TextStyle(fontSize: 13),
                  ),
                  for (final level in plan.matchesAtLevel.keys.toList()
                    ..sort((a, b) => a.$1 != b.$1
                        ? b.$1.compareTo(a.$1)
                        : b.$2.compareTo(a.$2)))
                    Text(
                      _super
                          ? '${level.$1} + ${level.$2} per robot: ${plan.matchesAtLevel[level]} matches'
                          : '${level.$1} per robot: ${plan.matchesAtLevel[level]} matches',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: level.$1 < 1 || _super && level.$2 < 1
                            ? Elysium.warning
                            : level.$1 >= AutoAssign.goalScouts
                                ? Elysium.success
                                : null,
                      ),
                    ),
                  if (_super && plan.matchesBelowMinimum > 0)
                    Text(
                      _ftc
                          ? 'Not enough people for 1 + 1 on all 4 robots (8 people, 4 of them Strategy or Leaders). Here: $_presentCount people, $_presentSupers of them Strategy or Leaders.'
                          : 'Not enough people for 1 + 1 on all 6 robots (12 people, 6 of them Strategy or Leaders). Here: $_presentCount people, $_presentSupers of them Strategy or Leaders.',
                      style: TextStyle(
                        color: Elysium.mutedOf(context),
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ElysiumCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Shifts',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  ShiftGrid(
                    matches: matches.sublist(_from, _to + 1),
                    members: widget.members
                        .where((m) => _present.contains(m.id))
                        .toList(),
                    cells: _cells(plan),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: plan.added.isEmpty || _saving ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Assign'),
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
