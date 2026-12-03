import 'package:flutter/material.dart' hide Text;

import 'dart:math';

import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/scout_hub.dart';
import '../widgets/role_shell.dart';
import '../widgets/event_bar.dart';
import '../widgets/entry_detail_dialog.dart';
import '../widgets/match_schedule_page.dart';




import '../widgets/localized_text.dart';

/// Leader: the event's data, scouting, forms, scouter rankings and
/// schedule. Members, assignments and codes are in Leader tools (account
/// menu); competitions are created and edited from the event bar.
class LeaderHomeScreen extends StatelessWidget {
  const LeaderHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        destinations: [
          ShellDestination(
            icon: Icons.bar_chart_outlined,
            selectedIcon: Icons.bar_chart_rounded,
            label: 'Data',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) => AnalyticsDashboard(
                key: ValueKey(competition.id),
                fixedCompetition: competition,
              ),
            ),
          ),
          ShellDestination(
            icon: Icons.sports_score_outlined,
            selectedIcon: Icons.sports_score_rounded,
            label: 'Scout',
            builder: (_) => const ScoutHub(),
          ),
          ShellDestination(
            icon: Icons.folder_open_outlined,
            selectedIcon: Icons.folder_open_rounded,
            label: 'Forms',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) => _FormsTab(competition: competition),
            ),
          ),
          ShellDestination(
            icon: Icons.leaderboard_outlined,
            selectedIcon: Icons.leaderboard_rounded,
            label: 'Rankings',
            builder: (_) => const _RankingsSection(),
          ),
          ShellDestination(
            icon: Icons.calendar_month_outlined,
            selectedIcon: Icons.calendar_month_rounded,
            label: 'Schedule',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  MatchSchedulePage(competition: competition),
            ),
          ),
        ],
      );
}

/// Scouters of this event, or teams over every event.
class _RankingsSection extends StatefulWidget {
  const _RankingsSection();

  @override
  State<_RankingsSection> createState() => _RankingsSectionState();
}

class _RankingsSectionState extends State<_RankingsSection> {
  int _view = 0;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: 0,
                    icon: Icon(Icons.groups_rounded),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Scouters', maxLines: 1),
                    ),
                  ),
                  ButtonSegment(
                    value: 1,
                    icon: Icon(Icons.emoji_events_rounded),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Teams, all events', maxLines: 1),
                    ),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (v) => setState(() => _view = v.first),
              ),
            ),
          ),
          Expanded(
            child: _view == 0
                ? WithCurrentEvent(
                    builder: (_, competition) =>
                        _RankingsTab(competition: competition),
                  )
                : const _OverallRankingsTab(),
          ),
        ],
      );
}

