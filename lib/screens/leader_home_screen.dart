import '../services/locale_service.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import 'dart:math';

import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/current_event.dart';
import '../services/data_repository.dart';
import '../services/form_library.dart';
import '../services/sync_service.dart';
import '../widgets/event_section.dart';
import '../widgets/form_blocks.dart';
import '../theme/elysium_theme.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/scout_hub.dart';
import '../widgets/form_editor.dart';
import '../widgets/leader_operations_page.dart';
import '../widgets/role_home.dart';
import '../widgets/role_shell.dart';
import '../widgets/strategy_section.dart';
import '../widgets/event_bar.dart';
import '../widgets/entry_detail_dialog.dart';

import '../widgets/localized_text.dart';
import '../widgets/filled_by.dart';
import '../widgets/form_viewer.dart';

/// Leader: whose forms are missing and what nobody scouted (V2.3), then
/// scouting, the data, the pick list, and the event.
/// The submitted forms, the scout ratings, the assignments and the form
/// editor open from the home screen; members and codes are in Leader tools
/// (account menu); competitions are created and edited from the event bar.
class LeaderHomeScreen extends StatelessWidget {
  const LeaderHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        destinations: [
          ShellDestination(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
            label: 'Home',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) => RoleHome(
                key: ValueKey(competition.id),
                competition: competition,
                tools: [
                  (
                    'Submitted forms',
                    (c) => SubmittedFormsPage(competition: c)
                  ),
                  ('Scout Ratings', (_) => const ScoutRatingsPage()),
                  (
                    'Assign matches',
                    (_) => const LeaderOperationsPage(initialTab: 1)
                  ),
                  ('Scouting forms', (_) => const FormEditorPage()),
                ],
              ),
            ),
          ),
          ShellDestination(
            icon: Icons.assignment_outlined,
            selectedIcon: Icons.assignment_rounded,
            label: 'Scout',
            builder: (_) => const ScoutHub(),
          ),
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
            icon: Icons.format_list_numbered_rounded,
            selectedIcon: Icons.format_list_numbered_rounded,
            label: 'Strategy',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  StrategySection(competition: competition),
            ),
          ),
          ShellDestination(
            icon: Icons.calendar_month_outlined,
            selectedIcon: Icons.calendar_month_rounded,
            label: 'Event',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  EventSection(competition: competition),
            ),
          ),
        ],
      );
}

/// Every form the team sent at the event (V2.3: from the home screen).
class SubmittedFormsPage extends StatelessWidget {
  final CompetitionInfo competition;
  const SubmittedFormsPage({super.key, required this.competition});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Submitted forms')),
        body: SafeArea(child: _FormsTab(competition: competition)),
      );
}

