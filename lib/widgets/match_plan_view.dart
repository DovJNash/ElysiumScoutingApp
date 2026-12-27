import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_file.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/event_now.dart';
import '../services/locale_service.dart';
import '../services/match_plan_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'auto_direction_text_field.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'match_list.dart';
import 'pick_list_view.dart';
import 'question_form.dart';
import 'question_view.dart';
import 'team_numbers_view.dart';
import 'team_picker.dart';
import 'while_shown.dart';

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

/// Our matches, the next one first, each with its plan (V2.3).
class MatchPlanList extends StatefulWidget {
  final CompetitionInfo competition;
  const MatchPlanList({super.key, required this.competition});

  @override
  State<MatchPlanList> createState() => _MatchPlanListState();
}

class _MatchPlanListState extends State<MatchPlanList> with WhileShown {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void onShown() => EventMatches.instance.watch();
  @override
  void onShownAgain() => _open();
  @override
  void onHidden() => EventMatches.instance.unwatch();

  @override
  void didUpdateWidget(covariant MatchPlanList old) {
    super.didUpdateWidget(old);
    if (old.competition.id != widget.competition.id) _open();
  }

  Future<void> _open({bool refresh = false}) async {
    unawaited(EventNumbers.instance.open(widget.competition));
    unawaited(MatchPlanService.instance
        .open(widget.competition.id, refresh: refresh));
    await EventMatches.instance.open(widget.competition.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          EventMatches.instance,
          MatchPlanService.instance,
          DataRepository.instance,
        ]),
        builder: (context, _) {
          final team = AuthService.instance.currentUser?.teamNumber ?? 0;
          final all = [
            for (final match in EventMatches.instance.matches)
              if (match.allTeams.contains(team)) match,
          ];
          final next = EventMatches.instance.upcomingOf(team);
          final keys = {for (final match in next) match.key};
          final played = [
            for (final match in all.reversed)
              if (!keys.contains(match.key)) match,
          ];
          if (all.isEmpty) {
            return EventMatches.instance.loaded
                ? RefreshIndicator(
                    onRefresh: () => _open(refresh: true),
                    child: ListView(children: const [
                      SizedBox(height: 40),
                      EmptyState(
                        icon: Icons.event_note_outlined,
                        title: 'Our matches are not in the schedule yet',
                        message: 'They appear here when the schedule of the '
                            'event is published.',
                      ),
                    ]),
                  )
                : const Center(child: CircularProgressIndicator());
          }
          return RefreshIndicator(
            onRefresh: () => _open(refresh: true),
            child: LayoutBuilder(
              builder: (context, box) => ListView(
                padding: formPadding(box.maxWidth),
                children: [
                  for (final (i, match) in next.indexed)
                    PlanMatchRow(
                      competition: widget.competition,
                      match: match,
                      first: i == 0,
                    ),
                  if (played.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 22, bottom: 4),
                      child: Text(
                        'Already played',
                        style: TextStyle(
                          color: Elysium.mutedOf(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    for (final match in played)
                      PlanMatchRow(
                          competition: widget.competition, match: match),
                  ],
                ],
              ),
            ),
          );
        },
      );
}

/// One of our matches; opens its plan.
class PlanMatchRow extends StatelessWidget {
  final CompetitionInfo competition;
  final TbaMatch match;

  /// Our next match: larger.
  final bool first;

