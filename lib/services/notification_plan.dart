import '../models/match_title.dart';
import 'match_assignment_service.dart';
import 'nexus_service.dart';
import 'tba_service.dart';

/// What to notify about, and in which words (V3.1.2). Nothing here touches the
/// phone or the server: that is [NotificationService].

/// How long before a match its reminder comes.
const reminderBefore = Duration(minutes: 10);

/// Android allows an app a limited number of alarms: only the next matches get
/// one, the others follow when these are over.
const maxReminders = 40;

/// A match that was reminded of and then moved by less than this is not
/// reminded of again (live times change by a minute all the time).
const _movedALot = Duration(minutes: 15);

/// "2026isios|qm_1_12": one match of an event, whatever is scouted in it.
String noticeKey(MatchAssignment a) => '${a.competitionId}|${a.matchKey}';

/// The number Android knows the reminder of a match by. The first thousand
/// are for the other notifications.
int noticeId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return 1000 + hash % 0x3fffffff;
}

/// The reminder of one match.
class MatchNotice {
  /// What this account scouts in the match (often one robot).
  final List<MatchAssignment> assignments;
  final DateTime startsAt;

  /// When to show it; null: now (the match starts in less than
  /// [reminderBefore]).
  final DateTime? showAt;

  /// The minutes to the start when it is shown.
  final int minutes;

  const MatchNotice({
    required this.assignments,
    required this.startsAt,
    required this.showAt,
    required this.minutes,
  });

  MatchAssignment get first => assignments.first;
  String get key => noticeKey(first);
}

TbaMatch? _find(List<TbaMatch>? matches, MatchAssignment a) => matches
    ?.where((m) =>
        m.matchLevel == a.matchLevel &&
        m.setNumber == a.setNumber &&
        m.matchNumber == a.matchNumber)
    .firstOrNull;

/// When the match of [a] starts: the live time of Nexus, else the schedule.
/// Null when it is not known.
DateTime? startOf(
  MatchAssignment a,
  Map<String, List<TbaMatch>> schedules, [
  Map<String, List<NexusMatch>> live = const {},
]) {
  final match = _find(schedules[a.competitionId], a);
  if (match?.playedAt != null) return match!.playedAt;
  final nexus = live[a.competitionId]
      ?.where((m) => m.matches(a.matchLevel, a.setNumber, a.matchNumber))
      .firstOrNull;
  return nexus?.startTime ?? match?.shownTime;
}

/// Whether the match of [a] started or was played already.
bool isOver(
  MatchAssignment a,
  Map<String, List<TbaMatch>> schedules,
  DateTime now, [
  Map<String, List<NexusMatch>> live = const {},
]) {
  final match = _find(schedules[a.competitionId], a);
  if (match?.playedAt != null || match?.redScore != null) return true;
  final start = startOf(a, schedules, live);
  return start != null && !start.isAfter(now);
}

/// The reminders of the next matches, first match first. [assignments] are
/// the ones without a form. [reminded] has the matches that already got their
/// reminder, with the start it was for.
List<MatchNotice> planReminders({
  required List<MatchAssignment> assignments,
  required Map<String, List<TbaMatch>> schedules,
  Map<String, List<NexusMatch>> live = const {},
  Map<String, DateTime> reminded = const {},
  required DateTime now,
  int limit = maxReminders,
}) {
  final byMatch = <String, List<MatchAssignment>>{};
  for (final a in assignments) {
    byMatch.putIfAbsent(noticeKey(a), () => []).add(a);
  }
  final notices = <MatchNotice>[];
  byMatch.forEach((key, mine) {
    final start = startOf(mine.first, schedules, live);
    if (start == null || isOver(mine.first, schedules, now, live)) return;
    final left = start.difference(now);
    if (left < const Duration(minutes: 1)) return;
    final before = reminded[key];
    if (before != null && start.difference(before) < _movedALot) return;
    // Too late for the 10 minutes (assigned just now, or the match was moved
    // forward): shown at once. The few seconds are for setting the alarm.
    final tooLate = left < reminderBefore + const Duration(seconds: 5);
    notices.add(MatchNotice(
      assignments: mine,
      startsAt: start,
      showAt: tooLate ? null : start.subtract(reminderBefore),
      minutes: tooLate
          ? (left.inSeconds / 60).round().clamp(1, reminderBefore.inMinutes)
          : reminderBefore.inMinutes,
    ));
  });
  notices.sort((a, b) => a.startsAt.compareTo(b.startsAt));
  return notices.take(limit).toList();
}

