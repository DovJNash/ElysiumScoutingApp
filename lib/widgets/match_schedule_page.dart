import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/locale_service.dart';
import '../services/auth_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../services/match_assignment_service.dart';
import '../services/match13_service.dart';
import '../services/nexus_service.dart';
import '../services/ftc_data_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'localized_text.dart';
import 'event_bar.dart';
import 'alliance_text.dart';
import '../services/current_event.dart';

/// The match schedule of any season and any competition, for every role.
/// Matches assigned to the signed-in scouter are marked with their robot.
///
/// Leader-made competitions show their generated quals; a Leader can
/// generate (or regenerate) them here.
class MatchSchedulePage extends StatefulWidget {
  /// Show only this competition (the current event), with no pickers.
  final CompetitionInfo? competition;
  const MatchSchedulePage({super.key, this.competition});

  @override
  State<MatchSchedulePage> createState() => _MatchSchedulePageState();
}

class _MatchSchedulePageState extends State<MatchSchedulePage> {
  List<TbaEvent> _events = [];
  TbaEvent? _selectedEvent;
  final List<TbaMatch> _matches = [];
  final List<TbaTeam> _teams = [];
  List<MatchAssignment> _assignments = [];
  int _year = CurrentEvent.instance.year;
  bool _loadingEvents = true;
  bool _loading = false;
  bool _generating = false;
  Object? _error;

  /// Live times and status from Nexus (empty when the event does not use
  /// it). Read again every 30 seconds while the page is open.
  List<NexusMatch> _nexus = [];
  Timer? _nexusTimer;

  /// match13 predictions by match key (empty without match13).
  Map<String, Match13Prediction> _predictions = {};

  Future<void> _loadNexus() async {
    final event = _selectedEvent;
    if (event == null || CompetitionRepository.isCustom(event.key)) return;
    final live = await NexusService.instance.matchesFor(event.key);
    final predictions = await Match13Service.instance.predictions(event.key);
    if (!mounted || _selectedEvent?.key != event.key) return;
    setState(() {
      _nexus = live ?? const [];
      _predictions = predictions;
      // Matches Nexus just published (e.g. the practice schedule) appear
      // without reloading.
      if (live != null && !_loading) {
        final merged = ScheduleService.mergeSchedule(_matches, [
          for (final m in live)
            if (m.redTeams.isNotEmpty || m.blueTeams.isNotEmpty)
              m.toTbaMatch(event.key),
        ]);
        if (merged.length != _matches.length) {
          _matches
            ..clear()
            ..addAll(merged);
        }
      }
    });
  }

  NexusMatch? _nexusFor(TbaMatch match) {
    for (final m in _nexus) {
      if (m.matches(match.matchLevel, match.setNumber, match.matchNumber)) {
        return m;
      }
    }
    return null;
  }

  bool get _isLeader =>
      AuthService.instance.currentUser?.role == UserRole.leader;