  const PlanMatchRow({
    super.key,
    required this.competition,
    required this.match,
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final team = AuthService.instance.currentUser?.teamNumber;
    final plan = MatchPlanService.instance.of(match.key);
    final written = plan != null && !plan.isEmpty;
    final twoPlans = MatchPlanService.instance.theirs(match.key) != null;
    final start = EventMatches.instance
        .startOf(match.matchLevel, match.setNumber, match.matchNumber);
    return InkWell(
      onTap: () => openMatchPlan(context, competition, match),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: first ? 14 : 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      match.title,
                      style: TextStyle(
                        fontSize: first ? 18 : 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (match.redScore != null)
                    m.Text(
                      '\u2066${match.redScore}-${match.blueScore}\u2069',
                      style: TextStyle(color: Elysium.mutedOf(context)),
                    )
                  else if (start != null)
                    m.Text(
                      startsIn(start),
                      style: TextStyle(
                        color: first ? null : Elysium.mutedOf(context),
                        fontWeight: first ? FontWeight.w600 : null,
                      ),
                    ),
                ]),
                const SizedBox(height: 4),
                AllianceText(
                  red: match.redTeams,
                  blue: match.blueTeams,
                  surrogates: match.surrogateTeams,
                  highlight: team,
                ),
                const SizedBox(height: 4),
                m.Text(
                  twoPlans
                      ? _t('Two versions of the plan. Open to choose one.')
                      : written
                          ? plan.updatedName.isEmpty
                              ? _t('Has a plan')
                              : _t('Plan by {name}', {'name': plan.updatedName})
                          : _t('No plan yet'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: twoPlans
                        ? warningOf(context)
                        : Elysium.mutedOf(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Icon(Icons.chevron_right_rounded, color: Elysium.mutedOf(context)),
        ]),
      ),
    );
  }
}

void openMatchPlan(
        BuildContext context, CompetitionInfo competition, TbaMatch match) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MatchPlanPage(competition: competition, match: match),
    ));

/// Our alliance against theirs, and what we want to do about it. Strategy
/// members and Leaders write it; Scouters read it, without the numbers.
class MatchPlanPage extends StatefulWidget {
  final CompetitionInfo competition;
  final TbaMatch match;

  const MatchPlanPage({
    super.key,
    required this.competition,
    required this.match,
  });

  @override
  State<MatchPlanPage> createState() => _MatchPlanPageState();
}

class _MatchPlanPageState extends State<MatchPlanPage> with WhileShown {
  final _plans = MatchPlanService.instance;
  final _text = TextEditingController();
  late MatchPlan _plan = _plans.of(widget.match.key) ?? const MatchPlan();
  Timer? _timer;
  Timer? _news;
  bool _dirty = false;
  bool _asking = false;
  PlanSave? _last;

  bool get _canWrite => MatchPlanService.canWrite;

