import 'package:flutter/material.dart' hide Text;

import '../models/form_file.dart';
import '../models/team_model.dart';
import '../services/app_navigation.dart';
import '../services/form_drafts.dart';
import '../services/locale_service.dart';
import '../services/team_rpc.dart';
import '../services/pit_map_service.dart';
import '../services/pit_scouting_service.dart';
import '../screens/scouter_home_screen.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'form_blocks.dart';
import 'pit_map_view.dart';
import 'pit_scouting_form.dart';
import 'question_form.dart';
import 'super_scouting_page.dart';
import 'team_picker.dart';

enum ScoutKind { match, superScouting, pit }

/// The "Scout" section: match scouting, Super Scouting and pit scouting for
/// the current event, switched with one control at the top. Each keeps its
/// place (and any half-filled form) when switching.
class ScoutHub extends StatefulWidget {
  final List<ScoutKind> kinds;
  final ScoutKind initial;

  const ScoutHub({
    super.key,
    this.kinds = ScoutKind.values,
    this.initial = ScoutKind.match,
  });

  /// The form type another screen wants to open (V2.3).
  static final ValueNotifier<ScoutKind?> request =
      ValueNotifier<ScoutKind?>(null);

  @override
  State<ScoutHub> createState() => _ScoutHubState();
}

class _ScoutHubState extends State<ScoutHub> {
  late ScoutKind _kind = widget.initial;
  late final Set<ScoutKind> _visited = {widget.initial};

