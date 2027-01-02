import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart' hide Text;
import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/old_forms.dart';
import '../models/robot_spot.dart';
import '../models/scouting_entry.dart';
import '../models/team_model.dart';
import '../services/english_only.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/event_averages.dart';
import '../services/event_now.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'entry_detail_dialog.dart';
import 'filled_by.dart';
import 'form_viewer.dart';
import 'localized_text.dart';
import 'robot_photo.dart';
import 'robot_spot_picker.dart';
import 'simple_charts.dart';
import 'sort_table.dart';
import 'team_picker.dart';

/// A number the teams can be sorted by.
@immutable
class TeamMetric {
  /// 'points', or the id of a number of the form ("shot.auto", "climb").
  final String id;
  final String label;
  final String meaning;
  final NumberStyle style;
  const TeamMetric._(this.id, this.label, this.meaning, this.style);

  static const points = TeamMetric._(
    'points',
    'Points',
    'Our estimate of the points the robot scores in a match: fuel scored and '
        'climbs. Not an official score.',
    NumberStyle.amount,
  );
  static const autoFuel = TeamMetric._(
    'shot.auto',
    'AUTO fuel',
    'Average fuel scored in AUTO, per match.',
    NumberStyle.amount,
  );
  static const teleopFuel = TeamMetric._(
    'shot.teleop',
    'Teleop fuel',
    'Average fuel scored in Teleop and Endgame, per match.',
    NumberStyle.amount,
  );
  static const delivered = TeamMetric._(
    'delivered',
    'Delivered',
    'Average fuel passed to the alliance\'s zone, per match.',
    NumberStyle.amount,
  );
  static const climb = TeamMetric._(
    'climb',
    'Climb',
    'In how many of its matches the robot climbed in Endgame.',
    NumberStyle.share,
  );
  static const defense = TeamMetric._(
    'defense',
    'Defense',
    'How well it defended, from 1 to 5. Only matches in which it played '
        'defense count.',
    NumberStyle.rating,
  );
  static const handling = TeamMetric._(
    'handling',
    'Handling defense',
    'How well it coped with robots defending against it, from 1 to 5.',
    NumberStyle.rating,
  );
  static const driver = TeamMetric._(
    'driver',
    'Driver',
    'How well it was driven, from 1 to 5, as the scouts saw.',
    NumberStyle.rating,
  );

  /// The numbers of the 2026 game.
  static const values = [
    points,
    autoFuel,
    teleopFuel,
    delivered,
    climb,
    defense,
    handling,
    driver,
  ];

  /// The numbers of [form], the points first. A question that means the same
  /// as in 2026 keeps the name it always had here.
  static List<TeamMetric> of(FormFile form) => [
        if (form.questions.any((q) => q.scores))
          form.season == 2026 && form.program == 'frc'
              ? points
              : TeamMetric._(
                  'points',
                  'Points',
                  'Our estimate of the points the robot scores in a match, from '
                      'the answers in the forms. Not an official score.'
                      // [FormFile.pointParts] says why (V3.1.2).
                      '${form.question('tips') == null ? '' : ' A Hive tip belongs '
                          'to the whole alliance, so a robot gets the part that '
                          'its own balls can do: about one tip for 8 balls.'}',
                  NumberStyle.amount,
                ),
        for (final n in form.numbers)
          values.where((m) => m.id == n.id && _isOld(n.question)).firstOrNull ??
              TeamMetric._(
                n.id,
                n.label,
                switch (n.style) {
                  NumberStyle.amount => 'Average per match, from the forms.',
                  NumberStyle.share =>
                    'In how many of its matches it did this.',
                  NumberStyle.rating => 'From 1 to 5, as the scouts saw.',
                },
                n.style,
              ),
      ];

  /// null = the forms say nothing about it for this team.
  double? valueOf(TeamStandingSummary t) => id == 'points'
      ? (t.matches.any((m) => m.points != null) ? t.compositeRating : null)
      : t.averages[id];

  /// The same in one match (V3.2).
  double? inMatch(TeamMatchNumbers m) =>
      id == 'points' ? m.points : m.values[id];

  /// The question the number comes from.
  FormQuestion? questionOf(FormFile form) => form.question(id.split('.').first);

  String format(num? v) => v == null
      ? '-'
      : switch (style) {
          NumberStyle.share => '${(v * 100).round()}%',
          NumberStyle.rating => '${shortNumber(v)}/5',
          NumberStyle.amount => shortNumber(v),
        };

  /// In one match a robot did it or not: that is no share.
  String formatMatch(double? v) =>
      style == NumberStyle.share && !id.endsWith('.rate') && (v == 0 || v == 1)
          ? _t(v == 1 ? 'Yes' : 'No')
          : format(v);

  @override
  bool operator ==(Object other) => other is TeamMetric && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Whether [q] still asks what it asked in the 2026 form.
