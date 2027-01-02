import 'dart:async';

import 'package:flutter/material.dart' hide Text;

import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/event_now.dart';
import '../services/event_work.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'localized_text.dart';
import 'event_bar.dart';
import 'role_home.dart' show NextMatchToScout;
import 'team_picker.dart';
import 'while_shown.dart';

/// Short match name used on the cards ("Quals 2", "Practice 3", "QF 2-1").
String matchTitle(String level, int set, int number) => switch (level) {
      'qm' => 'Quals $number',
      'pm' => 'Practice $number',
      _ => '${level.toUpperCase()} $set-$number',
    };

/// One assigned match: red alliance, "VS", blue alliance, with the robot the
/// scouter has to watch outlined.
class AssignedMatchCard extends StatelessWidget {
  final MatchAssignment assignment;

  /// The TBA match (for the six robots); null when the schedule is not
  /// available, then only the assigned robot is shown.
  final TbaMatch? match;
  final CompetitionInfo competition;
  final VoidCallback? onTap;

  const AssignedMatchCard({
    super.key,
    required this.assignment,
    required this.match,
    required this.competition,
    this.onTap,
  });

  TeamInfo _team(int number) {
    for (final team in competition.teams) {
      if (team.number == number) return team;
    }
    return TeamInfo.unlisted(number);
  }

