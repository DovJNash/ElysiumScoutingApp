import 'dart:async';

import '../services/locale_service.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/event_now.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'app_back.dart';
import 'alliance_text.dart';
import 'match_list.dart';
import 'team_picker.dart';
import 'while_shown.dart';

/// How a scout chooses what to scout.
enum ScoutPickMode { assigned, byMatch, byTeam }

/// The three ways to choose: my assigned matches, a match of the event, or a
/// team and then one of its matches.
class ScoutModeSwitch extends StatelessWidget {
  final ScoutPickMode mode;
  final ValueChanged<ScoutPickMode> onChanged;

  /// Without assignments the "Assigned" option is hidden.
  final bool showAssigned;

  const ScoutModeSwitch({
    super.key,
    required this.mode,
    required this.onChanged,
    this.showAssigned = true,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          // On a very narrow phone the words need the room of the icons.
          final icons = !showAssigned || box.maxWidth >= 320;
          ButtonSegment<ScoutPickMode> segment(
            ScoutPickMode value,
            IconData icon,
            String label,
          ) =>
              ButtonSegment(
                value: value,
                icon: icons ? Icon(icon) : null,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1),
                ),
              );
          return SizedBox(
            width: double.infinity,
            child: SegmentedButton<ScoutPickMode>(
              showSelectedIcon: false,
              segments: [
                if (showAssigned)
                  segment(ScoutPickMode.assigned, Icons.checklist_rounded,
                      'Assigned'),
                segment(ScoutPickMode.byMatch,
                    Icons.format_list_numbered_rounded, 'By match'),
                segment(ScoutPickMode.byTeam, Icons.groups_rounded, 'By team'),
              ],
              selected: {mode},
              onSelectionChanged: (value) => onChanged(value.first),
            ),
          );
        },
      );
}

/// Match scouting without an assignment: choose a match from the schedule,
/// then one of its six robots, or ([byTeam]) a team and then one of its
/// matches. Matches and robots this account already scouted are marked.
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

  /// Choose the team first, then one of its matches.
  final bool byTeam;

  /// Picking for Super Scouting (V1.4.7): robots this account already wrote
  /// a Super Scouting report for are marked.
  final bool superScouting;

  const ScoutMatchPicker({
    super.key,
    required this.competition,
    required this.onPick,
    required this.onManual,
    this.onBack,
    this.header,
    this.byTeam = false,
    this.superScouting = false,
  });

  @override
  State<ScoutMatchPicker> createState() => _ScoutMatchPickerState();
}

class _ScoutMatchPickerState extends State<ScoutMatchPicker> with WhileShown {
  List<TbaMatch> _matches = [];
  final _folds = MatchFolds();
  bool _loading = true;
  TbaMatch? _match;
  final _search = TextEditingController();
  String _query = '';
  bool _hideDone = false;

