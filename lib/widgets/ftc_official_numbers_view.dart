import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;

import '../models/ftc_team_numbers.dart';
import '../services/ftc_data_service.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'ftc_team_badge.dart';
import 'localized_text.dart';
import 'team_numbers_view.dart' 
    show ShareBar, shortNumber, warningOf;

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

/// An official number the FTC teams can be sorted by.
enum FtcMetric {
  points(
    'OPR',
    'How many points the robot adds to its alliance in a match, worked out '
        'from the results. Without fouls.',
  ),
  auto('Auto OPR', 'How many points the robot adds in Autonomous.'),
  teleop('Teleop OPR', 'How many points the robot adds in Teleop.'),
  alliance(
    'Average alliance score',
    'How many points the robot\'s alliance gets in a match, on average. '
        'Without fouls.',
  ),
  ranking(
    'Average RP',
    'How many ranking points the team gets in a match, on average. This '
        'decides the official rank.',
  );

  final String label;
  final String meaning;
  const FtcMetric(this.label, this.meaning);

  double? of(FtcTeamNumbers t) => switch (this) {
        points => t.adds,
        auto => t.addsAuto,
        teleop => t.addsTeleop,
        alliance => t.average,
        ranking => t.rankingScore,
      };

  String format(double v) =>
      this == ranking ? v.toStringAsFixed(2) : shortNumber(v);
}

/// From the best to the worst in [metric]; teams without the number last.
List<FtcTeamNumbers> sortFtcTeams(
  List<FtcTeamNumbers> teams,
  FtcMetric metric,
) =>
    [...teams]..sort((a, b) {
        if (metric != FtcMetric.ranking) {
          final x = metric.of(a), y = metric.of(b);
          if (x == null || y == null) {
            if (x != y) return x == null ? 1 : -1;
          } else if (x != y) {
            return y.compareTo(x);
          }
        }
        return a.rank.compareTo(b.rank);
      });

/// "Official" on FTC's Data page (V2.2.4): every team of the event with its
/// official numbers.
class FtcOfficialNumbersView extends StatefulWidget {
  final String eventKey;
  const FtcOfficialNumbersView({super.key, required this.eventKey});

  @override
  State<FtcOfficialNumbersView> createState() => _FtcOfficialNumbersViewState();
}

class _FtcOfficialNumbersViewState extends State<FtcOfficialNumbersView> {
  final _teams = ValueNotifier<List<FtcTeamNumbers>>(const []);
  final _search = TextEditingController();
  var _metric = FtcMetric.points;
  bool _loading = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_load);
    unawaited(_load());
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_load);
    _teams.dispose();
    _search.dispose();
    super.dispose();
  }

  /// The saved numbers right away (also offline), then the newest ones.
  Future<void> _load() async {
    final data = FtcDataService.instance;
    if (_teams.value.isEmpty) {
      final saved = await data.cachedNumbers(widget.eventKey);
      if (!mounted) return;
      if (saved.isNotEmpty) setState(() => _teams.value = saved);
    }
    try {
      final teams = await data.numbersAtEvent(widget.eventKey);
      if (!mounted) return;
      setState(() {
        if (teams.isNotEmpty) _teams.value = teams;
        _offline = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _offline = true;
        _loading = false;
      });
    }
  }

  void _open(FtcTeamNumbers team) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder(
          valueListenable: _teams,
          builder: (_, teams, __) => FtcTeamNumbersPage(
            teams.where((t) => t.team == team.team).firstOrNull ?? team,
          ),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final teams = sortFtcTeams(_teams.value, _metric);
    if (teams.isEmpty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final List<Widget> children;
    if (teams.isEmpty) {
      children = [
        const SizedBox(height: 48),
        Text(
          _offline
              ? 'Could not load the official results. Check your internet '
                  'connection.'
              : 'No official results yet. They will show here after the '
                  'first matches.',
          textAlign: TextAlign.center,
          style: muted,
        ),
      ];
    } else {
      final peak = teams.fold<double>(0, (m, t) => max(m, _metric.of(t) ?? 0));
      final query = _search.text.trim().toLowerCase();
      final found = [
        for (final (i, t) in teams.indexed)
          if ('${t.team}'.contains(query) ||
              t.name.toLowerCase().contains(query))
            (i + 1, t),
      ];
      children = [
        Text(
          _t('Official results of {n} teams, from FTCScout.',
              {'n': teams.length}),
          style: muted,
        ),
        if (_offline)
          Text('Showing the last saved copy.',
              style: TextStyle(color: warningOf(context))),
        const SizedBox(height: 12),
        Row(children: [
          Text('Sort by', style: muted),
          const SizedBox(width: 10),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: DropdownButton<FtcMetric>(
                isExpanded: true,
                value: _metric,
                onChanged: (v) {
                  if (v != null) setState(() => _metric = v);
                },
                items: [
                  for (final m in FtcMetric.values)
                    DropdownMenuItem(value: m, child: Text(m.label)),
                ],
              ),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text(_metric.meaning, style: muted),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: _t('Team number or name'),
          ),
        ),
        const SizedBox(height: 4),
        for (final (place, t) in found)
          _FtcTeamRow(
            place: place,
            team: t,
            metric: _metric,
            peak: peak,
            onTap: () => _open(t),
          ),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('No team matches the search.', style: muted),
          ),
      ];
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: children,
      ),
    );
  }
}

