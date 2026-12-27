import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/scouting_entry.dart';
import '../models/team_model.dart';
import 'all_teams_data_service.dart';
import 'analytics_service.dart';
import 'auth_service.dart';
import 'data_repository.dart';
import 'form_library.dart';
import 'nexus_service.dart';
import 'schedule_service.dart';
import 'tba_service.dart';

/// The matches of the current event with their live times (V2.3), for the
/// home screens and the match plan. The saved schedule shows at once; the
/// times are asked again while a screen shows them.
class EventMatches extends ChangeNotifier {
  EventMatches._() {
    ScheduleService.instance.changed.addListener(() => _load(_event));
    TbaService.instance.refreshTick.addListener(() => _load(_event));
  }
  static final EventMatches instance = EventMatches._();

  String? _event;
  List<TbaMatch> _matches = const [];
  List<NexusMatch> _live = const [];
  Timer? _timer;
  int _watchers = 0;

  /// A test gave the matches: nothing is loaded.
  bool _forTests = false;

  /// The schedule was read (from the device or the server).
  bool loaded = false;

  List<TbaMatch> get matches => _matches;

  /// The event the matches belong to.
  String? get event => _event;

  Future<void> open(String event) async {
    if (_forTests) return;
    if (_event != event) {
      _event = event;
      _matches = const [];
      _live = const [];
      loaded = false;
      try {
        final saved = await ScheduleService.instance.cachedMatchesFor(event);
        if (_event == event && saved.isNotEmpty) {
          _matches = saved;
          loaded = true;
          notifyListeners();
        }
      } catch (_) {}
    }
    await _load(event);
  }

  Future<void> _load(String? event) async {
    if (event == null || event != _event || _forTests) return;
    try {
      final fresh = await ScheduleService.instance.matchesFor(event);
      if (_event != event) return;
      _matches = fresh;
    } catch (_) {}
    if (_event != event) return;
    loaded = true;
    notifyListeners();
    await _loadTimes();
  }

  Future<void> _loadTimes() async {
    final event = _event;
    if (event == null || _forTests) return;
    try {
      final live = await NexusService.instance.matchesFor(event);
      if (_event != event || live == null) return;
      _live = live;
      notifyListeners();
    } catch (_) {}
  }

  void watch() {
    _watchers++;
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => _loadTimes());
  }

  void unwatch() {
    if (--_watchers > 0) return;
    _watchers = 0;
    _timer?.cancel();
    _timer = null;
  }

  NexusMatch? liveOf(String level, int set, int number) =>
      _live.where((m) => m.matches(level, set, number)).firstOrNull;

  TbaMatch? find(String level, int set, int number) => _matches
      .where((m) =>
          m.matchLevel == level &&
          m.setNumber == set &&
          m.matchNumber == number)
      .firstOrNull;

  /// When a match starts: the live estimate, or the schedule.
  DateTime? startOf(String level, int set, int number) =>
      liveOf(level, set, number)?.startTime ??
      find(level, set, number)?.shownTime;

  /// The match was played: it has a score, or it surely ended. Without live
  /// times the event may be a little behind its schedule. A match without a
  /// time (a competition a Leader made) is over once it was scouted, or a
  /// match after it was played.
  bool isOver(String level, int set, int number, {DateTime? now}) {
    now ??= DateTime.now();
    final ended = _ended(level, set, number, now);
    if (ended != null) return ended;
    final at = _matches.indexWhere((m) =>
        m.matchLevel == level && m.setNumber == set && m.matchNumber == number);
    return at >= 0 && at <= _lastPlayed(now);
  }

  /// null: it has no score and no time.
  bool? _ended(String level, int set, int number, DateTime now) {
    if (find(level, set, number)?.redScore != null) return true;
    final start = startOf(level, set, number);
    if (start == null) return null;
    final live = liveOf(level, set, number)?.startTime != null;
    return now.isAfter(start.add(Duration(minutes: live ? 8 : 15)));
  }

  (Object, Object, Object, int)? _playedFrom;
  int _played = -1;

  /// The place in [matches] of the last one that was played. Worked out again
  /// only when something changed, or after ten seconds.
  int _lastPlayed(DateTime now) {
    final forms = DataRepository.instance.scouting;
    final from = (_matches, _live, forms, now.millisecondsSinceEpoch ~/ 10000);
    if (from == _playedFrom) return _played;
    final scouted = {
      for (final f in forms)
        if (f.competition == _event) (f.matchLevel, f.matchSet, f.matchNum),
    };
    _playedFrom = from;
    return _played = _matches.lastIndexWhere((m) =>
        scouted.contains((m.matchLevel, m.setNumber, m.matchNumber)) ||
        _ended(m.matchLevel, m.setNumber, m.matchNumber, now) == true);
  }

  /// The matches [team] still has to play, in order.
  List<TbaMatch> upcomingOf(int team, {DateTime? now}) => [
        for (final m in _matches)
          if (m.allTeams.contains(team) &&
              !isOver(m.matchLevel, m.setNumber, m.matchNumber, now: now))
            m,
      ];

  @visibleForTesting
  void debugSet(String event, List<TbaMatch> matches,
      [List<NexusMatch> live = const []]) {
    _forTests = true;
    _event = event;
    _matches = matches;
    _live = live;
    loaded = true;
    notifyListeners();
  }
}

