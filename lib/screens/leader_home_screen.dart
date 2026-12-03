import 'package:flutter/material.dart' hide Text;

import 'dart:async';
import 'dart:math';

import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/tba_service.dart';
import '../services/data_repository.dart';
import '../services/schedule_service.dart';
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import 'scouter_home_screen.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/entry_detail_dialog.dart';
import '../widgets/home_button.dart';
import '../widgets/keep_alive_page.dart';
import '../widgets/my_submissions_sheet.dart';
import '../widgets/sync_status_badge.dart';
import '../widgets/tba_refresh_button.dart';
import '../services/locale_service.dart';
import '../widgets/match_schedule_page.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../widgets/team_picker.dart';
import '../widgets/create_competition_page.dart';
import '../widgets/super_scouting_page.dart';


import '../widgets/localized_text.dart';
import '../widgets/pit_scouting_form.dart';
import '../widgets/profile_page.dart';
import '../widgets/leader_operations_page.dart';

class LeaderHomeScreen extends StatefulWidget {
  const LeaderHomeScreen({super.key});

  @override
  State<LeaderHomeScreen> createState() => _LeaderHomeScreenState();
}

class _LeaderHomeScreenState extends State<LeaderHomeScreen> {
  List<CompetitionInfo> _competitions = [];
  CompetitionInfo? _comp;
  int _year = 2027;
  bool _loadingCompetitions = true;

  @override
  void initState() {
    super.initState();
    AppNavigation.homeRequests.addListener(_onHomeRequested);
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadCompetitions();
  }

  @override
  void dispose() {
    AppNavigation.homeRequests.removeListener(_onHomeRequested);
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    super.dispose();
  }

  /// The tab controller of the current build (set in [build]).
  TabController? _tabController;

  /// Home button: first tab (not the login screen).
  void _onHomeRequested() {
    if (mounted) _tabController?.animateTo(0);
  }

  /// "Refresh TBA data" button: load the competitions (and teams) again and
  /// keep the competition that is selected.
  void _onTbaRefreshed() {
    if (mounted) _loadCompetitions(keepSelection: true);
  }

  Future<void> _loadCompetitions({bool keepSelection = false}) async {
    setState(() => _loadingCompetitions = true);
    final competitions = await CompetitionRepository.loadCompetitions(
      year: _year,
    );
    if (!mounted) return;
    final previous = _comp?.id;
    setState(() {
      _competitions = competitions;
      _comp = keepSelection
          ? competitions.where((c) => c.id == previous).firstOrNull ??
              (competitions.isNotEmpty ? competitions.first : null)
          : (competitions.isNotEmpty ? competitions.first : null);
      _loadingCompetitions = false;
    });
  }

  bool _isOfflineError(Object error) {
    if (error is TimeoutException) return true;
    final message = error.toString();
    return message.contains('SocketException') ||
        message.contains('ClientException') ||
        message.contains('HandshakeException') ||
        message.contains('Failed host lookup') ||
        message.contains('XMLHttpRequest') ||
        message.contains('Network is unreachable');
  }

