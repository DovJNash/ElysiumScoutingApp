import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/picture_saver.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/assignments_overview.dart';
import 'package:frc_scouting_app/widgets/create_competition_page.dart';
import 'package:frc_scouting_app/widgets/event_bar.dart';
import 'package:frc_scouting_app/widgets/practice_competition_page.dart';
import 'package:frc_scouting_app/widgets/shift_grid.dart';
import 'package:frc_scouting_app/widgets/shift_pictures.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: the assignments open on the people, their picture is only Match or
/// only Super, the event list has two parts, and match13 is gone.
const event = CompetitionInfo(
  id: '2026test',
  name: 'Israel District Event',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
  ],
);

const copy = CompetitionInfo(
  id: 'custom_v320',
  name: 'Our own copy',
  teams: [TeamInfo(number: 1937, name: 'Elysium', logoUrl: '')],
);

TbaMatch qual(int number) => TbaMatch(
      key: '${event.id}_qm$number',
      competitionKey: event.id,
      matchLevel: 'qm',
      matchNumber: number,
      setNumber: 1,
      redTeams: const [1937, 254, 1690],
      blueTeams: const [5951, 2230, 4590],
      scheduledAt: DateTime(2026, 3, 8, 9).add(Duration(minutes: 8 * number)),
      redScore: null,
      blueScore: null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);

  /// Match scouting in 1 to 8, Super Scouting in 3 and 4.
  Future<void> signIn({String role = 'Leader', bool withSuper = true}) {
    Map<String, Object> row(int match, String name, {bool isSuper = false}) => {
          'assigned_to': name,
          'user_name': name,
          'match_level': 'qm',
          'set_number': 1,
          'match_number': match,
          'team_number': isSuper ? 254 : 1937,
          'kind': isSuper ? 'super' : 'scouting',
        };
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(id: 'me', name: 'Noa', role: role, teamNumber: 1937).toMap(),
      ),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
      'tba_matches_${event.id}':
          json.encode([for (var n = 1; n <= 12; n++) qual(n).toJson()]),
      'assignment_overview_v2_${event.id}': json.encode([
        for (var n = 1; n <= 8; n++) row(n, 'Noa'),
        if (withSuper)
          for (final n in [3, 4]) row(n, 'Dana', isSuper: true),
      ]),
    });
    return AuthService.instance.restoreSession();
  }

  setUp(() async {
    await signIn();
    await LocaleService.instance.setLocale(const Locale('en'));
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    CurrentEvent.instance.debugSet([event], event);
    EventMatches.instance
        .debugSet(event.id, [for (var n = 1; n <= 12; n++) qual(n)]);
  });
  tearDown(() => PictureSaver.debugSave = null);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester, Widget page,
      {bool dark = false}) async {
    await tester.pumpWidget(ListenableBuilder(
      listenable: LocaleService.instance,
      builder: (_, __) => MaterialApp(
        theme: dark ? Elysium.darkTheme() : Elysium.theme(),
        builder: (context, child) => Directionality(
          textDirection: LocaleService.instance.isHebrew
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: child!,
        ),
        home: Scaffold(body: page),
      ),
    ));
    await settle(tester);
  }

  double top(WidgetTester tester, Finder what) => tester.getTopLeft(what).dy;

  group('Assignments', () {
    testWidgets('open on "By team member"', (tester) async {
      size(tester, 360, 900);
      await show(tester, const AssignmentsOverview(competition: event));
      expect(find.text('By team member'), findsOneWidget);
      expect(find.byType(ShiftGrid), findsOneWidget);
      await LocaleService.instance.setLocale(const Locale('he'));
      await settle(tester);
      expect(find.text('לפי חבר קבוצה'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('have "Save as image" under the breaks', (tester) async {
      size(tester, 360, 900);
      await show(tester, const AssignmentsOverview(competition: event));
      final button = find.text('Save as image');
      expect(button, findsOneWidget);
      expect(
          top(tester, button), greaterThan(top(tester, find.text('Breaks'))));
      for (final person in ['Noa: ', 'Dana: ']) {
        expect(top(tester, button),
            greaterThan(top(tester, find.textContaining(person))));
      }
    });

    testWidgets('are saved as Regular or Super', (tester) async {
      size(tester, 360, 900);
      final saved = <String>[];
      PictureSaver.debugSave = (name, _) async => saved.add(name);
      Future<void> save({bool isSuper = false}) async {
        await tester.tap(find.text('Save as image'));
        await settle(tester);
        if (isSuper) {
          await tester.tap(find.text('Super'));
          await settle(tester);
        }
        await tester.tap(find.text('Save'));
        // The pictures are drawn outside the clock of the test.
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await show(tester, const AssignmentsOverview(competition: event));
      await tester.tap(find.text('By match'));
      await settle(tester);
      await save();
      // 8 matches: two pictures.
      expect(saved, ['Elysium shifts 2026test 1', 'Elysium shifts 2026test 2']);
      saved.clear();
      await save(isSuper: true);
      expect(saved, ['Elysium super shifts 2026test']);

      // Closing the sheet saves nothing.
      saved.clear();
      await tester.tap(find.text('Save as image'));
      await settle(tester);
      await tester.tapAt(const Offset(20, 20));
      await settle(tester);
      expect(saved, isEmpty);
      expect(find.text('Regular'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Before the picture is saved', () {
    Future<List<PictureChoice?>> ask(WidgetTester tester,
        {bool regular = true, bool special = true, bool dark = false}) async {
      final answers = <PictureChoice?>[];
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await askPicture(context, regular: regular, special: special),
            ),
            child: const Text('open'),
          ),
        ),
        dark: dark,
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      return answers;
    }

    for (final (language, regular, save, hebrew, english) in [
      ('en', 'Regular', 'Save', 'Hebrew', 'English'),
      ('he', 'רגיל', 'שמירה', 'עברית', 'אנגלית'),
    ]) {
      testWidgets('Hebrew is first and chosen ($language)', (tester) async {
        size(tester, 360, 740);
        await LocaleService.instance.setLocale(Locale(language));
        final answers = await ask(tester, dark: language == 'he');
        expect(find.text(regular), findsOneWidget);
        final (first, second) = (
          tester.getCenter(find.text(hebrew)).dx,
          tester.getCenter(find.text(english)).dx,
        );
        expect(first < second, language == 'en');
        expect(tester.takeException(), isNull);
        await tester.tap(find.text(save));
        await settle(tester);
        expect(answers.single, (isSuper: false, hebrew: true));
      });
    }

    testWidgets('Super and English can be chosen', (tester) async {
      size(tester, 1280, 800);
      final answers = await ask(tester);
      await tester.tap(find.text('Super'));
      await settle(tester);
      await tester.tap(find.text('English'));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(answers.single, (isSuper: true, hebrew: false));
    });

    testWidgets('a kind that nobody does cannot be chosen', (tester) async {
      size(tester, 360, 740);
      final answers = await ask(tester, regular: false);
      await tester.tap(find.text('Regular'));
      await settle(tester);
      await tester.tap(find.text('Save'));
      await settle(tester);
      expect(answers.single, (isSuper: true, hebrew: true));
    });
  });

  group('The event list', () {
    Future<void> open(WidgetTester tester, List<CompetitionInfo> events) async {
      size(tester, 360, 900);
      CurrentEvent.instance.debugSet(events, events.first);
      await show(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showEventPicker(context),
            child: const Text('open'),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
    }

    testWidgets('has the competitions, then the copies for practice',
        (tester) async {
      CompetitionRepository.addCompetition(copy);
      await open(tester, [copy, event]);
      final order = [
        for (final text in [
          'Competitions',
          'Israel District Event',
          'Practice',
          'Our own copy',
        ])
          top(tester, find.text(text)),
      ];
      expect(order, [...order]..sort());
      expect(tester.takeException(), isNull);
    });

    testWidgets('has "Create competition" at the top, for Leaders in FRC',
        (tester) async {
      await open(tester, [event]);
      final create = find.text('Create competition');
      expect(top(tester, create), lessThan(top(tester, find.text(event.name))));
      await tester.tap(create);
      await settle(tester);
      expect(find.byType(PracticeCompetitionPage), findsOneWidget);
      expect(find.text('Select event'), findsOneWidget);
      await tester.tap(find.text('Choose the teams yourself'));
      await settle(tester);
      expect(find.byType(EditCompetitionPage), findsOneWidget);
      expect(find.textContaining('Choose at least 12 teams'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());

      await signIn(role: 'Strategy');
      await open(tester, [event]);
      expect(find.text('Create competition'), findsNothing);
    });

    test('a competition of chosen teams belongs to this season', () {
      final made =
          PracticeCompetition.fromTeams('Ours', event.teams).competition;
      expect(
          CurrentEvent.yearOfKey(made.id), CompetitionRepository.seasons.last);
      expect((made.name, made.teams), ('Ours', event.teams));
      expect(PracticeCompetition.fromTeams('Ours', event.teams).quals, isEmpty);
    });

    testWidgets('has no heading for a part without events', (tester) async {
      await open(tester, [event]);
      expect(find.text('Competitions'), findsOneWidget);
      expect(find.text('Practice'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      CompetitionRepository.addCompetition(copy);
      await open(tester, [copy]);
      expect(find.text('Competitions'), findsNothing);
      expect(find.text('Practice'), findsOneWidget);
    });
  });

  test('nothing in the app names match13', () {
    final naming = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (file.path.toLowerCase().contains('match13') ||
              file.readAsStringSync().toLowerCase().contains('match13'))
            file.path,
    ];
    expect(naming, isEmpty);
    // Older versions of the app still ask it.
    expect(Directory('supabase/functions/match13-proxy').existsSync(), isTrue);
  });
}
