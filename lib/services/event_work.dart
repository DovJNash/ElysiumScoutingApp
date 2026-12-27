import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/user_model.dart';
import 'auth_service.dart';
import 'data_repository.dart';
import 'event_now.dart';
import 'match_assignment_service.dart';
import 'team_rpc.dart';

/// What one person of the team has to scout.
class PersonAssignment {
  final String personId;
  final String person;
  final MatchAssignment assignment;
  const PersonAssignment(this.personId, this.person, this.assignment);
}

/// Who scouts what at the current event (V2.3), for the home screens: this
/// account's matches, and for Leaders those of the whole team.
class EventWork extends ChangeNotifier {
  EventWork._();
  static final EventWork instance = EventWork._();

  String? _event;
  String? _user;
  List<MatchAssignment> _mine = const [];
  List<PersonAssignment> _team = const [];
  Timer? _timer;
  int _watchers = 0;

  /// A test gave the assignments: nothing is loaded.
  bool _forTests = false;

  /// The assignments were read, from the device or the server.
  bool loaded = false;

  /// This account's matches at the event.
  List<MatchAssignment> get mine => _mine;

  /// The matches of everyone in the team (Leaders).
  List<PersonAssignment> get team => _team;

  Future<void> open(String event) async {
    if (_forTests) return;
    final user = AuthService.instance.currentUser;
    if (user == null) return;
    final first = _event != event || _user != user.id;
    if (first) {
      _event = event;
      _user = user.id;
      _mine = const [];
      _team = const [];
      loaded = false;
    }
    await Future.wait([
      _loadMine(event, saved: first),
      if (user.role == UserRole.leader) _loadTeam(event, user.teamNumber),
    ]);
  }

  Future<void> _loadMine(String event, {required bool saved}) async {
    // What is on the device shows at once.
    for (final refresh in [if (saved) false, true]) {
      try {
        final all =
            await MatchAssignmentService.instance.loadMine(refresh: refresh);
        if (_event != event) return;
        _mine = [
          for (final a in all)
            if (a.competitionId == event) a,
        ];
      } catch (_) {
        if (_event != event || !refresh) continue;
      }
      loaded = true;
      notifyListeners();
    }
  }

  Future<void> _loadTeam(String event, int own) async {
    final prefs = await SharedPreferences.getInstance();
    // The same copy as the assignments overview of the Event section.
    final key = 'assignment_overview_v2_$event';
    if (_team.isEmpty) {
      try {
        _setTeam(event, json.decode(prefs.getString(key)!) as List, own);
      } catch (_) {}
    }
    try {
      final rows = await MatchAssignmentService.instance.overview(event);
      await prefs.setString(key, json.encode(rows));
      _setTeam(event, rows, own);
    } catch (_) {}
  }

  void _setTeam(String event, List rows, int own) {
    if (_event != event) return;
    _team = [
      for (final row in rows)
        // Scouts of other teams send their forms to their own team.
        if (row is Map &&
            ((row['scout_team'] as num?)?.toInt() ?? own) == own &&
            row['assigned_to'] != null)
          PersonAssignment(
            '${row['assigned_to']}',
            '${row['user_name'] ?? ''}',
            MatchAssignment.fromMap({...row, 'competition_id': event}),
          ),
    ];
    notifyListeners();
  }

  /// While a home screen is open, new assignments show up by themselves.
  void watch() {
    _watchers++;
    _timer ??= Timer.periodic(const Duration(seconds: 60), (_) {
      if (_event case final event?) unawaited(open(event));
    });
  }

  void unwatch() {
    if (--_watchers > 0) return;
    _watchers = 0;
    _timer?.cancel();
    _timer = null;
  }

  // ---------------------------------------------------------- what is left

  /// [person] sent the form of this match and robot.
  static bool isSent(MatchAssignment a, String person) {
    final repo = DataRepository.instance;
    bool robot(int team) => !a.hasTeam || team == a.teamNumber;
    return a.isSuper
        ? repo.superScouting.any((e) =>
            e.scouterId == person &&
            e.competition == a.competitionId &&
            robot(e.teamNum) &&
            e.isForMatch(
              matchLevel: a.matchLevel,
              matchSet: a.setNumber,
              matchNumber: a.matchNumber,
            ))
        : repo.scouting.any((e) =>
            e.scouterId == person &&
            e.competition == a.competitionId &&
            robot(e.teamNum) &&
            e.matchLevel == a.matchLevel &&
            e.matchSet == a.setNumber &&
            e.matchNum == a.matchNumber);
  }

  static const _levels = ['pm', 'qm', 'ef', 'qf', 'sf', 'f'];

  /// The order of the matches on the field.
  static int byMatch(MatchAssignment a, MatchAssignment b) {
    final level =
        _levels.indexOf(a.matchLevel).compareTo(_levels.indexOf(b.matchLevel));
    if (level != 0) return level;
    // Double elimination: every playoff match is its own set.
    final set = a.setNumber.compareTo(b.setNumber);
    return set != 0 ? set : a.matchNumber.compareTo(b.matchNumber);
  }

  static bool _isOver(MatchAssignment a, DateTime? now) => EventMatches.instance
      .isOver(a.matchLevel, a.setNumber, a.matchNumber, now: now);

  /// My matches that are still to come, the next one first.
  List<MatchAssignment> upcoming({DateTime? now}) {
    final me = AuthService.instance.currentUser?.id ?? '';
    return [
      for (final a in _mine)
        if (!_isOver(a, now) && !isSent(a, me)) a,
    ]..sort(byMatch);
  }

  /// My matches that were played, without a form from me. Practice matches
  /// do not count.
  List<MatchAssignment> late({DateTime? now}) {
    final me = AuthService.instance.currentUser?.id ?? '';
    return [
      for (final a in _mine)
        if (a.matchLevel != 'pm' && _isOver(a, now) && !isSent(a, me)) a,
    ]..sort(byMatch);
  }

  int get sent {
    final me = AuthService.instance.currentUser?.id ?? '';
    return _mine.where((a) => isSent(a, me)).length;
  }

  /// Who in the team did not send the form of a match that was played: the
  /// people with the most missing forms first.
  List<({String person, List<MatchAssignment> matches})> missing(
      {DateTime? now}) {
    final byPerson = <String, List<PersonAssignment>>{};
    for (final p in _team) {
      if (p.assignment.matchLevel == 'pm' ||
          !_isOver(p.assignment, now) ||
          // FTC has no Super Scouting questions yet: nothing to send.
          (isFtcAccount && p.assignment.isSuper) ||
          isSent(p.assignment, p.personId)) {
        continue;
      }
      byPerson.putIfAbsent(p.personId, () => []).add(p);
    }
    return [
      for (final rows in byPerson.values)
        (
          person: rows.first.person,
          matches: [for (final r in rows) r.assignment]..sort(byMatch),
        ),
    ]..sort((a, b) {
        final count = b.matches.length.compareTo(a.matches.length);
        return count != 0
            ? count
            : a.person.toLowerCase().compareTo(b.person.toLowerCase());
      });
  }

  @visibleForTesting
  void debugSet(String event,
      {List<MatchAssignment> mine = const [],
      List<PersonAssignment> team = const []}) {
    _forTests = true;
    _event = event;
    _mine = mine;
    _team = team;
    loaded = true;
    notifyListeners();
  }
}