  bool get _selectedIsCustom =>
      _selectedEvent != null &&
      CompetitionRepository.isCustom(_selectedEvent!.key);

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    ScheduleService.instance.changed.addListener(_onTbaRefreshed);
    _nexusTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (TickerMode.getNotifier(context).value) _loadNexus();
    });
    if (widget.competition != null) {
      _loadFixed();
    } else {
      _loadEvents();
    }
  }

  @override
  void didUpdateWidget(covariant MatchSchedulePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another event, or the same one edited (new teams get new quals).
    if (widget.competition != null &&
        widget.competition != oldWidget.competition) {
      _loadFixed();
    }
  }

  /// The current event only.
  Future<void> _loadFixed() async {
    final competition = widget.competition!;
    setState(() {
      _loadingEvents = false;
      _error = null;
    });
    // Not awaited: they only mark "your" matches.
    if (!_isLeader) _loadAssignments();
    final event = TbaEvent(key: competition.id, name: competition.name);
    _events = [event];
    await _load(event);
  }

  Future<void> _loadAssignments() async {
    try {
      final mine = await MatchAssignmentService.instance.loadMine();
      if (mounted) setState(() => _assignments = mine);
    } catch (_) {}
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    ScheduleService.instance.changed.removeListener(_onTbaRefreshed);
    _nexusTimer?.cancel();
    super.dispose();
  }

  /// "Refresh TBA data" button: keep the chosen competition, load it again.
  void _onTbaRefreshed() {
    if (!mounted) return;
    if (widget.competition != null) {
      _loadFixed();
    } else {
      _loadEvents(keepSelection: true);
    }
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
    for (final competition
        in await CompetitionRepository.customCompetitions()) {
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
      _error = loadError == null
          ? null
          : events.isNotEmpty
              ? 'No connection. Showing the events saved on this device.'
              : 'Could not load the competitions. Check your connection.';
      _loadingEvents = false;
    });
    if (_selectedEvent != null) {
      await _load(_selectedEvent!);
    }
  }

  /// Counts loads: only the latest one may show its result.
  int _loadToken = 0;

  Future<void> _load(TbaEvent event) async {
    final token = ++_loadToken;
    bool current() => mounted && token == _loadToken;
    // The same event again: its matches stay until the new ones are here.
    final again = _selectedEvent?.key == event.key && _matches.isNotEmpty;
    setState(() {
      _selectedEvent = event;
      _loading = !again;
      _error = null;
      if (again) return;
      _matches.clear();
      _teams.clear();
      _nexus = [];
    });
    _loadNexus();
    final custom = CompetitionRepository.isCustom(event.key);
    // First what is saved on the device, then the news from the internet.
    if (!again) {
      try {
        final matches =
            await ScheduleService.instance.cachedMatchesFor(event.key);
        final teams = custom
            ? const <TbaTeam>[]
            : await TbaService.instance.cachedTeams(event.key);
        if (current() && matches.isNotEmpty) {
          setState(() {
            _matches.addAll(matches);
            _teams.addAll(teams);
            _loading = false;
          });
        }
      } catch (_) {}
    }
    try {
      final matches = await ScheduleService.instance.matchesFor(event.key);
      final teams = custom
          ? const <TbaTeam>[]
          : await TbaService.instance.teamsAtEvent(event.key);
      if (current()) {
        setState(() {
          _matches
            ..clear()
            ..addAll(matches);
          _teams
            ..clear()
            ..addAll(teams);
        });
      }
    } catch (error) {
      final cachedMatches =
          await ScheduleService.instance.cachedMatchesFor(event.key);
      final cachedTeams = await TbaService.instance.cachedTeams(event.key);
      if (current()) {
        setState(() {
          _matches
            ..clear()
            ..addAll(cachedMatches);
          _teams
            ..clear()
            ..addAll(cachedTeams);
          _error = cachedMatches.isNotEmpty || cachedTeams.isNotEmpty
              ? 'No connection. Showing the schedule saved on this device.'
              : 'Could not load the schedule. Check your connection and pull down to try again.';
        });
      }
    } finally {
      if (current()) setState(() => _loading = false);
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

  @override
  Widget build(BuildContext context) {
    final busy = _loadingEvents || _loading || _generating;
    final hasSurrogates = _matches.any((m) => m.surrogateTeams.isNotEmpty);
    return Column(
      children: [
        if (widget.competition == null)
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
                  tooltip: LocaleService.instance.text('Refresh competitions'),
                  onPressed: busy ? null : _loadEvents,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
        if (_isLeader && _selectedIsCustom && !_loadingEvents && !_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: Elysium.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$_error',
                    style: const TextStyle(color: Elysium.warning),
                  ),
                ),
              ],
            ),
          ),
        if (hasSurrogates && !busy)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Text(
              '* surrogate: plays to fill the match, the result does not count for that team.',
              style: TextStyle(color: Elysium.mutedOf(context), fontSize: 12),
            ),
          ),
        if (_nexus.isNotEmpty && !busy)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              FtcDataService.isFtcEventKey(_selectedEvent?.key ?? '')
                  ? 'Live times from Nexus (ftc.nexus)'
                  : 'Live times from Nexus (frc.nexus)',
              style: TextStyle(color: Elysium.mutedOf(context), fontSize: 12),
            ),
          ),
        if (busy)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: _matches.isEmpty
                ? RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView(
                      children: [
                        const SizedBox(height: 40),
                        EmptyState(
                          icon: Icons.calendar_month_rounded,
                          title: _events.isEmpty
                              ? 'No competitions found'
                              : _selectedIsCustom
                                  ? 'No qualification matches yet'
                                  : 'The schedule is not out yet',
                          message: _events.isEmpty
                              ? null
                              : _selectedIsCustom
                                  ? (_isLeader
                                      ? 'Generate the quals with the button above.'
                                      : 'A Leader can generate them.')
                                  : 'It appears here as soon as the event '
                                      'publishes it. Pull down to check again.',
                        ),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: _matches.length,
                      separatorBuilder: (_, __) => const Divider(),
                      itemBuilder: (context, index) {
                        final match = _matches[index];
                        final mine = _mine(match);
                        final live = _nexusFor(match);
                        // Played: when it was played. Not yet: the live
                        // Nexus estimate, else the TBA schedule.
                        final startsAt = match.redScore != null
                            ? match.shownTime
                            : live?.startTime ?? match.scheduledAt;
                        // Nexus keeps "On field" on finished matches (and
                        // practice matches never get a score).
                        final over = startsAt != null &&
                            startsAt.isBefore(DateTime.now()
                                .subtract(const Duration(minutes: 15)));
                        final status = match.redScore == null && !over
                            ? (live?.status ?? '')
                            : '';
                        // match13's prediction, for matches not played yet.
                        final prediction = match.redScore == null
                            ? _predictions[match.key]
                            : null;
                        final dark =
                            Theme.of(context).brightness == Brightness.dark;
                        return Container(
                          color: mine == null
                              ? null
                              : Elysium.warning.fade(dark ? 0.10 : 0.07),
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      match.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),
                                  if (startsAt != null)
                                    material.Text(
                                      matchClock(startsAt),
                                      textDirection: TextDirection.ltr,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: Elysium.mutedOf(context),
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  if (match.redScore != null) ...[
                                    const SizedBox(width: 12),
                                    MatchScore(
                                      red: match.redScore!,
                                      blue: match.blueScore ?? 0,
                                    ),
                                  ],
                                ],
                              ),
                              if (status.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Text(
                                    status,
                                    style: const TextStyle(
                                      color: Elysium.primary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 3),
                              AllianceText(
                                red: match.redTeams,
                                blue: match.blueTeams,
                                surrogates: match.surrogateTeams,
                                highlight: mine?.hasTeam == true
                                    ? mine!.teamNumber
                                    : null,
                              ),
                              if (prediction != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: _PredictionLine(prediction),
                                ),
                              if (mine != null && mine.hasTeam)
                                Padding(
                                  padding: const EdgeInsets.only(top: 3),
                                  child: Text(
                                    mine.isSuper
                                        ? '${LocaleService.instance.text('Your robot (Super Scouting)')}: ${mine.teamNumber}'
                                        : '${LocaleService.instance.text('Your robot')}: ${mine.teamNumber}',
                                    style: const TextStyle(
                                      color: Elysium.warning,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
          ),
      ],
    );
  }

  Future<void> _reload() async {
    if (widget.competition != null) {
      await _loadFixed();
    } else if (_selectedEvent != null) {
      await _load(_selectedEvent!);
    } else {
      await _loadEvents();
    }
  }
}

/// "10:05", with the date when it is not today.
String matchClock(DateTime time) {
  final t = time.toLocal();
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(t.hour)}:${two(t.minute)}';
  return t.year == now.year && t.month == now.month && t.day == now.day
      ? clock
      : '${two(t.day)}/${two(t.month)} $clock';
}

/// Final score, red then blue, each in its alliance color.
class MatchScore extends StatelessWidget {
  final int red;
  final int blue;
  const MatchScore({super.key, required this.red, required this.blue});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const style = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 14,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    // Always red first, even in Hebrew.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$red',
            style: style.copyWith(
              color: dark ? AllianceText.redColorDark : AllianceText.redColor,
            ),
          ),
          Text(' – ', style: style.copyWith(color: Elysium.mutedOf(context))),
          Text(
            '$blue',
            style: style.copyWith(
              color: dark ? AllianceText.blueColorDark : AllianceText.blueColor,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Prediction: Red 68% · 158–117" (match13), in the favourite's colour.
class _PredictionLine extends StatelessWidget {
  final Match13Prediction prediction;
  const _PredictionLine(this.prediction);

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final red = prediction.redWinProb >= 0.5;
    final percent =
        ((red ? prediction.redWinProb : 1 - prediction.redWinProb) * 100)
            .round();
    final color = red ? const Color(0xFFD32F2F) : const Color(0xFF1E5BD8);
    return Row(
      children: [
        Icon(Icons.insights_rounded, size: 15, color: Elysium.mutedOf(context)),
        const SizedBox(width: 4),
        Flexible(
          child: material.Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 13, color: Elysium.mutedOf(context)),
              children: [
                TextSpan(text: '${t('Prediction')}: '),
                TextSpan(
                  text: '${t(red ? 'Red' : 'Blue')} \u2066$percent%\u2069',
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text: ' · \u2066${prediction.redScore.round()}–'
                      '${prediction.blueScore.round()}\u2069',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