bool _isOld(FormQuestion q) =>
    oldMatchForm.question(q.key)?.label.en == q.label.en;

/// 199.0 -> "199", 126.333 -> "126.3".
String shortNumber(num v) {
  final text = v.toStringAsFixed(1);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// The teams from the best to the worst in [metric], with their place. Teams
/// the forms say nothing about come last, without a place (null).
List<(int?, TeamStandingSummary)> rankTeams(
  List<TeamStandingSummary> standings,
  TeamMetric metric,
) {
  final known = standings.where((t) => metric.valueOf(t) != null).toList()
    ..sort((a, b) {
      final byValue = metric.valueOf(b)!.compareTo(metric.valueOf(a)!);
      return byValue != 0 ? byValue : a.teamNum.compareTo(b.teamNum);
    });
  final unknown = standings.where((t) => metric.valueOf(t) == null).toList()
    ..sort((a, b) => a.teamNum.compareTo(b.teamNum));
  return [
    for (final (i, t) in known.indexed) (i + 1, t),
    for (final t in unknown) (null, t),
  ];
}

/// The next match of [team] that was not played yet (null when none is left).
TbaMatch? nextMatchOf(int team, List<TbaMatch> matches, {DateTime? now}) {
  final soon = (now ?? DateTime.now()).subtract(const Duration(minutes: 15));
  return matches
      .where((m) =>
          m.allTeams.contains(team) &&
          m.redScore == null &&
          (m.shownTime == null || m.shownTime!.isAfter(soon)))
      .firstOrNull;
}

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

String _matchCount(int n) =>
    n == 1 ? _t('Only 1 match scouted') : _t('{n} matches scouted', {'n': n});

/// Warning text that reads well in light and dark mode.
Color warningOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFF0A955)
        : Elysium.warning;

/// What the user chose on the teams list. Kept by the Data screen, so it
/// stays when switching between the tabs.
class TeamListChoice {
  TeamMetric metric = TeamMetric.points;

  /// The worst first (only the table on a laptop).
  bool reversed = false;
  TbaMatch? match;
  String search = '';
}

/// Every scouted team, one number at a time, with a bar (V2.2.2). Replaces
/// the two charts, the ranking and the two tables, which showed the same
/// teams five times.
class TeamNumbersView extends StatefulWidget {
  final CompetitionInfo competition;
  final List<TeamStandingSummary> standings;
  final TeamListChoice choice;

  /// "31 teams, from 60 match forms by our scouts."
  final String source;

  const TeamNumbersView({
    super.key,
    required this.competition,
    required this.standings,
    required this.choice,
    required this.source,
  });

  @override
  State<TeamNumbersView> createState() => _TeamNumbersViewState();
}

class _TeamNumbersViewState extends State<TeamNumbersView> {
  List<TbaMatch> _matches = const [];
  late final _search = TextEditingController(text: widget.choice.search);

  /// For the open team page, so its numbers follow a corrected form.
  late final _standings = ValueNotifier(widget.standings);

  @override
  void initState() {
    super.initState();
    unawaited(_loadMatches());
  }

  @override
  void didUpdateWidget(TeamNumbersView old) {
    super.didUpdateWidget(old);
    // After this frame: the team page is another route, and cannot be
    // rebuilt in the middle of this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _standings.value = widget.standings;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _standings.dispose();
    super.dispose();
  }

  /// The saved schedule right away (also offline), then the newest one.
  Future<void> _loadMatches() async {
    final schedule = ScheduleService.instance;
    for (final load in [schedule.cachedMatchesFor, schedule.matchesFor]) {
      try {
        final matches = [
          for (final m in await load(widget.competition.id))
            if (m.allTeams.isNotEmpty) m,
        ];
        if (!mounted) return;
        if (matches.isNotEmpty) setState(() => _matches = matches);
      } catch (_) {
        // No schedule: the list works the same, without the match button.
      }
    }
  }

