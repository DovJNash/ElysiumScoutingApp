import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/team_model.dart';
import 'auth_service.dart';
import 'match_assignment_service.dart';
import 'tba_service.dart';
import 'ftc_data_service.dart';

/// The event (competition) the whole app is working on. It is chosen once,
/// from the event bar at the top, and every tab (scouting, data, schedule...)
/// uses it. Remembered on the device.
class CurrentEvent extends ChangeNotifier {
  CurrentEvent._();
  static final CurrentEvent instance = CurrentEvent._();

  static const _yearKey = 'elysium_current_event_year';
  static const _idKey = 'elysium_current_event_id';

  int _year = CompetitionRepository.seasons.last;
  List<CompetitionInfo> _competitions = [];
  CompetitionInfo? _competition;
  bool _loading = false;
  bool _loaded = false;
  String? _savedId;
  Future<void>? _firstLoad;
  int _loadToken = 0;

  int get year => _year;
  List<CompetitionInfo> get competitions => _competitions;
  CompetitionInfo? get competition => _competition;
  bool get loading => _loading;

  /// The name of a team of the open event ('' when it is not known).
  String teamName(int team) =>
      _competition?.teams.where((t) => t.number == team).firstOrNull?.ownName ??
      '';

  /// Whether [competitions] are the ones of [year] (while a newly chosen
  /// season still loads, they are the last season's).
  bool get listed => _listYear == _year && _competitions.isNotEmpty;

  /// True once the event list was loaded at least once.
  bool get loaded => _loaded;

