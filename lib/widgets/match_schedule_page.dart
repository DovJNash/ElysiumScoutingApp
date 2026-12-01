import 'package:flutter/material.dart' hide Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/locale_service.dart';
import '../services/auth_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../services/match_assignment_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'localized_text.dart';

/// The match schedule of any season and any competition, for every role.
/// Matches assigned to the signed-in scouter are marked with their robot.
///
/// Leader-made competitions show their generated quals; a Leader can
/// generate (or regenerate) them here.
class MatchSchedulePage extends StatefulWidget {
  const MatchSchedulePage({super.key});

  @override
  State<MatchSchedulePage> createState() => _MatchSchedulePageState();
}

class _MatchSchedulePageState extends State<MatchSchedulePage> {
  List<TbaEvent> _events = [];
  TbaEvent? _selectedEvent;
  final List<TbaMatch> _matches = [];
  final List<TbaTeam> _teams = [];
  List<MatchAssignment> _assignments = [];
  int _year = 2027;
  bool _loadingEvents = true;
  bool _loading = false;
  bool _generating = false;
  Object? _error;

  bool get _isLeader =>
      AuthService.instance.currentUser?.role == UserRole.leader;

  bool get _selectedIsCustom =>
      _selectedEvent != null &&
      CompetitionRepository.isCustom(_selectedEvent!.key);

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadEvents();
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    super.dispose();
  }

  /// "Refresh TBA data" button: keep the chosen competition, load it again.
  void _onTbaRefreshed() {
    if (mounted) _loadEvents(keepSelection: true);
  }

  /// The signed-in scouter's assignment for [match] (null if none).
  MatchAssignment? _mine(TbaMatch match) {
    final event = _selectedEvent;
    if (event == null) return null;
    for (final assignment in _assignments) {
      if (assignment.matches(
        competitionId: event.key,
        matchLevel: match.matchLevel,
        setNumber: match.setNumber,
        matchNumber: match.matchNumber,
      )) {
        return assignment;
      }
    }
    return null;
  }

  Future<void> _loadEvents({bool keepSelection = false}) async {
    final previous = keepSelection ? _selectedEvent?.key : null;
    setState(() {
      _loadingEvents = true;
      _error = null;
    });

    // The assignments only mark "your" matches; they never hide any.
    if (!_isLeader) {
      try {
        _assignments = await MatchAssignmentService.instance.loadMine(
          refresh: true,
        );
      } catch (_) {}
    }

    List<TbaEvent> events = [];
    Object? loadError;
    try {
      events = await TbaService.instance.israeliEvents(year: _year);
    } catch (error) {
      loadError = error;
      events = await TbaService.instance.cachedIsraeliEvents(year: _year);
    }
    if (events.isEmpty) {
      final competitions = await CompetitionRepository.loadCompetitions(
        year: _year,
      );
      events = competitions
          .map(
            (competition) =>
                TbaEvent(key: competition.id, name: competition.name),
          )
          .where((event) => event.key.startsWith('$_year'))
          .toList();
    }
    // Leader-made competitions (with their generated quals).
    final known = events.map((e) => e.key).toSet();
    for (final competition in await CompetitionRepository.customCompetitions()) {
      if (known.add(competition.id)) {
        events.add(TbaEvent(key: competition.id, name: competition.name));
      }
    }

    if (!mounted) return;
    final selected = events.where((e) => e.key == previous).firstOrNull ??
        (events.isEmpty ? null : events.first);
    setState(() {
      _events = events;
      _selectedEvent = selected;
      _error = loadError != null && events.isNotEmpty
          ? 'TBA is unavailable; showing cached events.'
          : loadError;
      _loadingEvents = false;
    });
    if (_selectedEvent != null) {
      await _load(_selectedEvent!);
    }
  }

  Future<void> _load(TbaEvent event) async {
    setState(() {
      _selectedEvent = event;
      _loading = true;
      _error = null;
      _matches.clear();
      _teams.clear();
    });
    final custom = CompetitionRepository.isCustom(event.key);
    try {
      final matches = await ScheduleService.instance.matchesFor(event.key);
      final teams = custom
          ? const <TbaTeam>[]
          : await TbaService.instance.teamsAtEvent(event.key);
      if (mounted) {
        setState(() {
          _matches.addAll(matches);
          _teams.addAll(teams);
        });
      }
    } catch (error) {
      final cachedMatches =
          await ScheduleService.instance.cachedMatchesFor(event.key);
      final cachedTeams = await TbaService.instance.cachedTeams(event.key);
      if (mounted) {
        setState(() {
          _matches
            ..clear()
            ..addAll(cachedMatches);
          _teams
            ..clear()
            ..addAll(cachedTeams);
          _error = cachedMatches.isNotEmpty || cachedTeams.isNotEmpty
              ? 'TBA is unavailable; showing any locally cached schedule data.'
              : error;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Leader: build a new random quals schedule for the chosen competition.
  Future<void> _generateQuals() async {
    final event = _selectedEvent;
    if (event == null || _generating) return;
    final competition = (await CompetitionRepository.customCompetitions())
        .where((c) => c.id == event.key)
        .firstOrNull;
    if (competition == null || !mounted) return;
    if (_matches.isNotEmpty) {
      final replace = await confirmDialog(
        context,
        title: 'Regenerate quals?',
        message: 'This replaces all ${_matches.length} qualification matches '
            'with a new random schedule and removes your team\'s quals '
            'assignments for this competition. Forms already submitted '
            'are kept.',
        confirmLabel: 'Regenerate',
      );
      if (!replace || !mounted) return;
    }
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final matches = await ScheduleService.instance.generateQuals(competition);
      if (!mounted) return;
      setState(() {
        _matches
          ..clear()
          ..addAll(matches);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${matches.length} qualification matches generated'),
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is PostgrestException
              ? error.message
              : error.toString().replaceFirst('Bad state: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  String _alliance(List<int> teams, List<int> surrogates) => teams.isEmpty
      ? '-'
      : teams
          .map((team) => surrogates.contains(team) ? '$team*' : '$team')
          .join(', ');

  @override
  Widget build(BuildContext context) {
    final busy = _loadingEvents || _loading || _generating;
    final hasSurrogates = _matches.any((m) => m.surrogateTeams.isNotEmpty);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              DropdownButton<int>(
                value: _year,
                items: CompetitionRepository.seasons
                    .map(
                      (year) =>
                          DropdownMenuItem(value: year, child: Text('$year')),
                    )
                    .toList(),
                onChanged: busy
                    ? null
                    : (year) {
                        if (year == null) return;
                        setState(() => _year = year);
                        _loadEvents();
                      },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<TbaEvent>(
                  value: _selectedEvent,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Competition'),
                  ),
                  hint: const Text('Choose an Israel event'),
                  items: _events
                      .map(
                        (event) => DropdownMenuItem(
                          value: event,
                          child: Text(event.label),
                        ),
                      )
                      .toList(),
                  onChanged: busy
                      ? null
                      : (event) {
                          if (event != null) _load(event);
                        },
                ),
              ),
              IconButton(
                tooltip: 'Refresh competitions',
                onPressed: busy ? null : _loadEvents,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
        if (_isLeader && _selectedIsCustom && !_loadingEvents && !_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _generating ? null : _generateQuals,
                icon: const Icon(Icons.shuffle_rounded),
                label: Text(
                  _generating
                      ? 'Generating quals...'
                      : _matches.isEmpty
                          ? 'Generate quals'
                          : 'Regenerate quals',
                ),
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Offline/cached data: $_error',
              style: const TextStyle(color: Elysium.warning),
            ),
          ),
        if (hasSurrogates && !busy)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              '* surrogate: plays to fill the match, the result does not count for that team.',
              style: TextStyle(color: Elysium.muted, fontSize: 12),
            ),
          ),
        if (busy)
          const LinearProgressIndicator()
        else
          Expanded(
            child: _matches.isEmpty
                ? Center(
                    child: Text(
                      _events.isEmpty
                          ? 'No Israel events found for this year.'
                          : _selectedIsCustom
                              ? 'No qualification matches generated yet.'
                              : _teams.isEmpty
                                  ? 'No schedule loaded'
                                  : '${_teams.length} teams loaded',
                      style: const TextStyle(color: Elysium.muted),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: _matches.length,
                    itemBuilder: (context, index) {
                      final match = _matches[index];
                      final mine = _mine(match);
                      return ElysiumCard(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: mine == null
                              ? null
                              : const Icon(
                                  Icons.star_rounded,
                                  color: Elysium.warning,
                                ),
                          title: Text(
                            match.title,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            'Red: ${_alliance(match.redTeams, match.surrogateTeams)}  •  '
                            'Blue: ${_alliance(match.blueTeams, match.surrogateTeams)}'
                            '${mine == null || !mine.hasTeam ? '' : mine.isSuper ? '\nYour robot (Super Scouting): ${mine.teamNumber}' : '\nYour robot: ${mine.teamNumber}'}',
                          ),
                          trailing: match.redScore == null
                              ? const Icon(Icons.schedule_rounded)
                              : Text(
                                  '${match.redScore}-${match.blueScore}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
          ),
      ],
    );
  }
}