// ---------------------------------------------------------------- Rankings
class _RankingsTab extends StatelessWidget {
  final CompetitionInfo competition;
  const _RankingsTab({required this.competition});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final board = AnalyticsService.computeScoutLeaderboard(
          competitionId: competition.id,
          scoutingEntries: repo.scouting,
          superEntries: repo.superScouting,
        );

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SectionTitle(
              'Scout Performance Rankings',
              subtitle: 'Who scouts accurately, often and on time.',
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('How the score works'),
                    content: const Text(
                      'Score = Accuracy 55% + Volume 25% + Speed 20%.\n\n'
                      'Accuracy compares each form to what the other scouters '
                      'entered for the same match and robot.\n\n'
                      'Volume: 12.5 points per form, up to 100.\n\n'
                      'Speed: forms filled in about 2 minutes score highest.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('OK'),
                      ),
                    ],
                  ),
                ),
                icon: const Icon(Icons.info_outline_rounded, size: 18),
                label: const Text('How is the score calculated?'),
              ),
            ),
            const SizedBox(height: 6),
            if (board.isEmpty)
              const EmptyState(
                icon: Icons.groups_rounded,
                title: 'No forms for this event yet',
                message: 'Scouters appear here after they submit forms.',
              ),
            ...List.generate(board.length, (i) {
              final s = board[i];
              final top = i == 0;
              final acc = s.accuracyPercent == null
                  ? 'not verifiable yet'
                  : '${s.accuracyPercent!.toStringAsFixed(1)}%';
              return ElysiumCard(
                margin: const EdgeInsets.only(bottom: 10),
                color: top
                    ? Elysium.primary.fade(0.08)
                    : dark
                        ? const Color(0xFF14243B)
                        : Elysium.surface,
                borderColor: top
                    ? Elysium.primary
                    : dark
                        ? const Color(0xFF354B68)
                        : Elysium.border,
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: top
                          ? Elysium.primary
                          : dark
                              ? const Color(0xFF243A56)
                              : Elysium.surface2,
                      child: Text(
                        '${i + 1}',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          color: top
                              ? Colors.white
                              : dark
                                  ? const Color(0xFFE7EFFB)
                                  : Elysium.navy,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.scouterName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Sessions ${s.sessionCount} • Accuracy $acc • Avg ${s.avgDurationSeconds.toStringAsFixed(0)}s'
                            '${s.peerVerifiedMatches > 0 ? ' • ${s.peerVerifiedMatches} cross-checked' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Elysium.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Elysium.success.fade(0.16),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        s.performanceScore.toStringAsFixed(1),
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Elysium.success,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class _OverallRankingsTab extends StatefulWidget {
  const _OverallRankingsTab();

  @override
  State<_OverallRankingsTab> createState() => _OverallRankingsTabState();
}

class _OverallRankingsTabState extends State<_OverallRankingsTab> {
  List<CompetitionInfo> _competitions = [];

  @override
  void initState() {
    super.initState();
    CompetitionRepository.loadCompetitions().then((competitions) {
      if (mounted) setState(() => _competitions = competitions);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final totals = <int, List<TeamStandingSummary>>{};
        for (final competition in _competitions) {
          final standings = AnalyticsService.computeTeamStandings(
            competition: competition,
            scoutingEntries: repo.scouting,
            superEntries: repo.superScouting,
          );
          for (final standing in standings.where(
            (item) => item.matchesScouted > 0,
          )) {
            totals.putIfAbsent(standing.teamNum, () => []).add(standing);
          }
        }
        final overall = totals.entries.map((entry) {
          final rows = entry.value;
          final rating =
              rows.map((row) => row.compositeRating).reduce((a, b) => a + b) /
                  rows.length;
          final matches = rows
              .map((row) => row.matchesScouted)
              .fold<int>(0, (a, b) => a + b);
          final name = rows.last.teamName;
          final logo = rows.last.logoUrl;
          return (entry.key, name, logo, rating, matches);
        }).toList()
          ..sort((a, b) => b.$4.compareTo(a.$4));

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SectionTitle(
              'Overall Team Rankings',
              subtitle:
                  'Average composite rating across every competition with this team scouted.',
            ),
            const SizedBox(height: 14),
            if (overall.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No cross-competition team data yet.',
                    style: TextStyle(color: Elysium.muted),
                  ),
                ),
              ),
            ...List.generate(overall.length, (index) {
              final row = overall[index];
              return ElysiumCard(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: index == 0
                        ? Elysium.primary
                        : dark
                            ? const Color(0xFF243A56)
                            : Elysium.surface2,
                    foregroundColor: index == 0
                        ? Colors.white
                        : dark
                            ? const Color(0xFFE7EFFB)
                            : Elysium.navy,
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  title: Text(
                    '${row.$1} • ${row.$2}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text('${row.$5} matches across competitions'),
                  trailing: Text(
                    row.$4.toStringAsFixed(1),
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      color: Elysium.primary,
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------- Forms
class _Row {
  final DateTime time;
  final ScoutingEntry? scouting;
  final SuperScoutingEntry? superEntry;
  _Row.s(ScoutingEntry e)
      : time = e.createdAtTime,
        scouting = e,
        superEntry = null;
  _Row.sup(SuperScoutingEntry e)
      : time = e.createdAtTime,
        scouting = null,
        superEntry = e;
}

class _FormsTab extends StatelessWidget {
  final CompetitionInfo competition;
  const _FormsTab({required this.competition});

  ({Color color, String label}) _accuracyFor(
    ScoutingEntry entry,
    List<ScoutingEntry> competitionEntries,
  ) {
    final peers = competitionEntries
        .where(
          (item) =>
              item.matchNum == entry.matchNum &&
              item.teamNum == entry.teamNum &&
              item.scouterId != entry.scouterId,
        )
        .toList();
    if (peers.length < 2) {
      return (color: Elysium.muted, label: 'Not enough peer forms');
    }

    double median(Iterable<num> values) {
      final sorted = [...values]..sort();
      final middle = sorted.length ~/ 2;
      return sorted.length.isOdd
          ? sorted[middle].toDouble()
          : (sorted[middle - 1] + sorted[middle]) / 2;
    }

    double normalizedError(num value, double reference, int floor) =>
        ((value - reference).abs() / max(reference.abs(), floor.toDouble()))
            .clamp(0.0, 1.0);

    final error = [
          normalizedError(
            entry.estimatedFuelValue(entry.autoShoot),
            median(peers.map((item) => item.estimatedFuelValue(item.autoShoot))),
            10,
          ),
          normalizedError(
            entry.estimatedFuelValue(entry.autoIntake),
            median(
              peers.map((item) => item.estimatedFuelValue(item.autoIntake)),
            ),
            10,
          ),
          normalizedError(
            entry.estimatedFuelValue(entry.teleopShoot),
            median(
              peers.map((item) => item.estimatedFuelValue(item.teleopShoot)),
            ),
            20,
          ),
          normalizedError(
            entry.estimatedFuelValue(entry.teleopIntake),
            median(
              peers.map((item) => item.estimatedFuelValue(item.teleopIntake)),
            ),
            20,
          ),
          normalizedError(
            entry.driverSkill,
            median(peers.map((item) => item.driverSkill).toList()),
            10,
          ),
        ].reduce((a, b) => a + b) /
        5;

    if (error <= 0.35) {
      return (color: Elysium.success, label: 'High form accuracy');
    }
    if (error >= 0.65) {
      return (color: Elysium.danger, label: 'Low form accuracy');
    }
    return (color: Elysium.warning, label: 'Moderate form accuracy');
  }

  @override
  Widget build(BuildContext context) {
    final leader = AuthService.instance.currentUser!;
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final rows = <_Row>[
          ...repo.scouting
              .where((e) => e.competition == competition.id)
              .map(_Row.s),
          ...repo.superScouting
              .where((e) => e.competition == competition.id)
              .map(_Row.sup),
        ]..sort((a, b) => b.time.compareTo(a.time));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: SectionTitle(
                'All Submitted Forms (${rows.length})',
                subtitle: 'Tap to inspect. Lead privilege: delete any form.',
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? const Center(
                      child: Text(
                        'No forms for this event.',
                        style: TextStyle(color: Elysium.muted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        final s = r.scouting;
                        final u = r.superEntry;
                        final title = s != null
                            ? '[Match ${s.matchNum}] Team ${s.teamNum} — ${s.scouterName}'
                            : '[Super] Team ${u!.teamNum} — ${u.scouterName}';
                        final sub = s != null
                            ? 'Auto scored ${s.fuelValue(s.autoShoot)}; alliance fuels ${s.fuelValue(s.autoIntake)} | '
                                'Teleop scored ${s.fuelValue(s.teleopShoot)}; alliance fuels ${s.fuelValue(s.teleopIntake)} | ${s.durationSeconds}s'
                            : 'BPS ${u!.bps.isEmpty ? '-' : u.bps} | Miss ${u.missPercent.isEmpty ? '-' : u.missPercent}';
                        final synced = s?.isSynced ?? u!.isSynced;

                        return ElysiumCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: s == null
                                ? null
                                : Builder(
                                    builder: (context) {
                                      final status = _accuracyFor(
                                        s,
                                        repo.scouting
                                            .where(
                                              (item) =>
                                                  item.competition ==
                                                  competition.id,
                                            )
                                            .toList(),
                                      );
                                      return Tooltip(
                                        message: status.label,
                                        child: Icon(
                                          status.color == Elysium.success
                                              ? Icons.verified_rounded
                                              : status.color == Elysium.danger
                                                  ? Icons.report_rounded
                                                  : Icons
                                                      .remove_circle_outline_rounded,
                                          color: status.color,
                                        ),
                                      );
                                    },
                                  ),
                            onTap: () => showEntryDetails(
                              context,
                              title: s != null
                                  ? 'Match ${s.matchNum} • Team ${s.teamNum}'
                                  : 'Super Scouting • Team ${u!.teamNum}',
                              rows:
                                  s != null ? s.detailRows() : u!.detailRows(),
                            ),
                            title: Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    sub,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (!synced) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.cloud_off_rounded,
                                    size: 14,
                                    color: Elysium.warning,
                                  ),
                                ],
                              ],
                            ),
                            trailing: IconButton(
                              tooltip: 'Delete form',
                              icon: const Icon(
                                Icons.delete_forever_rounded,
                                color: Elysium.danger,
                              ),
                              onPressed: () async {
                                final ok = await confirmDialog(
                                  context,
                                  title: 'Delete this form?',
                                  message: 'It will be removed for everyone.',
                                );
                                if (!ok) return;
                                if (s != null) {
                                  await SyncService.instance
                                      .deleteScoutingRecord(
                                    entry: s,
                                    requester: leader,
                                  );
                                } else {
                                  await SyncService.instance
                                      .deleteSuperScoutingRecord(
                                    entry: u!,
                                    requester: leader,
                                  );
                                }
                              },
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