  /// Whether a robot on the card has a name to show under its number.
  bool get _named => [
        ...?match?.redTeams,
        ...?match?.blueTeams,
        assignment.teamNumber,
      ].any((team) => _team(team).ownName.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final red = _Palette.red(dark);
    final blue = _Palette.blue(dark);
    final redTeams = match?.redTeams ?? const <int>[];
    final blueTeams = match?.blueTeams ?? const <int>[];
    final hasAlliances = redTeams.isNotEmpty || blueTeams.isNotEmpty;
    // The name tab has the colour of the alliance the scouted robot plays in
    // (grey when the schedule is not available).
    final tabColors = redTeams.contains(assignment.teamNumber)
        ? const [Color(0xFFF26A72), Color(0xFFD93A44)]
        : blueTeams.contains(assignment.teamNumber)
            ? const [Color(0xFF5E8BFF), Color(0xFF1F46D9)]
            : const [Color(0xFF8793A8), Color(0xFF5B6679)];

    Widget body;
    if (hasAlliances) {
      // Both halves have the same layout, so they are the same height
      // without having to stretch (no IntrinsicHeight: the tiles use a
      // LayoutBuilder, which does not support intrinsic sizes).
      body = Row(
        children: [
          Expanded(child: _alliance(redTeams, red, true)),
          Expanded(child: _alliance(blueTeams, blue, false)),
        ],
      );
    } else {
      // Schedule unavailable: show the assigned robot only.
      body = Padding(
        padding: const EdgeInsets.fromLTRB(60, 4, 60, 14),
        child: assignment.hasTeam
            ? _tile(assignment.teamNumber, blue, true)
            : Center(
                child: Text(
                  'Tap to choose a robot',
                  style: TextStyle(color: blue.text),
                ),
              ),
      );
    }

    final titleColor = tabColors[1];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: dark ? Elysium.darkSurfaceNow : Elysium.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Elysium.radius),
          side: BorderSide(
            color: dark ? Elysium.darkBorderNow : Elysium.border,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 14, 8),
                child: Text(
                  matchTitle(
                    assignment.matchLevel,
                    assignment.setNumber,
                    assignment.matchNumber,
                  ),
                  style: TextStyle(
                    color: dark && hasAlliances
                        ? Color.lerp(titleColor, Colors.white, 0.35)
                        : titleColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              Stack(
                alignment: Alignment.center,
                children: [
                  body,
                  if (hasAlliances)
                    Text(
                      'vs',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Elysium.mutedOf(context),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _alliance(List<int> teams, _Palette palette, bool left) {
    return Container(
      color: palette.fill,
      padding: EdgeInsets.fromLTRB(left ? 8 : 14, 10, left ? 14 : 8, 10),
      child: Row(
        children: [
          for (final number in teams)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: _tile(number, palette, number == assignment.teamNumber),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(int number, _Palette palette, bool assigned) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final logo = (constraints.maxWidth - 16).clamp(24.0, 56.0);
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: palette.tile,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: assigned ? palette.selected : palette.border,
              width: assigned ? 2.5 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TeamLogo(team: _team(number), size: logo),
              const SizedBox(height: 6),
              // As high for a long number, which is written smaller.
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(18) * 1.3,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                    ),
                  ),
                ),
              ),
              // Always the room of two lines, so all tiles are as high.
              if (_named)
                SizedBox(
                  height:
                      MediaQuery.textScalerOf(context).scale(11) * 1.2 * 2 + 1,
                  child: TeamNameText(
                    _team(number).ownName,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    color: palette.text,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Palette {
  final Color fill;
  final Color tile;
  final Color border;
  final Color selected;
  final Color text;

  const _Palette({
    required this.fill,
    required this.tile,
    required this.border,
    required this.selected,
    required this.text,
  });

  factory _Palette.red(bool dark) => dark
      ? const _Palette(
          fill: Color(0xFF3A1E27),
          tile: Color(0xFF4A2630),
          border: Color(0xFF8E3B48),
          selected: Color(0xFFFF6B78),
          text: Color(0xFFFF9AA3),
        )
      : const _Palette(
          fill: Color(0xFFFFE9EC),
          tile: Color(0xFFFFE1E5),
          border: Color(0xFFFF9AA5),
          selected: Color(0xFFD32F3C),
          text: Color(0xFFB3262E),
        );

  factory _Palette.blue(bool dark) => dark
      ? const _Palette(
          fill: Color(0xFF1A2A4D),
          tile: Color(0xFF223763),
          border: Color(0xFF3F5FA8),
          selected: Color(0xFF6C8CFF),
          text: Color(0xFFA9C0FF),
        )
      : const _Palette(
          fill: Color(0xFFEAF0FF),
          tile: Color(0xFFE2EAFF),
          border: Color(0xFFA6BCFF),
          selected: Color(0xFF1737E8),
          text: Color(0xFF1E3FA8),
        );
}

/// The Scouter's "To-do list": the matches assigned to them in one
/// competition: the next one on top (V3.2), as on the home screen, and then
/// the others in order. Matches they already submitted move to a collapsed
/// "Already submitted" section.
class AssignedMatchesPage extends StatefulWidget {
  final CompetitionInfo competition;
  final List<MatchAssignment> assignments;

  /// Called with the match and the robot to scout.
  final void Function(MatchAssignment assignment, TbaMatch? match) onPick;

  /// Back to the competition list (no back arrow when null).
  final VoidCallback? onBack;

  /// "Scout another match": pick a match and robot that are not on the list.
  final VoidCallback? onSelfPick;

  /// Shown under the empty list (for example: your matches are in another
  /// event).
  final Widget? emptyExtra;

  /// Shown above the list (the Assigned / By match / By team switch).
  final Widget? header;

  /// Super Scouting assignments (V1.4.7): "done" means a Super Scouting
  /// report was sent, and the matches are grouped into shifts.
  final bool superScouting;

  const AssignedMatchesPage({
    super.key,
    required this.competition,
    required this.assignments,
    required this.onPick,
    this.onBack,
    this.onSelfPick,
    this.emptyExtra,
    this.header,
    this.superScouting = false,
  });

  @override
  State<AssignedMatchesPage> createState() => _AssignedMatchesPageState();

  /// Shift number (1, 2, ...) of each position in [orders], the schedule
  /// positions of a person's matches in order: matches right after each
  /// other are one shift, a gap of one match or more starts the next.
  static List<int> shiftNumbers(List<int> orders) {
    final shifts = <int>[];
    for (var i = 0; i < orders.length; i++) {
      if (i == 0) {
        shifts.add(1);
      } else {
        final next = orders[i] - orders[i - 1] > 1;
        shifts.add(shifts.last + (next ? 1 : 0));
      }
    }
    return shifts;
  }
}

class _AssignedMatchesPageState extends State<AssignedMatchesPage>
    with WhileShown {
  List<TbaMatch> _matches = [];
  bool _loading = true;
  Timer? _clock;

  /// The countdown to the next match, and what was played meanwhile.
  @override
  void onShown() {
    EventMatches.instance.watch();
    unawaited(EventMatches.instance.open(widget.competition.id));
    _clock = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void onHidden() {
    EventMatches.instance.unwatch();
    _clock?.cancel();
  }

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_load);
    ScheduleService.instance.changed.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant AssignedMatchesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) {
      setState(() {
        _matches = [];
        _loading = true;
      });
      unawaited(EventMatches.instance.open(widget.competition.id));
      _load();
    }
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_load);
    ScheduleService.instance.changed.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.competition.id;
    // First what is saved on this device (V3.1.2).
    if (_loading) {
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
    // Another event was chosen while this one loaded.
    if (!mounted || id != widget.competition.id) return;
    setState(() {
      _matches = matches;
      _loading = false;
    });
  }

  TbaMatch? _matchOf(MatchAssignment assignment) {
    for (final match in _matches) {
      if (assignment.matches(
        competitionId: widget.competition.id,
        matchLevel: match.matchLevel,
        setNumber: match.setNumber,
        matchNumber: match.matchNumber,
      )) {
        return match;
      }
    }
    return null;
  }

  Future<void> _pick(MatchAssignment assignment, TbaMatch? match) async {
    if (assignment.hasTeam) {
      widget.onPick(assignment, match);
      return;
    }
    // Older assignment without a robot: choose one of the match's robots.
    final teams = [...?match?.redTeams, ...?match?.blueTeams];
    if (teams.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            LocaleService.instance.text(
              'The match schedule is not available yet.',
            ),
          ),
        ),
      );
      return;
    }
    final chosen = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Which robot do you scout?',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
            ),
            for (final team in teams)
              ListTile(
                title: Text('$team'),
                onTap: () => Navigator.of(context).pop(team),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    widget.onPick(
      MatchAssignment(
        competitionId: assignment.competitionId,
        matchLevel: assignment.matchLevel,
        setNumber: assignment.setNumber,
        matchNumber: assignment.matchNumber,
        teamNumber: chosen,
      ),
      match,
    );
  }

  /// Whether this account already submitted a match form for [assignment]
  /// (for its robot, or any robot of the match when none was assigned).
  bool _submitted(MatchAssignment assignment) {
    final me = AuthService.instance.currentUser?.id;
    if (widget.superScouting) {
      return DataRepository.instance.superScouting.any(
        (e) =>
            e.scouterId == me &&
            e.competition == widget.competition.id &&
            e.isForMatch(
              matchLevel: assignment.matchLevel,
              matchSet: assignment.setNumber,
              matchNumber: assignment.matchNumber,
            ) &&
            (!assignment.hasTeam || e.teamNum == assignment.teamNumber),
      );
    }
    return DataRepository.instance.scouting.any(
      (e) =>
          e.scouterId == me &&
          e.competition == widget.competition.id &&
          e.matchLevel == assignment.matchLevel &&
          e.matchSet == assignment.setNumber &&
          e.matchNum == assignment.matchNumber &&
          (!assignment.hasTeam || e.teamNum == assignment.teamNumber),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable:
            Listenable.merge([DataRepository.instance, EventMatches.instance]),
        builder: (context, _) => _list(),
      );

  Widget _list() {
    final sorted = [...widget.assignments]..sort(EventWork.byMatch);
    final todo = sorted.where((a) => !_submitted(a)).toList();
    final played = [
      for (final a in todo)
        if (EventMatches.instance
            .isOver(a.matchLevel, a.setNumber, a.matchNumber))
          a,
    ];
    final coming = [
      for (final a in todo)
        if (!played.contains(a)) a,
    ];
    final next = coming.firstOrNull;
    final done = sorted.where(_submitted).toList();
    Widget card(MatchAssignment assignment) => AssignedMatchCard(
          assignment: assignment,
          match: _matchOf(assignment),
          competition: widget.competition,
          onTap: () => _pick(assignment, _matchOf(assignment)),
        );

    Widget title(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            text,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.header != null) ...[
            widget.header!,
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              if (widget.onBack != null)
                IconButton(
                  tooltip: LocaleService.instance.text('Back'),
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              Expanded(
                child: SectionTitle(
                  'To-do list',
                  subtitle: widget.competition.name,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (next != null) ...[
            title('Your next match'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: NextMatchToScout(
                  event: widget.competition,
                  assignment: next,
                  onStart: () => _pick(next, _matchOf(next)),
                ),
              ),
            ),
            const SizedBox(height: 22),
          ],
          if (_loading) const LinearProgressIndicator(),
          if (!_loading && sorted.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    todo.isEmpty
                        ? LocaleService.instance.text('All done!')
                        : '${done.length} / ${sorted.length} '
                            '${LocaleService.instance.text('done')}'
                            '${todo.length == 1 && next != null ? '' : ' · ${LocaleService.instance.text('Tap a match to scout the outlined robot.')}'}',
                    style: TextStyle(
                      color: todo.isEmpty
                          ? Elysium.success
                          : Elysium.mutedOf(context),
                      fontWeight:
                          todo.isEmpty ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: done.length / sorted.length,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: todo.isEmpty ? Elysium.success : null,
            ),
            const SizedBox(height: 14),
          ],
          if (!_loading && sorted.isEmpty) ...[
            EmptyState(
              icon: Icons.checklist_rounded,
              title: 'No matches assigned to you here',
              message: 'A Leader assigns matches in Leader tools. Meanwhile '
                  'you can scout any match yourself.',
              action: widget.onSelfPick == null
                  ? null
                  : FilledButton.icon(
                      onPressed: widget.onSelfPick,
                      icon: const Icon(Icons.touch_app_rounded),
                      label: const Text('Choose a match myself'),
                    ),
            ),
            if (widget.emptyExtra != null) widget.emptyExtra!,
          ],
          if (!_loading && sorted.isNotEmpty && todo.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'All your assigned matches are submitted.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Elysium.success,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          for (final a in coming.skip(1)) card(a),
          if (played.isNotEmpty) ...[
            title('Not sent yet'),
            for (final a in played) card(a),
          ],
          if (done.isNotEmpty)
            Theme(
              data:
                  Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: const Icon(
                  Icons.check_circle_rounded,
                  color: Elysium.success,
                ),
                title: Text(
                  'Already submitted (${done.length})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                children: [for (final assignment in done) card(assignment)],
              ),
            ),
          if (widget.onSelfPick != null && sorted.isNotEmpty) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton.icon(
                onPressed: widget.onSelfPick,
                icon: const Icon(Icons.touch_app_rounded),
                label: const Text('Scout a match that is not on my list'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
