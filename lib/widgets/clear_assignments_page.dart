import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Removes this team's assignments in the matches that have not started yet
/// (V1.4.4): of everyone, or of the people the Leader picks. Returns true
/// when assignments were removed.
class ClearAssignmentsPage extends StatefulWidget {
  final TbaEvent event;
  final List<TbaMatch> matches;
  final List<TeamMember> members;

  const ClearAssignmentsPage({
    super.key,
    required this.event,
    required this.matches,
    required this.members,
  });

  /// A match that has no result and has not started yet.
  static bool isUpcoming(TbaMatch match, DateTime now) =>
      match.redScore == null &&
      (match.shownTime == null || match.shownTime!.isAfter(now));

  @override
  State<ClearAssignmentsPage> createState() => _ClearAssignmentsPageState();
}

class _ClearAssignmentsPageState extends State<ClearAssignmentsPage> {
  late final List<TbaMatch> _upcoming;
  late final Set<String> _upcomingKeys;
  late final Set<String> _chosen = {for (final m in widget.members) m.id};

  /// Upcoming assignments of each person, by member id.
  Map<String, int>? _counts;
  bool _clearing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _upcoming = widget.matches
        .where((m) => ClearAssignmentsPage.isUpcoming(m, now))
        .toList();
    _upcomingKeys = {
      for (final m in _upcoming)
        MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber),
    };
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await MatchAssignmentService.instance
          .loadEventAssignments(widget.event.key);
      final counts = <String, int>{};
      for (final row in rows) {
        final who = row.assignedTo;
        if (!row.ownTeam || who == null) continue;
        if (!_upcomingKeys.contains(row.matchKey)) continue;
        counts[who] = (counts[who] ?? 0) + 1;
      }
      if (mounted) setState(() => _counts = counts);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not load the assignments. Check the connection and try again.');
      }
    }
  }

  bool get _everyone => _chosen.length == widget.members.length;

  int get _total => _counts == null
      ? 0
      : _chosen.fold(0, (sum, id) => sum + (_counts![id] ?? 0));

  Future<void> _clear() async {
    final total = _total;
    if (total == 0 || _clearing) return;
    final t = LocaleService.instance.text;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: material.Text(t('Clear $total assignments?')),
        content: const Text(
          'Only matches that have not started yet. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Elysium.danger),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _clearing = true;
      _error = null;
    });
    try {
      final removed = await MatchAssignmentService.instance.clearMany(
        widget.event.key,
        _upcoming,
        memberIds: _everyone ? null : _chosen,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: material.Text(t('$removed assignments cleared.')),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _clearing = false;
          _error = 'Could not clear. Check the connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final counts = _counts;
    return Scaffold(
      appBar: AppBar(title: const Text('Clear future assignments')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Removes your team\'s assignments in the ${_upcoming.length} matches that have not started yet. Played matches and their forms stay.',
          ),
          const SizedBox(height: 16),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _everyone
                ? true
                : _chosen.isEmpty
                    ? false
                    : null,
            tristate: true,
            onChanged: (_) => setState(() {
              if (_everyone) {
                _chosen.clear();
              } else {
                _chosen.addAll(widget.members.map((m) => m.id));
              }
            }),
            title: const Text(
              'Everyone',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const Divider(height: 1),
          for (final m in widget.members)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _chosen.contains(m.id),
              onChanged: (v) => setState(() {
                if (v == true) {
                  _chosen.add(m.id);
                } else {
                  _chosen.remove(m.id);
                }
              }),
              title: material.Text(m.name),
              subtitle: Text(m.role),
              secondary: counts == null
                  ? null
                  : material.Text(
                      '${counts[m.id] ?? 0}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
            ),
          const SizedBox(height: 6),
          Text(
            'The number next to each person: their assignments in matches that have not started yet.',
            style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child:
                  Text(_error!, style: const TextStyle(color: Elysium.danger)),
            ),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Elysium.danger),
            onPressed:
                counts == null || _total == 0 || _clearing ? null : _clear,
            child: Text(
              counts == null
                  ? 'Loading...'
                  : _clearing
                      ? 'Clearing...'
                      : 'Clear $_total assignments',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
