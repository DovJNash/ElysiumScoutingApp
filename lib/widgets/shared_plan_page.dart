import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/user_model.dart';
import '../services/auto_assign.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/network_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Leader tools → Assignments → Shared plan (V2.2.1 beta).
///
/// Every team gives some of its scouts to the event; the event's
/// coordinators (named by an admin) make one plan for all of them, so the
/// teams do not compete for the same robots.
class SharedPlanPage extends StatefulWidget {
  final TbaEvent event;
  final List<TbaMatch> matches;

  /// The Leader's team.
  final List<TeamMember> members;

  const SharedPlanPage({
    super.key,
    required this.event,
    required this.matches,
    required this.members,
  });

  @override
  State<SharedPlanPage> createState() => _SharedPlanPageState();
}

class _SharedPlanPageState extends State<SharedPlanPage> {
  NetworkStatus? _status;
  Set<String> _pool = {};
  bool _savingPool = false;
  String? _error;

  // Coordinator
  List<PoolScout>? _allScouts;
  int _shiftLength = 4;
  int _breakLength = 2;
  AutoAssignPlan? _plan;
  bool _working = false;

  String get _event => widget.event.key;
  String t(String text) => LocaleService.instance.text(text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final status = await NetworkService.instance.status(_event);
      List<PoolScout>? all;
      if (status.coordinator) {
        all = await NetworkService.instance.coordinatorPool(_event);
      }
      if (!mounted) return;
      setState(() {
        _status = status;
        _pool = {...status.pool};
        _allScouts = all;
      });
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  Future<void> _savePool() async {
    setState(() {
      _savingPool = true;
      _error = null;
    });
    try {
      await NetworkService.instance.setPool(_event, _pool);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your scouts were saved.')),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _savingPool = false);
    }
  }

  Future<void> _setScoutsPerTeam(int count) async {
    try {
      await NetworkService.instance.setScoutsPerTeam(_event, count);
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  /// From the first match not played yet to the last qualification match.
  List<TbaMatch> get _openMatches {
    final m = widget.matches;
    final soon = DateTime.now().subtract(const Duration(minutes: 15));
    final from = m.indexWhere((x) =>
        x.redScore == null &&
        (x.shownTime == null || x.shownTime!.isAfter(soon)));
    if (from < 0) return const [];
    final lastQual = m.lastIndexWhere((x) => x.matchLevel == 'qm');
    final to = lastQual < from ? m.length - 1 : lastQual;
    return m.sublist(from, to + 1);
  }

  Future<void> _makePlan() async {
    final scouts = _allScouts ?? const <PoolScout>[];
    setState(() {
      _working = true;
      _error = null;
      _plan = null;
    });
    try {
      final rows = await MatchAssignmentService.instance.overview(_event);
      final existing = [
        for (final r in rows)
          EventAssignment(
            assignedTo: r['assigned_to']?.toString(),
            // The shared plan's own assignments are replaced.
            ownTeam: r['shared'] == true,
            assignment:
                MatchAssignment.fromMap({...r, 'competition_id': _event}),
          ),
      ];
      final plan = AutoAssign.plan(
        competitionId: _event,
        matches: _openMatches,
        // Match scouting only: Super Scouting stays with each team.
        members: [
          for (final s in scouts)
            TeamMember(id: s.id, name: s.name, role: UserRole.scouter),
        ],
        existing: existing,
        shiftLength: _shiftLength,
        breakLength: _breakLength,
        replaceOwn: true,
      );
      if (mounted) setState(() => _plan = plan);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _savePlan() async {
    final plan = _plan;
    if (plan == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save the shared plan?'),
        content: const Text(
          'The scouts the teams gave get these matches. Earlier assignments '
          'of the shared plan in these matches are replaced.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _working = true);
    try {
      final saved = await NetworkService.instance.saveSharedPlan(
        _event,
        clear: [
          for (final m in _openMatches)
            MatchAssignment.matchKeyOf(
                m.matchLevel, m.setNumber, m.matchNumber),
        ],
        rows: [
          for (final p in plan.added)
            {
              'assigned_to': p.member.id,
              'match_level': p.assignment.matchLevel,
              'set_number': p.assignment.setNumber,
              'match_number': p.assignment.matchNumber,
              'team_number': p.assignment.teamNumber,
            },
        ],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(t('{n} assignments saved.').replaceAll('{n}', '$saved')),
      ));
      setState(() => _plan = null);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final muted = TextStyle(color: Elysium.mutedOf(context));
    return Scaffold(
      appBar: AppBar(title: const Text('Shared plan')),
      body: status == null && _error == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'One plan for all teams at this event. Each team gives '
                  'some scouts, and the event\'s coordinators assign them. '
                  'Super Scouting stays with each team.',
                  style: muted,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                if (status != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    status.coordinators.isEmpty
                        ? t('No coordinator yet. An admin names them.')
                        : '${t('Coordinators:')} ${status.coordinators.map((c) => '${c.$1} (${c.$2})').join(', ')}',
                  ),
                  const SizedBox(height: 16),
                  const SectionTitle('Your team\'s scouts'),
                  Text(
                    t('The event asks each team for {n} scouts. You give {x}.')
                        .replaceAll('{n}', '${status.scoutsPerTeam}')
                        .replaceAll('{x}', '${_pool.length}'),
                    style: muted,
                  ),
                  for (final m in widget.members)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: _pool.contains(m.id),
                      title: material.Text(m.name),
                      subtitle: Text(m.role),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _pool.add(m.id);
                        } else {
                          _pool.remove(m.id);
                        }
                      }),
                    ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _savingPool ? null : _savePool,
                    child: Text(_savingPool ? 'Saving...' : 'Save our scouts'),
                  ),
                  if (status.coordinator) ..._coordinator(status, muted),
                ],
              ],
            ),
    );
  }

