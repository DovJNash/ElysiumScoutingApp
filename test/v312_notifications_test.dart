import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/app_navigation.dart';
import 'package:frc_scouting_app/services/app_settings_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_assignment_service.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/services/notification_device.dart';
import 'package:frc_scouting_app/services/notification_plan.dart';
import 'package:frc_scouting_app/services/notification_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/notification_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const event = '2026test';

MatchAssignment mine(
  int match, {
  int team = 1937,
  String level = 'qm',
  String kind = MatchAssignment.scouting,
  String competition = event,
}) =>
    MatchAssignment(
      competitionId: competition,
      matchLevel: level,
      setNumber: 1,
      matchNumber: match,
      teamNumber: team,
      kind: kind,
    );

TbaMatch at(int match, DateTime? start, {String level = 'qm', int? score}) =>
    TbaMatch(
      key: '${event}_$level$match',
      competitionKey: event,
      matchLevel: level,
      matchNumber: match,
      setNumber: 1,
      redTeams: const [1937],
      blueTeams: const [254],
      scheduledAt: start,
      redScore: score,
      blueScore: score,
    );

NexusMatch live(int match, DateTime start) => NexusMatch(
      matchLevel: 'qm',
      setNumber: 1,
      matchNumber: match,
      label: 'Qualification $match',
      status: '',
      estimatedStartTime: start,
    );

/// A phone that writes down what it is told.
class PretendPhone implements NotificationDevice {
  final Map<int, (DateTime, String, String?)> alarms = {};
  final List<(int, String, String?)> shown = [];
  final Map<int, String?> payloads = {};
  final List<int> cancelled = [];
  int set = 0;
  int asked = 0;
  bool isAllowed = false;

