import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:flutter/services.dart';

import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'team_picker.dart';

/// Match scouting without an assignment: choose a match from the schedule,
/// then one of its six robots. Matches and robots this account already
/// scouted are marked, and the list opens at the first match not scouted yet.
class ScoutMatchPicker extends StatefulWidget {
  final CompetitionInfo competition;

  /// Back to the competition list (null: no back button).
  final VoidCallback? onBack;

  /// A match and robot were chosen.
  final void Function(TbaMatch match, TeamInfo team) onPick;

  /// The match is not in the schedule: choose the robot and type the number.
  final VoidCallback onManual;

  /// Shown above the list (for example a link back to the to-do list).
  final Widget? header;

  const ScoutMatchPicker({
    super.key,
    required this.competition,
    required this.onPick,
    required this.onManual,
    this.onBack,
    this.header,
  });

  @override
  State<ScoutMatchPicker> createState() => _ScoutMatchPickerState();
}

class _ScoutMatchPickerState extends State<ScoutMatchPicker> {
  List<TbaMatch> _matches = [];
  bool _loading = true;
  TbaMatch? _match;
  final _search = TextEditingController();
  String _query = '';
  bool _hideDone = false;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant ScoutMatchPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) {
      _match = null;
      _load();
    }
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.competition.id;
    if (mounted) setState(() => _loading = true);
    List<TbaMatch> matches;
    try {
      matches = await ScheduleService.instance.matchesFor(id);
    } catch (_) {
      matches = await ScheduleService.instance.cachedMatchesFor(id);
    }
    if (!mounted || id != widget.competition.id) return;
    setState(() {
      _matches = matches;
      _loading = false;
    });
  }

  TeamInfo _team(int number) {
    for (final team in widget.competition.teams) {
      if (team.number == number) return team;
    }
    return TeamInfo.unlisted(number);
  }

  /// The robots of [match] this account already scouted.
  Set<int> _doneIn(TbaMatch match) {
    final me = AuthService.instance.currentUser?.id;
    return {
      for (final e in DataRepository.instance.scouting)
        if (e.scouterId == me &&
            e.competition == widget.competition.id &&
            e.matchNum == match.matchNumber &&
            e.matchLevel == match.matchLevel &&
            e.matchSet == match.setNumber)
          e.teamNum,
    };
  }

  bool _matchesQuery(TbaMatch match) {
    if (_query.isEmpty) return true;
    if ('${match.matchNumber}' == _query) return true;
    return match.allTeams.any((n) => '$n'.startsWith(_query));
  }

  @override
  Widget build(BuildContext context) {
    final match = _match;
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) =>
          match == null ? _matchList() : _robotPicker(match),
    );
  }

  Widget _backRow(String title, String subtitle, VoidCallback? onBack) => Row(
        children: [
          if (onBack != null)
            IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          Expanded(child: SectionTitle(title, subtitle: subtitle)),
        ],
      );

  Widget _matchList() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final shown = _matches.where((m) {
      if (!_matchesQuery(m)) return false;
      if (_hideDone && _doneIn(m).isNotEmpty) return false;
      return true;
    }).toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _backRow(
            widget.competition.name,
            'Choose the match you are watching',
            widget.onBack,
          ),
          if (widget.header != null) ...[
            const SizedBox(height: 8),
            widget.header!,
          ],
          const SizedBox(height: 10),
          if (_matches.isEmpty) ...[
            const ElysiumCard(
              padding: EdgeInsets.all(16),
              child: Text(
                'No match schedule is available for this competition yet. '
                'Choose the robot and type the match number instead.',
              ),
            ),
          ] else ...[
            if (_upNext() case final next?) ...[
              _upNextCard(next),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _search,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                labelText: 'Find a match or team number',
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _hideDone,
              onChanged: (v) => setState(() => _hideDone = v),
              title: const Text('Hide matches I already scouted'),
            ),
            if (shown.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No matches match your search.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Elysium.muted),
                ),
              ),
            for (final m in shown) _matchTile(m),
          ],
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: widget.onManual,
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Match not listed? Enter its number'),
            ),
          ),
        ],
      ),
    );
  }

  /// The first match after the last one this account scouted (null before
  /// the first form, or after the last match).
  TbaMatch? _upNext() {
    var last = -1;
    for (var i = 0; i < _matches.length; i++) {
      if (_doneIn(_matches[i]).isNotEmpty) last = i;
    }
    if (last < 0 || last + 1 >= _matches.length) return null;
    return _matches[last + 1];
  }

  Widget _upNextCard(TbaMatch match) => ElysiumCard(
        borderColor: Elysium.primary,
        child: ListTile(
          leading: const Icon(
            Icons.skip_next_rounded,
            color: Elysium.primary,
            size: 32,
          ),
          title: Text(
            'Up next: ${match.title}',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
          subtitle: const Text('The match after the last one you scouted'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => setState(() => _match = match),
        ),
      );

  Widget _matchTile(TbaMatch match) {
    final done = _doneIn(match);
    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(
          match.title,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: material.Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: match.redTeams.join('  '),
                style: const TextStyle(
                  color: Color(0xFFD32F2F),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const TextSpan(text: '   vs   '),
              TextSpan(
                text: match.blueTeams.join('  '),
                style: const TextStyle(
                  color: Color(0xFF1E5BD8),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        trailing: done.isEmpty
            ? const Icon(Icons.chevron_right_rounded)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Elysium.success,
                    size: 18,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    done.length == 1 ? 'Scouted' : '${done.length} scouted',
                    style: const TextStyle(
                      color: Elysium.success,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
        onTap: () => setState(() => _match = match),
      ),
    );
  }

  Widget _robotPicker(TbaMatch match) {
    final done = _doneIn(match);
    Widget robot(int number, Color color) {
      final team = _team(number);
      final scouted = done.contains(number);
      final notes = [
        if (scouted) 'You already scouted this robot',
        if (match.surrogateTeams.contains(number)) 'Surrogate',
      ];
      return ElysiumCard(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          shape: RoundedRectangleBorder(
            side: BorderSide(color: color),
            borderRadius: BorderRadius.circular(12),
          ),
          leading: TeamLogo(team: team, size: 36),
          title: Text(
            '${team.number}  ${team.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          subtitle: notes.isEmpty ? null : Text(notes.join(' • ')),
          trailing: scouted
              ? const Icon(Icons.check_circle_rounded, color: Elysium.success)
              : const Icon(Icons.chevron_right_rounded),
          onTap: () => widget.onPick(match, team),
        ),
      );
    }

    Widget alliance(String label, List<int> numbers, Color color) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            for (final number in numbers) robot(number, color),
          ],
        );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _match = null);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _backRow(
            match.title,
            'Choose the robot you are scouting',
            () => setState(() => _match = null),
          ),
          const SizedBox(height: 10),
          alliance('Red alliance', match.redTeams, const Color(0xFFD32F2F)),
          const SizedBox(height: 8),
          alliance('Blue alliance', match.blueTeams, const Color(0xFF1E5BD8)),
        ],
      ),
    );
  }
}