  List<Widget> _coordinator(NetworkStatus status, TextStyle muted) {
    final scouts = _allScouts ?? const <PoolScout>[];
    final byTeam = <int, int>{};
    for (final s in scouts) {
      byTeam[s.team] = (byTeam[s.team] ?? 0) + 1;
    }
    final eventTeams = {
      for (final m in widget.matches) ...m.allTeams,
    }.toList()
      ..sort();
    final none = [
      for (final team in eventTeams)
        if (!byTeam.containsKey(team)) team,
    ];
    final plan = _plan;
    return [
      const SizedBox(height: 24),
      const SectionTitle('Coordinator'),
      Row(
        children: [
          Expanded(child: Text('Scouts each team gives')),
          DropdownButton<int>(
            value: status.scoutsPerTeam,
            items: [
              for (var n = 0; n <= 10; n++)
                DropdownMenuItem(value: n, child: material.Text('$n')),
            ],
            onChanged: (v) => v == null ? null : _setScoutsPerTeam(v),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        t('{n} scouts from {t} teams.')
            .replaceAll('{n}', '${scouts.length}')
            .replaceAll('{t}', '${byTeam.length}'),
      ),
      for (final e in (byTeam.entries.toList()..sort((a, b) => a.key - b.key)))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: material.Text(
            '${t('Team')} \u2068${e.key}\u2069: ${e.value}',
            style: e.value < status.scoutsPerTeam
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
          ),
        ),
      if (none.isNotEmpty) ...[
        const SizedBox(height: 6),
        material.Text(
          '${t('Gave no scouts:')} ${none.join(', ')}',
          style: muted,
        ),
      ],
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _shiftLength,
              decoration: InputDecoration(labelText: t('Matches in a row')),
              items: [
                for (var n = 2; n <= 10; n++)
                  DropdownMenuItem(value: n, child: material.Text('$n')),
              ],
              onChanged: (v) => setState(() {
                _shiftLength = v ?? 4;
                _plan = null;
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _breakLength,
              decoration: InputDecoration(labelText: t('Break')),
              items: [
                for (var n = 1; n <= 5; n++)
                  DropdownMenuItem(value: n, child: material.Text('$n')),
              ],
              onChanged: (v) => setState(() {
                _breakLength = v ?? 2;
                _plan = null;
              }),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      OutlinedButton(
        onPressed: _working || scouts.isEmpty || _openMatches.isEmpty
            ? null
            : _makePlan,
        child: const Text('Make the shared plan'),
      ),
      if (_openMatches.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('No matches left to plan.', style: muted),
        ),
      if (plan != null) ...[
        const SizedBox(height: 12),
        Text(
          t('{n} assignments in {m} matches.')
              .replaceAll('{n}', '${plan.added.length}')
              .replaceAll('{m}', '${_openMatches.length}'),
        ),
        if (plan.matchesBelowMinimum > 0)
          Text(
            t('{n} matches still have a robot with no scout.')
                .replaceAll('{n}', '${plan.matchesBelowMinimum}'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _working ? null : _savePlan,
          child: const Text('Save the shared plan'),
        ),
      ],
    ];
  }
}
