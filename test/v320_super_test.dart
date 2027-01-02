import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/super_summary.dart';
import 'package:frc_scouting_app/widgets/simple_charts.dart';
import 'package:frc_scouting_app/widgets/super_forms_view.dart';

/// V3.2: all Super Scouting reports of a team together.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const event = CompetitionInfo(id: '2026test', name: 'Event', teams: [
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
  ]);
  final library = FormLibrary.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    library.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-super.json').readAsStringSync())!,
    ]);
    DataRepository.instance.superScouting = [];
  });
  tearDownAll(() => DataRepository.instance.superScouting = []);

  SuperScoutingEntry report(int number, Map<String, Object> answers,
      {String level = 'qm', String scout = 'Yoav', int minute = 0}) {
    final filled = FormAnswers();
    answers.forEach(filled.set);
    return superEntry(
      library.formFor(FormKind.superScouting, event.id)!,
      filled,
      FormStamp(
        id: '$level$number-$scout',
        uniqueKey: '$level$number-$scout',
        competition: event.id,
        scouterId: scout,
        scouterName: scout,
        team: 1690,
        seconds: 100,
        createdAt: '2026-12-24T10:${'${number + minute}'.padLeft(2, '0')}:00Z',
      ),
      (level: level, set: 1, number: number),
    );
  }

  List<SuperScoutingEntry> some() => [
        report(1, {'driving': 4, 'climbing': true, 'climbLevel': 'L2'}),
        // Two people watched the same match: it counts once.
        report(5, {'driving': 1, 'climbing': false, 'drivingNotes': 'Slow'}),
        report(
            5,
            {
              'driving': 3,
              'climbing': true,
              'climbLevel': 'L3',
              'generalNotes': 'Late note',
            },
            scout: 'Tamar',
            minute: 20),
        report(9, {
          'shooting': true,
          'accuracy': 5,
          'climbing': true,
          'climbLevel': 'L3'
        }),
        report(12, {'broke': true, 'brokeNote': 'x', 'conclusions': 'Strong'}),
        report(13, {'conclusions': 'Practice', 'driving': 5}, level: 'pm'),
      ];

  test('ratings, answers and the newest notes', () {
    final summary = SuperSummary.of(some())!;
    expect(summary.reports, 5);
    expect(summary.matches, 4);

    final driving =
        summary.numbers.firstWhere((n) => n.question.key == 'driving');
    expect(driving.average, 3); // 4, and 2 for the match two people saw
    expect(driving.byMatch,
        [('Q1', 4.0), ('Q5', 2.0), ('Q9', null), ('Q12', null)]);
    expect(
        summary.numbers.firstWhere((n) => n.question.key == 'accuracy').average,
        5);
    // Nobody rated it: there is no number.
    expect(summary.numbers.any((n) => n.question.key == 'bps'), isFalse);

    final climbing =
        summary.answers.firstWhere((a) => a.question.key == 'climbing');
    expect(climbing.reports, 4);
    expect(climbing.counts, [('Yes', 3), ('No', 1)]);
    expect(
        summary.answers
            .firstWhere((a) => a.question.key == 'climbLevel')
            .counts,
        [('L3', 2), ('L2', 1)]);

    // The report about match 5 was sent last.
    expect(
        [for (final n in summary.notes) n.text], ['Late note', 'x', 'Strong']);
  });

  test('practice matches and nothing at all', () {
    expect(SuperSummary.of(const []), isNull);
    expect(
        SuperSummary.of([
          report(1, {'driving': 5}, level: 'pm')
        ]),
        isNull);
    final one = SuperSummary.of([
      report(1, {'driving': 5})
    ])!;
    expect(one.reports, 1);
    // A report without an answer is still a report.
    expect(SuperSummary.of([report(1, {})])!.numbers, isEmpty);
  });

  Future<void> open(WidgetTester tester, List<SuperScoutingEntry> reports,
      {double width = 360}) async {
    tester.view.physicalSize = Size(width, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DataRepository.instance.superScouting = reports;
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SuperFormsView(competition: event))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'he']) {
    for (final width in [360.0, 1280.0]) {
      testWidgets('is above the reports ($language, ${width.round()})',
          (tester) async {
        await LocaleService.instance.setLocale(Locale(language));
        await open(tester, some(), width: width);
        expect(tester.takeException(), isNull);
        final t = LocaleService.instance.text;
        final title = find.text(t('Summary'));
        expect(title, findsOneWidget);
        expect(tester.getTopLeft(title).dy,
            lessThan(tester.getTopLeft(find.byType(ListTile).first).dy));
        expect(find.text('3/5'), findsOneWidget);
        expect(find.text(['${t('Yes')}: 3', '${t('No')}: 1'].inLine()), findsOneWidget);
        expect(find.textContaining('Strong'), findsOneWidget);
        expect(find.textContaining('Slow'), findsNothing);
        // Only a rating of several matches has a graph.
        expect(find.byType(BarsChart), findsOneWidget);
        expect(find.byType(ListTile), findsNWidgets(5));
      });
    }
  }

  testWidgets('one report says so', (tester) async {
    await open(tester, [
      report(1, {'driving': 5})
    ]);
    expect(
        find.text('Only 1 report, so this can change a lot.'), findsOneWidget);
    expect(find.text('5/5'), findsOneWidget);
    expect(find.byType(BarsChart), findsNothing);
  });

  testWidgets('only a practice report: no summary, the report is not listed',
      (tester) async {
    DataRepository.instance.superScouting = [
      report(1, {'driving': 5}, level: 'pm'),
    ];
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: SuperFormsView(competition: event))));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('Summary'), findsNothing);
  });
}
