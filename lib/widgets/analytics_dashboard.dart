import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import '../models/scouting_entry.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/all_teams_data_service.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../services/team_rpc.dart';
import '../theme/elysium_theme.dart';
import 'data_export_sheet.dart';
import 'event_bar.dart';
import 'form_blocks.dart';
import 'team_numbers_view.dart';
import 'localized_text.dart';
import 'match13_data_view.dart';
import 'pit_data_view.dart';
import 'super_forms_view.dart';
import 'what_is_shared_page.dart';
import '../models/form_file.dart' show FormKind;
import 'scout_hub.dart' show FormComingSoon;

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

  /// 0 = match forms, 3 = Super Scouting, 1 = pit forms, 4 = match13. The
  /// official ranking is in the Event section (V2.2.5).
  int _view = 0;

  /// Match forms of: false = this team, true = every team at the event.
  bool _allTeams = false;

  /// Sorting, match and search of the teams list.
  final _choice = TeamListChoice();
  Future<AllTeamsData>? _allTeamsLoad;
  String? _allTeamsEvent;

  Future<AllTeamsData> _loadAllTeams(String competitionId,
      {bool refresh = false}) {
    if (refresh || _allTeamsLoad == null || _allTeamsEvent != competitionId) {
      _allTeamsEvent = competitionId;
      _allTeamsLoad =
          AllTeamsDataService.instance.load(competitionId, refresh: refresh);
    }
    return _allTeamsLoad!;
  }

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadCompetitions();
    // Opening the Data screen brings the newest forms right away (V1.4.5).
    unawaited(DataRepository.instance.pullRemote());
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
            Icon(Icons.filter_list_rounded, color: Elysium.primaryNow),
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
                      style: TextStyle(color: Elysium.mutedOf(context)),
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
                        if (v != null) {
                          setState(() {
                            _selected = v;
                            _choice.match = null;
                          });
                        }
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
                  : Text(
                      'Choose another season to see its data.',
                      style: TextStyle(color: Elysium.mutedOf(context)),
                    ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        if (widget.fixedCompetition == null) _selector(theme),
        TextTabs<int>(
          tabs: [
            (0, 'Scouting'),
            (3, 'Super'),
            (1, 'Pit'),
            if (!isFtcAccount) (4, 'match13'),
          ],
          selected: _view,
          onSelected: (v) => setState(() => _view = v),
        ),
        Expanded(
          child: switch (_view) {
            1 when isFtcAccount => const FormComingSoon(FormKind.pit),
            3 when isFtcAccount => const FormComingSoon(FormKind.superScouting),
            1 => PitDataView(key: ValueKey(comp.id), competition: comp),
            3 => SuperFormsView(key: ValueKey(comp.id), competition: comp),
            4 => Match13DataView(key: ValueKey(comp.id), competition: comp),
            _ => _scoutingView(comp),
          },
        ),
      ],
    );
  }

  /// The data analysis, from the match forms only: this team's forms, or
  /// the forms of every team at the event.
  Widget _scoutingView(CompetitionInfo comp) {
    final isLeader = AuthService.instance.currentUser?.role == UserRole.leader;
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              // FTC teams keep their forms to themselves (V3).
              child: isFtcAccount
                  ? const SizedBox.shrink()
                  : ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      // The full width: a width measured before the Hebrew font
                      // loads is too small and cuts the labels.
                      child: SegmentedButton<bool>(
                        expandedInsets: EdgeInsets.zero,
                        // One line on a small phone, next to the text button.
                        style: const ButtonStyle(
                          padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 4)),
                        ),
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: false, label: Text('Our forms')),
                          ButtonSegment(value: true, label: Text('All forms')),
                        ],
                        selected: {_allTeams},
                        onSelectionChanged: (v) =>
                            setState(() => _allTeams = v.first),
                      ),
                    ),
            ),
          ),
          if (!isFtcAccount)
            TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                    builder: (_) => const WhatIsSharedPage()),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 44),
                textStyle: const TextStyle(
                  fontFamily: Elysium.font,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: const Text('What is shared'),
            ),
          if (isLeader)
            IconButton(
              tooltip: LocaleService.instance.text('Download data'),
              onPressed: () => showDataExportSheet(context, comp),
              icon: const Icon(Icons.download_rounded),
            ),
        ],
      ),
    );
    final body = _allTeams
        ? FutureBuilder<AllTeamsData>(
            future: _loadAllTeams(comp.id),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final error = snapshot.error;
              if (error is AllTeamsNotOpen) {
                return RefreshIndicator(
                  onRefresh: () async {
                    final load = _loadAllTeams(comp.id, refresh: true);
                    setState(() {});
                    await load.then((_) {}, onError: (_) {});
                  },
                  child: ListView(
                    children: [
                      const SizedBox(height: 40),
                      EmptyState(
                        icon: Icons.lock_outline_rounded,
                        title: 'All teams\' data opens after your team '
                            'sends match forms here.',
                        message: LocaleService.instance
                            .text('Your team sent {sent} of {needed} match '
                                'forms at this event.')
                            .replaceAll('{sent}', '${error.teamForms}')
                            .replaceAll('{needed}', '${error.needed}'),
                      ),
                    ],
                  ),
                );
              }
              if (snapshot.hasError) {
                return EmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load the forms of all teams.',
                  message: error is StateError ? error.message : null,
                  action: FilledButton.icon(
                    onPressed: () =>
                        setState(() => _loadAllTeams(comp.id, refresh: true)),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () async {
                  final load = _loadAllTeams(comp.id, refresh: true);
                  setState(() {});
                  await load.then((_) {}, onError: (_) {});
                },
                child: _analysis(
                  comp,
                  snapshot.data?.entries ?? const [],
                  savedAt: snapshot.data?.savedCopy == true
                      ? snapshot.data?.updatedAt
                      : null,
                ),
              );
            },
          )
        : ListenableBuilder(
            listenable: Listenable.merge(
                [DataRepository.instance, FormLibrary.instance]),
            builder: (context, _) =>
                _analysis(comp, DataRepository.instance.scouting),
          );
    return Column(children: [header, Expanded(child: body)]);
  }

  static String _savedTime(DateTime at) {
    final local = at.toLocal();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${two(local.hour)}:${two(local.minute)}';
    return local.year == now.year &&
            local.month == now.month &&
            local.day == now.day
        ? time
        : '${local.day}/${local.month} $time';
  }

  /// [savedAt]: the forms are the copy saved on the device at that time
  /// (no connection).
  Widget _analysis(
    CompetitionInfo comp,
    List<ScoutingEntry> forms, {
    DateTime? savedAt,
  }) {
    final standings = AnalyticsService.computeTeamStandings(
      competition: comp,
      scoutingEntries: forms,
      superEntries: DataRepository.instance.superScouting,
      // The questions only our team asks are in our own forms.
      form: FormLibrary.instance.dataForm(comp.id, own: !_allTeams),
    );
    // Nothing scouted yet: one message instead of an empty list.
    if (standings.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 40),
          EmptyState(
            icon: Icons.bar_chart_rounded,
            title: 'No scouting data yet',
            message: 'The teams appear here after the '
                'first match forms are submitted.',
          ),
        ],
      );
    }
    final formCount =
        forms.where((e) => e.competition == comp.id && !e.isPractice).length;
    final source = LocaleService.instance
        .text(_allTeams
            ? '{teams} teams, from {forms} match forms by the scouts of every team.'
            : '{teams} teams, from {forms} match forms by our scouts.')
        .replaceAll('{teams}', '${standings.length}')
        .replaceAll('{forms}', '$formCount');
    return TeamNumbersView(
      key: ValueKey('${comp.id}-$_allTeams'),
      competition: comp,
      standings: standings,
      choice: _choice,
      source: savedAt == null
          ? source
          : '$source ${LocaleService.instance.text('No connection. Saved copy from {time}.').replaceAll('{time}', _savedTime(savedAt))}',
    );
  }
}
