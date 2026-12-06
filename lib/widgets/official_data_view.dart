import '../services/locale_service.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../services/match13_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// "Official data": the event's official ranking table, loaded from The Blue
/// Alliance with all the columns TBA reports for it.
class OfficialDataView extends StatefulWidget {
  final CompetitionInfo competition;
  const OfficialDataView({super.key, required this.competition});

  @override
  State<OfficialDataView> createState() => _OfficialDataViewState();
}

class _OfficialDataViewState extends State<OfficialDataView> {
  TbaRankings? _rankings;
  List<Match13Team> _ratings = const [];
  bool _loading = true;
  bool _fromCache = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_load);
    super.dispose();
  }

  /// Leader-made competitions are not TBA events: there is no official
  /// ranking to load.
  bool get _custom => CompetitionRepository.isCustom(widget.competition.id);

  Future<void> _load() async {
    if (_custom) {
      setState(() {
        _rankings = null;
        _error = null;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    TbaRankings? rankings;
    Object? error;
    var fromCache = false;
    final ratingsFuture = Match13Service.instance.teams(widget.competition.id);
    try {
      rankings =
          await TbaService.instance.rankingsAtEvent(widget.competition.id);
    } catch (e) {
      error = e;
    }
    final ratings = await ratingsFuture;
    if (rankings == null && error == null) {
      // Nothing from TBA (event has no rankings yet): show the saved copy.
      rankings =
          await TbaService.instance.cachedRankings(widget.competition.id);
      fromCache = rankings != null;
    }
    if (!mounted) return;
    setState(() {
      _rankings = rankings;
      _ratings = ratings;
      _fromCache = fromCache;
      _error = error;
      _loading = false;
    });
  }

  String get _errorText {
    final text = (_error ?? '').toString();
    if (text.contains('(400)')) {
      return 'The server needs an update for this version of the app. Ask your team Leader.';
    }
    if (text.contains('(404)')) {
      return 'The Blue Alliance has no ranking for this competition yet.';
    }
    return 'Could not load the official ranking. Check your internet connection.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    if (_loading) return const Center(child: CircularProgressIndicator());

    final rankings = _rankings;
    if (rankings == null || rankings.rows.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 40),
          Icon(
            _error != null
                ? Icons.cloud_off_rounded
                : Icons.leaderboard_rounded,
            size: 48,
            color: Elysium.muted,
          ),
          const SizedBox(height: 12),
          Text(
            _custom
                ? 'Official data comes from The Blue Alliance, so it is only available for TBA events, not for competitions created in the app.'
                : _error != null
                    ? _errorText
                    : 'The official ranking is not available yet. It appears once qualification matches have been played.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Elysium.muted),
          ),
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Retry'),
            ),
          ),
          ..._ratingsSection(theme),
        ],
      );
    }

    final header = theme.textTheme.bodyMedium!.copyWith(
      fontWeight: FontWeight.w600,
    );
    DataColumn column(String label, {bool numeric = false}) => DataColumn(
          numeric: numeric,
          label: SizedBox(
            width: 78,
            child: material.Text(
              label,
              textAlign: TextAlign.center,
              style: header,
            ),
          ),
        );
    DataColumn narrow(String label) => DataColumn(
          label: material.Text(label, style: header),
        );

    DataCell cell(String value, {bool bold = false}) => DataCell(
          Center(
            child: material.Text(
              value,
              style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
            ),
          ),
        );

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_rounded, color: Elysium.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Official ranking',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: LocaleService.instance.text('Refresh'),
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const Text(
            'Source: The Blue Alliance',
            style: TextStyle(color: Elysium.muted, fontSize: 12),
          ),
          if (_fromCache)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Showing the last saved copy.',
                style: TextStyle(color: Elysium.warning, fontSize: 12),
              ),
            ),
          const SizedBox(height: 10),
          ElysiumCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 14,
                horizontalMargin: 14,
                headingRowHeight: 64,
                dataRowMinHeight: 40,
                dataRowMaxHeight: 44,
                headingRowColor: WidgetStatePropertyAll(
                  dark ? Elysium.darkRaised : Elysium.surface2,
                ),
                columns: [
                  narrow('Rank'),
                  narrow('Team'),
                  for (final name in rankings.sortColumns) column(name),
                  column('Record (W-L-T)'),
                  narrow('DQ'),
                  narrow('Played'),
                  for (final name in rankings.extraColumns) column('$name*'),
                ],
                rows: [
                  for (final row in rankings.rows)
                    DataRow(
                      color: row.teamNumber == 1937
                          ? WidgetStatePropertyAll(Elysium.primary.fade(0.16))
                          : null,
                      cells: [
                        cell('${row.rank}', bold: true),
                        cell('${row.teamNumber}', bold: true),
                        for (final value in row.sortValues) cell(value),
                        cell(row.record),
                        cell('${row.dq}'),
                        cell('${row.played}'),
                        for (final value in row.extraValues) cell(value),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '* Extra statistic reported by The Blue Alliance.',
            style: TextStyle(color: Elysium.muted, fontSize: 12),
          ),
          ..._ratingsSection(theme),
        ],
      ),
    );
  }

  /// match13 ratings (expected points each team adds) and the expected final
  /// rank from its simulation of the event. Nothing when match13 has no data.
  List<Widget> _ratingsSection(ThemeData theme) {
    if (_ratings.isEmpty) return const [];
    final dark = theme.brightness == Brightness.dark;
    final header = theme.textTheme.bodyMedium!.copyWith(
      fontWeight: FontWeight.w600,
    );
    final hasSim = _ratings.any((t) => t.simRank != null);
    DataColumn column(String label) => DataColumn(
          label: material.Text(
            LocaleService.instance.text(label),
            style: header,
          ),
        );
    DataCell cell(String value, {bool bold = false}) => DataCell(
          Center(
            child: material.Text(
              value,
              style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
            ),
          ),
        );
    String one(double v) => v.toStringAsFixed(1);
    return [
      const SizedBox(height: 28),
      const Row(
        children: [
          Icon(Icons.insights_rounded, color: Elysium.primary),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Team ratings',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      const Text(
        'Source: match13 · xP = points the team is expected to add to its alliance',
        style: TextStyle(color: Elysium.muted, fontSize: 12),
      ),
      const SizedBox(height: 10),
      ElysiumCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 18,
            horizontalMargin: 14,
            dataRowMinHeight: 40,
            dataRowMaxHeight: 44,
            headingRowColor: WidgetStatePropertyAll(
              dark ? Elysium.darkRaised : Elysium.surface2,
            ),
            columns: [
              column('#'),
              column('Team'),
              column('xP'),
              column('Auto'),
              column('Teleop'),
              column('Endgame'),
              if (hasSim) column('Expected rank'),
            ],
            rows: [
              for (var i = 0; i < _ratings.length; i++)
                DataRow(
                  color: _ratings[i].team == 1937
                      ? WidgetStatePropertyAll(Elysium.primary.fade(0.16))
                      : null,
                  cells: [
                    cell('${i + 1}'),
                    cell('${_ratings[i].team}', bold: true),
                    cell(one(_ratings[i].xp), bold: true),
                    cell(one(_ratings[i].xAuto)),
                    cell(one(_ratings[i].xTele)),
                    cell(one(_ratings[i].xEnd)),
                    if (hasSim)
                      cell(_ratings[i].simRank == null
                          ? ''
                          : _ratings[i].simRank!.toStringAsFixed(1)),
                  ],
                ),
            ],
          ),
        ),
      ),
    ];
  }
}
