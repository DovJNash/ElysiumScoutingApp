import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/team_model.dart';
import 'auth_service.dart';
import 'current_event.dart';
import 'data_repository.dart';
import 'match_assignment_service.dart';
import 'nexus_service.dart';
import 'schedule_service.dart';
import 'tba_service.dart';
import '../models/match_title.dart';
import 'team_rpc.dart';

/// A match assigned to this account that is starting now.
class MatchReminder {
  final MatchAssignment assignment;
  final CompetitionInfo competition;

  /// "Qualification 12".
  final String matchTitle;

  /// When the match should start (Nexus estimate, else the TBA schedule).
  final DateTime? startsAt;

  const MatchReminder({
    required this.assignment,
    required this.competition,
    required this.matchTitle,
    this.startsAt,
  });

  String get key => _keyOf(assignment);
}

String _keyOf(MatchAssignment a) =>
    '${a.competitionId}|${a.kind}|${a.matchLevel}|${a.setNumber}|'
    '${a.matchNumber}|${a.teamNumber}';

/// Watches the match schedule (live from Nexus when the event uses it, else
/// The Blue Alliance) and tells the app when a match assigned to this
/// account is about to start, so the scouter is asked to begin scouting it.
class MatchReminderService extends ChangeNotifier {
  MatchReminderService._();
  static final instance = MatchReminderService._();

  /// How long before the start the scouter is asked, and until when after it.
  static const before = Duration(minutes: 2);
  static const after = Duration(minutes: 4);

  Timer? _timer;
  MatchReminder? _due;
  final Set<String> _handled = {};
  List<MatchAssignment> _assignments = [];
  DateTime? _assignmentsAt;
  List<TbaMatch> _schedule = [];
  String? _scheduleEvent;
  DateTime? _scheduleAt;
  bool _checking = false;

  /// The match to start now (null: nothing to do). Its form may have been sent
  /// since the last check, by someone who did not wait for the reminder.
  MatchReminder? get due {
    final due = _due;
    final user = AuthService.instance.currentUser;
    if (due == null || user == null) return null;
    return alreadyScouted(due.assignment, user.id) ? null : due;
  }

  void start() {
    if (_timer != null) return;
    // A changed schedule is read again at the next check (V1.4.4).
    ScheduleService.instance.changed.addListener(() => _scheduleAt = null);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => check());
    check();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _due = null;
    _handled.clear();
    _assignments = [];
    _assignmentsAt = null;
    _schedule = [];
    _scheduleEvent = null;
    _scheduleAt = null;
  }

  /// The scouter answered the reminder (start or later): do not ask again.
  void dismiss(MatchReminder reminder) {
    _handled.add(reminder.key);
    if (_due?.key == reminder.key) {
      _due = null;
      notifyListeners();
    }
  }

  Future<void> check() async {
    if (_checking) return;
    _checking = true;
    try {
      final next = await _find();
      if (next?.key != _due?.key) {
        _due = next;
        notifyListeners();
      }
    } catch (_) {
      // Offline or no schedule: try again on the next tick.
    } finally {
      _checking = false;
    }
  }

  Future<MatchReminder?> _find() async {
    final user = AuthService.instance.currentUser;
    final event = CurrentEvent.instance.competition;
    if (user == null || event == null) return null;

    final now = DateTime.now();
    if (_assignmentsAt == null ||
        now.difference(_assignmentsAt!) > const Duration(minutes: 2)) {
      _assignments =
          await MatchAssignmentService.instance.loadMine(refresh: true);
      _assignmentsAt = now;
    }
    final mine = _assignments
        .where(
            (a) => a.competitionId == event.id && !_handled.contains(_keyOf(a)))
        .toList();
    if (mine.isEmpty) return null;

    if (_scheduleEvent != event.id ||
        _scheduleAt == null ||
        now.difference(_scheduleAt!) > const Duration(minutes: 5)) {
      try {
        _schedule = await ScheduleService.instance.matchesFor(event.id);
      } catch (_) {
        _schedule = await ScheduleService.instance.cachedMatchesFor(event.id);
      }
      _scheduleEvent = event.id;
      _scheduleAt = now;
    }
    final schedule = _schedule;
    final live = await NexusService.instance.matchesFor(event.id);

    MatchReminder? best;
    for (final a in mine) {
      if (alreadyScouted(a, user.id)) continue;
      NexusMatch? nexus;
      for (final m in live ?? const <NexusMatch>[]) {
        if (m.matches(a.matchLevel, a.setNumber, a.matchNumber)) nexus = m;
      }
      TbaMatch? tba;
      for (final m in schedule) {
        if (m.matchLevel == a.matchLevel &&
            m.setNumber == a.setNumber &&
            m.matchNumber == a.matchNumber) {
          tba = m;
        }
      }
      if (tba?.wasPlayed ?? false) continue;
      final startsAt = liveStart(nexus, tba);
      if (startsAt == null || !now.isBefore(startsAt.add(after))) continue;
      // Ask 2 minutes before the start, or as soon as the robots are on
      // deck (Nexus keeps "On field" on old matches, hence the time check).
      final dueNow = !now.isBefore(startsAt.subtract(before)) ||
          (nexus?.isOnFieldOrDeck == true &&
              !now.isBefore(startsAt.subtract(const Duration(minutes: 15))));
      if (!dueNow) continue;
      final reminder = MatchReminder(
        assignment: a,
        competition: event,
        matchTitle: tba?.title ??
            fullMatchTitle(a.matchLevel, a.setNumber, a.matchNumber),
        startsAt: startsAt,
      );
      if (best == null ||
          best.startsAt == null ||
          startsAt.isBefore(best.startsAt!)) {
        best = reminder;
      }
    }
    return best;
  }

  /// Whether this account sent (or saved) the form of [a].
  static bool alreadyScouted(MatchAssignment a, String userId) {
    final repo = DataRepository.instance;
    if (a.isSuper) {
      // FTC has no Super Scouting questions yet: there is no form to open.
      if (isFtcAccount) return true;
      return repo.superScouting.any(
        (e) =>
            e.scouterId == userId &&
            e.competition == a.competitionId &&
            (!a.hasTeam || e.teamNum == a.teamNumber) &&
            e.isForMatch(
              matchLevel: a.matchLevel,
              matchSet: a.setNumber,
              matchNumber: a.matchNumber,
            ),
      );
    }
    return repo.scouting.any(
      (e) =>
          e.scouterId == userId &&
          e.competition == a.competitionId &&
          e.matchNum == a.matchNumber &&
          e.matchLevel == a.matchLevel &&
          e.matchSet == a.setNumber &&
          (!a.hasTeam || e.teamNum == a.teamNumber),
    );
  }
}
