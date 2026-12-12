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
    await _firstLoad;
    final today = DateTime.now();
    for (final year in CompetitionRepository.seasons) {
      List<TbaEvent> events;
      try {
        events = await TbaService.instance.israeliEvents(year: year);
      } catch (_) {
        events = await TbaService.instance.cachedIsraeliEvents(year: year);
      }
      final live = events.where((e) => e.isOn(today)).firstOrNull;
      if (live != null) {
        if (_competition?.id != live.key) await openById(live.key);
        return;
      }
    }
  }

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
        await setYear(year);
        found = _competitions.where((c) => c.id == id).firstOrNull;
      }
    }
    if (found == null) return false;
    await select(found);
    return true;
  }

  /// Loads the events of [year] again and keeps the chosen one.
  Future<void> reload() async {
    final token = ++_loadToken;
    final year = _year;
    _loading = true;
    notifyListeners();
    List<CompetitionInfo> list;
    var failed = false;
    try {
      list = await CompetitionRepository.loadCompetitions(year: year);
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
  }

  /// The season [_competitions] was loaded for.
  int? _listYear;

  Future<void> setYear(int year) async {
    if (year == _year) return;
    _year = year;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_yearKey, year);
    } catch (_) {}
    await reload();
  }

  Future<void> select(CompetitionInfo? competition) async {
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
    _competition = current;
    _loaded = true;
    notifyListeners();
  }
}