/// How well the scouts do (V2.3: from the home screen).
class ScoutRatingsPage extends StatelessWidget {
  const ScoutRatingsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Scout Ratings')),
        body: const SafeArea(child: _RankingsSection()),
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
          TextTabs<int>(
            tabs: const [(0, 'Scouters'), (1, 'Teams, all events')],
            selected: _view,
            onSelected: (v) => setState(() => _view = v),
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
                      'Speed: forms that are sent soon after the match score '
                      'highest.',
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
            if (board.isNotEmpty)
              ElysiumCard(
                child: Column(
                  children: List.generate(board.length, (i) {
                    final s = board[i];
                    final acc = s.accuracyPercent == null
                        ? 'not verifiable yet'
                        : '${s.accuracyPercent!.toStringAsFixed(1)}%';
                    return Column(
                      children: [
                        if (i > 0) const Divider(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 28,
                                child: Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                    color: i == 0
                                        ? Elysium.primaryNow
                                        : Elysium.mutedOf(context),
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.scouterName,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Sessions ${s.sessionCount} • Accuracy $acc • Avg ${s.avgDurationSeconds.toStringAsFixed(0)}s'
                                      '${s.peerVerifiedMatches > 0 ? ' • ${s.peerVerifiedMatches} cross-checked' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Elysium.mutedOf(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                s.performanceScore.toStringAsFixed(1),
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color:
                                      dark ? Elysium.darkTextNow : Elysium.text,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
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
  /// Null until the events saved on this device are read.
  List<CompetitionInfo>? _competitions;

  /// Every year has its own game, so points of two years are never mixed.
  int _year = CurrentEvent.instance.year;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The events saved on this device at once, then the newest lists.
  Future<void> _load() async {
    for (final saved in [true, false]) {
      final competitions =
          await CompetitionRepository.allCompetitions(saved: saved);
      if (!mounted) return;
      setState(() => _competitions = competitions);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final dark = Theme.of(context).brightness == Brightness.dark;
        final forms = [
          for (final e in repo.scouting)
            if (FormLibrary.seasonOfEntry(e) == _year) e,
        ];
        final totals = <int, List<TeamStandingSummary>>{};
        for (final competition in _competitions ?? const <CompetitionInfo>[]) {
          final standings = AnalyticsService.computeTeamStandings(
            competition: competition,
            scoutingEntries: forms,
            superEntries: repo.superScouting,
            form: FormLibrary.instance.dataFormOfSeason(_year),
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
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: SegmentedButton<int>(
                  expandedInsets: EdgeInsets.zero,
                  showSelectedIcon: false,
                  segments: [
                    for (final year in CompetitionRepository.seasons)
                      ButtonSegment(value: year, label: Text('$year')),
                  ],
                  selected: {_year},
                  onSelectionChanged: (v) => setState(() => _year = v.first),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const SectionTitle(
              'Overall Team Rankings',
              subtitle:
                  'Average composite rating across every competition with this team scouted.',
            ),
            const SizedBox(height: 14),
            if (_competitions != null && overall.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No cross-competition team data yet.',
                  ),
                ),
              ),
            if (overall.isNotEmpty)
              ElysiumCard(
                child: Column(
                  children: List.generate(overall.length, (index) {
                    final row = overall[index];
                    return Column(
                      children: [
                        if (index > 0) const Divider(),
                        ListTile(
                          leading: SizedBox(
                            width: 24,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: index == 0
                                    ? Elysium.primaryNow
                                    : Elysium.mutedOf(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          minLeadingWidth: 24,
                          title: Text(
                            '${row.$1} • ${row.$2}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(row.$5 == 1
                              ? '1 match across competitions'
                              : '${row.$5} matches across competitions'),
                          trailing: Text(
                            row.$4.toStringAsFixed(1),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: dark ? Elysium.darkTextNow : Elysium.text,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------- Forms
/// One line about a match form (V1.4.7): what was scored and the climb.
String _matchSummary(ScoutingEntry s, String Function(String) t) {
  if (s.form.isNotEmpty) {
    if (!s.robotShowed) return t("Robot didn't show up");
    final form = FormLibrary.instance.formOf(s.form);
    if (form == null) return '';
    final answers = s.form.read();
    return [
      for (final q in form.questions)
        if (q.scores || q.topic == QuestionTopic.climb)
          if (answers.shown(q) case final text when text.isNotEmpty)
            q.split ? text : '${q.title}: $text',
    ].join(' · ');
  }
  final v = s.v4;
  if (v == null) {
    return '${t('Autonomous')} ${s.fuelValue(s.autoShoot)} · '
        '${t('Teleop')} ${s.fuelValue(s.teleopShoot)}';
  }
  final climb = v.endgameClimbLevel;
  return '${t('Autonomous')} ${v.autoBallsShot} · '
      '${t('Teleop')} ${v.teleopBallsShot} · '
      '${t('Climb')} ${climb.isEmpty ? t('No') : climb}';
}

/// One line about a Super Scouting report: its first answers.
String _superSummary(SuperScoutingEntry u, String Function(String) t) {
  final rows = u.form.isNotEmpty ? u.form.detailRows() : u.v5?.detailRows(t);
  if (rows == null) {
    return 'BPS ${u.bps.isEmpty ? '-' : u.bps} | '
        'Miss ${u.missPercent.isEmpty ? '-' : u.missPercent}';
  }
  return [
    for (final e in rows.entries)
      if (e.value.trim().isNotEmpty) '${t(e.key)}: ${t(e.value)}',
  ].take(3).join(' · ');
}

class _Row {
  final DateTime time;
  final ScoutingEntry? scouting;
  final SuperScoutingEntry? superEntry;

  String get scouterId => scouting?.scouterId ?? superEntry!.scouterId;
  String get scouterName => scouting?.scouterName ?? superEntry!.scouterName;
  int get teamNum => scouting?.teamNum ?? superEntry!.teamNum;
  _Row.s(ScoutingEntry e)
      : time = e.createdAtTime,
        scouting = e,
        superEntry = null;
  _Row.sup(SuperScoutingEntry e)
      : time = e.createdAtTime,
        scouting = null,
        superEntry = e;
}

class _FormsTab extends StatefulWidget {
  final CompetitionInfo competition;
  const _FormsTab({required this.competition});

  @override
  State<_FormsTab> createState() => _FormsTabState();
}

/// Every form of the event, newest first. Two filters (V1.4.7): who
/// submitted it and which team it is about.
class _FormsTabState extends State<_FormsTab> {
  CompetitionInfo get competition => widget.competition;

  /// Scouter id to show (null: everyone).
  String? _person;

  /// Team to show (null: all teams).
  int? _teamFilter;

  @override
  void didUpdateWidget(covariant _FormsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) {
      _person = null;
      _teamFilter = null;
    }
  }

  /// The two filters, over the forms of the event ([all]).
  Widget _filters(List<_Row> all) {
    final t = LocaleService.instance.text;
    final people = <String, String>{
      for (final r in all) r.scouterId: personName(r.scouterName),
    };
    final names = people.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final teams = {for (final r in all) r.teamNum}.toList()..sort();
    // A filter whose person / team has no forms left shows everything.
    final person = people.containsKey(_person) ? _person : null;
    final team = teams.contains(_teamFilter) ? _teamFilter : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<String?>(
              key: ValueKey('person ${competition.id} $person'),
              initialValue: person,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: t('Submitted by'),
                isDense: true,
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: material.Text(t('Everyone')),
                ),
                for (final p in names)
                  DropdownMenuItem<String?>(
                    value: p.key,
                    child: material.Text(
                      p.value,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _person = v),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonFormField<int?>(
              key: ValueKey('team ${competition.id} $team'),
              initialValue: team,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: t('Team'),
                isDense: true,
              ),
              items: [
                DropdownMenuItem<int?>(
                  value: null,
                  child: material.Text(t('All teams')),
                ),
                for (final n in teams)
                  DropdownMenuItem<int?>(
                    value: n,
                    child: material.Text('$n'),
                  ),
              ],
              onChanged: (v) => setState(() => _teamFilter = v),
            ),
          ),
        ],
      ),
    );
  }

  ({Color color, String label}) _accuracyFor(
    ScoutingEntry entry,
    List<ScoutingEntry> competitionEntries,
  ) {
    final peers = competitionEntries
        .where(
          (item) =>
              item.matchNum == entry.matchNum &&
              item.matchLevel == entry.matchLevel &&
              item.matchSet == entry.matchSet &&
              item.teamNum == entry.teamNum &&
              item.scouterId != entry.scouterId,
        )
        .toList();
    if (peers.length < 2) {
      return (color: Elysium.mutedOf(context), label: 'Not enough peer forms');
    }

    ({Color color, String label}) verdict(double error) => error <= 0.35
        ? (color: Elysium.success, label: 'High form accuracy')
        : error >= 0.65
            ? (color: Elysium.danger, label: 'Low form accuracy')
            : (color: Elysium.warning, label: 'Moderate form accuracy');

    if (entry.form.isNotEmpty) {
      final off = AnalyticsService.difference(
        entry,
        peers,
        FormLibrary.instance.dataForm(competition.id, own: false),
      );
      return off == null
          ? (color: Elysium.mutedOf(context), label: 'Not enough peer forms')
          : verdict(off);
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
            median(
                peers.map((item) => item.estimatedFuelValue(item.autoShoot))),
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
    return verdict(error);
  }

  @override
  Widget build(BuildContext context) {
    final leader = AuthService.instance.currentUser!;
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final all = <_Row>[
          ...repo.scouting
              .where((e) => e.competition == competition.id)
              .map(_Row.s),
          ...repo.superScouting
              .where((e) => e.competition == competition.id)
              .map(_Row.sup),
        ]..sort((a, b) => b.time.compareTo(a.time));
        final rows = all
            .where((r) =>
                (_person == null || r.scouterId == _person) &&
                (_teamFilter == null || r.teamNum == _teamFilter))
            .toList();
        final t = LocaleService.instance.text;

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
            if (all.isNotEmpty) _filters(all),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        all.isEmpty
                            ? 'No forms for this event.'
                            : 'No forms match these filters.',
                        style: TextStyle(color: Elysium.mutedOf(context)),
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
                            ? '${t(fullMatchTitle(s.matchLevel, s.matchSet, s.matchNum))}'
                                ' · ${t('Team')} ${s.teamNum}'
                            : '${t('Super Scouting')} · '
                                '${u!.v5?.hasMatch == true ? '${t(u.v5!.matchTitle)} · ' : ''}'
                                '${t('Team')} ${u.teamNum}';
                        final sub = s != null
                            ? _matchSummary(s, t)
                            : _superSummary(u!, t);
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
                            onTap: () => openSubmittedForm(
                              context,
                              match: s,
                              superEntry: u,
                            ),
                            title: material.Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                FilledByLine(s?.scouterName ?? u!.scouterName),
                                Row(
                                  children: [
                                    Flexible(
                                      child: material.Text(
                                        sub,
                                        maxLines: 2,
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
                              ],
                            ),
                            trailing: IconButton(
                              tooltip:
                                  LocaleService.instance.text('Delete form'),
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
