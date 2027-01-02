import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/filled_form_page.dart';
import 'package:frc_scouting_app/widgets/simple_charts.dart';
import 'package:frc_scouting_app/widgets/sort_table.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

/// V3.2: the numbers of one match, the table, and averages beside answers.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final event = CompetitionInfo(id: '2026test', name: 'Event', teams: [
    for (var i = 101; i <= 112; i++)
      TeamInfo(number: i, name: 'Robot $i', logoUrl: ''),
  ]);
  final library = FormLibrary.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        const UserModel(
                id: 'me', name: 'Noa', role: 'Strategy', teamNumber: 1937)
            .toMap(),
      ),
    });
    BlobStore.debugInstance = MemoryBlobStore();
    await AuthService.instance.restoreSession();
    await LocaleService.instance.setLocale(const Locale('en'));
    library.debugSet([
      for (final kind in ['match', 'super'])
        FormFile.tryDecode(
            File('assets/forms/frc-2026-$kind.json').readAsStringSync())!,
    ]);
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
  });
  tearDownAll(() => DataRepository.instance
    ..scouting = []
    ..superScouting = []);

  FormStamp stamp(int team, String id, String scout) => FormStamp(
        id: id,
        uniqueKey: id,
        competition: event.id,
        scouterId: scout,
        scouterName: scout,
        team: team,
        seconds: 200,
        createdAt: '2026-12-24T10:00:00Z',
      );

  ScoutingEntry form(int team, int number,
      {int auto = 0,
      int teleop = 0,
      String climb = 'Did not climb',
      int? driver,
      String level = 'qm',
      String scout = 'Dana'}) {
    final answers = FormAnswers()
      ..setCount('shot', auto, autoPeriod)
      ..setCount('shot', teleop, teleopPeriod)
      ..set('climb', climb);
    if (driver != null) answers.set('driver', driver);
    return matchEntry(
      library.formFor(FormKind.match, event.id)!,
      answers,
      stamp(team, '$team-$level$number-$scout', scout),
      (level: level, set: 1, number: number),
    );
  }

  SuperScoutingEntry report(int team, int number, int driving,
          {String level = 'qm'}) =>
      superEntry(
        library.formFor(FormKind.superScouting, event.id)!,
        FormAnswers()..set('driving', driving),
        stamp(team, 's$team-$level$number', 'Yoav'),
        (level: level, set: 1, number: number),
      );

  TbaMatch match(int number, List<int> red, List<int> blue, {int? score}) =>
      TbaMatch(
        key: '${event.id}_qm$number',
        competitionKey: event.id,
        matchLevel: 'qm',
        matchNumber: number,
        setNumber: 1,
        redTeams: red,
        blueTeams: blue,
        scheduledAt: null,
        redScore: score,
        blueScore: score,
      );

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(
      WidgetTester tester, List<ScoutingEntry> forms, TeamListChoice choice,
      {double width = 360}) async {
    size(tester, width, 2400);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TeamNumbersView(
          competition: event,
          standings: AnalyticsService.computeTeamStandings(
            competition: event,
            scoutingEntries: forms,
            superEntries: const [],
          ),
          choice: choice,
          source: 'source',
        ),
      ),
    ));
    await tester.pump();
  }

  const red = [101, 102, 103], blue = [104, 105, 106];

  group('By match', () {
    List<ScoutingEntry> forms() => [
          form(101, 1, teleop: 10, climb: 'L3'),
          form(101, 2, teleop: 90),
          form(102, 1, teleop: 33),
          form(104, 2, teleop: 71),
        ];

    testWidgets('a scouted match shows only its own numbers', (tester) async {
      final choice = TeamListChoice()
        ..metric = TeamMetric.teleopFuel
        ..match = match(1, red, blue, score: 50);
      await show(tester, forms(), choice);
      expect(find.text('10'), findsOneWidget);
      expect(find.text('33'), findsOneWidget);
      expect(find.text('50'), findsNothing, reason: 'the average of 101');
      expect(find.text('71'), findsNothing, reason: 'another match');
      expect(find.text('Not scouted in this match'), findsNWidgets(4));
      expect(find.text('From the forms of this match.'), findsOneWidget);
      expect(find.textContaining('averages so far'), findsNothing);
      expect(find.textContaining('matches scouted'), findsNothing);
      expect(find.byType(BarsChart), findsNothing);
      expect(tester.takeException(), isNull);

      // One match is a yes or a no, not a share.
      choice.metric = TeamMetric.climb;
      await show(tester, forms(), choice);
      expect(find.text('Yes'), findsOneWidget);
      expect(find.text('No'), findsOneWidget);
    });

    testWidgets('one that was not played shows the averages', (tester) async {
      await show(
          tester,
          forms(),
          TeamListChoice()
            ..metric = TeamMetric.teleopFuel
            ..match = match(7, red, blue));
      expect(find.text('Not played yet, averages so far'), findsOneWidget);
      expect(find.text('50'), findsOneWidget);
      expect(find.text('Only 1 match scouted'), findsNWidgets(2));
      expect(find.text('Not scouted yet'), findsNWidgets(3));
    });

    testWidgets('one that was played without forms says so', (tester) async {
      await show(tester, forms(),
          TeamListChoice()..match = match(7, red, blue, score: 12));
      expect(find.text('No forms for this match'), findsOneWidget);
      expect(find.textContaining('Not played yet'), findsNothing);
    });

    testWidgets('"Back to all matches" is at the top', (tester) async {
      final choice = TeamListChoice()..match = match(1, red, blue);
      await show(tester, forms(), choice);
      final back = find.text('Back to all matches');
      expect(tester.getTopLeft(back).dy,
          lessThan(tester.getTopLeft(find.text('Sort by')).dy));
      expect(find.text('Show all teams'), findsNothing);
      await tester.tap(back);
      await tester.pump();
      expect(choice.match, isNull);
      expect(back, findsNothing);
      expect(find.text('Only 1 match scouted'), findsNWidgets(2));
    });

    testWidgets('in Hebrew too', (tester) async {
      await LocaleService.instance.setLocale(const Locale('he'));
      for (final m in [
        match(1, red, blue),
        match(7, red, blue),
        match(7, red, blue, score: 1),
      ]) {
        await show(tester, forms(), TeamListChoice()..match = m);
        expect(find.textContaining(RegExp('Back to|match|Not |averages')),
            findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  });

  testWidgets('the forms are right after the team, whatever is sorted',
      (tester) async {
    await show(
        tester,
        [
          form(101, 1, teleop: 10, driver: 2),
          form(101, 1, teleop: 10, driver: 2, scout: 'Tamar'),
          form(101, 2, teleop: 10, driver: 2),
          form(102, 1, teleop: 60, driver: 5),
        ],
        TeamListChoice(),
        width: 1280);
    SortTable<(int?, TeamStandingSummary)> table() =>
        tester.widget(find.byWidgetPredicate((w) => w is SortTable));
    void check() {
      final columns = table().columns;
      expect([for (final c in columns.take(3)) c.label],
          ['Team', 'Forms', 'Matches']);
      expect({
        for (final r in table().rows) r.$2.teamNum: columns[1].value(r),
      }, {
        101: 3,
        102: 1,
      });
    }

    check();
    expect(table().rows.first.$2.teamNum, 102);
    Finder header(String label) => find.descendant(
        of: find.byWidgetPredicate((w) => w is SortTable),
        matching: find.text(label));
    await tester.tap(header('Driver'));
    await tester.pump();
    check();
    await tester.tap(header('Driver'));
    await tester.pump();
    check();
    expect(table().rows.first.$2.teamNum, 101);
    // The forms themselves are not a way to sort.
    await tester.tap(header('Forms'));
    await tester.pump();
    check();
    expect(table().rows.first.$2.teamNum, 101);
  });

  group('The average beside an answer', () {
    Future<void> open(WidgetTester tester,
        Future<void> Function(BuildContext context) go) async {
      size(tester, 360, 3000);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => go(context),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('a counter and a rating, and nothing is saved', (tester) async {
      final mine = form(101, 1, auto: 2, teleop: 10, driver: 4);
      final before = json.encode(mine.toSupabaseMap());
      DataRepository.instance.scouting = [
        mine,
        form(101, 2, auto: 4, teleop: 21, driver: 3),
        form(101, 9, auto: 90, teleop: 90, driver: 1, level: 'pm'),
        form(102, 1, teleop: 99, driver: 5),
      ];
      await open(tester, (c) => FilledFormPage.openMatch(c, mine));
      expect(find.text('Team average: AUTO 3 · Teleop 15.5'),
          findsOneWidget);
      expect(find.text('Team average: 3.5/5'), findsOneWidget);
      // Only numbers and ratings, and only what somebody answered.
      expect(find.textContaining('Team average'), findsNWidgets(2));
      expect(json.encode(mine.toSupabaseMap()), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one form of the team has none', (tester) async {
      final mine = form(101, 1, teleop: 10, driver: 4);
      DataRepository.instance.scouting = [
        mine,
        form(101, 9, teleop: 90, level: 'pm'),
      ];
      await open(tester, (c) => FilledFormPage.openMatch(c, mine));
      expect(find.textContaining('Team average'), findsNothing);
    });

    testWidgets('two scouts in one match: it is still one match',
        (tester) async {
      final mine = form(101, 1, teleop: 10, driver: 4);
      DataRepository.instance.scouting = [
        mine,
        form(101, 1, teleop: 20, driver: 2, scout: 'Tamar'),
      ];
      await open(tester, (c) => FilledFormPage.openMatch(c, mine));
      expect(find.text('Team average: 3/5 (From 1 match)'), findsOneWidget);
    });

    testWidgets('a Super Scouting rating, in Hebrew', (tester) async {
      await LocaleService.instance.setLocale(const Locale('he'));
      final mine = report(101, 1, 5);
      DataRepository.instance.superScouting = [
        mine,
        report(101, 2, 2),
        report(101, 3, 1, level: 'pm'),
        report(102, 1, 1),
      ];
      await open(tester, (c) => FilledFormPage.openSuper(c, mine));
      expect(find.text('ממוצע הקבוצה: 3.5/5'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
