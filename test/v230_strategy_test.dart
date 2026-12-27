import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_plan_service.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/services/pick_list_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/compare_view.dart';
import 'package:frc_scouting_app/widgets/match_plan_view.dart';
import 'package:frc_scouting_app/widgets/pick_list_view.dart';
import 'package:frc_scouting_app/widgets/question_view.dart';
import 'package:frc_scouting_app/widgets/strategy_section.dart';

/// The part of the server that keeps the pick list and the plans.
class FakeServer {
  final picks = <int, Map<String, dynamic>>{};
  final plans = <String, Map<String, dynamic>>{};

  /// Every change that came in, in order.
  final received = <Map<String, dynamic>>[];
  int clock = 0;
  bool down = false;

  Future<Object?> pickList(
      String event, String? since, List<Map<String, dynamic>> changes) async {
    if (down) throw StateError('No connection');
    received.addAll(changes);
    for (final c in changes) {
      change(c);
    }
    final from = int.tryParse(since ?? '') ?? -1;
    return {
      'now': '$clock',
      'rows': [
        for (final r in picks.values)
          if ((r['at'] as int) > from) r,
      ],
    };
  }

  void change(Map<String, dynamic> change, {String by = 'Noa'}) {
    clock++;
    final robot = change['robot'] as int;
    picks[robot] = {
      'robot': robot,
      'position': 0.0,
      'do_not_pick': false,
      'taken': false,
      'notes': '',
      'removed': false,
      ...?picks[robot],
      ...change,
      'updated_name': by,
      'at': clock,
    };
  }

  /// The list as the others see it.
  List<int> get order => (picks.values
          .where((r) => r['removed'] != true)
          .toList()
        ..sort(
            (a, b) => (a['position'] as num).compareTo(b['position'] as num)))
      .map((r) => r['robot'] as int)
      .toList();

  Future<Object?> plan(String function, Map<String, dynamic> params) async {
    if (down) throw StateError('No connection');
    if (function == 'match_plans_get') {
      return [
        for (final e in plans.entries) {'match': e.key, ...e.value},
      ];
    }
    final key = params['p_match'] as String;
    if (plans[key] case final now? when now['version'] != params['p_base']) {
      return {'match': key, ...now, 'conflict': true};
    }
    writePlan(key, params['p_body'], 'Noa');
    return {'match': key, ...plans[key]!};
  }

  void writePlan(String key, Object? body, String by) => plans[key] = {
        'plan': body,
        'version': (plans[key]?['version'] as int? ?? 0) + 1,
        'updated_name': by,
        'updated_at': '2026-12-24T10:00:00Z',
      };
}

Future<void> signIn(String role) async {
  SharedPreferences.setMockInitialValues({
    'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
      UserModel(id: 'me', name: 'Noa', role: role, teamNumber: 1937).toMap(),
    ),
  });
  await AuthService.instance.restoreSession();
}

const event = CompetitionInfo(
  id: '2026test',
  name: 'Event',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 2230, name: 'General Angels', logoUrl: ''),
    TeamInfo(number: 5951, name: 'Makers Assemble', logoUrl: ''),
    TeamInfo(number: 4590, name: 'GreenBlitz', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
    TeamInfo(number: 3075, name: 'Ha-Dream Team', logoUrl: ''),
  ],
);

ScoutingEntry form(int team, int number,
        {int auto = 0, int teleop = 0, String climb = 'Did not climb'}) =>
    matchEntry(
      FormLibrary.instance.formFor(FormKind.match, event.id)!,
      FormAnswers()
        ..setCount('shot', auto, autoPeriod)
        ..setCount('shot', teleop, teleopPeriod)
        ..set('climb', climb),
      FormStamp(
        id: '$team-$number',
        uniqueKey: '$team-$number',
        competition: event.id,
        scouterId: 's',
        scouterName: 'Dana',
        team: team,
        seconds: 200,
        createdAt: '2026-12-24T10:00:00Z',
      ),
      (level: 'qm', set: 1, number: number),
    );

