import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/match13_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// "match13" tab of the Data screen: each team's match13 rating at the event
/// (xP = points it is expected to add to its alliance) and its expected final
/// rank from match13's simulation of the event.
class Match13DataView extends StatefulWidget {
  final CompetitionInfo competition;
  const Match13DataView({super.key, required this.competition});

  @override
  State<Match13DataView> createState() => _Match13DataViewState();
}

class _Match13DataViewState extends State<Match13DataView> {
  List<Match13Team> _ratings = const [];
  bool _loading = true;

  bool get _supported => Match13Service.supports(widget.competition.id);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_supported) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final ratings = await Match13Service.instance.teams(widget.competition.id);
    if (!mounted) return;
    setState(() {
      _ratings = ratings;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_ratings.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 40),
          Icon(Icons.insights_rounded,
              size: 48, color: Elysium.mutedOf(context)),
          const SizedBox(height: 12),
          Text(
            _supported
                ? 'match13 has no data for this competition yet.'
                : 'match13 data is only available for Israeli events from The Blue Alliance.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Elysium.mutedOf(context)),
          ),
          if (_supported) ...[
            const SizedBox(height: 16),
            Center(
              child: OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ),
          ],
        ],
      );
    }

    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final header = theme.textTheme.bodyMedium!.copyWith(
      fontWeight: FontWeight.w600,
    );
    final ownTeam = AuthService.instance.currentUser?.teamNumber ?? 1937;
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

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Icon(Icons.insights_rounded, color: Elysium.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Team ratings',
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
          Text(
            'Source: match13 · xP = points the team is expected to add to its alliance',
            style: TextStyle(color: Elysium.mutedOf(context), fontSize: 12),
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
                  dark ? Elysium.darkRaisedNow : Elysium.surface2,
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
                      color: _ratings[i].team == ownTeam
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
          if (hasSim) ...[
            const SizedBox(height: 8),
            Text(
              'Expected rank: the average final rank in the match13 simulation of the rest of the event.',
              style: TextStyle(color: Elysium.mutedOf(context), fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