  @override
  void initState() {
    super.initState();
    _text.text = _plan.text;
    _text.addListener(() {
      if (_text.text == _plan.text) return;
      _change(MatchPlan(
        defend: _plan.defend,
        defender: _plan.defender,
        text: _text.text,
        version: _plan.version,
      ));
    });
    _plans.addListener(_onPlans);
    unawaited(EventNumbers.instance.open(widget.competition));
    unawaited(EventMatches.instance.open(widget.competition.id));
    unawaited(_plans.open(widget.competition.id));
    // The other plan came while this page was closed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_askConflict());
    });
  }

  @override
  void onShown() {
    EventMatches.instance.watch();
    // People keep the plan open while it is still being written.
    _news = Timer.periodic(const Duration(seconds: 15), (_) => _readAgain());
  }

  @override
  void onShownAgain() => _readAgain();

  void _readAgain() {
    if (_dirty || _asking) return;
    unawaited(_plans.open(widget.competition.id, refresh: true));
  }

  @override
  void onHidden() {
    EventMatches.instance.unwatch();
    _news?.cancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _plans.removeListener(_onPlans);
    if (_dirty) {
      final key = widget.match.key, plan = _plan;
      scheduleMicrotask(() => _plans.save(key, plan));
    }
    _text.dispose();
    super.dispose();
  }

  /// Somebody else saved a plan, and nothing was changed here.
  void _onPlans() {
    if (!mounted) return;
    final now = _plans.of(widget.match.key);
    setState(() {
      if (!_dirty && now != null) {
        final same = now.text.trim() == _text.text.trim();
        _plan = now;
        if (!same) _text.text = now.text;
      }
    });
    if (_plans.theirs(widget.match.key) != null) _askConflict();
  }

  void _change(MatchPlan plan) {
    setState(() {
      _plan = plan;
      _dirty = true;
    });
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 900), _save);
  }

  Future<void> _save({bool overTheirs = false}) async {
    final plan = _plan;
    _dirty = false;
    final outcome =
        await _plans.save(widget.match.key, plan, overTheirs: overTheirs);
    if (!mounted) return;
    setState(() {
      _last = outcome;
      // Goes on from the version that was just saved.
      final now = _plans.of(widget.match.key);
      if (outcome == PlanSave.saved && now != null) {
        _plan = _plan.basedOn(now.version);
      }
    });
  }

  Future<void> _askConflict() async {
    final theirs = _plans.theirs(widget.match.key);
    if (_asking || theirs == null) return;
    _asking = true;
    final keep = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      // One of the two plans goes away: Back must not choose which.
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: m.Text(theirs.updatedName.isEmpty
              ? _t('Someone else changed this plan too')
              : _t('{name} changed this plan too',
                  {'name': theirs.updatedName})),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (theirs.defend != null)
                  m.Text(
                      '${_t('Who to defend')}: \u2066${theirs.defend}\u2069'),
                if (theirs.defender != null)
                  m.Text(
                      '${_t('Who plays defense')}: \u2066${theirs.defender}\u2069'),
                m.Text(theirs.text.trim().isEmpty
                    ? _t('Their plan has no text.')
                    : theirs.text.trim()),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Use theirs'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Keep mine'),
            ),
          ],
        ),
      ),
    );
    _asking = false;
    if (!mounted || keep == null) return;
    if (keep) {
      await _save(overTheirs: true);
    } else {
      _dirty = false;
      await _plans.takeTheirs(widget.match.key);
    }
  }

  // ------------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.match.title)),
        body: ListenableBuilder(
          listenable:
              Listenable.merge([EventNumbers.instance, EventMatches.instance]),
          builder: (context, _) => LayoutBuilder(
            builder: (context, box) => _page(context, box.maxWidth),
          ),
        ),
      );

  Widget _page(BuildContext context, double width) {
    final match = widget.match;
    final our = AuthService.instance.currentUser?.teamNumber ?? 0;
    final weAreRed = match.redTeams.contains(our);
    final ours = weAreRed ? match.redTeams : match.blueTeams;
    final theirs = weAreRed ? match.blueTeams : match.redTeams;
    final wide = width >= 820;
    final start = EventMatches.instance
        .startOf(match.matchLevel, match.setNumber, match.matchNumber);
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final us = _Alliance(
      competition: widget.competition,
      title: 'Our alliance',
      red: weAreRed,
      teams: ours,
      withNumbers: _canWrite,
    );
    final them = _Alliance(
      competition: widget.competition,
      title: 'Their alliance',
      red: !weAreRed,
      teams: theirs,
      withNumbers: _canWrite,
    );
    final side = max(16.0, (width - 1040) / 2);
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 14, side, 28),
      children: [
        if (match.redScore == null && start != null) ...[
          m.Text(startsIn(start), style: muted),
          const SizedBox(height: 10),
        ],
        // A Scouter came for the plan: it is first.
        if (!_canWrite) ...[
          ..._read(context),
          const SizedBox(height: 26),
        ],
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: us),
            const SizedBox(width: 28),
            Expanded(child: them),
          ])
        else ...[
          us,
          const SizedBox(height: 22),
          them,
        ],
        if (_canWrite) ...[
          if (numbersFrom() case final from?) ...[
            const SizedBox(height: 12),
            Text(from, style: muted.copyWith(fontSize: 13.5)),
          ],
          const SizedBox(height: 26),
          ..._write(context, ours, theirs),
        ],
      ],
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      );

  /// A choice between robots; the chosen one can be tapped off again.
  Widget _robots(List<int> robots, int? chosen, ValueChanged<int?> onChosen) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final robot in robots)
          SizedBox(
            width: 96,
            child: AnswerBlock(
              label: '$robot',
              on: chosen == robot,
              height: 46,
              onTap: () => onChosen(chosen == robot ? null : robot),
            ),
          ),
      ]);

  /// The robot of the other alliance that scores the most.
  String? _hint(List<int> theirs) {
    TeamStandingSummary? top;
    for (final robot in theirs) {
      final n = EventNumbers.instance.of(robot);
      if (n == null || n.pointsRange == null) continue;
      if (top == null || n.compositeRating > top.compositeRating) top = n;
    }
    return top == null || top.compositeRating <= 0
        ? null
        : _t('{team} scores the most of them.',
            {'team': '\u2066${top.teamNum}\u2069'});
  }

  List<Widget> _write(BuildContext context, List<int> ours, List<int> theirs) {
    final muted = TextStyle(color: Elysium.mutedOf(context), fontSize: 13.5);
    return [
      _title('Who to defend'),
      if (_hint(theirs) case final hint?) ...[
        m.Text(hint, style: muted),
        const SizedBox(height: 8),
      ],
      _robots(
        theirs,
        _plan.defend,
        (robot) => _change(MatchPlan(
          defend: robot,
          defender: _plan.defender,
          text: _plan.text,
          version: _plan.version,
        )),
      ),
      const SizedBox(height: 22),
      _title('Who plays defense'),
      _robots(
        ours,
        _plan.defender,
        (robot) => _change(MatchPlan(
          defend: _plan.defend,
          defender: robot,
          text: _plan.text,
          version: _plan.version,
        )),
      ),
      const SizedBox(height: 22),
      _title('Plan for the drive team'),
      AutoDirectionTextField(
        controller: _text,
        minLines: 4,
        maxLines: 12,
        decoration: InputDecoration(
          hintText: _t('Autonomous, who scores where, the climb...'),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _dirty || _plans.isSending(widget.match.key)
            ? 'Saving...'
            : _plans.isWaiting(widget.match.key) || _last == PlanSave.waiting
                ? 'No connection. The plan is saved on this device and sent '
                    'later.'
                : _plan.version == 0
                    ? 'Everyone on your team can read the plan.'
                    : 'Saved. Everyone on your team can read it.',
        style: muted,
      ),
    ];
  }

  List<Widget> _read(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    if (_plan.isEmpty) {
      return [Text('Strategy did not write a plan yet.', style: muted)];
    }
    return [
      if (_plan.text.trim().isNotEmpty) ...[
        _title('Plan for the drive team'),
        m.Text(_plan.text.trim(), style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 16),
      ],
      if (_plan.defend != null) ...[
        _title('Who to defend'),
        m.Text('${_plan.defend}', style: const TextStyle(fontSize: 18)),
        const SizedBox(height: 16),
      ],
      if (_plan.defender != null) ...[
        _title('Who plays defense'),
        m.Text('${_plan.defender}', style: const TextStyle(fontSize: 18)),
        const SizedBox(height: 16),
      ],
      if (_plan.updatedName.isNotEmpty)
        m.Text(_t('Plan by {name}', {'name': _plan.updatedName}), style: muted),
    ];
  }
}