  Future<void> _chooseMatch() async {
    final ours = AuthService.instance.currentUser?.teamNumber ?? 0;
    final picked = await showModalBottomSheet<(TbaMatch?,)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MatchSheet(
        matches: _matches,
        ourTeam: ours,
        next: nextMatchOf(ours, _matches),
      ),
    );
    if (picked != null && mounted) {
      setState(() => widget.choice.match = picked.$1);
    }
  }

  void _open(int? place, TeamStandingSummary team) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder(
          valueListenable: _standings,
          builder: (_, standings, __) => TeamNumbersPage(
            standings.where((t) => t.teamNum == team.teamNum).firstOrNull ??
                team,
            event: standings,
          ),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final choice = widget.choice;
    final metrics = TeamMetric.of(
      widget.standings.firstOrNull?.form ??
          FormLibrary.instance.dataForm(widget.competition.id),
    );
    // Another game may not have the number that was chosen before.
    if (!metrics.contains(choice.metric)) {
      choice.metric = metrics.firstOrNull ?? TeamMetric.points;
    }
    final metric = metrics.firstWhere(
      (m) => m == choice.metric,
      orElse: () => TeamMetric.points,
    );
    final ranked = rankTeams(widget.standings, metric);
    final peak =
        ranked.fold<double>(0, (m, r) => max(m, metric.valueOf(r.$2) ?? 0));
    final anyClimb =
        widget.standings.any((t) => t.climbRate > 0 || t.autoClimbRate > 0);

    Widget row((int?, TeamStandingSummary) r) => _TeamRow(
          place: r.$1,
          team: r.$2,
          metric: metric,
          peak: peak,
          onTap: () => _open(r.$1, r.$2),
        );

    final List<Widget> rows;
    final match = choice.match;
    if (match != null) {
      final byTeam = {for (final r in ranked) r.$2.teamNum: r};
      final own = _formsOf(match);
      final best = own.values
          .fold<double>(0, (top, n) => max(top, metric.inMatch(n) ?? 0));
      List<Widget> alliance(String title, Color color, List<int> teams) => [
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Text(title,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color)),
            ),
            for (final team in teams)
              if (byTeam[team] case final r? when own.isEmpty)
                row(r)
              else if (own[team] case final numbers?)
                _TeamRow(
                  team: byTeam[team]!.$2,
                  match: numbers,
                  metric: metric,
                  peak: best,
                  onTap: () => _open(null, byTeam[team]!.$2),
                )
              else
                _NotScoutedRow(_info(team), inMatch: own.isNotEmpty),
          ];
      final dark = Theme.of(context).brightness == Brightness.dark;
      rows = [
        ...alliance(
            'Red alliance',
            dark ? AllianceText.redColorDark : AllianceText.redColor,
            match.redTeams),
        ...alliance(
            'Blue alliance',
            dark ? AllianceText.blueColorDark : AllianceText.blueColor,
            match.blueTeams),
      ];
    } else {
      final query = choice.search.trim().toLowerCase();
      final found = ranked.where((r) =>
          query.isEmpty ||
          '${r.$2.teamNum}'.contains(query) ||
          r.$2.teamName.toLowerCase().contains(query));
      rows = [
        for (final r in found) row(r),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('No scouted team matches the search.', style: muted),
          ),
      ];
    }

    return LayoutBuilder(builder: (context, constraints) {
      final table = match == null && constraints.maxWidth >= tableWidth;
      return _list(context, ranked, metrics, metric, rows, anyClimb,
          table: table);
    });
  }

  /// What the forms of [match] say about its robots (V3.2). Empty: nobody
  /// sent a form for it.
  Map<int, TeamMatchNumbers> _formsOf(TbaMatch match) => {
        for (final t in widget.standings)
          if (match.allTeams.contains(t.teamNum))
            for (final n in t.matches)
              if (n.level == match.matchLevel &&
                  n.set == match.setNumber &&
                  n.number == match.matchNumber)
                t.teamNum: n,
      };

  /// What the teams are sorted by. The graph shows the same number.
  List<Widget> _sortPicker(List<TeamMetric> metrics, TeamMetric metric,
          {required bool anyClimb}) =>
      [
        Text('Sort by', style: TextStyle(color: Elysium.mutedOf(context))),
        const SizedBox(width: 10),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: DropdownButton<TeamMetric>(
              isExpanded: true,
              value: metric,
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  widget.choice
                    ..metric = v
                    ..reversed = false;
                });
              },
              items: [
                for (final m in metrics)
                  // No robot climbs in some events: nothing to sort then.
                  if (m != TeamMetric.climb || anyClimb || metric == m)
                    DropdownMenuItem(value: m, child: Text(m.label)),
              ],
            ),
          ),
        ),
      ];

  /// Every team at once, the best first, with the average of the event. On a
  /// laptop the choice of the number stands right above it.
  Widget _graph(List<(int?, TeamStandingSummary)> ranked,
          List<TeamMetric> metrics, TeamMetric metric,
          {required bool anyClimb, required bool table}) =>
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (table) ...[
              Row(children: _sortPicker(metrics, metric, anyClimb: anyClimb)),
              const SizedBox(height: 8),
            ],
            BarsChart(
              title: 'Tap a bar to see its number',
              bars: [
                for (final (_, t) in ranked)
                  ('${t.teamNum}', metric.valueOf(t)),
              ],
              line: eventAverage(widget.standings, metric),
              lineLabel: 'Event average',
              note: (i) => ranked[i].$2.matchesScouted == 1
                  ? 'Only 1 match scouted'
                  : null,
              format: metric.format,
            ),
          ],
        ),
      );

  /// The table of a laptop: every number at once.
  Widget _table(List<(int?, TeamStandingSummary)> ranked,
      List<TeamMetric> metrics, TeamMetric metric) {
    final choice = widget.choice;
    final query = choice.search.trim().toLowerCase();
    var rows = [
      for (final r in ranked)
        if (query.isEmpty ||
            '${r.$2.teamNum}'.contains(query) ||
            r.$2.teamName.toLowerCase().contains(query))
          r,
    ];
    if (choice.reversed) {
      rows = sortRows(rows, (r) => metric.valueOf(r.$2), highFirst: false);
    }
    return SortTable<(int?, TeamStandingSummary)>(
      sortedBy: metrics.indexOf(metric) + _fixed,
      highFirst: !choice.reversed,
      onSort: (i) {
        if (i < _fixed) return;
        setState(() {
          final next = metrics[i - _fixed];
          choice.reversed = next == choice.metric && !choice.reversed;
          choice.metric = next;
        });
      },
      onTap: (r) => _open(r.$1, r.$2),
      rows: rows,
      columns: [
        SortColumn(
          label: 'Team',
          width: 210,
          value: (r) => r.$2.teamNum,
          cell: (r) => Row(children: [
            SizedBox(
              width: 28,
              child: Text(r.$1 == null ? '-' : '${r.$1}',
                  style: TextStyle(color: Elysium.mutedOf(context))),
            ),
            TeamLogo(
              team: TeamInfo(
                  number: r.$2.teamNum,
                  name: r.$2.teamName,
                  logoUrl: r.$2.logoUrl),
              size: 26,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${r.$2.teamNum} — ${r.$2.teamName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
        SortColumn.number(
          label: 'Forms',
          width: 72,
          value: (r) => r.$2.matches.fold<int>(0, (sum, m) => sum + m.forms),
          text: (v) => '$v',
        ),
        SortColumn(
          label: 'Matches',
          width: 78,
          value: (r) => r.$2.matchesScouted,
          cell: (r) => _MatchesCell(r.$2.matchesScouted),
        ),
        for (final m in metrics)
          SortColumn.number(
            label: m.label,
            meaning: m.meaning,
            width: 90,
            value: (r) => m.valueOf(r.$2),
            text: m.format,
          ),
      ],
    );
  }

  /// The team, its forms and its matches come first and always stay there.
  static const _fixed = 3;

  Widget _list(
    BuildContext context,
    List<(int?, TeamStandingSummary)> ranked,
    List<TeamMetric> metrics,
    TeamMetric metric,
    List<Widget> rows,
    bool anyClimb, {
    required bool table,
  }) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final choice = widget.choice;
    final match = choice.match;
    final scouted = match != null && _formsOf(match).isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (match == null) ...[
          Text(widget.source, style: muted),
          const SizedBox(height: 12),
        ] else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => choice.match = null),
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('Back to all matches'),
            ),
          ),
        Row(
          children: [
            if (!table) ..._sortPicker(metrics, metric, anyClimb: anyClimb),
            if (_matches.isNotEmpty || match != null) ...[
              if (!table) const SizedBox(width: 10),
              Flexible(
                child: OutlinedButton(
                  onPressed: _chooseMatch,
                  child: Text(
                      match == null
                          ? 'By match'
                          : table
                              ? match.title
                              : shortMatchTitle(match.matchLevel,
                                  match.setNumber, match.matchNumber),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ],
        ),
        if (match != null && !scouted) ...[
          const SizedBox(height: 12),
          Text(
            match.matchLevel == 'pm'
                // Its forms are not in any number.
                ? 'Practice matches do not count, so these are averages'
                : match.redScore == null
                    ? 'Not played yet, averages so far'
                    : 'No forms for this match',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
        if (!table) ...[
          const SizedBox(height: 8),
          Text(scouted ? 'From the forms of this match.' : metric.meaning,
              style: muted),
        ],
        if (match == null) ...[
          const SizedBox(height: 12),
          TextField(
            inputFormatters: const [EnglishOnly()],
            controller: _search,
            onChanged: (v) => setState(() => choice.search = v),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: _t('Team number or name'),
            ),
          ),
          if (ranked.length > 1 && choice.search.trim().isEmpty)
            _graph(ranked, metrics, metric, anyClimb: anyClimb, table: table),
          const SizedBox(height: 4),
        ],
        if (table) _table(ranked, metrics, metric) else ...rows,
      ],
    );
  }

  TeamInfo _info(int team) =>
      widget.competition.teams.where((t) => t.number == team).firstOrNull ??
      TeamInfo.unlisted(team);
}

/// In how many matches the numbers of a team were seen.
class _MatchesCell extends StatelessWidget {
  final int matches;
  const _MatchesCell(this.matches);

  @override
  Widget build(BuildContext context) {
    final text = Text(
      '$matches',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: matches == 1 ? warningOf(context) : null,
        fontWeight: matches == 1 ? FontWeight.w600 : null,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return matches == 1
        ? Tooltip(message: _t('Only 1 match scouted'), child: text)
        : text;
  }
}

class _TeamRow extends StatelessWidget {
  final int? place;
  final TeamStandingSummary team;

  /// Only the numbers of this match, not the averages.
  final TeamMatchNumbers? match;
  final TeamMetric metric;
  final double peak;
  final VoidCallback onTap;

  const _TeamRow({
    this.place,
    required this.team,
    this.match,
    required this.metric,
    required this.peak,
    required this.onTap,
  });

  double? get _value => switch (match) {
        null => metric.valueOf(team),
        final m => metric.inMatch(m),
      };

  /// Why the number is 0 or missing, so it isn't read as a bad robot.
  String? get _why {
    final value = _value;
    final did = match?.done ?? team.rates;
    if (value == null) {
      final question = metric.questionOf(team.form);
      if (question != null &&
          !question.zero.isEmpty &&
          did[question.key] == 0) {
        return question.zero.shown;
      }
      return metric.style == NumberStyle.rating
          ? 'Not rated in the forms'
          : match == null
              ? 'Nobody saw it yet'
              : 'Nobody saw it';
    }
    if (metric != TeamMetric.points || value > 0) return null;
    return (did[team.form.about(QuestionTopic.defense)?.key] ?? 0) > 0
        ? 'Did not score, played defense'
        : 'Did not score in the forms';
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context), fontSize: 13);
    final value = _value;
    final why = _why;
    final forms = match?.forms ?? 0;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(
          children: [
            if (match == null)
              SizedBox(
                width: 30,
                child: Text(place == null ? '-' : '$place',
                    style: muted.copyWith(
                        fontSize: 14,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            TeamLogo(
              team: TeamInfo(
                  number: team.teamNum,
                  name: team.teamName,
                  logoUrl: team.logoUrl),
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('${team.teamNum} — ${team.teamName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 10),
                      Text(
                          match == null
                              ? metric.format(value)
                              : metric.formatMatch(value),
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()])),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ShareBar(share: peak <= 0 ? 0 : (value ?? 0) / peak),
                  const SizedBox(height: 4),
                  Wrap(spacing: 10, children: [
                    if (match == null)
                      Text(
                        _matchCount(team.matchesScouted),
                        style: team.matchesScouted == 1
                            ? muted.copyWith(
                                color: warningOf(context),
                                fontWeight: FontWeight.w600)
                            : muted,
                      ),
                    if (forms > 1)
                      Text(_t('{n} scouts', {'n': forms}), style: muted),
                    if (why != null) Text(why, style: muted),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A team of the chosen match that nobody scouted yet.
class _NotScoutedRow extends StatelessWidget {
  final TeamInfo team;

  /// Somebody else was scouted in this match, and this robot was not.
  final bool inMatch;
  const _NotScoutedRow(this.team, {this.inMatch = false});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(children: [
          if (!inMatch) const SizedBox(width: 30),
          TeamLogo(team: team, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${team.number} — ${team.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(inMatch ? 'Not scouted in this match' : 'Not scouted yet',
                    style: TextStyle(
                        color: Elysium.mutedOf(context), fontSize: 13)),
              ],
            ),
          ),
        ]),
      );
}

/// A thin bar, [share] of the full width, from the side the text starts.
class ShareBar extends StatelessWidget {
  final double share;
  const ShareBar({super.key, required this.share});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: share.clamp(0.0, 1.0),
          minHeight: 6,
          color: Theme.of(context).colorScheme.primary,
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? Elysium.darkRaisedNow
              : Elysium.surface2,
        ),
      );
}

/// Choose the match whose robots the list shows; our next match is first.
class _MatchSheet extends StatelessWidget {
  final List<TbaMatch> matches;
  final int ourTeam;
  final TbaMatch? next;

  const _MatchSheet({
    required this.matches,
    required this.ourTeam,
    required this.next,
  });

  @override
  Widget build(BuildContext context) {
    Widget tile(TbaMatch m, {String? label}) => ListTile(
          onTap: () => Navigator.of(context).pop((m,)),
          title: Text(label == null ? m.title : '${_t(label)}: ${_t(m.title)}'),
          subtitle: AllianceText(
            red: m.redTeams,
            blue: m.blueTeams,
            surrogates: m.surrogateTeams,
            highlight: ourTeam,
          ),
        );
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            if (next case final m?) ...[
              tile(m, label: 'Your next match'),
              const Divider(height: 1),
            ],
            for (final m in matches)
              if (m.key != next?.key) tile(m),
          ],
        ),
      ),
    );
  }
}

/// One team: its averages in words, then every scouted match.
class TeamNumbersPage extends StatelessWidget {
  final TeamStandingSummary team;

  /// Every team at the event, for the average of the event (null: the numbers
  /// of the Strategy section, when the team comes from there).
  final List<TeamStandingSummary>? event;
  const TeamNumbersPage(this.team, {super.key, this.event});

  List<TeamStandingSummary> get _event {
    if (event case final teams?) return teams;
    final teams = EventNumbers.instance.standings;
    return teams.any((t) => identical(t, team)) ? teams : const [];
  }

  @override
  Widget build(BuildContext context) {
    final t = team;
    final event = _event;
    final entry = t.matches.firstOrNull?.entries.firstOrNull;
    final metrics = {for (final m in TeamMetric.of(t.form)) m.id: m};
    final n = t.matchesScouted;
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final peak = t.matches.fold<double>(0, (m, x) => max(m, x.points ?? 0));

    // "2 of 3 matches", with the rating when there is one.
    String times(FormQuestion q, {double? rating, String answer = ''}) {
      final seen = t.matches.where((m) => m.done.containsKey(q.key)).length;
      final count = t.matches.where((m) => m.did(q.key)).length;
      if (seen == 0) return _t('Nobody saw it yet');
      if (count == 0) return _t('No');
      return [
        _t('{count} of {n} matches', {'count': count, 'n': seen}),
        if (rating != null)
          _t('rating {rating}/5', {'rating': shortNumber(rating)}),
        if (answer.isNotEmpty) q.option(answer)?.shown ?? _t(answer),
      ].inLine(' • ');
    }

    Widget line(String label, String value, [String? id]) => Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(label)),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(value,
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              if (metrics[id] case final metric?)
                ..._besideEvent(context, event, metric),
            ],
          ),
        );

    return Scaffold(
      appBar: TopBar(title: Text('${t.teamNum} — ${t.teamName}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (n == 1)
                    Text(
                      'Only 1 match scouted, so these numbers can change a '
                      'lot.',
                      style: TextStyle(
                          color: warningOf(context),
                          fontWeight: FontWeight.w600),
                    )
                  else
                    Text(_t('Averages of {n} scouted matches.', {'n': n}),
                        style: muted),
                  if (event.length > 1)
                    Text('The mark on a bar is the average of the event.',
                        style: muted),
                ],
              ),
            ),
            if (entry != null)
              RobotPhotoThumb(
                event: entry.competition,
                team: TeamInfo(
                    number: t.teamNum, name: t.teamName, logoUrl: t.logoUrl),
                size: 56,
              ),
          ]),
          const SizedBox(height: 8),
          line(
              'Points per match (our estimate)',
              t.pointsRange == null ? '-' : shortNumber(t.compositeRating),
              'points'),
          for (final q in t.form.questions)
            if (q.kind == QuestionKind.robot)
              ..._starts(context, q)
            else
              for (final (label, value, id) in _answers(q, times))
                line(label, value, id),
          const SizedBox(height: 24),
          const SectionTitle('Every scouted match',
              subtitle:
                  'Estimated points in each match. Tap a match to see its form.'),
          if (t.matches.where((m) => m.points != null).length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: BarsChart(
                title: 'Points in each match',
                bars: [
                  for (final m in t.matches)
                    (shortMatchTitle(m.level, m.set, m.number), m.points),
                ],
                line: t.compositeRating,
                lineLabel: 'Team average',
                values: true,
                format: shortNumber,
              ),
            ),
          const SizedBox(height: 4),
          for (final m in t.matches) _matchRow(context, m, peak),
        ],
      ),
    );
  }

  /// The number of the team next to the average of the event, and its best
  /// and worst match (V3.2).
  List<Widget> _besideEvent(BuildContext context,
      List<TeamStandingSummary> event, TeamMetric metric) {
    final own = metric.valueOf(team);
    final known = [
      for (final t in event)
        if (metric.valueOf(t) case final v?) v,
    ];
    final average = known.length < 2 ? null : eventAverage(event, metric);
    final seen = team.matches.where((m) => metric.inMatch(m) != null).length;
    final range = seen < 2 || metric.style == NumberStyle.share
        ? null
        : matchRange(team, metric);
    final facts = [
      if (average != null) '${_t('Event average')} ${metric.format(average)}',
      if (range case (final low, final high))
        _t('Best match {high}, worst match {low}',
            {'high': metric.format(high), 'low': metric.format(low)}),
      if (seen == 1 && team.matchesScouted > 1) _t('From 1 match'),
    ];
    if (facts.isEmpty) return const [];
    final top = switch (metric.style) {
      NumberStyle.share => 1.0,
      NumberStyle.rating => 5.0,
      NumberStyle.amount => known.fold<double>(own ?? 0, max),
    };
    return [
      if (own != null && average != null && top > 0) ...[
        const SizedBox(height: 4),
        BarWithAverage(share: own / top, average: average / top),
      ],
      const SizedBox(height: 4),
      Text(facts.inLine(' • '),
          style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13)),
    ];
  }

  /// Where the robot started (V3, FTC).
  List<Widget> _starts(BuildContext context, FormQuestion q) {
    final spots = [
      for (final m in team.matches)
        if (RobotSpot.parse(m.picked[q.key] ?? '') case final spot?) spot,
    ];
    if (spots.isEmpty) return const [];
    return [
      const SizedBox(height: 12),
      Text(q.title),
      const SizedBox(height: 8),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: RobotSpotsView(question: q, spots: spots),
      ),
      const SizedBox(height: 6),
      Text(
        'All matches, shown on the red side.',
        style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
      ),
      const SizedBox(height: 4),
    ];
  }

  /// The names the 2026 questions have on this page.
  static const _names = {
    'autoClimb': 'AUTO climb',
    'climb': 'Endgame climb',
    'defense': 'Played defense',
    'handling': 'Faced defense',
    'driver': 'Driver',
    'collect': 'Collects from',
  };

  /// The same question can be asked in Autonomous and in Teleop.
  String _titleOf(FormQuestion q) =>
      team.form.questions.any((o) => o.key != q.key && o.title == q.title)
          ? '${q.title} (${_t(q.period == autoPeriod ? 'AUTO' : 'Teleop')})'
          : q.title;

  /// What the page says about one question: a name, a value, and the id of its
  /// [TeamMetric].
  List<(String, String, String)> _answers(
    FormQuestion q,
    String Function(FormQuestion q, {double? rating, String answer}) times,
  ) {
    final name = _isOld(q) ? _names[q.key] ?? q.title : _titleOf(q);
    switch (q.kind) {
      case QuestionKind.counter:
      case QuestionKind.number:
        return [
          for (final m in TeamMetric.of(team.form))
            if (m != TeamMetric.points && m.id.split('.').first == q.key)
              (m.label, m.format(m.valueOf(team)), m.id),
        ];
      case QuestionKind.yesNo:
        return [(name, times(q), q.key)];
      case QuestionKind.rating:
        final rating = team.averages[q.key];
        return [
          (
            name,
            !q.zero.isEmpty
                ? times(q, rating: rating)
                : rating == null
                    ? _t('Not rated in the forms')
                    : '${shortNumber(rating)}/5',
            q.key,
          ),
        ];
      case QuestionKind.choice when q.options.any((o) => o.none):
        return [(name, times(q, answer: team.common[q.key] ?? ''), q.key)];
      case QuestionKind.choice:
      case QuestionKind.field:
        final answer = team.common[q.key] ?? '';
        if (answer.isEmpty) return const [];
        final seen =
            team.matches.where((m) => m.picked[q.key]!.isNotEmpty).length;
        final same =
            team.matches.where((m) => m.picked[q.key] == answer).length;
        return [
          (
            name,
            '${q.option(answer)?.shown ?? _t(answer)} • '
                '${_t('{count} of {n} matches', {'count': same, 'n': seen})}',
            q.key,
          ),
        ];
      case QuestionKind.multi:
        final seen = [
          for (final e in (team.shares[q.key] ?? const {}).entries)
            if (e.value > 0) q.option(e.key)?.shown ?? _t(e.key),
        ];
        return seen.isEmpty ? const [] : [(name, seen.join(', '), q.key)];
      case QuestionKind.robot: // the picture above
      case QuestionKind.text:
        return const [];
    }
  }

  /// The form of the match; with several scouts, first choose whose.
  Future<void> _openMatch(BuildContext context, TeamMatchNumbers m) async {
    var form = m.entries.first;
    if (m.entries.length > 1) {
      final picked = await showModalBottomSheet<ScoutingEntry>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _FormSheet(m),
      );
      if (picked == null || !context.mounted) return;
      form = picked;
    }
    // Our own form is opened from this team's forms: the newest version, and
    // a Leader can correct it. Forms of other teams can only be read.
    final own = DataRepository.instance.scouting
        .where((e) => e.id == form.id)
        .firstOrNull;
    await openSubmittedForm(context,
        match: own ?? form, canEdit: own != null, numbers: team);
  }

  /// The short line under a match: what was counted and what it did.
  List<String> _matchDetails(TeamMatchNumbers m, FormQuestion q) {
    final old = _isOld(q);
    final picked = m.picked[q.key] ?? '';
    return switch (q.kind) {
      QuestionKind.counter when q.split && q.topic == QuestionTopic.scoring => [
          for (final (period, name) in [
            (autoPeriod, 'AUTO'),
            (teleopPeriod, 'Teleop'),
          ])
            if (m.values['${q.key}.$period'] case final v?)
              '${_t(name)} ${shortNumber(v)}',
        ],
      // Only what gave points: a form can count a lot more than fits here.
      QuestionKind.counter when q.split => [
          if (q.scores || q.outOf.isNotEmpty || q.extra)
            if ((m.values['${q.key}.$autoPeriod'] ?? 0) +
                    (m.values['${q.key}.$teleopPeriod'] ?? 0)
                case final v when v > 0)
              '${q.title} ${shortNumber(v)}',
        ],
      QuestionKind.counter || QuestionKind.number => [
          if (m.values[q.key] case final v? when v > 0)
            '${old ? _t('Delivered') : q.title} ${shortNumber(v)}',
        ],
      QuestionKind.yesNo => [
          if (m.did(q.key) && (q.scores || q.data))
            old && q.key == 'autoClimb'
                ? _t('AUTO climb')
                : q.title.endsWith('?')
                    ? '${q.title} ${_t('Yes')}'
                    : q.title,
        ],
      QuestionKind.choice
          when picked != 'No' && m.did(q.key) && (q.scores || q.data) =>
        [
          '${old ? _t('Climb') : q.title} '
              '${q.option(picked)?.shown ?? _t(picked)}',
        ],
      QuestionKind.rating
          when q.topic == QuestionTopic.defense && m.did(q.key) =>
        [_t('Played defense')],
      _ => const [],
    };
  }

  Widget _matchRow(BuildContext context, TeamMatchNumbers m, double peak) {
    final details = [
      for (final q in team.form.questions) ..._matchDetails(m, q),
      if (m.forms > 1) _t('{n} scouts', {'n': m.forms}),
    ];
    return InkWell(
      onTap: () => _openMatch(context, m),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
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
                    child: Text(fullMatchTitle(m.level, m.set, m.number),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  Text(m.points == null ? '-' : shortNumber(m.points!),
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()])),
                ]),
                const SizedBox(height: 5),
                ShareBar(share: peak <= 0 ? 0 : (m.points ?? 0) / peak),
                const SizedBox(height: 4),
                Text(details.inLine(' • '),
                    style: TextStyle(
                        color: Elysium.mutedOf(context), fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: Elysium.mutedOf(context)),
        ]),
      ),
    );
  }
}

/// Several scouts watched the robot in this match: choose whose form to open.
class _FormSheet extends StatelessWidget {
  final TeamMatchNumbers match;
  const _FormSheet(this.match);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in match.entries)
              ListTile(
                onTap: () => Navigator.of(context).pop(e),
                title: FilledByLine(e.scouterName),
                // The direction marks keep the date readable in Hebrew.
                subtitle: e.createdAt.isEmpty
                    ? null
                    : Text(
                        '\u2066${FilledByBanner.formatTime(e.createdAt)}\u2069'),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
