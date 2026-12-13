import '../services/locale_service.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/auth_service.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/match_assignment_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'form_customization_view.dart';
import 'home_button.dart';
import 'localized_text.dart';
import 'auto_assign_page.dart';
import 'clear_assignments_page.dart';
import 'shared_plan_page.dart';
import '../services/current_event.dart';

class LeaderOperationsPage extends StatefulWidget {
  const LeaderOperationsPage({super.key});

  @override
  State<LeaderOperationsPage> createState() => _LeaderOperationsPageState();
}

class _LeaderOperationsPageState extends State<LeaderOperationsPage> {
  final _password = TextEditingController();
  final _strategyCode = TextEditingController();
  final _leaderCode = TextEditingController();
  final _scouterCode = TextEditingController();
  List<TeamMember> _members = [];
  TeamMember? _member;
  List<TbaEvent> _events = [];
  TbaEvent? _event;
  List<TbaMatch> _matches = [];

  /// Assigned matches of the chosen member: match key -> assignment.
  Map<String, MatchAssignment> _assigned = {};

  /// People on each robot of each match, from every team using the app:
  /// "qm_1_12_1937" -> (match scouts, Super Scouts).
  Map<String, (int, int)> _robotCounts = {};

  /// What tapping a robot assigns to a Strategy member: the match form or
  /// the Super Scouting form. Scouters always get the match form.
  String _kind = MatchAssignment.scouting;
  int _year = CurrentEvent.instance.year;
  bool _savingCodes = false;
  bool _showPassword = false;
  bool _loadingMembers = true;
  bool _loadingEvents = false;
  bool _loadingMatches = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMembers();
    _loadEvents();
    ScheduleService.instance.changed.addListener(_loadMatches);
  }

  @override
  void dispose() {
    ScheduleService.instance.changed.removeListener(_loadMatches);
    _password.dispose();
    _strategyCode.dispose();
    _leaderCode.dispose();
    _scouterCode.dispose();
    super.dispose();
  }

  Future<void> _loadMembers() async {
    setState(() {
      _loadingMembers = true;
      _error = null;
    });
    try {
      final members = await MatchAssignmentService.instance.loadTeamMembers();
      if (!mounted) return;
      setState(() {
        _members = members;
        _member = members.isEmpty ? null : members.first;
        _loadingMembers = false;
      });
      if (_member != null) await _loadAssignedMatches();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loadingMembers = false;
      });
    }
  }

  Future<void> _loadEvents() async {
    setState(() {
      _loadingEvents = true;
      _error = null;
    });
    List<TbaEvent> events = [];
    Object? error;
    try {
      events = await TbaService.instance.israeliEvents(year: _year);
    } catch (e) {
      error = e;
      events = await TbaService.instance.cachedIsraeliEvents(year: _year);
    }
    // Leader-made competitions (generated quals) can be assigned too.
    final known = events.map((e) => e.key).toSet();
    for (final competition
        in await CompetitionRepository.customCompetitions()) {
      if (known.add(competition.id)) {
        events = [
          ...events,
          TbaEvent(key: competition.id, name: competition.name),
        ];
      }
    }
    if (!mounted) return;
    // Start on the event chosen in the app (else the first one).
    final chosen = CurrentEvent.instance.competition?.id;
    setState(() {
      _events = events;
      _event = events.where((e) => e.key == chosen).firstOrNull ??
          (events.isEmpty ? null : events.first);
      _loadingEvents = false;
      _error = error?.toString();
    });
    if (_event != null) await _loadMatches();
  }

  Future<void> _loadMatches() async {
    final event = _event;
    if (event == null) return;
    setState(() {
      _loadingMatches = true;
      _matches = [];
    });
    Object? error;
    List<TbaMatch> matches = [];
    try {
      matches = await ScheduleService.instance.matchesFor(event.key);
    } catch (e) {
      error = e;
      matches = await ScheduleService.instance.cachedMatchesFor(event.key);
    }
    if (!mounted) return;
    setState(() {
      _matches = matches;
      _loadingMatches = false;
      if (error != null) _error = error.toString();
    });
    await Future.wait([_loadAssignedMatches(), _loadRobotCounts()]);
  }

  Future<void> _loadRobotCounts() async {
    final event = _event;
    if (event == null) return;
    try {
      final rows =
          await MatchAssignmentService.instance.loadEventAssignments(event.key);
      final counts = <String, (int, int)>{};
      for (final row in rows) {
        final a = row.assignment;
        if (!a.hasTeam) continue;
        final key = '${a.matchKey}_${a.teamNumber}';
        final (scouts, supers) = counts[key] ?? (0, 0);
        counts[key] = a.isSuper ? (scouts, supers + 1) : (scouts + 1, supers);
      }
      if (mounted && _event?.key == event.key) {
        setState(() => _robotCounts = counts);
      }
    } catch (_) {
      // The counts are extra information: the screen works without them.
    }
  }

  Future<void> _openAutoAssign() async {
    final event = _event;
    if (event == null || _matches.isEmpty) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AutoAssignPage(
          event: event,
          matches: _matches,
          members: _members,
        ),
      ),
    );
    if (saved == true) {
      await Future.wait([_loadAssignedMatches(), _loadRobotCounts()]);
    }
  }

  /// The event's shared plan (V2.2.1 beta, FRC).
  Future<void> _openSharedPlan() async {
    final event = _event;
    if (event == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SharedPlanPage(
          event: event,
          matches: _matches,
          members: _members,
        ),
      ),
    );
    await Future.wait([_loadAssignedMatches(), _loadRobotCounts()]);
  }

  Future<void> _openClearAssignments() async {
    final event = _event;
    if (event == null || _matches.isEmpty) return;
    final cleared = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ClearAssignmentsPage(
          event: event,
          matches: _matches,
          members: _members,
        ),
      ),
    );
    if (cleared == true) {
      await Future.wait([_loadAssignedMatches(), _loadRobotCounts()]);
    }
  }

  Future<void> _loadAssignedMatches() async {
    final member = _member;
    final event = _event;
    if (member == null || event == null) return;
    try {
      final assignments = await MatchAssignmentService.instance.loadForMember(
        member,
      );
      if (!mounted) return;
      setState(() {
        _assigned = {
          for (final assignment in assignments)
            if (assignment.competitionId == event.key)
              _assignmentKey(assignment): assignment,
        };
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  String _assignmentKey(MatchAssignment assignment) =>
      '${assignment.competitionId}_${assignment.matchLevel}_'
      '${assignment.setNumber}_${assignment.matchNumber}';

  /// Strategy members and Leaders can be given Super Scouting (V1.4.4).
  bool get _canSuper =>
      _member?.role == UserRole.strategy || _member?.role == UserRole.leader;

  String get _effectiveKind => _canSuper ? _kind : MatchAssignment.scouting;

  MatchAssignment _asAssignment(TbaEvent event, TbaMatch match, int team) =>
      MatchAssignment(
        competitionId: event.key,
        matchLevel: match.matchLevel,
        setNumber: match.setNumber,
        matchNumber: match.matchNumber,
        teamNumber: team,
        kind: _effectiveKind,
      );

  /// Tapping a robot of the match assigns it to the chosen member (as match
  /// scouting or Super Scouting, see [_kind]); tapping the same robot with
  /// the same kind again removes the assignment.
  Future<void> _toggleTeam(TbaMatch match, int team) async {
    final member = _member;
    final event = _event;
    if (member == null || event == null) return;
    final assignment = _asAssignment(event, match, team);
    final key = _assignmentKey(assignment);
    final current = _assigned[key];
    final assign = current == null ||
        current.teamNumber != team ||
        current.kind != assignment.kind;
    setState(() => _error = null);
    try {
      await MatchAssignmentService.instance.setAssignment(
        member: member,
        assignment: assignment,
        assigned: assign,
      );
      if (mounted) {
        setState(() {
          if (assign) {
            _assigned[key] = assignment;
          } else {
            _assigned.remove(key);
          }
        });
        await _loadRobotCounts();
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  Future<void> _saveCodes() async {
    if (_savingCodes) return;
    setState(() {
      _savingCodes = true;
      _error = null;
    });
    try {
      await MatchAssignmentService.instance.updateTeamCodes(
        password: _password.text,
        strategyCode: _strategyCode.text,
        leaderCode: _leaderCode.text,
        scouterCode: _scouterCode.text,
      );
      _password.clear();
      _strategyCode.clear();
      _leaderCode.clear();
      _scouterCode.clear();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Team access codes updated')),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _savingCodes = false);
    }
  }

  /// FTC (V2.1): no Strategy role, and no forms to customize yet.
  bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: _ftc ? 2 : 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Leader tools'),
            actions: const [HomeButton()],
            bottom: TabBar(
              // The selected tab stays readable on the blue bar.
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorColor: Colors.white,
              labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              unselectedLabelStyle: TextStyle(fontSize: 12),
              tabs: [
                const Tab(
                  icon: Icon(Icons.key_rounded),
                  child: Text('Access codes'),
                ),
                const Tab(
                  icon: Icon(Icons.assignment_ind_rounded),
                  child: Text('Assignments'),
                ),
                if (!_ftc)
                  const Tab(
                    icon: Icon(Icons.tune_rounded),
                    child: Text('Form Customization'),
                  ),
              ],
            ),
          ),
          body: TabBarView(children: [
            _accessCodes(),
            _assignments(),
            if (!_ftc) const FormCustomizationView(),
          ]),
        ),
      );

  Widget _accessCodes() {
    final leader = AuthService.instance.currentUser!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ElysiumCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              material.Text(
                '${LocaleService.instance.text('Access codes of team')} '
                '\u2068${leader.teamNumber} ${leader.teamName}\u2069',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: !_showPassword,
                decoration: InputDecoration(
                  labelText: LocaleService.instance.text('Current password'),
                  suffixIcon: IconButton(
                    tooltip: LocaleService.instance.text(
                      _showPassword ? 'Hide password' : 'Show password',
                    ),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Leave a code empty to keep it. Scouters can only sign up once the Scouter code is set.',
                style: TextStyle(color: Elysium.mutedOf(context)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _scouterCode,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: LocaleService.instance.text('New Scouter code'),
                ),
              ),
              if (!_ftc) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _strategyCode,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text('New Strategy code'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _leaderCode,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                    labelText: LocaleService.instance.text('New Leader code')),
              ),
              const SizedBox(height: 14),
              ElevatedButton(
                onPressed: _savingCodes ? null : _saveCodes,
                child: Text(_savingCodes ? 'Saving...' : 'Update access codes'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Codes are stored only on the server and are never bundled in the app.',
        ),
        if (_error != null) _errorMessage(),
      ],
    );
  }

  Widget _assignments() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_loadingMembers)
          const LinearProgressIndicator()
        else if (_members.isEmpty)
          const Text(
            'No accounts of your team were found.',
          )
        else
          DropdownButtonFormField<TeamMember>(
            initialValue: _member,
            isExpanded: true,
            decoration: InputDecoration(
                labelText: LocaleService.instance.text('Team member')),
            items: _members
                .map(
                  (member) => DropdownMenuItem(
                    value: member,
                    child: material.Text(
                      '${member.name} • '
                      '${LocaleService.instance.text(member.role)}',
                    ),
                  ),
                )
                .toList(),
            onChanged: (member) async {
              setState(() => _member = member);
              await _loadAssignedMatches();
            },
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(_ftc ? 'Season' : 'Year'),
            const SizedBox(width: 12),
            DropdownButton<int>(
              value: _year,
              items: CompetitionRepository.seasons
                  .map(
                    (year) => DropdownMenuItem(
                      value: year,
                      // FTC seasons span two years: 2027 is "2026/27".
                      child: Text(_ftc ? '${year - 1}/${year % 100}' : '$year'),
                    ),
                  )
                  .toList(),
              onChanged: (year) {
                if (year == null) return;
                setState(() => _year = year);
                _loadEvents();
              },
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<TbaEvent>(
                initialValue: _event,
                isExpanded: true,
                decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Event')),
                items: _events
                    .map(
                      (event) => DropdownMenuItem(
                        value: event,
                        child: Text(
                          event.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _loadingEvents
                    ? null
                    : (event) {
                        setState(() => _event = event);
                        _loadMatches();
                      },
              ),
            ),
          ],
        ),
        if (_error != null) _errorMessage(),
        if (_loadingEvents || _loadingMatches)
          const LinearProgressIndicator()
        else if (_event == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No events are available for this season yet.'),
          )
        else if (_matches.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No matches found for this event.'),
          )
        else ...[
          const SizedBox(height: 10),
          if (_canSuper) ...[
            const Text(
              'This person can do match scouting or Super Scouting. Choose the type, then tap a robot.',
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: MatchAssignment.scouting,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Match scouting', maxLines: 1),
                  ),
                ),
                ButtonSegment(
                  value: MatchAssignment.superScouting,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Super Scouting', maxLines: 1),
                  ),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (value) =>
                  setState(() => _kind = value.first),
            ),
          ] else
            const Text(
              'Choose a match, then tap the robot this person should scout in it. Unassigned matches stay hidden from that account.',
            ),
          const SizedBox(height: 6),
          Text(
            'The number next to a robot: how many people, from all teams, already scout it in that match (match scouts + Super Scouts).',
            style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
          ),
          const SizedBox(height: 10),
          if (_members.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _openAutoAssign,
                  icon: const Icon(Icons.auto_fix_high_rounded),
                  label: const Text('Auto-assign'),
                ),
                OutlinedButton.icon(
                  onPressed: _openClearAssignments,
                  icon: const Icon(Icons.event_busy_rounded),
                  label: const Text('Clear future assignments'),
                ),
                if (!_ftc)
                  OutlinedButton.icon(
                    onPressed: _openSharedPlan,
                    icon: const Icon(Icons.groups_rounded),
                    label: const Text('Shared plan (beta)'),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          for (final match in _matches) _matchTile(match),
        ],
      ],
    );
  }

  Widget _matchTile(TbaMatch match) {
    final event = _event!;
    final key = _assignmentKey(_asAssignment(event, match, 0));
    final current = _assigned[key];
    final assigned = current?.teamNumber;
    final title = match.title;
    Widget alliance(String label, List<int> teams, Color color) => Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 44,
              child: Text(
                label,
                style: TextStyle(color: color, fontWeight: FontWeight.w700),
              ),
            ),
            for (final team in teams)
              ChoiceChip(
                label: material.Text(_chipLabel(match, team)),
                selected: assigned == team,
                showCheckmark: false,
                selectedColor: color,
                side: BorderSide(color: color),
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: assigned == team ? Colors.white : color,
                ),
                onSelected: (_) => _toggleTeam(match, team),
              ),
          ],
        );
    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (match.shownTime != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 10),
                  child: material.Text(
                    _clock(match.shownTime!),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: Elysium.mutedOf(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              if (current != null)
                Text(
                  current.hasTeam
                      ? current.isSuper
                          ? 'Super Scouts ${current.teamNumber}'
                          : 'Scouts ${current.teamNumber}'
                      : 'Assigned (no robot)',
                  style: const TextStyle(
                    color: Elysium.success,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          alliance('Red', match.redTeams, const Color(0xFFD32F2F)),
          const SizedBox(height: 6),
          alliance('Blue', match.blueTeams, const Color(0xFF1E5BD8)),
        ],
      ),
    );
  }

  /// "1937 · 2+1": the robot and how many people (all teams) scout it in
  /// [match]: match scouts + Super Scouts.
  String _chipLabel(TbaMatch match, int team) {
    final key =
        '${MatchAssignment.matchKeyOf(match.matchLevel, match.setNumber, match.matchNumber)}_$team';
    final (scouts, supers) = _robotCounts[key] ?? (0, 0);
    if (scouts == 0 && supers == 0) return '$team';
    return supers == 0
        ? '$team · \u2066$scouts\u2069'
        : '$team · \u2066$scouts+$supers\u2069';
  }

  /// "10:05", with the date when it is not today.
  static String _clock(DateTime time) {
    final t = time.toLocal();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final clock = '${two(t.hour)}:${two(t.minute)}';
    return t.year == now.year && t.month == now.month && t.day == now.day
        ? clock
        : '${two(t.day)}/${two(t.month)} $clock';
  }

  Widget _errorMessage() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(_error!, style: const TextStyle(color: Elysium.danger)),
      );
}