/// The robots of one alliance, with their numbers for those who plan.
class _Alliance extends StatelessWidget {
  final CompetitionInfo competition;
  final String title;
  final bool red;
  final List<int> teams;
  final bool withNumbers;

  const _Alliance({
    required this.competition,
    required this.title,
    required this.red,
    required this.teams,
    required this.withNumbers,
  });

  @override
  Widget build(BuildContext context) {
    final numbers = [
      for (final t in teams) withNumbers ? EventNumbers.instance.of(t) : null,
    ];
    final known = [
      for (final n in numbers)
        if (n != null && n.pointsRange != null) n.compositeRating,
    ];
    final all = EventTeams(competition);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: allianceColor(context, red),
              ),
            ),
          ),
          if (known.isNotEmpty)
            m.Text(
              _t('about {n} points',
                  {'n': known.fold<double>(0, (a, b) => a + b).round()}),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
        ]),
        const SizedBox(height: 4),
        for (final (i, team) in teams.indexed)
          _Robot(
            team: all.of(team),
            numbers: numbers[i],
            metrics: metricsOf(competition.id),
            withNumbers: withNumbers,
          ),
      ],
    );
  }
}

/// One robot of the match: points, how steady it is, the climb, and what it
/// is good at.
class _Robot extends StatelessWidget {
  final TeamInfo team;
  final TeamStandingSummary? numbers;
  final List<TeamMetric> metrics;
  final bool withNumbers;

