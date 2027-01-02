import 'dart:async';
import 'package:flutter/material.dart' hide Text;
import '../models/scouting_entry.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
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
import 'pit_data_view.dart';
import 'super_forms_view.dart';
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

  /// 0 = match forms, 3 = Super Scouting, 1 = pit forms. The
  /// official ranking is in the Event section (V2.2.5).
  int _view = 0;

  /// Sorting, match and search of the teams list.
  final _choice = TeamListChoice();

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
            if (CompetitionRepository.seasons.length > 1) ...[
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
            ],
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
            _ => _scoutingView(comp),
          },
        ),
      ],
    );
  }

  /// The data analysis, from the match forms of this team.
  Widget _scoutingView(CompetitionInfo comp) {
    final isLeader = AuthService.instance.currentUser?.role == UserRole.leader;
    return Column(
      children: [
        if (isLeader)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(top: 6, end: 8),
              child: IconButton(
                tooltip: LocaleService.instance.text('Download data'),
                onPressed: () => showDataExportSheet(context, comp),
                icon: const Icon(Icons.download_rounded),
              ),
            ),
          ),
        Expanded(
          child: ListenableBuilder(
            listenable: Listenable.merge(
                [DataRepository.instance, FormLibrary.instance]),
            builder: (context, _) => MatchFormNumbers(
              competition: comp,
              forms: DataRepository.instance.scouting,
              choice: _choice,
            ),
          ),
        ),
      ],
    );
  }
}

/// The numbers of the teams at [competition], from [forms].
class MatchFormNumbers extends StatelessWidget {
  final CompetitionInfo competition;
  final List<ScoutingEntry> forms;
  final TeamListChoice choice;

  /// The forms are those of the teams that share, not only ours.
  final bool shared;

  /// The forms are the copy saved on the device at that time (no connection).
  final DateTime? savedAt;

  const MatchFormNumbers({
    super.key,
    required this.competition,
    required this.forms,
    required this.choice,
    this.shared = false,
    this.savedAt,
  });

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

  @override
  Widget build(BuildContext context) {
    final standings = AnalyticsService.computeTeamStandings(
      competition: competition,
      scoutingEntries: forms,
      superEntries: DataRepository.instance.superScouting,
      // The questions only our team asks are in our own forms.
      form: FormLibrary.instance.dataForm(competition.id, own: !shared),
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
    final t = LocaleService.instance.text;
    final formCount = forms
        .where((e) => e.competition == competition.id && !e.isPractice)
        .length;
    final source = t(shared
            ? '{teams} teams, from {forms} match forms by the scouts of every team.'
            : '{teams} teams, from {forms} match forms.')
        .replaceAll('{teams}', '${standings.length}')
        .replaceAll('{forms}', '$formCount');
    return TeamNumbersView(
      key: ValueKey('${competition.id}-$shared'),
      competition: competition,
      standings: standings,
      choice: choice,
      source: savedAt == null
          ? source
          : '$source ${t('No connection. Saved copy from {time}.').replaceAll('{time}', _savedTime(savedAt!))}',
    );
  }
}