  Future<void> _createCompetition(BuildContext context) async {
    final result = await Navigator.of(context).push<NewCompetition>(
      MaterialPageRoute(
        builder: (_) => CreateCompetitionPage(
          existingIds: _competitions.map((c) => c.id).toSet(),
        ),
      ),
    );
    if (result == null || !mounted || !context.mounted) return;
    final competition = CompetitionInfo(
      id: result.id,
      name: result.name,
      teams: result.teams,
    );

    String? notice;
    try {
      final password = await AuthService.instance.currentPassword();
      if (password == null) {
        throw StateError('Your sign-in has expired. Log out and log in again.');
      }
      await CompetitionRepository.createCompetition(
        requesterId: AuthService.instance.currentUser!.id,
        requesterPassword: password,
        competition: competition,
      );
    } on StateError catch (error) {
      if (!mounted || !context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
      return;
    } on PostgrestException catch (error) {
      // The database refused it (e.g. the ID is taken): do not create it.
      if (!mounted || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not create the competition: ${error.message}'),
        ),
      );
      return;
    } catch (error) {
      if (!_isOfflineError(error)) {
        if (!mounted || !context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Could not create the competition: '
              '${error.toString().replaceFirst('Exception: ', '')}',
            ),
          ),
        );
        return;
      }
      CompetitionRepository.addCompetition(competition);
      notice = 'No connection: the competition exists only on this device '
          'until it is created again while online.';
    }
    if (notice == null) {
      // Quals: every team gets its random qualification matches right away.
      try {
        final quals = await ScheduleService.instance.generateQuals(competition);
        notice = 'Competition created with ${quals.length} '
            'qualification matches';
      } catch (error) {
        final message = error is PostgrestException
            ? error.message
            : error.toString().replaceFirst('Exception: ', '');
        notice = 'Competition created, but the quals could not be generated '
            '($message). Generate them from the Schedule tab.';
      }
    }
    if (!mounted || !context.mounted) return;
    setState(() {
      _competitions = [..._competitions, competition];
      _comp = competition;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(notice)));
  }

  String _errorText(Object error) => error is PostgrestException
      ? error.message
      : error.toString().replaceFirst(RegExp(r'^(Exception|Bad state): '), '');

  /// Edit the name / teams of a competition this Leader created. A changed
  /// team list gets new quals right away.
  Future<void> _editCompetition(
    BuildContext context,
    CompetitionInfo comp,
  ) async {
    final result = await Navigator.of(context).push<NewCompetition>(
      MaterialPageRoute(builder: (_) => CreateCompetitionPage(initial: comp)),
    );
    if (result == null || !mounted || !context.mounted) return;
    final updated = CompetitionInfo(
      id: comp.id,
      name: result.name,
      teams: result.teams,
      createdBy: comp.createdBy,
    );
    final teamsChanged = {for (final t in comp.teams) t.number}.length !=
            {for (final t in updated.teams) t.number}.length ||
        !updated.teams.every((t) => comp.teams.any((c) => c.number == t.number));
    String notice;
    try {
      final password = await AuthService.instance.currentPassword();
      if (password == null) {
        throw StateError('Your sign-in has expired. Log out and log in again.');
      }
      await CompetitionRepository.updateCompetition(
        requesterId: AuthService.instance.currentUser!.id,
        requesterPassword: password,
        competition: updated,
      );
      notice = 'Competition updated';
      if (teamsChanged) {
        try {
          final quals = await ScheduleService.instance.generateQuals(updated);
          notice = 'Competition updated. The teams changed, so '
              '${quals.length} new qualification matches were generated';
        } catch (error) {
          notice = 'Competition updated, but new quals could not be '
              'generated (${_errorText(error)}). Generate them from the '
              'Schedule tab.';
        }
      }
    } catch (error) {
      notice = 'Could not update the competition: ${_errorText(error)}';
      if (!mounted || !context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
      return;
    }
    if (!mounted || !context.mounted) return;
    setState(() {
      _competitions = [
        for (final c in _competitions) c.id == updated.id ? updated : c,
      ];
      _comp = updated;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(notice)));
  }

  Future<void> _deleteCompetition(
    BuildContext context,
    CompetitionInfo comp,
  ) async {
    final sure = await confirmDialog(
      context,
      title: 'Delete ${comp.name}?',
      message: 'This deletes the competition, its qualification matches and '
          'every match assignment for it. Submitted forms are kept on the '
          'server: creating a competition with the same ID shows them again.',
      confirmLabel: 'Delete',
    );
    if (!sure || !mounted || !context.mounted) return;
    try {
      final password = await AuthService.instance.currentPassword();
      if (password == null) {
        throw StateError('Your sign-in has expired. Log out and log in again.');
      }
      await CompetitionRepository.deleteCompetition(
        requesterId: AuthService.instance.currentUser!.id,
        requesterPassword: password,
        id: comp.id,
      );
    } catch (error) {
      if (!mounted || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not delete the competition: ${_errorText(error)}'),
        ),
      );
      return;
    }
    if (!mounted || !context.mounted) return;
    setState(() {
      _competitions = _competitions.where((c) => c.id != comp.id).toList();
      _comp = _competitions.isEmpty ? null : _competitions.first;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Competition deleted')));
  }

  /// No competition in the chosen season: change the season or create one.
  Widget _noCompetitions(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.emoji_events_outlined,
                size: 56,
                color: Elysium.muted,
              ),
              const SizedBox(height: 12),
              const Text(
                'No competitions in this season yet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Season'),
                  const SizedBox(width: 10),
                  DropdownButton<int>(
                    value: _year,
                    items: CompetitionRepository.seasons
                        .map(
                          (year) => DropdownMenuItem(
                            value: year,
                            child: Text('$year'),
                          ),
                        )
                        .toList(),
                    onChanged: (year) {
                      if (year == null) return;
                      setState(() => _year = year);
                      _loadCompetitions();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _createCompetition(context),
                icon: const Icon(Icons.add_business_rounded),
                label: const Text('Create competition'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final leader = AuthService.instance.currentUser!;
    final theme = Theme.of(context);
    return DefaultTabController(
      length: 8,
      child: Builder(
        builder: (context) {
          final tabs = DefaultTabController.of(context);
          _tabController = tabs;
          return AnimatedBuilder(
            animation: tabs,
            builder: (context, _) => PopScope(
              canPop: tabs.index == 0,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) tabs.animateTo(0);
              },
              child: Scaffold(
                appBar: AppBar(
                  leading: const HomeButton(),
                  title: ElysiumAppBarTitle('Lead • ${leader.name}'),
                  actions: [
                    const SyncStatusBadge(),
                    const TbaRefreshButton(),
                    IconButton(
                      tooltip: 'Leader tools',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const LeaderOperationsPage(),
                        ),
                      ),
                      icon: const Icon(Icons.admin_panel_settings_rounded),
                    ),
                    IconButton(
                      tooltip: LocaleService.instance.text(
                        'Create competition',
                      ),
                      onPressed: () => _createCompetition(context),
                      icon: const Icon(Icons.add_business_rounded),
                    ),
                    IconButton(
                      tooltip: 'Account',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const ProfilePage()),
                      ),
                      icon: const Icon(Icons.account_circle_rounded),
                    ),
                    // The Schedule tab already shows the match schedule.
                    IconButton(
                      tooltip: 'Submitted forms',
                      onPressed: () => showMySubmissionsSheet(
                        context,
                        superMode: false,
                        all: true,
                      ),
                      icon: const Icon(Icons.history_rounded),
                    ),
                  ],
                  bottom: const TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    indicatorColor: Colors.white,
                    indicatorWeight: 3,
                    labelColor: Colors.white,
                    unselectedLabelColor: Colors.white70,
                    tabs: [
                      Tab(
                        icon: Icon(Icons.leaderboard_rounded),
                        child: Text('Rankings'),
                      ),
                      Tab(
                        icon: Icon(Icons.folder_open_rounded),
                        child: Text('Forms'),
                      ),
                      Tab(
                        icon: Icon(Icons.bar_chart_rounded),
                        child: Text('Data'),
                      ),
                      Tab(
                        icon: Icon(Icons.emoji_events_rounded),
                        child: Text('Overall'),
                      ),
                      Tab(
                        icon: Icon(Icons.calendar_month_rounded),
                        child: Text('Schedule'),
                      ),
                      Tab(
                        icon: Icon(Icons.assignment_ind_rounded),
                        child: Text('Super Scouting'),
                      ),
                      Tab(
                        icon: Icon(Icons.sports_score_rounded),
                        child: Text('Match Scouting'),
                      ),
                      Tab(
                        icon: Icon(Icons.handyman_rounded),
                        child: Text('Pit'),
                      ),
                    ],
                  ),
                ),
                body: _comp == null
                    ? _loadingCompetitions
                        ? const Center(child: CircularProgressIndicator())
                        : _noCompetitions(context)
                    : Column(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              border: Border(
                                bottom: BorderSide(color: theme.dividerColor),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 6,
                            ),
                            child: Row(
                              children: [
                                DropdownButton<int>(
                                  value: _year,
                                  items: CompetitionRepository.seasons
                                      .map(
                                        (year) => DropdownMenuItem(
                                          value: year,
                                          child: Text('$year'),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (year) {
                                    if (year == null) return;
                                    setState(() => _year = year);
                                    _loadCompetitions();
                                  },
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.emoji_events_outlined,
                                  color: Elysium.primary,
                                ),
                                const SizedBox(width: 10),
                                const Text(
                                  'Event',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: DropdownButton<CompetitionInfo>(
                                    value: _comp,
                                    isExpanded: true,
                                    dropdownColor:
                                        Theme.of(context).colorScheme.surface,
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
                                      if (v != null) setState(() => _comp = v);
                                    },
                                  ),
                                ),
                                // Competitions this Leader created in the app.
                                if (_comp != null &&
                                    _comp!.createdBy == leader.id)
                                  PopupMenuButton<String>(
                                    tooltip: 'Edit or delete this competition',
                                    icon: const Icon(Icons.more_vert_rounded),
                                    onSelected: (action) => action == 'edit'
                                        ? _editCompetition(context, _comp!)
                                        : _deleteCompetition(context, _comp!),
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: ListTile(
                                          leading: Icon(Icons.edit_rounded),
                                          title: Text('Edit competition'),
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'delete',
                                        child: ListTile(
                                          leading: Icon(
                                            Icons.delete_outline_rounded,
                                            color: Elysium.danger,
                                          ),
                                          title: Text('Delete competition'),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: TabBarView(
                              children: [
                                _RankingsTab(competition: _comp!),
                                _FormsTab(competition: _comp!),
                                AnalyticsDashboard(fixedCompetition: _comp),
                                const _OverallRankingsTab(),
                                const MatchSchedulePage(),
                                SuperScoutingPage(competition: _comp!),
                                // The match form, for the chosen event.
                                ScouterHomeScreen(
                                  embedded: true,
                                  competition: _comp,
                                ),
                                KeepAlivePage(
                                  child: _LeaderPitTab(competition: _comp!),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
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
              subtitle: 'Score = Accuracy 55% + Volume 25% + Speed 20%. '
                  'Accuracy compares each form to the median of other scouters for the same match/team '
                  '(or team fallback). Volume is 12.5 points per session, capped at 100. '
                  'Speed is 100 minus 0.25 points per second away from a 120-second target, clamped to 40–100.',
            ),
            const SizedBox(height: 14),
            if (board.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    'No scouting sessions for this event yet.',
                    style: TextStyle(color: Elysium.muted),
                  ),
                ),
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

class _LeaderPitTab extends StatefulWidget {
  final CompetitionInfo competition;
  const _LeaderPitTab({required this.competition});

  @override
  State<_LeaderPitTab> createState() => _LeaderPitTabState();
}

class _LeaderPitTabState extends State<_LeaderPitTab> {
  TeamInfo? _team;

  @override
  void didUpdateWidget(covariant _LeaderPitTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) _team = null;
  }

  @override
  Widget build(BuildContext context) {
    final team = _team;
    if (team == null) {
      return TeamPicker(
        competition: widget.competition,
        accent: Elysium.primary,
        onBack: null,
        onSelected: (picked) => setState(() => _team = picked),
      );
    }
    return PitScoutingForm(
      key: ValueKey('${widget.competition.id}_${team.number}'),
      competition: widget.competition,
      team: team,
      onBack: () => setState(() => _team = null),
      onSubmitted: () => setState(() => _team = null),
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