String _matches(int n) => n == 1
    ? _t('1 official match')
    : _t('{n} official matches', {'n': n});

class _FtcTeamRow extends StatelessWidget {
  final int place;
  final FtcTeamNumbers team;
  final FtcMetric metric;
  final double peak;
  final VoidCallback onTap;

  const _FtcTeamRow({
    required this.place,
    required this.team,
    required this.metric,
    required this.peak,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context), fontSize: 13);
    const tabular = [FontFeature.tabularFigures()];
    final value = metric.of(team);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(children: [
          SizedBox(
            width: 30,
            child: Text(value == null ? '-' : '$place',
                style: muted.copyWith(fontSize: 14, fontFeatures: tabular)),
          ),
          FtcTeamBadge(teamNumber: team.team, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(team.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 10),
                  Text(value == null ? '-' : metric.format(value),
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFeatures: tabular)),
                ]),
                const SizedBox(height: 5),
                ShareBar(share: peak <= 0 ? 0 : (value ?? 0) / peak),
                const SizedBox(height: 4),
                Text(
                  '${_t('Official rank')} ${team.rank} • ${_matches(team.played)}',
                  style: muted,
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// One FTC team: what it adds, what the robot does itself, and how its
/// alliances score.
class FtcTeamNumbersPage extends StatelessWidget {
  final FtcTeamNumbers team;
  const FtcTeamNumbersPage(this.team, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = team;
    final muted = TextStyle(color: Elysium.mutedOf(context));

    Widget line(String label, String value) => Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: Text(label)),
              const SizedBox(width: 16),
              Expanded(
                flex: 2,
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );

    // A section of the numbers there are; nothing when there are none.
    List<Widget> section(
        String title, String subtitle, List<(String, String?)> lines) {
      final known = [
        for (final (label, value) in lines)
          if (value != null) line(label, value),
      ];
      if (known.isEmpty) return const [];
      return [
        const SizedBox(height: 24),
        SectionTitle(title, subtitle: subtitle),
        const SizedBox(height: 4),
        ...known,
      ];
    }

    String? number(double? v) => v == null ? null : shortNumber(v);
    String? outOf(double? v, int most) => v == null
        ? null
        : _t('{points} of {max} points',
            {'points': shortNumber(v), 'max': most});

    return Scaffold(
      appBar: AppBar(title: Text(t.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (t.played == 1)
            Text(
              'Only 1 official match, so these numbers can change a lot.',
              style: TextStyle(
                  color: warningOf(context),
                  fontWeight: FontWeight.w600),
            )
          else
            Text(_t('Averages of {n} official matches.', {'n': t.played}),
                style: muted),
          const SizedBox(height: 8),
          line('Official rank', '${t.rank}'),
          line('Record (W-L-T)', t.record),
          if (t.rankingScore case final v?)
            line('Average RP', v.toStringAsFixed(2)),
          ...section(
            'What the robot adds to its alliance',
            'Worked out from the results of all its matches, not counted.',
            [
              ('OPR', number(t.adds)),
              ('Auto OPR', number(t.addsAuto)),
              ('Hive in Autonomous', number(t.hiveAuto)),
              ('Artifacts in Autonomous', number(t.artifactsAuto)),
              ('Teleop OPR', number(t.addsTeleop)),
              ('Hive in Teleop', number(t.hiveTeleop)),
              ('Artifacts in Teleop', number(t.artifactsTeleop)),
            ],
          ),
          ...section(
            'What the robot did itself',
            'Recorded for each robot, average per match.',
            [
              (
                'Leaving in Autonomous',
                outOf(t.leave, FtcTeamNumbers.leaveMax)
              ),
              (
                'Parking in Autonomous',
                outOf(t.autoPark, FtcTeamNumbers.autoParkMax)
              ),
              ('Parking at the end', outOf(t.endPark, t.endParkMax)),
            ],
          ),
          ...section(
            'Its alliance\'s scores',
            'Both robots together, without fouls.',
            [
              ('Average', number(t.average)),
              ('Best match', number(t.best)),
              ('Worst match', number(t.worst)),
              (
                'Distance from the average',
                number(t.change),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