TbaMatch qual(int number, List<int> red, List<int> blue,
        {DateTime? at, int? redScore, int? blueScore}) =>
    TbaMatch(
      key: '2026test_qm$number',
      competitionKey: '2026test',
      matchLevel: 'qm',
      matchNumber: number,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: at,
      redScore: redScore,
      blueScore: blueScore,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final list = PickListService.instance;
  final plans = MatchPlanService.instance;
  late FakeServer server;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
    // Best to worst: 1690, 5951, 254, 2230. Nobody saw 4590 and 3075.
    DataRepository.instance.scouting = [
      for (final (i, points) in [50, 52, 48].indexed)
        form(1690, i + 1, auto: 10, teleop: points, climb: 'L3'),
      form(5951, 1, auto: 20, teleop: 25, climb: 'L1'),
      form(5951, 2, auto: 2, teleop: 5),
      form(5951, 3, auto: 20, teleop: 60, climb: 'L1'),
      form(254, 1, teleop: 30),
      form(254, 2, teleop: 28, climb: 'L2'),
      form(2230, 1, teleop: 4),
    ];
    EventNumbers.instance.debugOpen(event);
    server = FakeServer();
    list.debugReset();
    list.debugCall = server.pickList;
    plans.debugReset();
    plans.debugCall = server.plan;
    StrategySection.tab.value = StrategyTab.picks;
  });

  tearDownAll(() => DataRepository.instance.scouting = []);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
    await tester.pumpAndSettle();
  }

  /// The teams from top to bottom, as they are on the screen.
  List<int> shown(WidgetTester tester) {
    final found = <(double, int)>[];
    for (final e in find.byType(Text).evaluate()) {
      final text = (e.widget as Text).data ?? '';
      final team = RegExp('^\u2066(\\d+)\u2069 — ').firstMatch(text);
      if (team == null) continue;
      final box = e.renderObject! as RenderBox;
      found.add((box.localToGlobal(Offset.zero).dy, int.parse(team.group(1)!)));
    }
    found.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, team) in found) team];
  }

  group('The pick list service', () {
    test('sends only what changed, and gets what others changed', () async {
      await signIn('Strategy');
      server
        ..change({'robot': 254, 'position': 1.0}, by: 'Dana')
        ..change({'robot': 1690, 'position': 2.0}, by: 'Dana');
      await list.open(event.id);
      expect([for (final r in list.rows) r.robot], [254, 1690]);

      // Two people change the same team: both changes stay.
      server.change({'robot': 254, 'notes': 'Strong auto'}, by: 'Dana');
      list.change({
        254: {'taken': true},
      });
      expect(list.of(254)!.taken, isTrue, reason: 'shows at once');
      await list.sync();
      expect(server.received, [
        {'robot': 254, 'taken': true},
      ]);
      expect(server.picks[254]!['notes'], 'Strong auto');
      expect(list.of(254)!.notes, 'Strong auto');
      expect(list.of(254)!.taken, isTrue);
      expect(list.hasUnsent, isFalse);
    });

    test('keeps changes made without internet, also after a restart', () async {
      await signIn('Leader');
      server.change({'robot': 254, 'position': 1.0});
      await list.open(event.id);
      server.down = true;
      list.change({
        254: {'notes': 'Fast'},
        1690: {'position': 2.0},
      });
      await list.sync();
      expect(list.offline, isTrue);
      expect(list.hasUnsent, isTrue);
      await pumpEventQueue();

      // The app is closed and opened again, still without internet.
      list.debugReset();
      list.debugCall = server.pickList;
      await list.open(event.id);
      expect([for (final r in list.rows) r.robot], [254, 1690]);
      expect(list.of(254)!.notes, 'Fast');

      server.down = false;
      await list.sync();
      expect(server.order, [254, 1690]);
      expect(server.picks[254]!['notes'], 'Fast');
      expect(list.offline, isFalse);
      expect(list.hasUnsent, isFalse);
    });

    test('moving a team changes only that team', () async {
      await signIn('Strategy');
      for (final (i, robot) in [254, 1690, 5951, 2230].indexed) {
        server.change({'robot': robot, 'position': i + 1.0});
      }
      await list.open(event.id);
      List<PickRow> others(int robot) => [
            for (final r in list.rows)
              if (r.robot != robot) r,
          ];

      list.move(2230, others(2230), 1);
      await list.sync();
      expect(server.order, [254, 2230, 1690, 5951]);
      expect(server.received, hasLength(1));

      list.move(254, others(254), 3);
      await list.sync();
      expect(server.order, [2230, 1690, 5951, 254]);
      list.move(5951, others(5951), 0);
      await list.sync();
      expect(server.order, [5951, 2230, 1690, 254]);

      // Many moves into the same gap: the numbers run out and start again.
      for (var i = 0; i < 60; i++) {
        final robot = list.rows[2].robot;
        list.move(robot, others(robot), 1);
        await list.sync();
        expect(server.order.toSet(), hasLength(4));
        expect(server.order, [for (final r in list.rows) r.robot]);
      }
      final places = [for (final r in list.rows) r.position];
      expect(places.toSet(), hasLength(4));
    });

    test('is only for Strategy members and Leaders', () async {
      await signIn('Scouter');
      await list.open(event.id);
      list.change({
        254: {'notes': 'x'},
      });
      await list.sync();
      expect(server.received, isEmpty);
      expect(PickListService.allowed, isFalse);
    });
  });

  group('The pick list screen', () {
    testWidgets('starts from our data, without our own team', (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      await show(tester, const PickListView(competition: event));
      expect(find.text('No pick list yet'), findsOneWidget);
      await tester.tap(find.text('Create from our data'));
      await tester.pumpAndSettle();
      expect(server.order, [1690, 5951, 254, 2230, 3075, 4590]);
      expect(shown(tester), [1690, 5951, 254, 2230, 3075, 4590]);
      // Two teams nobody scouted: no points and no climb.
      expect(find.text('–'), findsNWidgets(4));
    });

    testWidgets('a very narrow phone keeps its room for the names',
        (tester) async {
      await signIn('Strategy');
      for (final (i, robot) in [254, 1690].indexed) {
        server.change({'robot': robot, 'position': i + 1.0});
      }
      size(tester, 360, 700);
      await show(tester, const PickListView(competition: event));
      expect(find.text('Points'), findsOneWidget);
      expect(find.text('Climb'), findsOneWidget);
      size(tester, 311, 674);
      await tester.pumpAndSettle();
      expect(find.text('Points'), findsOneWidget);
      expect(find.text('Climb'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('dragging a team puts it where it was dropped', (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      for (final (i, robot) in [254, 1690, 5951, 2230].indexed) {
        server.change({'robot': robot, 'position': i + 1.0});
      }
      await show(tester, const PickListView(competition: event));
      final handle = find.byIcon(Icons.drag_handle_rounded).at(3);
      final drag = await tester.startGesture(tester.getCenter(handle));
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(server.order, [254, 2230, 1690, 5951]);
    });

    testWidgets('a team has notes, and can be marked "do not pick"',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      for (final (i, robot) in [254, 1690].indexed) {
        server.change({'robot': robot, 'position': i + 1.0});
      }
      await show(tester, const PickListView(competition: event));
      await tester.tap(find.textContaining('The Cheesy Poofs'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Broke twice');
      await tester.tap(find.byType(Switch));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(server.picks[254]!['notes'], 'Broke twice');
      expect(server.picks[254]!['do_not_pick'], isTrue);
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      // It moved below the others, with its note.
      expect(shown(tester).take(2), [1690, 254]);
      expect(find.text('Do not pick'), findsOneWidget);
      expect(find.text('Broke twice'), findsOneWidget);
    });

    testWidgets('alliance selection: a tap takes a team, and undo',
        (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      for (final (i, robot) in [254, 1690, 5951].indexed) {
        server.change({'robot': robot, 'position': i + 1.0});
      }
      await show(tester, const PickListView(competition: event));
      await tester.tap(find.text('Alliance selection'));
      await tester.pumpAndSettle();
      expect(find.text('Best teams left (3)'), findsOneWidget);
      await tester.tap(find.textContaining('The Cheesy Poofs'));
      await tester.pumpAndSettle();
      expect(server.picks[254]!['taken'], isTrue);
      expect(find.text('Best teams left (2)'), findsOneWidget);
      expect(shown(tester), [1690, 5951, 254]);

      // Another Strategy member marks one: it moves here too.
      server.change({'robot': 1690, 'taken': true}, by: 'Dana');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('Best teams left (1)'), findsOneWidget);
      expect(find.text('Taken (2)'), findsOneWidget);

      await tester.tap(find.textContaining('Undo'));
      await tester.pumpAndSettle();
      expect(server.picks[254]!['taken'], isFalse);
      expect(server.picks[1690]!['taken'], isTrue);
    });

    testWidgets('has a column for each number on a laptop', (tester) async {
      size(tester, 1280, 800);
      await signIn('Leader');
      server.change({'robot': 1690, 'position': 1.0});
      await show(tester, const PickListView(competition: event));
      expect(find.text('Points'), findsOneWidget);
      expect(find.text('Climb'), findsOneWidget);
      expect(find.text('Not on the list (5)'), findsOneWidget);
      await tester.tap(find.text('Add all'));
      await tester.pumpAndSettle();
      expect(server.order, hasLength(6));
    });
  });

  group('Compare', () {
    testWidgets('four teams fit on a phone, the best in bold', (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      await show(
        tester,
        CompareView(
          competition: event,
          teams: const [254, 1690, 5951, 2230],
          onChanged: (_) {},
        ),
      );
      final best = [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if (t.style?.fontWeight == FontWeight.w800) t.data,
      ];
      expect(best, isNotEmpty);
      expect(find.text('Consistency'), findsOneWidget);
      expect(find.text('L3'), findsOneWidget);
      // There is no room for a fifth.
      expect(find.byIcon(Icons.add_rounded), findsNothing);
    });

    testWidgets('teams are added by number or name', (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      await show(tester, const StrategySection(competition: event));
      await tester.tap(find.text('Compare'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose a team'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'poofs');
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('— The Cheesy Poofs'));
      await tester.pumpAndSettle();
      expect(find.text('The Cheesy Poofs'), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
    });
  });

  group('The match plan', () {
    final match = qual(12, [1937, 254, 1690], [5951, 2230, 4590]);
    Finder robot(int team) => find.widgetWithText(AnswerBlock, '$team');

    testWidgets('shows both alliances with their numbers', (tester) async {
      for (final (width, height) in [(375.0, 1600.0), (1280.0, 900.0)]) {
        size(tester, width, height);
        await signIn('Strategy');
        await show(tester, MatchPlanPage(competition: event, match: match));
        expect(find.text('Our alliance'), findsOneWidget);
        expect(find.text('Their alliance'), findsOneWidget);
        expect(find.textContaining('points a match'), findsNWidgets(3));
        expect(find.textContaining('Steady'), findsOneWidget);
        expect(find.textContaining('Climb: \u2066L3\u2069 · 3 of 3'),
            findsOneWidget);
        expect(find.text('Not scouted yet'), findsNWidgets(2));
        expect(find.textContaining('scores the most of them'), findsOneWidget);
      }
    });

    testWidgets('is saved by itself, and the team can read it', (tester) async {
      size(tester, 375, 1600);
      await signIn('Strategy');
      await show(tester, MatchPlanPage(competition: event, match: match));
      await tester.tap(robot(5951));
      await tester.tap(robot(254));
      await tester.enterText(find.byType(TextField), 'We start on the left');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(server.plans['qm12']!['plan'], {
        'defend': 5951,
        'defender': 254,
        'text': 'We start on the left',
      });
      expect(find.textContaining('Saved.'), findsOneWidget);
      // Tapping the robot again takes it back.
      await tester.tap(robot(5951));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(server.plans['qm12']!['plan'], {
        'defender': 254,
        'text': 'We start on the left',
      });
      expect(server.plans['qm12']!['version'], 2);

      await tester.pumpWidget(const SizedBox());
      await signIn('Scouter');
      plans.debugReset();
      plans.debugCall = server.plan;
      await show(tester, MatchPlanPage(competition: event, match: match));
      expect(find.text('We start on the left'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      // Scouters do not see the numbers of the teams.
      expect(find.textContaining('points'), findsNothing);
      expect(find.text('Points'), findsNothing);
    });

    testWidgets('two people at once: nothing is lost without asking',
        (tester) async {
      size(tester, 375, 1600);
      await signIn('Leader');
      await show(tester, MatchPlanPage(competition: event, match: match));
      server.writePlan('qm12', {'text': 'Defend 2230'}, 'Dana');
      await tester.enterText(find.byType(TextField), 'Mine');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dana'), findsOneWidget);
      expect(find.text('Defend 2230'), findsOneWidget);
      expect(server.plans['qm12']!['plan'], {'text': 'Defend 2230'});
      await tester.tap(find.text('Keep mine'));
      await tester.pumpAndSettle();
      expect(server.plans['qm12']!['plan'], {'text': 'Mine'});

      server.writePlan('qm12', {'text': 'Again theirs'}, 'Dana');
      await tester.enterText(find.byType(TextField), 'Mine again');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use theirs'));
      await tester.pumpAndSettle();
      expect(server.plans['qm12']!['plan'], {'text': 'Again theirs'});
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Again theirs',
      );
    });

    test('written without internet, it is sent later', () async {
      await signIn('Strategy');
      await plans.open(event.id);
      server.down = true;
      expect(await plans.save(match.key, const MatchPlan(text: 'Offline')),
          PlanSave.waiting);
      expect(plans.isWaiting(match.key), isTrue);

      plans.debugReset();
      plans.debugCall = server.plan;
      await plans.open(event.id);
      expect(plans.of(match.key)!.text, 'Offline');
      server.down = false;
      await plans.open(event.id, refresh: true);
      expect(server.plans['qm12']!['plan'], {'text': 'Offline'});
      expect(plans.isWaiting(match.key), isFalse);
    });

    testWidgets('our matches are listed, the next one first', (tester) async {
      size(tester, 375, 812);
      await signIn('Strategy');
      final now = DateTime.now();
      EventMatches.instance.debugSet(event.id, [
        qual(3, [1937, 254, 1690], [5951, 2230, 4590],
            at: now.subtract(const Duration(hours: 1)),
            redScore: 80,
            blueScore: 64),
        qual(8, [254, 1690, 3075], [5951, 2230, 4590],
            at: now.add(const Duration(minutes: 5))),
        qual(12, [1937, 254, 1690], [5951, 2230, 4590],
            at: now.add(const Duration(minutes: 11, seconds: 30))),
        qual(20, [5951, 2230, 4590], [1937, 254, 3075],
            at: now.add(const Duration(hours: 2))),
      ]);
      server.writePlan('qm12', {'text': 'Left side'}, 'Dana');
      StrategySection.tab.value = StrategyTab.plans;
      await show(tester, const StrategySection(competition: event));
      final titles = [
        for (final t in tester.widgetList<Text>(find.byType(Text)))
          if ((t.data ?? '').startsWith('Qualification')) t.data,
      ];
      expect(
          titles, ['Qualification 12', 'Qualification 20', 'Qualification 3']);
      expect(find.text('in 12 min'), findsOneWidget);
      expect(find.text('Plan by Dana'), findsOneWidget);
      expect(find.text('No plan yet'), findsNWidgets(2));
    });
  });

  group('What is over', () {
    test('goes by the score, the live time, or the schedule', () {
      final now = DateTime(2026, 12, 24, 12);
      DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));
      final matches = EventMatches.instance;
      const red = [1937, 254, 1690], blue = [5951, 2230, 4590];
      matches.debugSet(event.id, [
        qual(1, red, blue, at: ago(3), redScore: 1, blueScore: 2),
        qual(2, red, blue, at: ago(10)),
        qual(3, red, blue, at: ago(20)),
        qual(4, red, blue, at: ago(30)),
        qual(5, red, blue),
      ], [
        // The event is late: match 4 did not start yet.
        NexusMatch(
          matchLevel: 'qm',
          setNumber: 1,
          matchNumber: 4,
          label: 'Qualification 4',
          status: 'Now queuing',
          estimatedStartTime: now.add(const Duration(minutes: 4)),
        ),
      ]);
      bool over(int n) => matches.isOver('qm', 1, n, now: now);
      expect([for (var n = 1; n <= 5; n++) over(n)],
          [true, false, true, false, false]);
      expect(
          [for (final m in matches.upcomingOf(1937, now: now)) m.matchNumber],
          [2, 4, 5]);
      expect(matches.upcomingOf(3075, now: now), isEmpty);
    });
  });
}