/// The numbers of every team at the current event (V2.3), for the pick list,
/// the match plan and the home screens: from the forms of every team as soon
/// as they are open to us, otherwise from the forms of our scouts.
class EventNumbers extends ChangeNotifier {
  EventNumbers._() {
    DataRepository.instance.addListener(_changed);
    FormLibrary.instance.addListener(_changed);
  }
  static final EventNumbers instance = EventNumbers._();

  CompetitionInfo? _event;
  int _team = 0;
  List<ScoutingEntry>? _everyone;
  List<TeamStandingSummary>? _standings;

  /// The numbers come from the forms of every team.
  bool get fromEveryTeam => _everyone != null;

  void _changed() {
    _standings = null;
    notifyListeners();
  }

  Future<void> open(CompetitionInfo event) async {
    final user = AuthService.instance.currentUser;
    if (user == null || !user.plansMatches) return;
    final team = user.teamNumber;
    if (_event?.id != event.id || _team != team) _everyone = null;
    if (!identical(_event, event) || _team != team) _standings = null;
    _event = event;
    _team = team;
    try {
      final data = await AllTeamsDataService.instance.load(event.id);
      if (_event?.id != event.id || _team != team) return;
      if (data.entries.isEmpty) return;
      _everyone = data.entries;
      _changed();
    } catch (_) {
      // Not open to us yet, or offline: our own forms.
    }
  }

  /// The forms the numbers come from. Ours count at once, also those that
  /// were not uploaded yet.
  List<ScoutingEntry> get forms {
    final event = _event?.id;
    final ours = [
      for (final e in DataRepository.instance.scouting)
        if (e.competition == event) e,
    ];
    final everyone = _everyone;
    if (everyone == null) return ours;
    final keys = {for (final e in ours) e.uniqueKey};
    return [
      ...ours,
      for (final e in everyone)
        if (!keys.contains(e.uniqueKey)) e,
    ];
  }

  List<TeamStandingSummary> get standings {
    final event = _event;
    if (event == null) return const [];
    return _standings ??= AnalyticsService.computeTeamStandings(
      competition: event,
      scoutingEntries: forms,
      superEntries: DataRepository.instance.superScouting,
      form: FormLibrary.instance.dataForm(event.id, own: !fromEveryTeam),
    );
  }

  TeamStandingSummary? of(int team) =>
      standings.where((t) => t.teamNum == team).firstOrNull;

  @visibleForTesting
  void debugOpen(CompetitionInfo event) {
    _event = event;
    _everyone = null;
    _changed();
  }
}
