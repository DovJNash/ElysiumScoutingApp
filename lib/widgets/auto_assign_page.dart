import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/user_model.dart';
import '../services/auto_assign.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Automatic assignment for one event: the Leader picks the matches and who
/// is here, sees what would be assigned, then saves it. Returns true when
/// assignments were saved.
class AutoAssignPage extends StatefulWidget {
  final TbaEvent event;
  final List<TbaMatch> matches;
  final List<TeamMember> members;

  const AutoAssignPage({
    super.key,
    required this.event,
    required this.matches,
    required this.members,
  });

  @override
  State<AutoAssignPage> createState() => _AutoAssignPageState();
}

class _AutoAssignPageState extends State<AutoAssignPage> {
  late int _from;
  late int _to;
  late final Set<String> _present = {for (final m in widget.members) m.id};
  bool _everyone = false;
  List<EventAssignment>? _existing;
  AutoAssignPlan? _plan;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final m = widget.matches;
    // From the first match not played yet, to the last qualification.
    final soon = DateTime.now().subtract(const Duration(minutes: 15));
    final firstOpen = m.indexWhere((x) =>
        x.redScore == null &&
        (x.shownTime == null || x.shownTime!.isAfter(soon)));
    _from = firstOpen < 0 ? 0 : firstOpen;
    final lastQual = m.lastIndexWhere((x) => x.matchLevel == 'qm');
    _to = lastQual < _from ? m.length - 1 : lastQual;
    _loadExisting();
  }

  Future<void> _loadExisting() async {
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
    setState(() {
      _plan = AutoAssign.plan(
        competitionId: widget.event.key,
        matches: widget.matches.sublist(_from, _to + 1),
        members:
            widget.members.where((m) => _present.contains(m.id)).toList(),
        existing: existing,
        everyoneEveryMatch: _everyone,
      );
    });
  }

  Future<void> _save() async {
    final plan = _plan;
    if (plan == null || plan.added.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await MatchAssignmentService.instance.saveMany(
        widget.event.key,
        [for (final p in plan.added) (p.member, p.assignment)],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: material.Text(LocaleService.instance
            .text('${plan.added.length} assignments saved.')),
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
          child: material.Text(t(matches[i].title), overflow: TextOverflow.ellipsis),
        );
    final plan = _plan;
    return Scaffold(
      appBar: AppBar(title: const Text('Auto-assign')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Goal for every robot in every match: at least 2 match scouts and 1 Super Scout. People already assigned by any team count. Existing assignments are kept.',
          ),
          const SizedBox(height: 6),
          Text(
            'Super Scouting goes only to Strategy members.',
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
            value: _everyone,
            onChanged: (v) => _changed(() => _everyone = v),
            title: const Text('Assign everyone in every match'),
            subtitle: const Text(
              'Off: only what is missing is filled, and the others rest.',
            ),
          ),
          const SizedBox(height: 8),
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
              subtitle: Text(m.role),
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
              child: Text(_error!, style: const TextStyle(color: Elysium.danger)),
            ),
          const SizedBox(height: 12),
          if (plan == null)
            FilledButton(
              onPressed: _existing == null || _present.isEmpty ? null : _preview,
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
                  if (plan.isComplete)
                    const Text(
                      'Every robot reaches the goal.',
                      style: TextStyle(
                        color: Elysium.success,
                        fontWeight: FontWeight.w600,
                      ),
                    )
                  else ...[
                    if (plan.missingScouts > 0)
                      Text(
                        'Not enough people: ${plan.missingScouts} match scout spots stay empty.',
                        style: const TextStyle(color: Elysium.warning),
                      ),
                    if (plan.missingSupers > 0)
                      Text(
                        'Not enough Strategy members: ${plan.missingSupers} Super Scout spots stay empty.',
                        style: const TextStyle(color: Elysium.warning),
                      ),
                  ],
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
