import 'dart:math';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text;
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/data_repository.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'team_picker.dart';
import 'localized_text.dart';
import 'official_data_view.dart';
import 'pit_data_view.dart';

/// Live analytics used by Strategy (Data tab) and Leader (Data tab).
/// If [fixedCompetition] is given, the dashboard follows it and hides its own
/// competition selector.
class AnalyticsDashboard extends StatefulWidget {
  final CompetitionInfo? fixedCompetition;
  const AnalyticsDashboard({super.key, this.fixedCompetition});

  @override
  State<AnalyticsDashboard> createState() => _AnalyticsDashboardState();
}

class _AnalyticsDashboardState extends State<AnalyticsDashboard> {
  List<CompetitionInfo> _competitions = [];
  CompetitionInfo? _selected;

  /// Season whose competitions are listed (only used without a fixed
  /// competition).
  int _year = CompetitionRepository.seasons.last;
  bool _loadingCompetitions = true;

  /// 0 = scouting data (match / super scouting analytics), 1 = pit scouting
  /// forms, 2 = official data (the TBA ranking table).
  int _view = 0;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadCompetitions();
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    super.dispose();
  }

  void _onTbaRefreshed() {
    if (mounted) _loadCompetitions(keepSelection: true);
  }

  Future<void> _loadCompetitions({bool keepSelection = false}) async {
    setState(() => _loadingCompetitions = true);
    final competitions = await CompetitionRepository.loadCompetitions(
      year: _year,
    );
    if (!mounted) return;
    final previous = _selected?.id;
    setState(() {
      _competitions = competitions;
      _selected = keepSelection
          ? competitions.where((c) => c.id == previous).firstOrNull ??
              (competitions.isNotEmpty ? competitions.first : null)
          : (competitions.isNotEmpty ? competitions.first : null);
      _loadingCompetitions = false;
    });
  }

  /// Season + competition pickers (shown when no competition is fixed).
  Widget _selector(ThemeData theme) => Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(bottom: BorderSide(color: theme.dividerColor)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.filter_list_rounded, color: Elysium.primary),
            const SizedBox(width: 10),
            DropdownButton<int>(
              value: _year,
              underline: const SizedBox.shrink(),
              dropdownColor: theme.colorScheme.surface,
              items: CompetitionRepository.seasons
                  .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
                  .toList(),
              onChanged: _loadingCompetitions
                  ? null
                  : (year) {
                      if (year == null || year == _year) return;
                      setState(() {
                        _year = year;
                        _selected = null;
                        _competitions = [];
                      });
                      _loadCompetitions();
                    },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _competitions.isEmpty
                  ? Text(
                      _loadingCompetitions
                          ? 'Loading...'
                          : 'No competitions found for this season.',
                      style: const TextStyle(color: Elysium.muted),
                    )
                  : DropdownButton<CompetitionInfo>(
                      value: _selected,
                      isExpanded: true,
                      dropdownColor: theme.colorScheme.surface,
                      underline: const SizedBox.shrink(),
                      items: _competitions
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(c.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selected = v);
                      },
                    ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final comp = widget.fixedCompetition ?? _selected;
    final theme = Theme.of(context);
    if (comp == null) {
      if (widget.fixedCompetition != null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Column(
        children: [
          _selector(theme),
          Expanded(
            child: Center(
              child: _loadingCompetitions
                  ? const CircularProgressIndicator()
                  : const Text(
                      'Choose another season to see its data.',
                      style: TextStyle(color: Elysium.muted),
                    ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        if (widget.fixedCompetition == null) _selector(theme),
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.bar_chart_rounded, size: 18),
                label: const Text('Scouting data'),
                selected: _view == 0,
                onSelected: (_) => setState(() => _view = 0),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.handyman_rounded, size: 18),
                label: const Text('Pit data'),
                selected: _view == 1,
                onSelected: (_) => setState(() => _view = 1),
              ),
              ChoiceChip(
                avatar: const Icon(Icons.emoji_events_rounded, size: 18),
                label: const Text('Official data'),
                selected: _view == 2,
                onSelected: (_) => setState(() => _view = 2),
              ),
            ],
          ),
        ),
        Expanded(
          child: _view == 1
              ? PitDataView(key: ValueKey(comp.id), competition: comp)
              : _view == 2
                  ? OfficialDataView(key: ValueKey(comp.id), competition: comp)
                  : ListenableBuilder(
            listenable: DataRepository.instance,
            builder: (context, _) {
              final repo = DataRepository.instance;
              final standings = AnalyticsService.computeTeamStandings(
                competition: comp,
                scoutingEntries: repo.scouting,
                superEntries: repo.superScouting,
              );
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _chart(standings),
                  const SizedBox(height: 16),
                  _ratingChart(standings),
                  const SizedBox(height: 16),
                  _ranking(standings),
                  const SizedBox(height: 16),
                  _telemetryTable(standings),
                  const SizedBox(height: 16),
                  _zoneTable(standings),
                  const SizedBox(height: 16),
                  _superTable(context, standings),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Text _axisText(String v) => Text(v,
      style: const TextStyle(
          fontSize: 11, fontWeight: FontWeight.w700, color: Elysium.muted));

  FlTitlesData _titles(List<TeamStandingSummary> top) => FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 38,
            getTitlesWidget: (value, meta) => _axisText(meta.formattedValue),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            getTitlesWidget: (value, meta) {
              final i = value.toInt();
              if (i < 0 || i >= top.length || value != i.toDouble()) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${top[i].teamNum}',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Elysium.navy)),
              );
            },
          ),
        ),
      );

  FlGridData get _grid => FlGridData(
        show: true,
        drawVerticalLine: false,
        getDrawingHorizontalLine: (v) =>
            FlLine(color: Elysium.border, strokeWidth: 1),
      );

  Widget _emptyChart() => const Padding(
        padding: EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Text('No scouted matches for this competition yet.',
              style: TextStyle(color: Elysium.muted)),
        ),
      );

  Widget _chart(List<TeamStandingSummary> standings) {
    final top = standings.where((t) => t.matchesScouted > 0).take(6).toList();
    final peak = top.fold<double>(
        0, (m, t) => max(m, max(t.avgAutoShoot, t.avgTeleopShoot)));
    return ElysiumCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Auto vs Teleop Scoring (top teams)'),
          const SizedBox(height: 8),
          Row(children: [
            _legend(Elysium.primary, 'Avg auto scored'),
            const SizedBox(width: 16),
            _legend(Elysium.accent, 'Avg teleop scored'),
          ]),
          const SizedBox(height: 16),
          if (top.isEmpty)
            _emptyChart()
          else
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: peak <= 0 ? 1 : peak * 1.2,
                  gridData: _grid,
                  borderData: FlBorderData(show: false),
                  titlesData: _titles(top),
                  barGroups: List.generate(top.length, (i) {
                    final t = top[i];
                    return BarChartGroupData(x: i, barRods: [
                      BarChartRodData(
                          toY: t.avgAutoShoot,
                          color: Elysium.primary,
                          width: 12,
                          borderRadius: BorderRadius.circular(4)),
                      BarChartRodData(
                          toY: t.avgTeleopShoot,
                          color: Elysium.accent,
                          width: 12,
                          borderRadius: BorderRadius.circular(4)),
                    ]);
                  }),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _ratingChart(List<TeamStandingSummary> standings) {
    final top = standings.where((t) => t.matchesScouted > 0).take(10).toList();
    final peak = top.fold<double>(0, (m, t) => max(m, t.compositeRating));
    return ElysiumCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Overall Rating (top 10)',
              subtitle: 'Scouting + super scouting combined'),
          const SizedBox(height: 16),
          if (top.isEmpty)
            _emptyChart()
          else
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: peak <= 0 ? 1 : peak * 1.15,
                  gridData: _grid,
                  borderData: FlBorderData(show: false),
                  titlesData: _titles(top),
                  barGroups: List.generate(top.length, (i) {
                    return BarChartGroupData(x: i, barRods: [
                      BarChartRodData(
                          toY: top[i].compositeRating,
                          color: i == 0 ? Elysium.navy : Elysium.primary,
                          width: 18,
                          borderRadius: BorderRadius.circular(4)),
                    ]);
                  }),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String text) => Row(children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(text, style: const TextStyle(fontSize: 12, color: Elysium.muted)),
      ]);

  Widget _ranking(List<TeamStandingSummary> standings) {
    return ElysiumCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Overall Team Standing',
              subtitle: 'Weighted index of auto, teleop, driver, defense and super-scouting data'),
          const SizedBox(height: 12),
          ...List.generate(standings.length, (i) {
            final t = standings[i];
            final first = i == 0 && t.compositeRating > 0;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor: first
                    ? Elysium.primary
                    : Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF243A56)
                        : Elysium.surface2,
                child: Text('${i + 1}',
                    style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: first
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface)),
              ),
              title: Row(children: [
                TeamLogo(
                    team: TeamInfo(number: t.teamNum, name: t.teamName, logoUrl: t.logoUrl),
                    size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('${t.teamNum} — ${t.teamName}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ]),
              subtitle: Text(
                  'Matches ${t.matchesScouted} • Super ${t.superReportsCount} • Driver ${t.avgDriverSkill.toStringAsFixed(1)}/10'),
              trailing: Text('${t.compositeRating.toStringAsFixed(1)} pts',
                  style: const TextStyle(
                      fontWeight: FontWeight.w900, color: Elysium.primary)),
            );
          }),
        ],
      ),
    );
  }

  Widget _tableCard(String title, Widget table) => ElysiumCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(title),
            const SizedBox(height: 10),
            SingleChildScrollView(scrollDirection: Axis.horizontal, child: table),
          ],
        ),
      );

  Text _b(String s) => Text(s, style: const TextStyle(fontWeight: FontWeight.w900));

  Color _tableHeaderColor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF243A56)
          : Elysium.surface2;

  Widget _telemetryTable(List<TeamStandingSummary> s) => _tableCard(
        'Scoring & Alliance-Zone Fuel Telemetry (averages)',
        DataTable(
          headingRowColor:
              WidgetStatePropertyAll(_tableHeaderColor(context)),
          columnSpacing: 18,
          columns: const [
            DataColumn(label: Text('Team')),
            DataColumn(label: Text('Matches')),
            DataColumn(label: Text('Auto Shot Est.')),
            DataColumn(label: Text('Auto Fuel Est.')),
            DataColumn(label: Text('Tele Shot Est.')),
            DataColumn(label: Text('Tele Fuel Est.')),
            DataColumn(label: Text('Est BPS')),
            DataColumn(label: Text('Miss %')),
          ],
          rows: s
              .map((t) => DataRow(cells: [
                    DataCell(_b('${t.teamNum}')),
                    DataCell(Text('${t.matchesScouted}')),
                    DataCell(Text(t.avgAutoShoot.toStringAsFixed(1))),
                    DataCell(Text(t.avgAutoIntake.toStringAsFixed(1))),
                    DataCell(Text(t.avgTeleopShoot.toStringAsFixed(1))),
                    DataCell(Text(t.avgTeleopIntake.toStringAsFixed(1))),
                    DataCell(Text(t.estimatedBps.toStringAsFixed(1))),
                    DataCell(Text('${t.estimatedMissPercent.toStringAsFixed(0)}%')),
                  ]))
              .toList(),
        ),
      );

  Widget _zoneTable(List<TeamStandingSummary> s) => _tableCard(
        'Zone Control (seconds) & Defense / Driver Ratings',
        DataTable(
          headingRowColor:
              WidgetStatePropertyAll(_tableHeaderColor(context)),
          columnSpacing: 18,
          columns: const [
            DataColumn(label: Text('Team')),
            DataColumn(label: Text('Alliance')),
            DataColumn(label: Text('Neutral')),
            DataColumn(label: Text('Opponent')),
            DataColumn(label: Text('Doing Def')),
            DataColumn(label: Text('Stand Def')),
            DataColumn(label: Text('Driver')),
          ],
          rows: s
              .map((t) => DataRow(cells: [
                    DataCell(_b('${t.teamNum}')),
                    DataCell(Text('${t.avgAllianceTime.toStringAsFixed(0)}s')),
                    DataCell(Text('${t.avgNeutralTime.toStringAsFixed(0)}s')),
                    DataCell(Text('${t.avgOpponentTime.toStringAsFixed(0)}s')),
                    DataCell(Text('${t.avgDoingDefence.toStringAsFixed(1)}/10')),
                    DataCell(Text('${t.avgStandDefence.toStringAsFixed(1)}/10')),
                    DataCell(Text('${t.avgDriverSkill.toStringAsFixed(1)}/10')),
                  ]))
              .toList(),
        ),
      );

  Widget _superTable(BuildContext context, List<TeamStandingSummary> standings) {
    final withSuper = standings.where((t) => t.superEntries.isNotEmpty).toList();
    Widget clip(String v) => ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 170),
          child: Text(v.trim().isEmpty ? '-' : v,
              maxLines: 2, overflow: TextOverflow.ellipsis),
        );

    return _tableCard(
      'Super Scouting Intelligence (tap a team for the full report)',
      withSuper.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No Super Scouting reports for this competition yet.',
                  style: TextStyle(color: Elysium.muted)),
            )
          : DataTable(
              headingRowColor:
                  WidgetStatePropertyAll(_tableHeaderColor(context)),
              columnSpacing: 18,
              dataRowMinHeight: 48,
              dataRowMaxHeight: 64,
              columns: const [
                DataColumn(label: Text('Team')),
                DataColumn(label: Text('Capacity')),
                DataColumn(label: Text('Bump')),
                DataColumn(label: Text('Defense')),
                DataColumn(label: Text('Limitations')),
                DataColumn(label: Text('Penalties')),
              ],
              rows: withSuper.map((t) {
                final latest = t.superEntries.first;
                return DataRow(cells: [
                  DataCell(
                    _b('${t.teamNum}'),
                    onTap: () => showEntryDetails(context,
                        title: 'Team ${t.teamNum} • latest report',
                        rows: latest.detailRows()),
                  ),
                  DataCell(clip(latest.robotCap)),
                  DataCell(clip(latest.bumpSpeed)),
                  DataCell(clip(latest.defenceStyle)),
                  DataCell(clip(latest.robotLimits)),
                  DataCell(clip(latest.penalties)),
                ]);
              }).toList(),
            ),
    );
  }
}