  Future<void> initialize() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final year = prefs.getInt(_yearKey);
      if (year != null && CompetitionRepository.seasons.contains(year)) {
        _year = year;
      }
      _savedId = prefs.getString(_idKey);
    } catch (_) {}
    TbaService.instance.refreshTick.addListener(reload);
    // V2.1: FRC and FTC have different events. Signing in to (or out of)
    // the other program loads its events.
    _program = AuthService.instance.currentUser?.isFtc;
    AuthService.instance.addListener(_onAccountChanged);
    // Not awaited: the app opens right away and the bar fills in.
    _firstLoad = reload();
    _openLiveEvent();
  }

  bool? _program;

  void _onAccountChanged() {
    final program = AuthService.instance.currentUser?.isFtc;
    if (program == null || program == _program) return;
    _program = program;
    _competition = null;
    _competitions = [];
    _listYear = null;
    _loaded = false;
    _firstLoad = reload();
    _openLiveEvent();
  }

  /// The season an event key belongs to: TBA "2026isios" -> 2026, FTC
  /// "2627-ILSOM1" -> 2027.
  static int? yearOfKey(String id) {
    if (FtcDataService.isFtcEventKey(id)) {
      final end = int.tryParse(id.substring(2, 4));
      return end == null ? null : 2000 + end;
    }
    return int.tryParse(id.length >= 4 ? id.substring(0, 4) : '');
  }

  /// An Israeli event is happening today: open it when the app starts
  /// (event days are what the app is for).
  Future<void> _openLiveEvent() async {
    final program = _program;
    _chosen = false;
    await _firstLoad;
    final today = DateTime.now();
    // What is saved first, so it opens at once; then the newest lists.
    for (final saved in [true, false]) {
      for (final year in CompetitionRepository.seasons) {
        List<TbaEvent> events;
        try {
          events = saved
              ? await TbaService.instance.cachedIsraeliEvents(year: year)
              : await TbaService.instance.israeliEvents(year: year);
        } catch (_) {
          continue;
        }
        // Another account, or an event chosen by hand, in the meantime.
        if (program != _program || _chosen) return;
        final live = events.where((e) => e.isOn(today)).firstOrNull;
        if (live != null) {
          if (_competition?.id != live.key) await openById(live.key);
          return;
        }
      }
    }
  }

  /// An event or a season was chosen by hand since the app opened.
  bool _chosen = false;

  /// No event chosen yet but a Leader assigned matches: open the event of
  /// the first one, so a scouter starts on their to-do list.
  Future<void> pickFromAssignments() async {
    await _firstLoad;
    if (_competition != null) return;
    List<MatchAssignment> mine;
    try {
      mine = await MatchAssignmentService.instance.loadMine(refresh: true);
    } catch (_) {
      return;
    }
    if (mine.isEmpty || _competition != null) return;
    await openById(mine.first.competitionId);
  }

  /// Chooses the event with [id], switching to its season when it belongs to
  /// another one (event keys start with the year). False when not found.
  Future<bool> openById(String id) async {
    var found = _competitions.where((c) => c.id == id).firstOrNull;
    if (found == null) {
      final year = yearOfKey(id);
      if (year != null &&
          year != _year &&
          CompetitionRepository.seasons.contains(year)) {
        await _setYear(year);
        found = _competitions.where((c) => c.id == id).firstOrNull;
      }
    }
    if (found == null) return false;
    await _select(found);
    return true;
  }

  /// Loads the events of [year] again and keeps the chosen one.
  Future<void> reload() async {
    final token = ++_loadToken;
    final year = _year;
    _loading = true;
    notifyListeners();
    // Nothing to show yet for this season: the saved copy first.
    if (!listed) {
      try {
        final saved = await CompetitionRepository.savedCompetitions(year: year);
        if (token != _loadToken) return;
        if (saved.isNotEmpty) _showSaved(saved, year);
      } catch (_) {
        if (token != _loadToken) return;
      }
    }
    List<CompetitionInfo> list;
    var failed = false;
    try {
      list = _keepSame(
        await CompetitionRepository.loadCompetitions(year: year),
      );
    } catch (_) {
      failed = true;
      // Keep what is shown, unless it belongs to another season.
      list = _competitions
          .where((c) => _listYear == year || _listYear == null)
          .toList();
    }
    // A newer load (another season, a refresh) started meanwhile.
    if (token != _loadToken) return;
    final wanted = _competition?.id ?? _savedId;
    final found = list.where((c) => c.id == wanted).firstOrNull;
    _competitions = list;
    _listYear = year;
    // A failed load never closes the event that is open (and its form).
    if (found != null || !failed || _competition?.id != wanted) {
      _competition = found;
    }
    _loading = false;
    _loaded = true;
    notifyListeners();
    _refreshTeams();
  }

  void _showSaved(List<CompetitionInfo> saved, int year) {
    _competitions = saved;
    _listYear = year;
    final wanted = _competition?.id ?? _savedId;
    final found = saved.where((c) => c.id == wanted).firstOrNull;
    if (found != null) _competition = found;
    // An event missing here may still come from the server.
    if (found != null || wanted == null) _loaded = true;
    notifyListeners();
  }

  /// [list], with the events that did not change left as they are, so the
  /// screens showing one do not load it again.
  List<CompetitionInfo> _keepSame(List<CompetitionInfo> list) {
    final shown = {for (final c in _competitions) c.id: c};
    return [
      for (final c in list)
        if (shown[c.id] case final old? when old.sameAs(c)) old else c,
    ];
  }

  /// The FTC list comes with the saved teams of each event; the chosen one
  /// gets its newest teams here.
  Future<void> _refreshTeams() async {
    final event = _competition;
    if (event == null || !FtcDataService.isFtcEventKey(event.id)) return;
    try {
      final teams = await TbaService.instance.teamsAtEvent(event.id);
      final now = _competition;
      if (teams.isEmpty || now == null || now.id != event.id) return;
      final updated = CompetitionInfo(
        id: now.id,
        name: now.name,
        startDate: now.startDate,
        teams: [
          for (final t in teams)
            TeamInfo.fromTba(
              number: t.number,
              name: t.name,
              logoUrl: t.logoUrl,
            ),
        ],
      );
      if (updated.sameAs(now)) return;
      CompetitionRepository.updateEvent(updated);
      upsert(updated);
    } catch (_) {
      // No connection: the saved teams stay.
    }
  }

  /// The season [_competitions] was loaded for.
  int? _listYear;

  Future<void> setYear(int year) {
    _chosen = true;
    return _setYear(year);
  }

  Future<void> _setYear(int year) async {
    if (year == _year) return;
    _year = year;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_yearKey, year);
    } catch (_) {}
    await reload();
  }

  Future<void> select(CompetitionInfo? competition) {
    if (competition != null) _chosen = true;
    return _select(competition);
  }

  Future<void> _select(CompetitionInfo? competition) async {
    _competition = competition;
    _savedId = competition?.id;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (competition == null) {
        await prefs.remove(_idKey);
      } else {
        await prefs.setString(_idKey, competition.id);
      }
    } catch (_) {}
    _refreshTeams();
  }

  /// A competition was created or edited in the app: show it right away.
  void upsert(CompetitionInfo competition) {
    final exists = _competitions.any((c) => c.id == competition.id);
    _competitions = exists
        ? [
            for (final c in _competitions)
              c.id == competition.id ? competition : c
          ]
        : [..._competitions, competition];
    if (_competition?.id == competition.id) _competition = competition;
    notifyListeners();
  }

  void remove(String id) {
    _competitions = _competitions.where((c) => c.id != id).toList();
    if (_competition?.id == id) select(null);
    notifyListeners();
  }

  /// For tests.
  @visibleForTesting
  void debugSet(List<CompetitionInfo> competitions, CompetitionInfo? current) {
    _competitions = competitions;
    _listYear = null;
    _competition = current;
    _loaded = true;
    notifyListeners();
  }
}