  /// By team: the team chosen (null: show the team list).
  TeamInfo? _teamChoice;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_load);
    ScheduleService.instance.changed.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant ScoutMatchPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) {
      _matches = [];
      _match = null;
      _teamChoice = null;
      _load();
    }
    if (oldWidget.byTeam != widget.byTeam) {
      _match = null;
      _teamChoice = null;
    }
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_load);
    ScheduleService.instance.changed.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  /// The live times, only while the list is on screen.
  @override
  void onShown() => EventMatches.instance.watch();
  @override
  void onHidden() => EventMatches.instance.unwatch();

  Future<void> _load() async {
    final id = widget.competition.id;
    // It knows which matches were played.
    unawaited(EventMatches.instance.open(id));
    if (mounted) setState(() => _loading = _matches.isEmpty);
    // First what is saved on this device (V3.1.2).
    if (_matches.isEmpty) {
      final saved = await ScheduleService.instance.cachedMatchesFor(id);
      if (!mounted || id != widget.competition.id) return;
      if (saved.isNotEmpty) {
        setState(() {
          _matches = saved;
          _loading = false;
        });
      }
    }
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
    if (widget.superScouting) {
      return {
        for (final e in DataRepository.instance.superScouting)
          if (e.scouterId == me &&
              e.competition == widget.competition.id &&
              e.isForMatch(
                matchLevel: match.matchLevel,
                matchSet: match.setNumber,
                matchNumber: match.matchNumber,
              ))
            e.teamNum,
      };
    }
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
      listenable:
          Listenable.merge([DataRepository.instance, EventMatches.instance]),
      builder: (context, _) {
        if (widget.byTeam) {
          final team = _teamChoice;
          return team == null ? _teamList() : _teamMatches(team);
        }
        return match == null ? _matchList() : _robotPicker(match);
      },
    );
  }

  /// By team, step 1: the teams of the event.
  Widget _teamList() => Column(
        children: [
          if (widget.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: widget.header!,
            ),
          Expanded(
            child: TeamPicker(
              competition: widget.competition,
              onBack: widget.onBack,
              onSelected: (team) => setState(() => _teamChoice = team),
            ),
          ),
        ],
      );

  /// By team, step 2: the matches of [team] (tap one to scout it).
  Widget _teamMatches(TeamInfo team) {
    final theirs =
        _matches.where((m) => m.allTeams.contains(team.number)).toList();
    void back() => setState(() => _teamChoice = null);
    return BackHandler(
      enabled: true,
      onBack: back,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.header != null) ...[
              widget.header!,
              const SizedBox(height: 10),
            ],
            _backRow(
              '${team.number}  ${team.name}',
              'Choose the match you are watching',
              back,
            ),
            const SizedBox(height: 10),
            if (_loading)
              const LinearProgressIndicator()
            else if (theirs.isEmpty)
              const ElysiumCard(
                padding: EdgeInsets.all(16),
                child: Text(
                  'This team has no matches in the schedule yet. '
                  'Type the match number instead.',
                ),
              )
            else
              ElysiumCard(
                child: Column(
                  children: [
                    for (var i = 0; i < theirs.length; i++) ...[
                      if (i > 0) const Divider(),
                      _teamMatchTile(theirs[i], team),
                    ],
                  ],
                ),
              ),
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
      ),
    );
  }

  Widget _teamMatchTile(TbaMatch match, TeamInfo team) {
    final scouted = _doneIn(match).contains(team.number);
    final red = match.redTeams.contains(team.number);
    return ListTile(
      title: Text(
        match.title,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: AllianceText(
        red: match.redTeams,
        blue: match.blueTeams,
        surrogates: match.surrogateTeams,
        highlight: team.number,
      ),
      leading: Icon(
        Icons.circle,
        size: 14,
        color: allianceColor(context, red),
      ),
      trailing: scouted
          ? const Icon(Icons.check_rounded, color: Elysium.success)
          : const Icon(Icons.chevron_right_rounded),
      onTap: () => widget.onPick(match, team),
    );
  }

  Widget _backRow(String title, String subtitle, VoidCallback? onBack) => Row(
        children: [
          if (onBack != null)
            IconButton(
              tooltip: LocaleService.instance.text('Back'),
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
    final next = MatchGroups.of(_matches).next;
    Widget row(TbaMatch match) =>
        _matchTile(match, next: identical(match, next));
    // The list begins with the next match; a search looks in all of them.
    final rows = _query.isNotEmpty
        ? [for (final match in shown) row(match)]
        : foldedMatches(
            MatchGroups.of(shown),
            folds: _folds,
            onFold: () => setState(() {}),
            row: row,
          );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // The event is already in the bar above; only show a title when
          // there is somewhere to go back to.
          if (widget.onBack != null) ...[
            _backRow(
              widget.competition.name,
              'Choose the match you are watching',
              widget.onBack,
            ),
            const SizedBox(height: 10),
          ],
          if (widget.header != null) ...[
            widget.header!,
            const SizedBox(height: 10),
          ],
          if (_matches.isEmpty) ...[
            const ElysiumCard(
              padding: EdgeInsets.all(16),
              child: Text(
                'No match schedule is available for this competition yet. '
                'Choose the robot and type the match number instead.',
              ),
            ),
          ] else ...[
            // The list below begins with the next match.
            if (_upNext() case final up? when !identical(up, next)) ...[
              _upNextCard(up),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _search,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                labelText:
                    LocaleService.instance.text('Find a match or team number'),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: LocaleService.instance.text('Clear'),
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
            if (rows.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No matches match your search.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
              ),
            if (rows.isNotEmpty)
              ElysiumCard(
                child: Column(
                  children: [
                    for (final (i, row) in rows.indexed) ...[
                      if (i > 0) const Divider(),
                      row,
                    ],
                  ],
                ),
              ),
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

  /// The first match after the last one this account scouted that was not
  /// played yet (null before the first form, or when there is none left).
  TbaMatch? _upNext() {
    var last = -1;
    for (var i = 0; i < _matches.length; i++) {
      if (_doneIn(_matches[i]).isNotEmpty) last = i;
    }
    if (last < 0) return null;
    return _matches.skip(last + 1).where((m) => !_isOver(m)).firstOrNull;
  }

  /// Without a result an event can be far behind its schedule, so only a
  /// match of hours ago is surely over.
  static bool _isOver(TbaMatch m) =>
      m.wasPlayed ||
      (m.scheduledAt
              ?.isBefore(DateTime.now().subtract(const Duration(hours: 3))) ??
          false);

  Widget _upNextCard(TbaMatch match) => ElysiumCard(
        borderColor: Elysium.primaryNow,
        child: ListTile(
          title: Text(
            'Up next: ${match.title}',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: Elysium.blueTextOf(context),
            ),
          ),
          trailing: Icon(Icons.arrow_forward_rounded,
              color: Elysium.blueTextOf(context)),
          onTap: () => setState(() => _match = match),
        ),
      );

  Widget _matchTile(TbaMatch match, {required bool next}) {
    final done = _doneIn(match);
    return MatchRow(
      match: match,
      next: next,
      start: EventMatches.instance
          .startOf(match.matchLevel, match.setNumber, match.matchNumber),
      end: done.isEmpty
          ? null
          : Text(
              done.length == 1 ? 'Scouted' : '${done.length} scouted',
              style: const TextStyle(
                color: Elysium.success,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
      onTap: () => setState(() => _match = match),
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
      return ListTile(
        leading: TeamLogo(team: team, size: 36),
        title: Text(
          '${team.number}  ${team.name}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: notes.isEmpty ? null : Text(notes.inLine(' • ')),
        trailing: scouted
            ? const Icon(Icons.check_rounded, color: Elysium.success)
            : null,
        onTap: () => widget.onPick(match, team),
      );
    }

    Widget alliance(String label, List<int> numbers, Color color) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            ElysiumCard(
              borderColor: color.fade(0.45),
              child: Column(
                children: [
                  for (var i = 0; i < numbers.length; i++) ...[
                    if (i > 0) const Divider(),
                    robot(numbers[i], color),
                  ],
                ],
              ),
            ),
          ],
        );

    return BackHandler(
      enabled: true,
      onBack: () => setState(() => _match = null),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _backRow(
            match.title,
            'Choose the robot you are scouting',
            () => setState(() => _match = null),
          ),
          const SizedBox(height: 10),
          alliance(
              'Red alliance', match.redTeams, allianceColor(context, true)),
          const SizedBox(height: 16),
          alliance(
              'Blue alliance', match.blueTeams, allianceColor(context, false)),
        ],
      ),
    );
  }
}
