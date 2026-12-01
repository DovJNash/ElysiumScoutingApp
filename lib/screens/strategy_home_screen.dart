import 'package:flutter/material.dart' hide Text;

import '../models/team_model.dart';
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/entry_detail_dialog.dart';
import '../widgets/home_button.dart';
import '../widgets/my_submissions_sheet.dart';
import '../widgets/sync_status_badge.dart';
import '../widgets/tba_refresh_button.dart';
import '../widgets/team_picker.dart';
import '../widgets/match_schedule_page.dart';
import '../widgets/localized_text.dart';
import '../widgets/pit_scouting_form.dart';
import '../widgets/profile_page.dart';
import '../widgets/super_scouting_page.dart';
import 'scouter_home_screen.dart';

class StrategyHomeScreen extends StatefulWidget {
  const StrategyHomeScreen({super.key});

  @override
  State<StrategyHomeScreen> createState() => _StrategyHomeScreenState();
}

class _StrategyHomeScreenState extends State<StrategyHomeScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  List<CompetitionInfo> _competitions = [];
  int _year = 2027;
  bool _loadingCompetitions = true;

  CompetitionInfo? _comp;

  CompetitionInfo? _pitComp;
  TeamInfo? _pitTeam;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this)
      ..addListener(() {
        if (!_tabs.indexIsChanging) setState(() {});
      });
    AppNavigation.homeRequests.addListener(_onHomeRequested);
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadCompetitions();
  }

  /// Home button: first tab, no competition chosen (not the login screen).
  Future<void> _onHomeRequested() async {
    if (!mounted) return;
    if (_comp != null || _pitTeam != null) {
      final leave = await confirmDialog(
        context,
        title: 'Go back to the start?',
        message: 'A form you have not submitted yet will be lost.',
        confirmLabel: 'Go back',
      );
      if (!leave || !mounted) return;
    }
    _tabs.animateTo(0);
    setState(() {
      _comp = null;
      _pitComp = null;
      _pitTeam = null;
    });
  }

  /// "Refresh TBA data" button: load the competitions (and teams) again.
  void _onTbaRefreshed() {
    if (mounted) _loadCompetitions();
  }

  Future<void> _loadCompetitions() async {
    setState(() => _loadingCompetitions = true);
    final competitions = await CompetitionRepository.loadCompetitions(
      year: _year,
    );
    if (!mounted) return;
    setState(() {
      _competitions = competitions;
      _loadingCompetitions = false;
      if (_comp != null && !_competitions.any((item) => item.id == _comp!.id)) {
        _comp = null;
      }
      if (_pitComp != null &&
          !_competitions.any((item) => item.id == _pitComp!.id)) {
        _pitComp = null;
        _pitTeam = null;
      }
    });
  }

  Widget _yearSelector() => Row(
        children: [
          const Expanded(child: SectionTitle('Choose a season')),
          DropdownButton<int>(
            value: _year,
            items: CompetitionRepository.seasons
                .map((year) =>
                    DropdownMenuItem(value: year, child: Text('$year')))
                .toList(),
            onChanged: (year) {
              if (year == null) return;
              setState(() {
                _year = year;
                _comp = null;
                _pitComp = null;
              });
              _loadCompetitions();
            },
          ),
        ],
      );

  @override
  void dispose() {
    AppNavigation.homeRequests.removeListener(_onHomeRequested);
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    _tabs.dispose();
    super.dispose();
  }

  bool get _canPopApp => _tabs.index == 0 && _comp == null;

  void _goBack() {
    if (_tabs.index != 0) {
      _tabs.animateTo(0);
      return;
    }
    setState(() {
      if (_comp != null) _comp = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser!;
    return PopScope(
      canPop: _canPopApp,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: const HomeButton(),
          title: ElysiumAppBarTitle('Strategy • ${user.name}'),
          actions: [
            const SyncStatusBadge(),
            const TbaRefreshButton(),
            IconButton(
              tooltip: 'Submitted forms',
              onPressed: () => showMySubmissionsSheet(context, superMode: true),
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: 'Account',
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ProfilePage())),
              icon: const Icon(Icons.account_circle_rounded),
            ),
            IconButton(
              tooltip: 'Match schedule',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      title: const Text('Match Schedule'),
                      actions: const [HomeButton()],
                    ),
                    body: const MatchSchedulePage(),
                  ),
                ),
              ),
              icon: const Icon(Icons.calendar_month_rounded),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            indicatorColor: Colors.white,
            indicatorWeight: 3,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: const [
              Tab(
                icon: Icon(Icons.assignment_ind_rounded),
                text: 'Super Scouting',
              ),
              Tab(icon: Icon(Icons.bar_chart_rounded), text: 'Data'),
              Tab(icon: Icon(Icons.calendar_month_rounded), text: 'Schedule'),
              Tab(icon: Icon(Icons.handyman_rounded), text: 'Pit Scouting'),
              Tab(
                icon: Icon(Icons.sports_score_rounded),
                text: 'Match Scouting',
              ),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabs,
          children: [
            _superTab(),
            const AnalyticsDashboard(),
            const MatchSchedulePage(),
            _pitTab(),
            // Matches a Leader assigned to this account for the match form.
            const ScouterHomeScreen(embedded: true),
          ],
        ),
      ),
    );
  }

  Widget _pitTab() {
    if (_loadingCompetitions) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_pitComp == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _yearSelector(),
          const SectionTitle('Select Competition for Pit Scouting'),
          const SizedBox(height: 14),
          ..._competitions.map(
            (competition) => ElysiumCard(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text(
                  competition.name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text('${competition.teams.length} teams'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => setState(() => _pitComp = competition),
              ),
            ),
          ),
        ],
      );
    }
    if (_pitTeam == null) {
      return TeamPicker(
        competition: _pitComp!,
        accent: Elysium.primary,
        onBack: () => setState(() => _pitComp = null),
        onSelected: (team) => setState(() => _pitTeam = team),
      );
    }
    return PitScoutingForm(
      key: ValueKey('${_pitComp!.id}_${_pitTeam!.number}'),
      competition: _pitComp!,
      team: _pitTeam!,
      onBack: () => setState(() => _pitTeam = null),
      onSubmitted: () => setState(() => _pitTeam = null),
    );
  }

  Widget _superTab() {
    if (_loadingCompetitions) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_comp == null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _yearSelector(),
          const SectionTitle('Select Competition for Super Scouting'),
          const SizedBox(height: 14),
          ..._competitions.map(
            (comp) => ElysiumCard(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                title: Text(
                  comp.name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text('${comp.teams.length} teams'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => setState(() => _comp = comp),
              ),
            ),
          ),
        ],
      );
    }

    return SuperScoutingPage(
      key: ValueKey(_comp!.id),
      competition: _comp!,
      onExit: () => setState(() => _comp = null),
    );
  }
}