  @override
  void initState() {
    super.initState();
    FormFocus.instance.addListener(_refresh);
    AppNavigation.scoutRequest.addListener(_onScoutRequest);
    ScoutHub.request.addListener(_onKindRequest);
    _onScoutRequest();
    // This section may open for the first time because of the request.
    if (ScoutHub.request.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onKindRequest());
    }
  }

  void _onKindRequest() {
    final kind = ScoutHub.request.value;
    if (kind == null || !mounted) return;
    ScoutHub.request.value = null;
    if (!widget.kinds.contains(kind) || kind == _kind) return;
    setState(() {
      _kind = kind;
      _visited.add(kind);
    });
  }

  @override
  void dispose() {
    FormFocus.instance.removeListener(_refresh);
    AppNavigation.scoutRequest.removeListener(_onScoutRequest);
    ScoutHub.request.removeListener(_onKindRequest);
    super.dispose();
  }

  /// "Start scouting" from the match reminder: show the right form type (the
  /// page itself opens the match).
  void _onScoutRequest() {
    final request = AppNavigation.scoutRequest.value;
    if (request == null || !mounted) return;
    final kind = request.isSuper ? ScoutKind.superScouting : ScoutKind.match;
    if (!widget.kinds.contains(kind) || kind == _kind) return;
    setState(() {
      _kind = kind;
      _visited.add(kind);
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static String _label(ScoutKind kind) => switch (kind) {
        ScoutKind.match => 'Match',
        ScoutKind.superScouting => 'Super',
        ScoutKind.pit => 'Pit',
      };

  Widget _page(ScoutKind kind) => WithCurrentEvent(
        prompt: 'Choose the competition you are scouting.',
        builder: (context, competition) => competition.notStarted()
            ? EventNotStarted(competition: competition)
            : switch (kind) {
                ScoutKind.match => ScouterHomeScreen(
                    embedded: true,
                    competition: competition,
                  ),
                ScoutKind.superScouting when isFtcAccount =>
                  const FormComingSoon(FormKind.superScouting),
                ScoutKind.pit when isFtcAccount =>
                  const FormComingSoon(FormKind.pit),
                ScoutKind.superScouting =>
                  SuperScoutingPage(competition: competition),
                ScoutKind.pit => PitScoutingTab(competition: competition),
              },
      );

  @override
  Widget build(BuildContext context) {
    final kinds = widget.kinds;
    final showSwitch = kinds.length > 1 && !FormFocus.instance.active;
    return Column(
      children: [
        if (showSwitch)
          TextTabs<ScoutKind>(
            tabs: [for (final kind in kinds) (kind, _label(kind))],
            selected: _kind,
            onSelected: (kind) => setState(() {
              _kind = kind;
              _visited.add(kind);
            }),
          ),
        Expanded(
          child: IndexedStack(
            index: kinds.indexOf(_kind),
            children: [
              for (final kind in kinds)
                TickerMode(
                  enabled: kind == _kind,
                  child: _visited.contains(kind)
                      ? _page(kind)
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// FTC's Super Scouting and Pit Scouting: they have their place, and their
/// questions come later (V3).
class FormComingSoon extends StatelessWidget {
  final FormKind kind;
  const FormComingSoon(this.kind, {super.key});

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: Icons.assignment_outlined,
        title: 'Coming soon',
        message: kind == FormKind.pit
            ? 'The questions of Pit Scouting will be added here.'
            : 'The questions of Super Scouting will be added here.',
      );
}

/// Instead of a form, for an event that is still ahead (V3).
class EventNotStarted extends StatelessWidget {
  final CompetitionInfo competition;
  const EventNotStarted({super.key, required this.competition});

  @override
  Widget build(BuildContext context) {
    final start = DateTime.parse(competition.startDate);
    return EmptyState(
      icon: Icons.event_rounded,
      title: 'This event has not started yet',
      message: LocaleService.instance
          .text('You can scout here from {date}.')
          .replaceAll('{date}',
              '\u2066${start.day}.${start.month}.${start.year}\u2069'),
      action: OutlinedButton(
        onPressed: () => showEventPicker(context),
        child: const Text('Choose another event'),
      ),
    );
  }
}

/// Pit scouting: choose a team of the event (on the Nexus pit map when the
/// event has one, V1.5, or from the list), then fill in its pit form.
class PitScoutingTab extends StatefulWidget {
  final CompetitionInfo competition;
  const PitScoutingTab({super.key, required this.competition});

  @override
  State<PitScoutingTab> createState() => _PitScoutingTabState();
}

class _PitScoutingTabState extends State<PitScoutingTab> {
  TeamInfo? _team;

  /// The unfinished form of a pit visit after a match (V1.5).
  FormDraft? _visit;
  PitMap? _map;
  bool _showList = false;

  @override
  void initState() {
    super.initState();
    _loadMap();
  }

  @override
  void didUpdateWidget(covariant PitScoutingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) {
      _team = null;
      _map = null;
      _loadMap();
    }
  }

  Future<void> _loadMap({bool refresh = false}) async {
    final id = widget.competition.id;
    final map = await PitMapService.instance.mapFor(id, refresh: refresh);
    if (!mounted || widget.competition.id != id) return;
    setState(() => _map = map);
  }

  /// The team of [number] as listed for the event (or unlisted).
  TeamInfo _teamInfo(int number) {
    for (final team in widget.competition.teams) {
      if (team.number == number) return team;
    }
    return TeamInfo.unlisted(number);
  }

  void _open(TeamInfo team) => setState(() {
        _team = team;
        _visit = null;
      });

  Widget _picker() {
    final list = TeamPicker(
      competition: widget.competition,
      accent: Elysium.primaryNow,
      onBack: null,
      onSelected: _open,
    );
    final unfinished = UnfinishedForms(
      kind: FormKind.pit,
      competition: widget.competition,
      onContinue: (draft) => setState(() {
        _team = _teamInfo(draft.team);
        _visit = draft.visit.isEmpty ? null : draft;
      }),
    );
    final map = _map;
    // A map without teams in its pits cannot be used to pick one.
    if (map == null || !map.hasTeams) {
      return Column(children: [unfinished, Expanded(child: list)]);
    }
    return Column(
      children: [
        unfinished,
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.map_outlined),
                  label: Text('Pit map'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.list_rounded),
                  label: Text('Team list'),
                ),
              ],
              selected: {_showList},
              onSelectionChanged: (v) => setState(() => _showList = v.first),
            ),
          ),
        ),
        Expanded(
          child: _showList
              ? list
              : ListenableBuilder(
                  listenable: PitScoutingService.instance,
                  builder: (context, _) {
                    final done = {
                      for (final e in PitScoutingService.instance.entries)
                        if (e.competition == widget.competition.id) e.teamNum,
                    };
                    return Column(
                      children: [
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            'Tap a team to fill in its pit form. Green: already done.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: PitMapView(
                              map: map,
                              done: done,
                              onTeam: (number) => _open(_teamInfo(number)),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Back to the team list, after asking (V2.3 keeps an unfinished form, so
  /// nothing is lost).
  Future<void> _leaveForm() async {
    final leave = keepsDrafts(FormKind.pit, widget.competition.id) ||
        await confirmDialog(
          context,
          title: 'Leave this form?',
          message: 'The answers you entered for this team will be lost.',
          confirmLabel: 'Leave',
        );
    if (leave && mounted) setState(() => _team = null);
  }

  @override
  Widget build(BuildContext context) {
    final team = _team;
    if (team == null) return _picker();
    return BackHandler(
      enabled: true,
      onBack: _leaveForm,
      child: FormFocusMarker(
        child: PitScoutingForm(
          key: ValueKey(
              '${widget.competition.id}_${team.number}_${_visit?.visit}'),
          competition: widget.competition,
          team: team,
          visitMatch: _visit?.visitTitle,
          visitTag: _visit?.visit ?? '',
          onBack: _leaveForm,
          onSubmitted: () => setState(() => _team = null),
        ),
      ),
    );
  }
}