  @override
  bool get checksWhileClosed => true;
  @override
  Future<void> initialize({void Function(String?)? onTap}) async {}
  @override
  Future<String?> openedBy() async => null;
  @override
  Future<void> show(int id, NoticeKind kind,
          {required String title, String? body, String? payload}) async =>
      shown.add((id, title, body));
  @override
  Future<void> schedule(int id, NoticeKind kind,
      {required DateTime at,
      required String title,
      String? body,
      String? payload}) async {
    set++;
    alarms[id] = (at, title, body);
    payloads[id] = payload;
  }

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    alarms.remove(id);
  }

  @override
  Future<Set<int>> scheduled() async => alarms.keys.toSet();
  @override
  Future<bool> allowed() async => isAllowed;
  @override
  Future<bool> askPermission() async {
    asked++;
    return isAllowed = true;
  }

  @override
  Future<void> openSettings() async {}
  @override
  Future<void> startChecking(Function worker) async {}
  @override
  Future<void> stopChecking() async {}
  @override
  void answerWorker(Future<void> Function() check) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 6, 10);
  /// "14:30", as the reminders write it.
  String clock(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    final local = at.toLocal();
    return '\u2066${two(local.hour)}:${two(local.minute)}\u2069';
  }

  DateTime after(int minutes) => now.add(Duration(minutes: minutes));

  group('which reminders', () {
    test('ten minutes before every next match, first match first', () {
      final plan = planReminders(
        assignments: [mine(3), mine(2), mine(1), mine(9)],
        schedules: {
          event: [at(1, after(-20)), at(2, after(30)), at(3, after(60))],
        },
        now: now,
      );
      // Match 1 is over and match 9 has no time.
      expect(plan.map((n) => n.first.matchNumber), [2, 3]);
      expect(plan.first.showAt, after(20));
      expect(plan.first.minutes, 10);
    });

    test('practice matches too, and never one that was played', () {
      final plan = planReminders(
        assignments: [mine(1, level: 'pm'), mine(2)],
        schedules: {
          event: [
            at(1, after(30), level: 'pm'),
            at(2, after(40), score: 55),
          ],
        },
        now: now,
      );
      expect(plan.single.first.matchLevel, 'pm');
    });

    test('the live time of the match counts', () {
      final plan = planReminders(
        assignments: [mine(2)],
        schedules: {
          event: [at(2, after(30))],
        },
        live: {
          event: [live(2, after(50))],
        },
        now: now,
      );
      expect(plan.single.startsAt, after(50));
      expect(plan.single.showAt, after(40));
    });

    test('less than ten minutes left: at once, with the minutes left', () {
      final schedules = {
        event: [at(2, after(6))],
      };
      final plan =
          planReminders(assignments: [mine(2)], schedules: schedules, now: now);
      expect(plan.single.showAt, isNull);
      expect(plan.single.minutes, 6);
      // A match that starts right now has the question of the app itself.
      expect(
        planReminders(
          assignments: [mine(2)],
          schedules: schedules,
          now: after(6).subtract(const Duration(seconds: 30)),
        ),
        isEmpty,
      );
    });

    test('a match is reminded of again only when it moved a lot', () {
      List<MatchNotice> plan(int start) => planReminders(
            assignments: [mine(2)],
            schedules: {
              event: [at(2, after(start))],
            },
            reminded: {noticeKey(mine(2)): after(9)},
            now: now,
          );
      expect(plan(9), isEmpty);
      expect(plan(13), isEmpty);
      expect(plan(40), hasLength(1));
    });

    test('two robots in one match are one reminder', () {
      final plan = planReminders(
        assignments: [mine(2), mine(2, team: 254)],
        schedules: {
          event: [at(2, after(30))],
        },
        now: now,
      );
      expect(plan, hasLength(1));
      expect(plan.single.assignments, hasLength(2));
    });

    test('only the next ones get an alarm', () {
      final plan = planReminders(
        assignments: [for (var i = 1; i <= 90; i++) mine(i)],
        schedules: {
          event: [for (var i = 1; i <= 90; i++) at(i, after(20 + i * 7))],
        },
        now: now,
      );
      expect(plan, hasLength(maxReminders));
      expect(plan.last.first.matchNumber, maxReminders);
    });

    test('the ids of all matches of an event are different', () {
      final ids = {
        for (final level in ['pm', 'qm', 'sf'])
          for (var i = 1; i <= 150; i++)
            noticeId(noticeKey(mine(i, level: level))),
      };
      expect(ids, hasLength(450));
      expect(ids.every((id) => id >= 1000 && id < 1 << 31), isTrue);
    });
  });

  group('what changed in the assignments', () {
    AssignmentNews news(List<MatchAssignment>? told, List<MatchAssignment> list,
            {Set<int> over = const {}}) =>
        assignmentNews(
          told: told,
          now: list,
          over: (a) => over.contains(a.matchNumber),
        );

    test('the first list on a device is no news', () {
      expect(news(null, [mine(1), mine(2)]).isEmpty, isTrue);
    });
    test('the same list in another order is no news', () {
      expect(news([mine(1), mine(2)], [mine(2), mine(1)]).isEmpty, isTrue);
    });
    test('added matches are counted once each', () {
      final result = news([mine(1)], [mine(1), mine(2), mine(2, team: 254)]);
      expect(result.added, 1);
      expect(result.changed, isFalse);
    });
    test('another robot, or a match less, is a change', () {
      expect(news([mine(1)], [mine(1, team: 254)]).changed, isTrue);
      expect(news([mine(1), mine(2)], [mine(1)]).changed, isTrue);
    });
    test('matches that are over never count', () {
      expect(news([mine(1)], [mine(2)], over: {1, 2}).isEmpty, isTrue);
    });
  });

  test('an event is near from two days before until its last day', () {
    bool near(int day, [String end = '2026-12-07']) =>
        eventIsNear('2026-12-06', end, DateTime(2026, 12, day, 23));
    expect(near(3), isFalse);
    expect(near(4), isTrue);
    expect(near(7), isTrue);
    expect(near(8), isFalse);
    expect(near(8, ''), isTrue); // three days when the end is not known
    expect(eventIsNear('', '', now), isFalse);
  });

  group('the words', () {
    String t(String text) => LocaleService.instance.text(text);

    test('Hebrew counts one and two in its own way', () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLocale(const Locale('he'));
      String added(int n) => assignmentNewsText(AssignmentNews(added: n), t);
      expect(added(1), 'שובץ לכם משחק חדש');
      expect(added(2), 'שובצו לכם שני משחקים חדשים');
      expect(added(5), 'שובצו לכם 5 משחקים חדשים');
      expect(assignmentNewsText(const AssignmentNews(changed: true), t),
          'השיבוצים שלכם השתנו');
      expect(startsInText(10, t), 'המשחק שלכם מתחיל בעוד 10 דקות');
      expect(startsInText(1, t), 'המשחק שלכם מתחיל בעוד דקה');
      for (final kind in NoticeKind.values) {
        expect(t(kind.label), isNot(kind.label));
      }
      expect(t('Version {version} is available'), 'גרסה {version} זמינה');
    });

    test('English', () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLocale(const Locale('en'));
      expect(assignmentNewsText(const AssignmentNews(added: 1), t),
          'You have 1 new match to scout');
      expect(assignmentNewsText(const AssignmentNews(added: 3), t),
          'You have 3 new matches to scout');
      final plan = planReminders(
        assignments: [
          mine(12),
          mine(12, team: 1690, kind: MatchAssignment.superScouting),
          mine(12, team: 0, kind: MatchAssignment.superScouting),
        ],
        schedules: {
          event: [at(12, after(30))],
        },
        now: now,
      );
      expect(startsInText(plan.single.minutes, t),
          'Your match starts in 10 minutes');
      // Super Scouting always says so.
      expect(
        noticeBody(plan.single, t, (_, team) => team == 1937 ? 'Elysium' : ''),
        'Qualification 12 · ${clock(after(30))} · \u20681937 Elysium\u2069'
        ' · Super: \u20681690\u2069 · Super Scouting',
      );
    });
  });

  group('on the phone', () {
    late PretendPhone phone;
    late NotificationService service;
    final start = DateTime.now().add(const Duration(hours: 2));

    Future<void> save(String key, List<Map<String, dynamic>> rows) async =>
        (await SharedPreferences.getInstance())
            .setString(key, json.encode(rows));
    Future<void> assign(List<MatchAssignment> list) =>
        save('elysium_match_assignments_me', [for (final a in list) a.toMap()]);
    Future<void> schedule(List<TbaMatch> list) =>
        save('tba_matches_$event', [for (final m in list) m.toJson()]);

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
          const UserModel(
                  id: 'me', name: 'Noa', role: 'Scouter', teamNumber: 1937)
              .toMap(),
        ),
      });
      await AuthService.instance.restoreSession();
      await LocaleService.instance.setLocale(const Locale('en'));
      DataRepository.instance.scouting = [];
      const competition = CompetitionInfo(
        id: event,
        name: 'District 1',
        teams: [TeamInfo(number: 1937, name: 'Elysium', logoUrl: '')],
      );
      CurrentEvent.instance.debugSet([competition], competition);
      phone = PretendPhone();
      service = NotificationService.withDevice(phone);
      await schedule([
        at(1, start),
        at(2, start.add(const Duration(minutes: 30))),
      ]);
      await assign([mine(1), mine(2)]);
    });

    int id(int match) => noticeId(noticeKey(mine(match)));

    test('sets the alarms once, and moves one with its match', () async {
      await service.debugRun();
      expect(phone.alarms.keys, {id(1), id(2)});
      expect(phone.alarms[id(1)]!.$1.millisecondsSinceEpoch,
          start.subtract(reminderBefore).millisecondsSinceEpoch ~/ 1000 * 1000);
      expect(phone.alarms[id(1)]!.$2, 'Your match starts in 10 minutes');
      expect(phone.alarms[id(1)]!.$3,
          'Qualification 1 · ${clock(start)} · \u20681937 Elysium\u2069');
      await service.debugRun();
      expect(phone.set, 2);

      await schedule([
        at(1, start.add(const Duration(minutes: 5))),
        at(2, start.add(const Duration(minutes: 30))),
      ]);
      await service.debugRun();
      expect(phone.set, 3);
      expect(phone.alarms, hasLength(2));
      expect(phone.shown, isEmpty);
    });

    test('takes the alarm back when the assignment is gone', () async {
      await service.debugRun();
      await assign([mine(2)]);
      await service.debugRun();
      expect(phone.alarms.keys, {id(2)});
    });

    test('an alarm that is a little late stays, a dropped one is shown',
        () async {
      // The alarm of match 1 was for [ago] before now, and did not come.
      Future<void> late(Duration ago) async {
        final prefs = await SharedPreferences.getInstance();
        final state = json.decode(prefs.getString('elysium_notify_state')!)
            as Map<String, dynamic>;
        state['planned'][noticeKey(mine(1))]['at'] =
            DateTime.now().subtract(ago).millisecondsSinceEpoch;
        await prefs.setString('elysium_notify_state', json.encode(state));
        await schedule([
          at(1, DateTime.now().add(reminderBefore - ago)),
          at(2, start.add(const Duration(minutes: 30))),
        ]);
      }

      await service.debugRun();
      await late(const Duration(seconds: 10));
      await service.debugRun();
      expect(phone.alarms.keys, {id(1), id(2)});
      expect(phone.shown, isEmpty);

      await late(const Duration(minutes: 3));
      await service.debugRun();
      expect(phone.alarms.keys, {id(2)});
      expect(phone.shown.single.$2, 'Your match starts in 7 minutes');
      await service.debugRun();
      expect(phone.shown, hasLength(1));
    });

    test('none when they are turned off', () async {
      await service.debugRun();
      await AppSettingsService.instance.setNotifies(NoticeKind.matches, false);
      addTearDown(() =>
          AppSettingsService.instance.setNotifies(NoticeKind.matches, true));
      await service.debugRun();
      expect(phone.alarms, isEmpty);
    });

    test('none after logging out', () async {
      await service.debugRun();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'current_frc_user_v3_${SupabaseConfig.projectRef}',
        json.encode(const UserModel(
                id: 'other', name: 'Gal', role: 'Scouter', teamNumber: 1937)
            .toMap()),
      );
      await AuthService.instance.restoreSession();
      await service.debugRun();
      expect(phone.alarms, isEmpty);
    });

    test('new assignments only while nobody looks, and only once', () async {
      await service.debugRun(watched: false, news: true);
      expect(phone.shown, isEmpty); // the first list

      await assign([mine(1), mine(2), mine(3)]);
      await service.debugRun(watched: false, news: true);
      expect(phone.shown.single.$2, 'You have 1 new match to scout');
      await service.debugRun(watched: false, news: true);
      expect(phone.shown, hasLength(1));

      await assign([mine(1), mine(2), mine(3), mine(4)]);
      await service.debugRun(watched: true, news: true);
      await service.debugRun(watched: false, news: true);
      expect(phone.shown, hasLength(1)); // it was seen in the app
    });

    test('asks for the permission once, when there are matches', () async {
      await assign([]);
      await service.debugRun();
      expect(phone.asked, 0);
      await assign([mine(1)]);
      await service.debugRun(watched: false);
      expect(phone.asked, 0);
      await service.debugRun();
      await service.debugRun();
      expect(phone.asked, 1);
    });

    testWidgets('a tap opens the match, and closes the page over it',
        (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navigator,
        home: const Text('Home'),
      ));
      unawaited(navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('Profile')),
      ));
      await tester.pumpAndSettle();
      await tester.runAsync(() => service.debugRun());
      addTearDown(() {
        AppNavigation.scoutRequest.value = null;
        AppNavigation.sectionRequest.value = null;
      });

      final payload = phone.payloads[id(2)]!;
      final other = payload.replaceFirst('"user":"me"', '"user":"other"');
      expect(other, isNot(payload));
      await service.debugTap(other, navigator);
      expect(AppNavigation.scoutRequest.value, isNull);

      final done = service.debugTap(payload, navigator);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await done;
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Profile'), findsNothing);
      expect(AppNavigation.scoutRequest.value?.matchNumber, 2);
      expect(AppNavigation.sectionRequest.value, 'Scout');
    });

    testWidgets('three switches in the profile, only where they work',
        (tester) async {
      Future<void> show() => tester.pumpWidget(MaterialApp(
            theme: Elysium.theme(),
            home: Scaffold(
              body:
                  ListView(children: [NotificationSettings(service: service)]),
            ),
          ));
      await show();
      expect(find.byType(SwitchListTile), findsNothing);

      phone.isAllowed = true;
      service.available.value = true;
      await tester.pumpWidget(const SizedBox());
      await show();
      await tester.pumpAndSettle();
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNWidgets(3));
      await tester.tap(find.text('New versions'));
      await tester.pumpAndSettle();
      expect(AppSettingsService.instance.notifies(NoticeKind.updates), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('elysium_notify_updates'), isFalse);
      await AppSettingsService.instance.setNotifies(NoticeKind.updates, true);
    });
  });
}
