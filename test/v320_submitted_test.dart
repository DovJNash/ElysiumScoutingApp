import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/leader_home_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/pick_several.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: the Submitted forms page. Several scouts and teams can be chosen,
/// and every row says who filled the form in.
const event = CompetitionInfo(
  id: '2026test',
  name: 'Event',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
    TeamInfo(number: 2230, name: 'General Angels', logoUrl: ''),
  ],
);

FormFile fileOf(String kind) => FormFile.tryDecode(
    File('assets/forms/frc-2026-$kind.json').readAsStringSync())!;

FormStamp stamp(String id, String scouter, String name, int team, int hour) =>
    FormStamp(
      id: id,
      uniqueKey: id,
      competition: event.id,
      scouterId: scouter,
      scouterName: name,
      team: team,
      seconds: 100,
      createdAt: '2026-12-24T${'$hour'.padLeft(2, '0')}:00:00Z',
    );

ScoutingEntry match(
        String scouter, String name, int team, int number, int hour) =>
    matchEntry(
      FormLibrary.instance.formFor(FormKind.match, event.id)!,
      FormAnswers()..setCount('shot', 12, teleopPeriod),
      stamp('m$number', scouter, name, team, hour),
      (level: 'qm', set: 1, number: number),
    );

SuperScoutingEntry superForm(
        String scouter, String name, int team, int number, int hour) =>
    superEntry(
      FormLibrary.instance.formFor(FormKind.superScouting, event.id)!,
      FormAnswers(),
      stamp('s$number', scouter, name, team, hour),
      (level: 'qm', set: 1, number: number),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(id: 'me', name: 'Noa', role: 'Leader', teamNumber: 1937)
            .toMap(),
      ),
    });
    await AuthService.instance.restoreSession();
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance
        .debugSet([fileOf('match'), fileOf('super'), fileOf('pit')]);
    DataRepository.instance
      ..scouting = [
        // Dana had a Hebrew name when she sent her first form.
        match('a', 'דנה', 2230, 1, 8),
        match('a', 'Dana', 1690, 2, 9),
        match('b', 'Yoav', 254, 3, 10),
        match('c', 'תמר', 1690, 4, 11),
      ]
      ..superScouting = [superForm('b', 'Yoav', 1690, 5, 12)];
  });

  tearDownAll(() => DataRepository.instance
    ..scouting = []
    ..superScouting = []);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester,
      {double width = 360, ThemeData? theme}) async {
    size(tester, width, 900);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      builder: (_, child) => Directionality(
        textDirection: LocaleService.instance.isHebrew
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child!,
      ),
      home: const SubmittedFormsPage(competition: event),
    ));
    await tester.pumpAndSettle();
  }

  /// The match numbers of the forms on the page, from top to bottom.
  List<int> shown(WidgetTester tester) => [
        for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
          int.parse(RegExp(r'Qualification (\d+)')
              .firstMatch((tile.title! as Text).data!)!
              .group(1)!),
      ];

  Finder filter(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(InkWell));

  Future<void> choose(
      WidgetTester tester, String label, List<String> rows) async {
    await tester.tap(filter(label));
    await tester.pumpAndSettle();
    for (final row in rows) {
      await tester.tap(find.widgetWithText(CheckboxListTile, row));
      await tester.pump();
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets('several scouts and several teams', (tester) async {
    await show(tester);
    expect(shown(tester), [5, 4, 3, 2, 1]);
    expect(find.text('All Submitted Forms (5)'), findsOneWidget);
    expect(find.text('Reset'), findsNothing);

    await choose(tester, 'Scouts', ['Dana', 'Yoav']);
    expect(shown(tester), [5, 3, 2, 1]);

    await choose(tester, 'Teams', ['1690', '254']);
    // One of the scouts and one of the teams, the match and the super forms.
    expect(shown(tester), [5, 3, 2]);
    expect(find.text('All Submitted Forms (3)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scout who got a new name is one person', (tester) async {
    await show(tester);
    await tester.tap(filter('Scouts'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(3));
    // The name of the newest form.
    expect(find.widgetWithText(CheckboxListTile, 'Dana'), findsOneWidget);
    expect(find.widgetWithText(CheckboxListTile, 'דנה'), findsNothing);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Dana'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(shown(tester), [2, 1]);
  });

  testWidgets('the X clears one filter, and Reset all of them', (tester) async {
    await show(tester);
    await choose(tester, 'Scouts', ['Yoav']);
    await choose(tester, 'Teams', ['1690']);
    expect(shown(tester), [5]);
    expect(find.byTooltip('Clear'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Clear').first);
    await tester.pumpAndSettle();
    expect(shown(tester), [5, 4, 2], reason: 'the team is still chosen');
    expect(find.byTooltip('Clear'), findsOneWidget);

    await choose(tester, 'Scouts', ['Yoav']);
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(shown(tester), [5, 4, 3, 2, 1]);
    expect(find.byTooltip('Clear'), findsNothing);
    expect(find.text('Reset'), findsNothing);
  });

  testWidgets('closing the list without Done changes nothing', (tester) async {
    await show(tester);
    await choose(tester, 'Scouts', ['Yoav']);
    await tester.tap(filter('Scouts'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Dana'));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(shown(tester), [5, 3]);
  });

  testWidgets('a chosen scout whose forms are gone does not hide the rest',
      (tester) async {
    await show(tester);
    await choose(tester, 'Teams', ['254']);
    expect(shown(tester), [3]);
    DataRepository.instance
      ..scouting = [match('c', 'תמר', 1690, 4, 11)]
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(shown(tester), [5, 4]);
    expect(find.byTooltip('Clear'), findsNothing);
  });

  testWidgets('a row says who the scout is, without the answers',
      (tester) async {
    await show(tester);
    expect(find.text('Scout: \u2068Dana\u2069'), findsOneWidget);
    // The name it was sent with stays.
    expect(find.text('Scout: \u2068דנה\u2069'), findsOneWidget);
    expect(find.text('Scout: \u2068Yoav\u2069'), findsNWidgets(2));
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
      final texts = tester.widgetList<Text>(find.descendant(
          of: find.byWidget(tile), matching: find.byType(Text)));
      expect(texts, hasLength(2), reason: 'the title and the scout');
    }
    expect(find.textContaining('12'), findsNothing);
    // How well a match form fits the others: only match forms have it.
    expect(find.byIcon(Icons.remove_circle_outline_rounded), findsNWidgets(4));
    expect(find.byTooltip('Not enough peer forms'), findsNWidgets(4));

    await LocaleService.instance.setLocale(const Locale('he'));
    await tester.pumpWidget(const SizedBox());
    await show(tester);
    expect(find.text('סקאוט: \u2068Dana\u2069'), findsOneWidget);
  });

  testWidgets('fits a small phone and a wide window, in both languages',
      (tester) async {
    DataRepository.instance.scouting = [
      match('a', 'Alexandra Ben-Shitrit Mizrahi', 2230, 1, 8),
      match('b', 'Yoav', 1690, 2, 9),
    ];
    for (final language in ['en', 'he']) {
      await LocaleService.instance.setLocale(Locale(language));
      final t = LocaleService.instance.text;
      for (final theme in [Elysium.theme(), Elysium.darkTheme()]) {
        for (final width in [360.0, 1400.0]) {
          await tester.pumpWidget(const SizedBox());
          await show(tester, width: width, theme: theme);
          await tester.tap(filter(t('Scouts')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.tap(find.byType(CheckboxListTile).first);
          await tester.tap(find.byType(CheckboxListTile).last);
          await tester.tap(find.text(t('Done')));
          await tester.pumpAndSettle();
          expect(find.text(t('Reset')), findsOneWidget,
              reason: '$language $width');
          expect(tester.takeException(), isNull, reason: '$language $width');
        }
      }
    }
  });

  testWidgets('the list to choose from can be searched, also in Hebrew',
      (tester) async {
    size(tester, 360, 640);
    Set<int>? answer;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => answer = await pickSeveral<int>(
            context,
            title: 'Scouts',
            items: [
              (1, 'Dana'),
              (2, 'תמר'),
              for (var i = 3; i < 40; i++) (i, 'Scout number $i'),
            ],
            picked: {1},
          ),
          child: const Text('Open'),
        ),
      ),
    ));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'תמ');
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsOneWidget);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'תמר'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'NUMBER 39');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    // What the search hid is still chosen.
    expect(answer, {1, 2, 39});
  });

  testWidgets('"Scout Ratings" is gone from the home screen of the Leader',
      (tester) async {
    size(tester, 360, 4000);
    CurrentEvent.instance.debugSet([event], event);
    EventMatches.instance.debugSet(event.id, []);
    await tester.pumpWidget(const MaterialApp(home: LeaderHomeScreen()));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Submitted forms'), findsOneWidget);
    expect(find.text('Assign matches'), findsOneWidget);
    expect(find.text('Scout Ratings'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