  const _Robot({
    required this.team,
    required this.numbers,
    required this.metrics,
    required this.withNumbers,
  });

  @override
  Widget build(BuildContext context) {
    final n = numbers;
    final muted = TextStyle(color: Elysium.mutedOf(context), fontSize: 13.5);
    final strong = n == null ? const <String>[] : strengthsOf(n, metrics);
    return InkWell(
      onTap: n == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => TeamNumbersPage(n))),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TeamLogo(team: team, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                m.Text(
                  '\u2066${team.number}\u2069 — ${team.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (n != null) ...[
                  if (pointsLine(n) case final line?)
                    m.Text(line, style: muted),
                  if (climbLine(n) case final line?) m.Text(line, style: muted),
                  if (strong.isNotEmpty)
                    m.Text('${_t('Strong in')}: ${strong.join(', ')}',
                        style: muted),
                ] else if (withNumbers)
                  Text('Not scouted yet', style: muted),
              ],
            ),
          ),
          if (n != null && n.pointsRange != null) ...[
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                m.Text(shortNumber(n.compositeRating),
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w700)),
                Text('Points', style: muted.copyWith(fontSize: 12)),
              ],
            ),
          ],
        ]),
      ),
    );
  }
}

/// "12 to 48 points a match · Steady" (null when nothing is known).
String? pointsLine(TeamStandingSummary t) {
  final range = t.pointsRange;
  if (range == null) return null;
  if (t.matchesScouted == 1) return _t('Only 1 match scouted');
  return [
    _t('{low} to {high} points a match',
        {'low': range.$1.round(), 'high': range.$2.round()}),
    _t(t.consistency.label),
  ].join(' · ');
}

/// "Climb: L3 · 4 of 5 matches" (null when the form does not ask about it).
String? climbLine(TeamStandingSummary t) {
  final question = t.form.about(QuestionTopic.climb);
  if (question == null) return null;
  final seen = [
    for (final match in t.matches)
      if (match.done.containsKey(question.key)) match.did(question.key),
  ];
  if (seen.isEmpty) return null;
  final times = seen.where((did) => did).length;
  if (times == 0) return _t('Did not climb');
  final level = t.common[question.key] ?? '';
  return [
    if (level.isEmpty)
      _t('Climb')
    else
      '${_t('Climb')}: \u2066${question.option(level)?.shown ?? level}\u2069',
    _t('{count} of {n} matches', {'count': times, 'n': seen.length}),
  ].join(' · ');
}

/// The numbers in which the team is among the best at the event, at most
/// two: "Auto fuel (#2)".
List<String> strengthsOf(TeamStandingSummary t, List<TeamMetric> metrics) {
  final all = EventNumbers.instance.standings;
  final good = <(int, String)>[];
  for (final metric in metrics) {
    // The points are next to the name already.
    if (metric == TeamMetric.points) continue;
    final value = metric.valueOf(t);
    if (value == null || value <= 0) continue;
    final known = [
      for (final other in all)
        if (metric.valueOf(other) case final v?) v,
    ];
    // Teams with the same number share the place.
    final place = 1 + known.where((v) => v > value).length;
    if (known.length >= 4 && place <= max(3, known.length ~/ 5)) {
      final name =
          metric == TeamMetric.delivered ? 'Delivering fuel' : metric.label;
      good.add((place, '${_t(name)} \u2066(#$place)\u2069'));
    }
  }
  good.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, text) in good.take(2)) text];
}