/// What changed in the assignments since the account was told about them.
class AssignmentNews {
  /// Matches that were added. 0 with [changed] false: nothing to say.
  final int added;

  /// Some were taken away or got another robot.
  final bool changed;

  const AssignmentNews({this.added = 0, this.changed = false});
  bool get isEmpty => added == 0 && !changed;
}

/// One assignment: the match, the robot and the form.
String assignmentKey(MatchAssignment a) =>
    '${noticeKey(a)}|${a.teamNumber}|${a.kind}';

/// Compares [now] with [told], the list the account knows (null: the first
/// list on this device, which is no news). Matches that are [over] never
/// count: nobody has to do anything about them.
AssignmentNews assignmentNews({
  required List<MatchAssignment>? told,
  required List<MatchAssignment> now,
  required bool Function(MatchAssignment) over,
}) {
  if (told == null) return const AssignmentNews();
  final before = told.map(assignmentKey).toSet();
  final after = now.map(assignmentKey).toSet();
  final added = {
    for (final a in now)
      if (!before.contains(assignmentKey(a)) && !over(a)) noticeKey(a),
  };
  final removed =
      told.any((a) => !after.contains(assignmentKey(a)) && !over(a));
  return AssignmentNews(added: added.length, changed: removed);
}

/// Whether an event is on, or starts in the next two days. The dates are like
/// "2026-12-06"; without a last day it takes three.
bool eventIsNear(String start, String end, DateTime now) {
  final first = DateTime.tryParse(start);
  if (first == null) return false;
  final last = DateTime.tryParse(end) ??
      DateTime(first.year, first.month, first.day + 2);
  final today = DateTime(now.year, now.month, now.day);
  return !today.isBefore(DateTime(first.year, first.month, first.day - 2)) &&
      !today.isAfter(last);
}

/// "Your match starts in 10 minutes", in the words of [t] (Hebrew says one
/// and two in another way).
String startsInText(int minutes, String Function(String) t) =>
    switch (minutes) {
      1 => t('Your match starts in 1 minute'),
      2 => t('Your match starts in 2 minutes'),
      _ => t('Your match starts in {n} minutes').replaceAll('{n}', '$minutes'),
    };

/// "You have 3 new matches to scout", or that the assignments changed.
String assignmentNewsText(AssignmentNews news, String Function(String) t) {
  if (news.changed) return t('Your assignments changed');
  return switch (news.added) {
    1 => t('You have 1 new match to scout'),
    2 => t('You have 2 new matches to scout'),
    _ =>
      t('You have {n} new matches to scout').replaceAll('{n}', '${news.added}'),
  };
}

/// "Qualification 12 · 14:30 · 1937 Elysium": the match and what to scout in
/// it. The time is still right when the phone was off and shows this late.
String noticeBody(
  MatchNotice notice,
  String Function(String) t,
  String Function(String event, int team) teamName,
) {
  final first = notice.first;
  final parts = <String>{
    for (final a in notice.assignments)
      if (a.hasTeam)
        // Kept together, so Hebrew does not turn the number and name around.
        '${a.isSuper ? '${t('Super')}: ' : ''}'
            '\u2068${'${a.teamNumber} ${teamName(a.competitionId, a.teamNumber)}'.trim()}\u2069'
      else if (a.isSuper)
        t('Super Scouting'),
  };
  String two(int n) => n.toString().padLeft(2, '0');
  final start = notice.startsAt.toLocal();
  return [
    t(fullMatchTitle(first.matchLevel, first.setNumber, first.matchNumber)),
    '\u2066${two(start.hour)}:${two(start.minute)}\u2069',
    ...parts,
  ].join(' · ');
}
